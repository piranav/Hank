import AppKit
import HankKernel

@MainActor
public protocol LauncherViewControllerDelegate: AnyObject {
  func launcher(_ launcher: LauncherViewController, queryDidChange query: String)
  func launcher(
    _ launcher: LauncherViewController, execute action: CommandActionDescriptor,
    for command: CommandDescriptor)
  func launcherDidRequestDismiss(_ launcher: LauncherViewController)
}

@MainActor
public final class LauncherViewController: NSViewController {
  public weak var delegate: (any LauncherViewControllerDelegate)?
  public var iconProvider: ((IconSource) -> NSImage?)?
  public var onAIStop: (() -> Void)?
  public var onAIRetry: (() -> Void)?
  public var onAIPaste: ((String) -> Void)?

  private enum Mode {
    case results
    case actions(command: CommandDescriptor, actions: [CommandActionDescriptor])
  }

  private struct NavigationFrame {
    let scope: CommandScopeID
    let title: String
    let placeholder: String
    let query: String
    let results: [RankedResult]
    let selectedRow: Int
  }

  private let visualEffectView = NSVisualEffectView()
  private let searchField = LauncherSearchField()
  private let separator = NSBox()
  private let scrollView = NSScrollView()
  private let tableView = NSTableView()
  private let footerLabel = NSTextField(labelWithString: "")
  private let performanceHUDLabel = NSTextField(labelWithString: "")
  private let emptyTitle = NSTextField(labelWithString: "")
  private let emptySubtitle = NSTextField(labelWithString: "")
  private let emptyContainer = NSStackView()
  private let permissionOverlay = NSVisualEffectView()
  private let permissionTitle = NSTextField(labelWithString: "")
  private let permissionMessage = NSTextField(wrappingLabelWithString: "")
  private let permissionGrantButton = NSButton(title: "Grant Access", target: nil, action: nil)
  private let permissionCancelButton = NSButton(title: "Not Now", target: nil, action: nil)
  private var permissionGrantAction: (() -> Void)?
  private var permissionCancelAction: (() -> Void)?
  private let aiOverlay = NSVisualEffectView()
  private let aiTitle = NSTextField(labelWithString: "")
  private let aiMetadata = NSTextField(labelWithString: "")
  private let aiTextView = NSTextView()
  private let aiProgress = NSProgressIndicator()
  private let aiStopButton = NSButton(title: "Stop", target: nil, action: nil)
  private let aiRetryButton = NSButton(title: "Retry", target: nil, action: nil)
  private let aiPasteButton = NSButton(title: "Paste", target: nil, action: nil)
  private let aiCopyButton = NSButton(title: "Copy", target: nil, action: nil)
  private let aiCloseButton = NSButton(title: "Close", target: nil, action: nil)

  private var results: [RankedResult] = []
  private var isSearching = false
  private var mode: Mode = .results
  private var configuration = HankVisualConfiguration()
  private var navigationStack: [NavigationFrame] = []
  private var scopeTitle = "Hank"
  private var scopePlaceholder = "Search applications and commands…"

  public private(set) var currentScope: CommandScopeID = .root

  public override func loadView() {
    visualEffectView.material = .hudWindow
    visualEffectView.blendingMode = .behindWindow
    visualEffectView.state = .active
    visualEffectView.wantsLayer = true
    visualEffectView.layer?.cornerRadius = 14
    visualEffectView.layer?.masksToBounds = true
    view = visualEffectView
    configureSearchField()
    configureTable()
    configureFooter()
    configurePerformanceHUD()
    configureEmptyState()
    configurePermissionOverlay()
    configureAIOverlay()
    installConstraints()
  }

  public override func viewDidAppear() {
    super.viewDidAppear()
    focusSearchField()
  }

  public func prepareForPresentation() {
    mode = .results
    navigationStack.removeAll()
    currentScope = .root
    scopeTitle = "Hank"
    scopePlaceholder = "Search applications and commands…"
    searchField.placeholderString = scopePlaceholder
    searchField.stringValue = ""
    dismissAIResponse()
    updateEmptyState()
    tableView.reloadData()
    selectFirstRow()
    focusSearchField()
  }

  public func focusSearchField() {
    view.window?.makeFirstResponder(searchField)
  }

  public var query: String { searchField.stringValue }

  public var canNavigateBack: Bool { !navigationStack.isEmpty }

  public func setQuery(_ query: String, notifyDelegate: Bool = true) {
    mode = .results
    searchField.stringValue = query
    if notifyDelegate {
      delegate?.launcher(self, queryDidChange: query)
    }
    updateEmptyState()
  }

  public func openActionsForTesting() {
    openActions()
  }

  public func setResults(_ results: [RankedResult]) {
    let selectedCommandID = self.results.indices.contains(tableView.selectedRow)
      ? self.results[tableView.selectedRow].command.id
      : nil
    self.results = results
    isSearching = false
    guard case .results = mode else { return }
    tableView.reloadData()
    if let selectedCommandID,
      let selectedIndex = results.firstIndex(where: { $0.command.id == selectedCommandID })
    {
      tableView.selectRowIndexes(IndexSet(integer: selectedIndex), byExtendingSelection: false)
    } else {
      selectFirstRow()
    }
    updateEmptyState()
    updateFooter()
  }

  public func setSearching(_ searching: Bool) {
    isSearching = searching
    updateEmptyState()
    updateFooter()
  }

  public func setPerformanceHUD(
    enabled: Bool,
    hotKeyMilliseconds: Double?,
    queryMilliseconds: Double?
  ) {
    performanceHUDLabel.isHidden = !enabled
    guard enabled else { return }
    let hotKey = hotKeyMilliseconds.map { String(format: "%.1f ms", $0) } ?? "—"
    let query = queryMilliseconds.map { String(format: "%.1f ms", $0) } ?? "—"
    performanceHUDLabel.stringValue = "Frame \(hotKey)  ·  Query \(query)"
  }

  public func showExecutionReport(_ report: CommandExecutionReport) {
    let detail = report.details.prefix(2).joined(separator: " · ")
    footerLabel.stringValue = detail.isEmpty ? report.title : "\(report.title) · \(detail)"
    footerLabel.toolTip = ([report.title] + report.details).joined(separator: "\n")
    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
      self?.footerLabel.toolTip = nil
      self?.updateFooter()
    }
  }

  public func showPermissionPrompt(
    title: String,
    message: String,
    onGrant: @escaping () -> Void,
    onCancel: @escaping () -> Void
  ) {
    permissionTitle.stringValue = title
    permissionMessage.stringValue = message
    permissionGrantAction = onGrant
    permissionCancelAction = onCancel
    permissionGrantButton.isEnabled = true
    permissionGrantButton.title = "Grant Access"
    permissionOverlay.isHidden = false
    view.window?.makeFirstResponder(permissionGrantButton)
  }

  public func updatePermissionPrompt(message: String, isWaiting: Bool) {
    permissionMessage.stringValue = message
    permissionGrantButton.title = isWaiting ? "Waiting for macOS…" : "Grant Access"
    permissionGrantButton.isEnabled = !isWaiting
  }

  public func dismissPermissionPrompt() {
    permissionOverlay.isHidden = true
    permissionGrantAction = nil
    permissionCancelAction = nil
    focusSearchField()
  }

  public func showAIResponse(
    title: String,
    metadata: String,
    text: String,
    isStreaming: Bool
  ) {
    aiTitle.stringValue = title
    aiMetadata.stringValue = metadata
    aiTextView.string = text
    aiProgress.isHidden = !isStreaming
    if isStreaming { aiProgress.startAnimation(nil) } else { aiProgress.stopAnimation(nil) }
    aiCopyButton.isEnabled = !text.isEmpty
    aiPasteButton.isEnabled = !text.isEmpty && !isStreaming
    aiStopButton.isHidden = !isStreaming
    aiRetryButton.isHidden = isStreaming
    aiOverlay.isHidden = false
    aiTextView.scrollToEndOfDocument(nil)
    view.window?.makeFirstResponder(aiTextView)
  }

  public func dismissAIResponse() {
    aiOverlay.isHidden = true
    aiProgress.stopAnimation(nil)
    aiTextView.string = ""
  }

  public func pushScope(
    _ scope: CommandScopeID,
    title: String,
    placeholder: String = "Search…",
    initialQuery: String = ""
  ) {
    navigationStack.append(
      NavigationFrame(
        scope: currentScope,
        title: scopeTitle,
        placeholder: scopePlaceholder,
        query: searchField.stringValue,
        results: results,
        selectedRow: tableView.selectedRow
      ))
    showScope(scope, title: title, placeholder: placeholder, initialQuery: initialQuery)
  }

  public func replaceScope(
    _ scope: CommandScopeID,
    title: String,
    placeholder: String = "Search…"
  ) {
    showScope(scope, title: title, placeholder: placeholder, initialQuery: "")
  }

  @discardableResult
  public func popScope() -> Bool {
    guard let frame = navigationStack.popLast() else { return false }
    mode = .results
    isSearching = false
    currentScope = frame.scope
    scopeTitle = frame.title
    scopePlaceholder = frame.placeholder
    searchField.placeholderString = frame.placeholder
    searchField.stringValue = frame.query
    results = frame.results
    tableView.rowHeight = 58 * configuration.textScale
    tableView.reloadData()
    if results.indices.contains(frame.selectedRow) {
      tableView.selectRowIndexes(IndexSet(integer: frame.selectedRow), byExtendingSelection: false)
      tableView.scrollRowToVisible(frame.selectedRow)
    } else {
      selectFirstRow()
    }
    updateEmptyState()
    updateFooter()
    focusSearchField()
    delegate?.launcher(self, queryDidChange: frame.query)
    return true
  }

  public func apply(configuration: HankVisualConfiguration) {
    self.configuration = configuration
    switch configuration.appearance {
    case .system: view.appearance = nil
    case .light: view.appearance = NSAppearance(named: .aqua)
    case .dark: view.appearance = NSAppearance(named: .darkAqua)
    }
    tableView.rowHeight = 58 * configuration.textScale
    tableView.reloadData()
  }

  private func configureSearchField() {
    searchField.placeholderString = "Search applications and commands…"
    searchField.font = .systemFont(ofSize: 20, weight: .medium)
    searchField.focusRingType = .none
    searchField.isBezeled = false
    searchField.drawsBackground = false
    searchField.delegate = self
    searchField.translatesAutoresizingMaskIntoConstraints = false
    searchField.setAccessibilityLabel("Hank search")
    searchField.onKeyCommand = { [weak self] command in
      self?.handle(command)
    }
    visualEffectView.addSubview(searchField)

    separator.boxType = .separator
    separator.translatesAutoresizingMaskIntoConstraints = false
    visualEffectView.addSubview(separator)
  }

  private func configureTable() {
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("HankPrimaryColumn"))
    column.resizingMask = .autoresizingMask
    tableView.addTableColumn(column)
    tableView.headerView = nil
    tableView.backgroundColor = .clear
    tableView.gridStyleMask = []
    tableView.intercellSpacing = .zero
    tableView.rowHeight = 58
    tableView.selectionHighlightStyle = .none
    tableView.usesAutomaticRowHeights = false
    tableView.delegate = self
    tableView.dataSource = self
    tableView.target = self
    tableView.action = #selector(singleClick)
    tableView.doubleAction = #selector(doubleClick)
    tableView.setAccessibilityLabel("Hank results")

    scrollView.documentView = tableView
    scrollView.drawsBackground = false
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.translatesAutoresizingMaskIntoConstraints = false
    visualEffectView.addSubview(scrollView)
  }

  private func configureFooter() {
    footerLabel.font = .systemFont(ofSize: 11)
    footerLabel.textColor = .tertiaryLabelColor
    footerLabel.alignment = .right
    footerLabel.stringValue = "⌥Space to reopen  ·  Esc to close"
    footerLabel.translatesAutoresizingMaskIntoConstraints = false
    visualEffectView.addSubview(footerLabel)
  }

  private func configurePerformanceHUD() {
    performanceHUDLabel.font = .monospacedSystemFont(ofSize: 10, weight: .medium)
    performanceHUDLabel.textColor = .systemOrange
    performanceHUDLabel.alignment = .left
    performanceHUDLabel.isHidden = true
    performanceHUDLabel.translatesAutoresizingMaskIntoConstraints = false
    performanceHUDLabel.setAccessibilityLabel("Hank performance measurements")
    visualEffectView.addSubview(performanceHUDLabel)
  }

  private func configureEmptyState() {
    emptyTitle.font = .systemFont(ofSize: 15, weight: .semibold)
    emptyTitle.alignment = .center
    emptySubtitle.font = .systemFont(ofSize: 12)
    emptySubtitle.textColor = .secondaryLabelColor
    emptySubtitle.alignment = .center
    emptyContainer.orientation = .vertical
    emptyContainer.alignment = .centerX
    emptyContainer.spacing = 6
    emptyContainer.addArrangedSubview(emptyTitle)
    emptyContainer.addArrangedSubview(emptySubtitle)
    emptyContainer.translatesAutoresizingMaskIntoConstraints = false
    visualEffectView.addSubview(emptyContainer)
  }

  private func configurePermissionOverlay() {
    permissionOverlay.material = .popover
    permissionOverlay.blendingMode = .withinWindow
    permissionOverlay.state = .active
    permissionOverlay.wantsLayer = true
    permissionOverlay.layer?.cornerRadius = 14
    permissionOverlay.translatesAutoresizingMaskIntoConstraints = false
    permissionOverlay.isHidden = true

    permissionTitle.font = .systemFont(ofSize: 20, weight: .semibold)
    permissionTitle.alignment = .center
    permissionMessage.font = .systemFont(ofSize: 13)
    permissionMessage.textColor = .secondaryLabelColor
    permissionMessage.alignment = .center
    permissionMessage.maximumNumberOfLines = 5
    permissionMessage.preferredMaxLayoutWidth = 470

    permissionGrantButton.bezelStyle = .rounded
    permissionGrantButton.keyEquivalent = "\r"
    permissionGrantButton.target = self
    permissionGrantButton.action = #selector(grantPermission)
    permissionCancelButton.bezelStyle = .rounded
    permissionCancelButton.keyEquivalent = "\u{1b}"
    permissionCancelButton.target = self
    permissionCancelButton.action = #selector(cancelPermission)

    let buttons = NSStackView(views: [permissionCancelButton, permissionGrantButton])
    buttons.orientation = .horizontal
    buttons.spacing = 10
    buttons.distribution = .fillEqually
    let stack = NSStackView(views: [permissionTitle, permissionMessage, buttons])
    stack.orientation = .vertical
    stack.alignment = .centerX
    stack.spacing = 16
    stack.translatesAutoresizingMaskIntoConstraints = false
    permissionOverlay.addSubview(stack)
    visualEffectView.addSubview(permissionOverlay)
    NSLayoutConstraint.activate([
      stack.centerXAnchor.constraint(equalTo: permissionOverlay.centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: permissionOverlay.centerYAnchor),
      stack.leadingAnchor.constraint(greaterThanOrEqualTo: permissionOverlay.leadingAnchor, constant: 36),
      stack.trailingAnchor.constraint(lessThanOrEqualTo: permissionOverlay.trailingAnchor, constant: -36),
      buttons.widthAnchor.constraint(equalToConstant: 280),
    ])
  }

  private func configureAIOverlay() {
    aiOverlay.material = .popover
    aiOverlay.blendingMode = .withinWindow
    aiOverlay.state = .active
    aiOverlay.wantsLayer = true
    aiOverlay.layer?.cornerRadius = 14
    aiOverlay.translatesAutoresizingMaskIntoConstraints = false
    aiOverlay.isHidden = true

    aiTitle.font = .systemFont(ofSize: 18, weight: .semibold)
    aiMetadata.font = .systemFont(ofSize: 11)
    aiMetadata.textColor = .secondaryLabelColor
    aiMetadata.lineBreakMode = .byTruncatingTail
    aiProgress.style = .spinning
    aiProgress.controlSize = .small
    aiProgress.isHidden = true

    aiTextView.isEditable = false
    aiTextView.isSelectable = true
    aiTextView.drawsBackground = false
    aiTextView.font = .systemFont(ofSize: 13.5)
    aiTextView.textColor = .labelColor
    aiTextView.textContainerInset = NSSize(width: 8, height: 8)
    aiTextView.isAutomaticQuoteSubstitutionEnabled = false
    aiTextView.isAutomaticDashSubstitutionEnabled = false

    let responseScroll = NSScrollView()
    responseScroll.documentView = aiTextView
    responseScroll.drawsBackground = false
    responseScroll.hasVerticalScroller = true
    responseScroll.autohidesScrollers = true

    aiCopyButton.target = self
    aiCopyButton.action = #selector(copyAIResponse)
    aiPasteButton.target = self
    aiPasteButton.action = #selector(pasteAIResponse)
    aiPasteButton.keyEquivalent = "\r"
    aiPasteButton.keyEquivalentModifierMask = [.command]
    aiStopButton.target = self
    aiStopButton.action = #selector(stopAIResponse)
    aiRetryButton.target = self
    aiRetryButton.action = #selector(retryAIResponse)
    aiCloseButton.target = self
    aiCloseButton.action = #selector(closeAIResponse)
    aiCloseButton.keyEquivalent = "\u{1b}"

    let header = NSStackView(views: [aiTitle, aiProgress, aiMetadata])
    header.orientation = .horizontal
    header.alignment = .centerY
    header.spacing = 8
    aiMetadata.setContentHuggingPriority(.defaultLow, for: .horizontal)
    let buttons = NSStackView(
      views: [aiCloseButton, aiStopButton, aiRetryButton, aiCopyButton, aiPasteButton])
    buttons.orientation = .horizontal
    buttons.spacing = 8
    let stack = NSStackView(views: [header, responseScroll, buttons])
    stack.orientation = .vertical
    stack.alignment = .trailing
    stack.spacing = 10
    stack.translatesAutoresizingMaskIntoConstraints = false
    responseScroll.translatesAutoresizingMaskIntoConstraints = false
    header.translatesAutoresizingMaskIntoConstraints = false
    aiOverlay.addSubview(stack)
    visualEffectView.addSubview(aiOverlay)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: aiOverlay.leadingAnchor, constant: 18),
      stack.trailingAnchor.constraint(equalTo: aiOverlay.trailingAnchor, constant: -18),
      stack.topAnchor.constraint(equalTo: aiOverlay.topAnchor, constant: 16),
      stack.bottomAnchor.constraint(equalTo: aiOverlay.bottomAnchor, constant: -14),
      header.widthAnchor.constraint(equalTo: stack.widthAnchor),
      responseScroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
      responseScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 250),
    ])
  }

  private func installConstraints() {
    NSLayoutConstraint.activate([
      searchField.leadingAnchor.constraint(equalTo: visualEffectView.leadingAnchor, constant: 22),
      searchField.trailingAnchor.constraint(
        equalTo: visualEffectView.trailingAnchor, constant: -22),
      searchField.topAnchor.constraint(equalTo: visualEffectView.topAnchor, constant: 17),
      searchField.heightAnchor.constraint(equalToConstant: 34),

      separator.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 15),
      separator.leadingAnchor.constraint(equalTo: visualEffectView.leadingAnchor),
      separator.trailingAnchor.constraint(equalTo: visualEffectView.trailingAnchor),

      scrollView.topAnchor.constraint(equalTo: separator.bottomAnchor),
      scrollView.leadingAnchor.constraint(equalTo: visualEffectView.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: visualEffectView.trailingAnchor),
      scrollView.bottomAnchor.constraint(equalTo: footerLabel.topAnchor, constant: -8),

      footerLabel.leadingAnchor.constraint(equalTo: visualEffectView.leadingAnchor, constant: 16),
      footerLabel.trailingAnchor.constraint(
        equalTo: visualEffectView.trailingAnchor, constant: -16),
      footerLabel.bottomAnchor.constraint(equalTo: visualEffectView.bottomAnchor, constant: -10),
      footerLabel.heightAnchor.constraint(equalToConstant: 17),

      performanceHUDLabel.leadingAnchor.constraint(
        equalTo: visualEffectView.leadingAnchor, constant: 16),
      performanceHUDLabel.centerYAnchor.constraint(equalTo: footerLabel.centerYAnchor),

      emptyContainer.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
      emptyContainer.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),

      permissionOverlay.leadingAnchor.constraint(equalTo: visualEffectView.leadingAnchor, constant: 14),
      permissionOverlay.trailingAnchor.constraint(equalTo: visualEffectView.trailingAnchor, constant: -14),
      permissionOverlay.topAnchor.constraint(equalTo: visualEffectView.topAnchor, constant: 14),
      permissionOverlay.bottomAnchor.constraint(equalTo: visualEffectView.bottomAnchor, constant: -14),

      aiOverlay.leadingAnchor.constraint(equalTo: visualEffectView.leadingAnchor, constant: 14),
      aiOverlay.trailingAnchor.constraint(equalTo: visualEffectView.trailingAnchor, constant: -14),
      aiOverlay.topAnchor.constraint(equalTo: visualEffectView.topAnchor, constant: 14),
      aiOverlay.bottomAnchor.constraint(equalTo: visualEffectView.bottomAnchor, constant: -14),
    ])
  }

  @objc private func grantPermission() {
    permissionGrantAction?()
  }

  @objc private func cancelPermission() {
    permissionCancelAction?()
  }

  @objc private func copyAIResponse() {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(aiTextView.string, forType: .string)
    aiMetadata.stringValue = "Copied"
  }

  @objc private func pasteAIResponse() {
    guard !aiTextView.string.isEmpty else { return }
    onAIPaste?(aiTextView.string)
  }

  @objc private func stopAIResponse() {
    aiMetadata.stringValue = "Stopping…"
    onAIStop?()
  }

  @objc private func retryAIResponse() {
    onAIRetry?()
  }

  @objc private func closeAIResponse() {
    dismissAIResponse()
    focusSearchField()
  }

  private func handle(_ command: LauncherKeyCommand) {
    switch command {
    case .moveUp: moveSelection(delta: -1)
    case .moveDown: moveSelection(delta: 1)
    case .executePrimary: executeSelected()
    case .executeSecondary: executeSecondary()
    case .openActions: openActions()
    case .navigateBack:
      if case .results = mode, searchField.stringValue.isEmpty {
        _ = popScope()
      }
    case .escape:
      if case .actions = mode {
        mode = .results
        tableView.rowHeight = 58 * configuration.textScale
        tableView.reloadData()
        selectFirstRow()
        updateEmptyState()
        updateFooter()
      } else {
        delegate?.launcherDidRequestDismiss(self)
      }
    }
  }

  private func moveSelection(delta: Int) {
    let count = tableView.numberOfRows
    guard count > 0 else { return }
    let current = max(0, tableView.selectedRow)
    let next = min(max(0, current + delta), count - 1)
    tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
    tableView.scrollRowToVisible(next)
    tableView.reloadData(
      forRowIndexes: IndexSet(integersIn: 0..<count), columnIndexes: IndexSet(integer: 0))
  }

  private func executeSelected() {
    let row = tableView.selectedRow
    guard row >= 0 else { return }
    switch mode {
    case .results:
      guard results.indices.contains(row), let primary = results[row].command.primaryAction else {
        return
      }
      delegate?.launcher(self, execute: primary, for: results[row].command)
    case .actions(let command, let actions):
      guard actions.indices.contains(row) else { return }
      delegate?.launcher(self, execute: actions[row], for: command)
    }
  }

  private func executeSecondary() {
    guard case .results = mode else { return }
    let row = tableView.selectedRow
    guard results.indices.contains(row), results[row].command.actions.count > 1 else { return }
    delegate?.launcher(self, execute: results[row].command.actions[1], for: results[row].command)
  }

  private func openActions() {
    guard case .results = mode else { return }
    let row = tableView.selectedRow
    guard results.indices.contains(row) else { return }
    let command = results[row].command
    mode = .actions(command: command, actions: command.actions)
    tableView.rowHeight = 48
    tableView.reloadData()
    selectFirstRow()
    emptyContainer.isHidden = true
    footerLabel.stringValue = "↩ Run Action  ·  Esc Back"
  }

  private func selectFirstRow() {
    if tableView.numberOfRows > 0 {
      tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
    } else {
      tableView.deselectAll(nil)
    }
  }

  private func updateEmptyState() {
    guard case .results = mode else {
      emptyContainer.isHidden = true
      return
    }
    emptyContainer.isHidden = !results.isEmpty
    if results.isEmpty, isSearching {
      emptyTitle.stringValue = "Searching…"
      emptySubtitle.stringValue =
        currentScope == .root ? "Looking for matches." : "Searching \(scopeTitle.lowercased())…"
      return
    }
    if searchField.stringValue.isEmpty {
      if currentScope == .root {
        emptyTitle.stringValue = "Ready when you are"
        emptySubtitle.stringValue =
          "Type to find an app or utility. Favorites and recent apps will appear here."
      } else {
        emptyTitle.stringValue = scopeTitle
        emptySubtitle.stringValue = "Type to search, or press Delete to go back."
      }
    } else {
      emptyTitle.stringValue = "No matches"
      emptySubtitle.stringValue = "Try a shorter name or a different spelling."
    }
  }

  private func showScope(
    _ scope: CommandScopeID,
    title: String,
    placeholder: String,
    initialQuery: String
  ) {
    mode = .results
    isSearching = !initialQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    currentScope = scope
    scopeTitle = title
    scopePlaceholder = placeholder
    searchField.placeholderString = placeholder
    searchField.stringValue = initialQuery
    results = []
    tableView.rowHeight = 58 * configuration.textScale
    tableView.reloadData()
    updateEmptyState()
    updateFooter()
    focusSearchField()
    delegate?.launcher(self, queryDidChange: initialQuery)
  }

  private func updateFooter() {
    let scopeHint = currentScope == .root ? "" : "\(scopeTitle)  ·  "
    let backHint = canNavigateBack ? "⌫ Back  ·  " : ""
    footerLabel.stringValue =
      results.isEmpty
      ? "\(scopeHint)\(backHint)⌥Space to reopen  ·  Esc to close"
      : "\(scopeHint)\(backHint)↩ Open  ·  ⌘↩ Alternate  ·  ⌘K Actions"
  }

  @objc private func singleClick() {
    let row = tableView.clickedRow
    guard results.indices.contains(row) else { return }
    tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    let command = results[row].command
    if case .scope = command.kind {
      executeSelected()
    } else if command.mode == .fallback {
      executeSelected()
    }
  }

  @objc private func doubleClick() {
    executeSelected()
  }
}

extension LauncherViewController: NSTextFieldDelegate {
  public func controlTextDidChange(_ notification: Notification) {
    guard case .results = mode else { return }
    delegate?.launcher(self, queryDidChange: searchField.stringValue)
  }

  public func control(
    _ control: NSControl,
    textView: NSTextView,
    doCommandBy commandSelector: Selector
  ) -> Bool {
    guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else {
      return false
    }
    handle(.escape)
    return true
  }
}

extension LauncherViewController: NSTableViewDataSource, NSTableViewDelegate {
  public func numberOfRows(in tableView: NSTableView) -> Int {
    switch mode {
    case .results: results.count
    case .actions(_, let actions): actions.count
    }
  }

  public func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
    switch mode {
    case .results: 58 * configuration.textScale
    case .actions: 48
    }
  }

  public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int)
    -> NSView?
  {
    switch mode {
    case .results:
      guard results.indices.contains(row) else { return nil }
      let rowView =
        (tableView.makeView(withIdentifier: LauncherRowView.identifier, owner: self)
          as? LauncherRowView)
        ?? LauncherRowView()
      let result = results[row]
      rowView.configure(
        result: result,
        image: iconProvider?(result.command.icon) ?? defaultImage(for: result.command.icon),
        textScale: configuration.textScale,
        selected: row == tableView.selectedRow
      )
      return rowView
    case .actions(_, let actions):
      guard actions.indices.contains(row) else { return nil }
      let rowView =
        (tableView.makeView(withIdentifier: ActionRowView.identifier, owner: self) as? ActionRowView)
        ?? ActionRowView()
      rowView.configure(action: actions[row], selected: row == tableView.selectedRow)
      return rowView
    }
  }

  public func tableViewSelectionDidChange(_ notification: Notification) {
    let count = tableView.numberOfRows
    guard count > 0 else { return }
    tableView.reloadData(
      forRowIndexes: IndexSet(integersIn: 0..<count), columnIndexes: IndexSet(integer: 0))
  }

  private func defaultImage(for source: IconSource) -> NSImage? {
    switch source {
    case .systemSymbol(let name):
      return NSImage(systemSymbolName: name, accessibilityDescription: nil)
    case .application(let url):
      return NSWorkspace.shared.icon(forFile: url.path)
    case .file(let url):
      return NSWorkspace.shared.icon(forFile: url.path)
    case .emoji(let value):
      let image = NSImage(size: NSSize(width: 32, height: 32))
      image.lockFocus()
      NSString(string: value).draw(
        in: NSRect(x: 0, y: 1, width: 32, height: 31),
        withAttributes: [.font: NSFont.systemFont(ofSize: 25), .paragraphStyle: centeredStyle()]
      )
      image.unlockFocus()
      return image
    case .color(let hex): return colorSwatch(hex: hex)
    case .none:
      return nil
    }
  }

  private func centeredStyle() -> NSParagraphStyle {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    return style
  }

  private func colorSwatch(hex: String) -> NSImage? {
    let normalized = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
    guard normalized.count == 6, let value = UInt64(normalized, radix: 16) else { return nil }
    let color = NSColor(
      red: CGFloat((value >> 16) & 0xff) / 255,
      green: CGFloat((value >> 8) & 0xff) / 255,
      blue: CGFloat(value & 0xff) / 255,
      alpha: 1
    )
    let image = NSImage(size: NSSize(width: 32, height: 32))
    image.lockFocus()
    color.setFill()
    NSBezierPath(roundedRect: NSRect(x: 1, y: 1, width: 30, height: 30), xRadius: 7, yRadius: 7)
      .fill()
    image.unlockFocus()
    return image
  }
}
