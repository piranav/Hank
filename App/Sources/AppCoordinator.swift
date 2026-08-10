import AppKit
import CoreGraphics
import HankAX
import HankAI
import HankBuiltins
import HankEvents
import HankKernel
import HankPermissions
import HankSecrets
import HankStore
import HankUI
import HankWindowing
import OSLog
import ServiceManagement

private extension String {
  var nilIfEmpty: String? { isEmpty ? nil : self }
}

@MainActor
final class AppCoordinator: NSObject {
  private let logger = Logger(subsystem: "com.piranav.Hank", category: "AppCoordinator")
  private let clock = ContinuousClock()

  private let paths: HankPaths
  private let preferences: AppPreferences
  private let usageRepository: GRDBUsageRepository
  private let registry = CommandRegistry()
  private let providerRegistry = CommandProviderRegistry()
  private let rankingService = RankingService()
  private let dispatcher = CommandActionDispatcher()
  private let applicationIndexer: ApplicationIndexer
  private let hotKeyRegistrar = GlobalHotKeyRegistrar()
  private let commandHotKeyCenter = CommandHotKeyCenter()
  private let doubleTapModifierMonitor = DoubleTapModifierMonitor()
  private let performanceMetrics = LauncherPerformanceMetrics()
  private let diagnosticCenter: DiagnosticCenter
  private let iconCache: ApplicationIconCache
  private let calculatorEngine: CalculatorEngine
  private let fileSearchAccessManager: FileSearchAccessManager
  private let fileSearchScopeStore: FileSearchScopeStore
  private let fileSearchBackend: SpotlightFileSearchBackend
  private let clipboardMonitor: ClipboardMonitor
  private let pasteService: ClipboardPasteService
  private let permissionCenter = PermissionCenter()
  private let snippetRenderer = SnippetRenderer()
  private let accessibility = AccessibilityService()
  private let menuSearchCache = MenuSearchCache()
  private let selectionService: SelectionService
  private let aiCredentialVault: KeychainCredentialVault
  private let utilityCredentialVault = KeychainCredentialVault(
    service: "com.piranav.Hank.utilities")
  private let aiService: AIService
  private let aiToolRegistry = AIToolRegistry()
  private let aiToolAuthorizer = AIAlertToolAuthorizer()

  private let launcherViewController = LauncherViewController()
  private let panel: CommandPanel
  private let panelPresenter: PanelPresenter
  private let settingsModel: SettingsViewModel
  private let settingsWindowController: SettingsWindowController
  private let windowLayoutEditorWindowController = WindowLayoutEditorWindowController()
  private var aiChatWindowController: AIChatWindowController?
  private var welcomeWindowController: WelcomeWindowController?
  private var snippetExpansionController: SnippetExpansionController?

  private var statusItem: NSStatusItem?
  private var applicationRecords: [ApplicationRecord] = []
  private var candidates: [SearchCandidate] = []
  private var searchTask: Task<Void, Never>?
  private var rootFileSearchTask: Task<Void, Never>?
  private var rootFileSearchQuery: String?
  private var rootSearchResults: [RankedResult] = []
  private var rootFileResults: [RankedResult] = []
  private var indexTask: Task<Void, Never>?
  private var watcherDebounceTask: Task<Void, Never>?
  private var directoryWatcher: ApplicationDirectoryWatcher?
  private var workspaceObservers: [NSObjectProtocol] = []
  private var hotKeyAvailable = false
  private var didOpenActionsForCapture = false
  private var searchRevision: UInt64 = 0
  private var utilityActivityMessage: String?
  private var directInvocationTargetApplication: NSRunningApplication?
  private var accessibilityPermissionTask: Task<Void, Never>?
  private var activeAIExecutionTask: Task<Void, Never>?
  private var activeAIExecutionID: UUID?
  private var lastAIInvocation: (CommandActionDescriptor, CommandDescriptor)?
  private var hasReadyAIProvider = false

  init(paths: HankPaths, usageRepository: GRDBUsageRepository) {
    self.paths = paths
    diagnosticCenter = DiagnosticCenter(directory: paths.logs)
    self.usageRepository = usageRepository
    let appPreferences = AppPreferences()
    preferences = appPreferences
    applicationIndexer = ApplicationIndexer(snapshotURL: paths.applicationIndexURL)
    iconCache = ApplicationIconCache(directory: paths.iconCacheURL)
    calculatorEngine = CalculatorEngine(currencyCacheURL: paths.currencyCacheURL)
    let fileAccessManager = FileSearchAccessManager()
    fileSearchAccessManager = fileAccessManager
    let fileScopeStore = FileSearchScopeStore(roots: fileAccessManager.searchRoots)
    fileSearchScopeStore = fileScopeStore
    fileSearchBackend = SpotlightFileSearchBackend(scopeStore: fileScopeStore)
    clipboardMonitor = ClipboardMonitor(
      repository: usageRepository,
      imageDirectory: paths.clipboardImagesURL,
      retention: appPreferences.clipboardRetention
    )
    pasteService = ClipboardPasteService(
      imageDirectory: paths.clipboardImagesURL,
      restoreDelay: { .milliseconds(appPreferences.pasteRestoreDelayMilliseconds) }
    )
    selectionService = SelectionService(
      accessibility: accessibility,
      pasteboard: pasteService,
      clipboardMonitor: clipboardMonitor,
      fallbackEnabled: { appPreferences.selectionFallbackEnabled }
    )
    let credentialVault = KeychainCredentialVault()
    aiCredentialVault = credentialVault
    aiService = AIService(vault: credentialVault)

    panel = CommandPanel(contentRect: NSRect(origin: .zero, size: preferences.panelSize.size))
    if ProcessInfo.processInfo.arguments.contains("--allow-capture") {
      panel.sharingType = .readOnly
    }
    panelPresenter = PanelPresenter(panel: panel)

    let version =
      Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
      ?? "0.1.0-dev"
    settingsModel = SettingsViewModel(
      hotKey: preferences.hotKey,
      menuBarEnabled: preferences.menuBarEnabled,
      launchAtLogin: SMAppService.mainApp.status == .enabled,
      doubleTapModifier: appPreferences.doubleTapModifier,
      appearance: preferences.appearance,
      textScale: preferences.textScale,
      panelSize: preferences.panelSize,
      applicationSupportPath: paths.applicationSupport.path,
      cachePath: paths.caches.path,
      logsPath: paths.logs.path,
      version: version,
      picturesCapturePath: paths.picturesCaptureURL.path,
      movieRecordingsPath: paths.movieRecordingsURL.path,
      audioRecordingsPath: paths.audioRecordingsURL.path
    )
    settingsWindowController = SettingsWindowController(model: settingsModel)
    super.init()

    launcherViewController.delegate = self
    launcherViewController.iconProvider = { [weak self] source -> NSImage? in
      guard let self else { return nil }
      switch source {
      case .application(let url): return self.iconCache.icon(for: url)
      case .file(let url): return NSWorkspace.shared.icon(forFile: url.path)
      case .systemSymbol(let name):
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)
      case .emoji, .color: return nil
      case .none: return nil
      }
    }
    launcherViewController.apply(configuration: preferences.visualConfiguration)
    launcherViewController.onAIStop = { [weak self] in
      self?.activeAIExecutionTask?.cancel()
    }
    launcherViewController.onAIRetry = { [weak self] in
      guard let self, let invocation = self.lastAIInvocation else { return }
      self.performAuthorized(action: invocation.0, for: invocation.1)
    }
    launcherViewController.onAIPaste = { [weak self] text in
      guard let self else { return }
      Task { @MainActor [weak self] in
        guard let self else { return }
        do {
          let item = StoredClipboardItem(
            kind: .text,
            text: text,
            contentHash: "quick-ai.\(UUID().uuidString.lowercased())"
          )
          try await self.pasteService.paste(item, into: self.phase3TargetApplication())
          self.launcherViewController.dismissAIResponse()
          self.panelPresenter.hide(restoreTarget: false)
        } catch {
          self.present(error: error)
        }
      }
    }
    panel.contentViewController = launcherViewController
    panelPresenter.onDismiss = { [weak self] in
      self?.searchTask?.cancel()
      self?.rootFileSearchTask?.cancel()
      self?.rootFileSearchQuery = nil
    }
    configureSettingsCallbacks()
    settingsModel.performanceHUDEnabled = preferences.performanceHUDEnabled
    settingsModel.clipboardEnabled = preferences.clipboardEnabled
    settingsModel.clipboardRetentionDays = preferences.clipboardRetention.rawValue
    settingsModel.fileSearchWholeDisk = preferences.fileSearchWholeDisk
    settingsModel.fileSearchLocations = fileSearchAccessManager.searchLocationPaths
    settingsModel.unavailableFileSearchLocationCount =
      fileSearchAccessManager.unavailableLocationCount
    settingsModel.pasteRestoreDelayMilliseconds = preferences.pasteRestoreDelayMilliseconds
    settingsModel.snippetExpansionEnabled = preferences.snippetExpansionEnabled
    settingsModel.snippetShellEnabled = preferences.snippetShellEnabled
    settingsModel.selectionFallbackEnabled = preferences.selectionFallbackEnabled
    settingsModel.showDisabledMenuItems = preferences.showDisabledMenuItems
    settingsModel.populateLazyMenus = preferences.populateLazyMenus
    snippetExpansionController = SnippetExpansionController(
      repository: usageRepository,
      permissionCenter: permissionCenter,
      pasteService: pasteService,
      renderer: snippetRenderer,
      shellEnabled: { appPreferences.snippetShellEnabled },
      statusChanged: { [weak settingsModel] message in
        settingsModel?.statusMessage = message
      },
      selectedText: { [weak selectionService] application in
        try await selectionService?.capture(from: application).text
      }
    )
  }

  func start() {
    NSApp.setActivationPolicy(.accessory)
    configureMenuBar()
    registerHotKey(preferences.hotKey, persistOnSuccess: false)
    configureDoubleTapModifier(preferences.doubleTapModifier, requestPermission: false)
    observeWorkspace()
    panelPresenter.prewarm()
    Task { await diagnosticCenter.record(category: "lifecycle", event: "application started") }

    Task { [weak self] in
      guard let self else { return }
      await self.configureAIProviders()
      await self.dispatcher.register(
        namespace: "application",
        executor: ApplicationCommandExecutor(usageRepository: self.usageRepository)
      )
      await self.dispatcher.register(
        namespace: "system",
        executor: SystemCommandExecutor(
          openSettings: { [weak self] in self?.showSettings() },
          quit: { NSApp.terminate(nil) }
        )
      )
      let coreExecutor = CoreUtilityCommandExecutor(
        repository: self.usageRepository,
        pasteService: self.pasteService,
        targetApplication: { [weak self] in self?.panelPresenter.capturedTargetApplication }
      )
      for namespace in ["calculator", "file", "quicklink"] {
        await self.dispatcher.register(namespace: namespace, executor: coreExecutor)
      }
      await self.providerRegistry.register(
        FileSearchProvider(backend: self.fileSearchBackend, wholeDisk: { [weak self] in
          await MainActor.run { self?.preferences.fileSearchWholeDisk ?? false }
        })
      )
      await self.providerRegistry.register(
        CalculatorHistoryProvider(repository: self.usageRepository)
      )
      await self.providerRegistry.register(QuicklinkProvider(repository: self.usageRepository))
      await self.providerRegistry.register(ClipboardProvider(repository: self.usageRepository))
      await self.providerRegistry.register(EmojiProvider(repository: self.usageRepository))
      await self.providerRegistry.register(ColorProvider(repository: self.usageRepository))
      await self.providerRegistry.register(SnippetProvider(repository: self.usageRepository))
      await self.providerRegistry.register(SystemUtilityProvider())
      await self.providerRegistry.register(SmallUtilityProvider())
      await self.providerRegistry.register(AIAskProvider())
      await self.aiToolRegistry.register(
        FileSearchAIToolHandler(
          backend: self.fileSearchBackend,
          wholeDisk: { [weak self] in
            await MainActor.run { self?.preferences.fileSearchWholeDisk ?? false }
          }
        ))
      await self.aiToolRegistry.register(ReadFileAIToolHandler())
      await self.aiToolRegistry.register(
        ClipboardSearchAIToolHandler(repository: self.usageRepository))
      await self.aiToolRegistry.register(CalendarLookupAIToolHandler())
      await self.aiToolRegistry.register(CreateReminderAIToolHandler())
      await self.aiToolRegistry.register(
        WebSearchAIToolHandler(provider: .brave, vault: self.aiCredentialVault))
      await self.aiToolRegistry.register(
        WebSearchAIToolHandler(provider: .tavily, vault: self.aiCredentialVault))
      await self.dispatcher.register(
        namespace: "clipboard",
        executor: ClipboardCommandExecutor(
          repository: self.usageRepository,
          imageDirectory: self.paths.clipboardImagesURL,
          pasteService: self.pasteService,
          targetApplication: { [weak self] in
            self?.panelPresenter.capturedTargetApplication
          }
        )
      )
      let emojiColorExecutor = EmojiColorCommandExecutor(
        repository: self.usageRepository,
        pasteService: self.pasteService,
        targetApplication: { [weak self] in self?.panelPresenter.capturedTargetApplication }
      )
      await self.dispatcher.register(namespace: "emoji", executor: emojiColorExecutor)
      await self.dispatcher.register(namespace: "color", executor: emojiColorExecutor)
      await self.dispatcher.register(
        namespace: "snippet",
        executor: SnippetCommandExecutor(
          repository: self.usageRepository,
          renderer: self.snippetRenderer,
          pasteService: self.pasteService,
          shellEnabled: { [weak self] in self?.preferences.snippetShellEnabled ?? false },
          targetApplication: { [weak self] in self?.panelPresenter.capturedTargetApplication },
          openSettings: { [weak self] in self?.showSettings() },
          selectedText: { [weak self] in
            try await self?.selectionService.capture(from: self?.phase3TargetApplication()).text
          }
        )
      )
      await self.dispatcher.register(
        namespace: "utility",
        executor: SystemUtilityExecutor(
          permissionCenter: self.permissionCenter,
          picturesDirectory: self.paths.picturesCaptureURL,
          moviesDirectory: self.paths.movieRecordingsURL,
          audioDirectory: self.paths.audioRecordingsURL,
          activityChanged: { [weak self] message in self?.setUtilityActivity(message) }
        )
      )
      await self.dispatcher.register(
        namespace: "small",
        executor: SmallUtilityExecutor(
          repository: self.usageRepository,
          credentials: self.utilityCredentialVault,
          cacheDirectory: self.paths.generatedDataURL,
          activityChanged: { [weak self] message in self?.setUtilityActivity(message) }
        )
      )
      let phase3Executor = Phase3CommandExecutor(
        accessibility: self.accessibility,
        repository: self.usageRepository,
        selectionService: self.selectionService,
        targetApplication: { [weak self] in self?.phase3TargetApplication() },
        openWindowSettings: { [weak self] in self?.showSettings() },
        layoutsChanged: { [weak self] in
          guard let self else { return }
          await self.reloadWindowLayoutSettings()
          await self.rebuildCommandSnapshot()
        }
      )
      for namespace in ["window", "layout", "menu", "selection"] {
        await self.dispatcher.register(namespace: namespace, executor: phase3Executor)
      }
      await self.dispatcher.register(
        namespace: "ai",
        executor: AICommandExecutor(
          service: self.aiService,
          repository: self.usageRepository,
          accessibility: self.accessibility,
          selectionService: self.selectionService,
          pasteService: self.pasteService,
          targetApplication: { [weak self] in self?.phase3TargetApplication() },
          defaultProviderID: { [weak self] in self?.preferences.defaultAIProviderID },
          presenter: { [weak self] title, metadata, text, isStreaming in
            self?.showQuickAIResponse(
              title: title, metadata: metadata, text: text, isStreaming: isStreaming)
          },
          openChat: { [weak self] in self?.showAIChat() }
        )
      )
      await self.loadCommandsAndStartIndexing()
      if self.preferences.snippetExpansionEnabled {
        let enabled =
          await self.snippetExpansionController?.setEnabled(
            true,
            requestPermissions: false
          ) ?? false
        if !enabled {
          self.preferences.snippetExpansionEnabled = false
          self.settingsModel.snippetExpansionEnabled = false
        }
      }
    }

    if preferences.clipboardEnabled {
      clipboardMonitor.start()
    }

    if ProcessInfo.processInfo.arguments.contains("--show-settings") {
      preferences.completedOnboarding = true
      DispatchQueue.main.async { [weak self] in self?.showSettings() }
    } else if ProcessInfo.processInfo.arguments.contains("--show-launcher") {
      preferences.completedOnboarding = true
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.toggleLauncher()
        let arguments = ProcessInfo.processInfo.arguments
        if let queryFlag = arguments.firstIndex(of: "--query"),
          arguments.indices.contains(queryFlag + 1)
        {
          self.launcherViewController.setQuery(arguments[queryFlag + 1])
        }
      }
    } else if !preferences.completedOnboarding {
      showWelcome()
    } else if !preferences.completedFileSearchAccessOnboarding {
      DispatchQueue.main.async { [weak self] in
        self?.showFileSearchAccessOnboarding()
      }
    }
  }

  func stop() {
    searchTask?.cancel()
    rootFileSearchTask?.cancel()
    indexTask?.cancel()
    watcherDebounceTask?.cancel()
    hotKeyRegistrar.unregister()
    commandHotKeyCenter.unregisterAll()
    doubleTapModifierMonitor.stop()
    Task { await diagnosticCenter.record(category: "lifecycle", event: "application stopped") }
    clipboardMonitor.stop()
    for observer in workspaceObservers {
      NSWorkspace.shared.notificationCenter.removeObserver(observer)
    }
    workspaceObservers.removeAll()
  }

  @objc private func toggleLauncherFromMenu() {
    toggleLauncher()
  }

  @objc private func openSettingsFromMenu() {
    showSettings()
  }

  @objc private func quitFromMenu() {
    NSApp.terminate(nil)
  }

  private func toggleLauncher() {
    if panel.isVisible {
      panelPresenter.hide()
      return
    }

    let start = clock.now
    let signpost = HankSignposts.begin("HotKeyToFirstFrame")
    launcherViewController.prepareForPresentation()
    panelPresenter.show(size: preferences.panelSize.size)
    search(query: "")
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.performanceMetrics.recordHotKeyToFrame(startedAt: start)
      self.updateDiagnosticModel()
      HankSignposts.end("HotKeyToFirstFrame", id: signpost)
    }
  }

  private func loadCommandsAndStartIndexing() async {
    applicationRecords = await applicationIndexer.cachedApplications()
    await rebuildCommandSnapshot()

    let paths = await applicationIndexer.watchedPaths()
    directoryWatcher = ApplicationDirectoryWatcher(paths: paths) { [weak self] in
      Task { @MainActor in self?.scheduleIndexRefresh() }
    }

    indexTask?.cancel()
    indexTask = Task { [weak self] in
      guard let self else { return }
      let records = await self.applicationIndexer.rebuild()
      guard !Task.isCancelled else { return }
      self.applicationRecords = records
      await self.rebuildCommandSnapshot()
    }
  }

  private func scheduleIndexRefresh() {
    watcherDebounceTask?.cancel()
    watcherDebounceTask = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(850))
      guard let self, !Task.isCancelled else { return }
      let records = await self.applicationIndexer.rebuild()
      guard !Task.isCancelled else { return }
      self.applicationRecords = records
      await self.rebuildCommandSnapshot()
    }
  }

  private func rebuildCommandSnapshot() async {
    let usage = (try? await usageRepository.snapshot()) ?? UsageSnapshot()
    let runningBundleIDs = Set(
      NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    let applicationCommands = applicationRecords.map { application in
      ApplicationCommandFactory.command(
        for: application,
        isFavorite: usage.preferences[application.id]?.isFavorite ?? false,
        isRunning: application.bundleIdentifier.map(runningBundleIDs.contains) ?? false
      )
    }
    let customizations = (try? await usageRepository.commandCustomizations()) ?? [:]
    let windowLayouts = (try? await usageRepository.windowLayouts()) ?? []
    let aiCommands = (try? await usageRepository.aiCommands()) ?? []
    let allCommands =
      applicationCommands + ApplicationCommandFactory.systemCommands()
      + Phase2CommandFactory.rootCommands()
      + [
        ClipboardProvider.rootCommand,
        EmojiProvider.rootCommand,
        ColorProvider.pickCommand,
        ColorProvider.historyCommand,
        SnippetProvider.rootCommand,
      ] + SystemUtilityCommandFactory.rootCommands()
      + Phase3CommandFactory.rootCommands(layouts: windowLayouts)
      + [AICommandFactory.askRoot, AICommandFactory.chatRoot]
      + aiCommands.filter(\.isEnabled).map(AICommandFactory.saved)
    let customizedCommands = allCommands.compactMap { command -> CommandDescriptor? in
      guard customizations[command.id]?.isEnabled != false else { return nil }
      guard let alias = customizations[command.id]?.alias, !alias.isEmpty else { return command }
      return command.withAliases(command.aliases + [alias])
    }
    await registry.replaceAll(with: customizedCommands)
    candidates = await registry.candidates()
    updateCommandSettings(commands: allCommands, customizations: customizations)
    registerCommandHotKeys(customizations: customizations, commands: customizedCommands)
    await reloadQuicklinkSettings()
    await reloadSnippetSettings()
    await reloadWindowLayoutSettings()
    performanceMetrics.recordIndexedApplicationCount(applicationRecords.count)
    updateDiagnosticModel()
    if panel.isVisible {
      search(query: launcherViewController.query)
    }
  }

  private func search(query: String) {
    searchTask?.cancel()
    searchRevision &+= 1
    let revision = searchRevision
    let scope = launcherViewController.currentScope
    if scope != .root {
      rootFileSearchTask?.cancel()
      rootFileSearchTask = nil
      rootFileSearchQuery = nil
      rootFileResults = []
      searchProvider(scope: scope, query: query, revision: revision)
      return
    }
    let fileQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
    beginRootFileSearchIfNeeded(query: fileQuery)
    let currentCandidates = candidates
    let start = clock.now
    let signpost = HankSignposts.begin("LocalSearch")
    searchTask = Task { [weak self] in
      guard let self else { return }
      do {
        let usage = try await self.usageRepository.snapshot()
        var results = await self.rankingService.rank(
          query: query,
          candidates: currentCandidates,
          usage: usage,
          limit: 50
        )
        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          let evaluation = try? await self.calculatorEngine.evaluate(query)
        {
          let calculatorResult = RankedResult(
            command: Phase2CommandFactory.calculatorResult(evaluation),
            score: Double.greatestFiniteMagnitude,
            matchedCharacterOffsets: [],
            isFavorite: false
          )
          results.insert(calculatorResult, at: 0)
        }
        if !fileQuery.isEmpty {
          results.append(
            RankedResult(
              command: Phase2CommandFactory.fileSearchFallback(query: fileQuery),
              score: -Double.greatestFiniteMagnitude,
              matchedCharacterOffsets: [],
              isFavorite: false
            )
          )
        }
        if self.hasReadyAIProvider, fileQuery.count >= 2 {
          results.append(
            RankedResult(
              command: AICommandFactory.quickAsk(prompt: fileQuery),
              score: -Double.greatestFiniteMagnitude + 1,
              matchedCharacterOffsets: [],
              isFavorite: false
            ))
        }
        guard !Task.isCancelled else { return }
        guard revision == self.searchRevision,
          self.launcherViewController.currentScope == .root
        else { return }
        self.rootSearchResults = results
        self.renderRootSearchResults(for: fileQuery)
        if ProcessInfo.processInfo.arguments.contains("--show-actions"),
          !self.didOpenActionsForCapture,
          !results.isEmpty
        {
          self.didOpenActionsForCapture = true
          self.launcherViewController.openActionsForTesting()
        }
        self.performanceMetrics.recordQuery(startedAt: start)
        self.updateDiagnosticModel()
      } catch is CancellationError {
        HankSignposts.end("LocalSearch", id: signpost)
        return
      } catch {
        self.logger.error("Search failed: \(error.localizedDescription, privacy: .public)")
        if revision == self.searchRevision,
          self.launcherViewController.currentScope == .root
        {
          self.rootSearchResults = []
          self.renderRootSearchResults(for: fileQuery)
        }
        HankSignposts.end("LocalSearch", id: signpost)
        return
      }
      HankSignposts.end("LocalSearch", id: signpost)
    }
  }

  private func beginRootFileSearchIfNeeded(query: String) {
    guard query.count >= 2 else {
      rootFileSearchTask?.cancel()
      rootFileSearchTask = nil
      rootFileSearchQuery = nil
      rootFileResults = []
      return
    }
    guard rootFileSearchQuery != query else { return }

    rootFileSearchTask?.cancel()
    rootFileSearchQuery = query
    rootFileResults = []
    let wholeDisk = preferences.fileSearchWholeDisk
    rootFileSearchTask = Task { [weak self] in
      guard let self else { return }
      do {
        let records = try await self.fileSearchBackend.search(
          query: query,
          wholeDisk: wholeDisk,
          limit: 20
        )
        guard !Task.isCancelled, self.rootFileSearchQuery == query else { return }
        self.rootFileResults = records.map(FileSearchProvider.rankedResult(for:))
        self.renderRootSearchResults(for: query)
      } catch is CancellationError {
        return
      } catch {
        self.logger.error("Root file search failed: \(error.localizedDescription, privacy: .public)")
      }
    }
  }

  private func renderRootSearchResults(for query: String) {
    guard launcherViewController.currentScope == .root,
      launcherViewController.query.trimmingCharacters(in: .whitespacesAndNewlines) == query
    else { return }

    var results = rootSearchResults
    guard !rootFileResults.isEmpty else {
      launcherViewController.setResults(results)
      return
    }
    results.removeAll {
      if case .utility(let metadata) = $0.command.kind {
        return metadata.identifier == "file-search-query"
      }
      return false
    }
    let insertionIndex: Int
    if let first = results.first, case .calculator = first.command.kind {
      insertionIndex = 1
    } else {
      insertionIndex = 0
    }
    results.insert(contentsOf: rootFileResults, at: insertionIndex)
    launcherViewController.setResults(Array(results.prefix(50)))
  }

  private func searchProvider(scope: CommandScopeID, query: String, revision: UInt64) {
    launcherViewController.setSearching(
      !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    )
    searchTask = Task { [weak self] in
      guard let self else { return }
      let providers: [any CommandProvider]
      if scope == CoreUtilityScope.files {
        let wholeDisk = self.preferences.fileSearchWholeDisk
        providers = [
          FileSearchProvider(
            backend: self.fileSearchBackend,
            wholeDisk: { wholeDisk }
          )
        ]
      } else if scope == AccessibilityScope.menuSearch {
        providers = [
          MenuSearchProvider(
            accessibility: self.accessibility,
            cache: self.menuSearchCache,
            showDisabled: self.preferences.showDisabledMenuItems,
            populateLazyMenus: self.preferences.populateLazyMenus
          )
        ]
      } else {
        providers = await self.providerRegistry.providers(for: scope)
      }
      var merged: [RankedResult] = []
      do {
        for provider in providers {
          let request = ProviderSearchRequest(
            scope: scope,
            query: query,
            revision: revision,
            limit: 100,
            targetApplication: self.targetApplicationContext()
          )
          for try await batch in provider.search(request) {
            guard !Task.isCancelled, batch.revision == self.searchRevision,
              batch.scope == self.launcherViewController.currentScope
            else { continue }
            merged.removeAll { result in
              batch.results.contains { $0.id == result.id }
            }
            merged.append(contentsOf: batch.results)
            merged.sort {
              if $0.score != $1.score { return $0.score > $1.score }
              return $0.command.title.localizedStandardCompare($1.command.title)
                == .orderedAscending
            }
            self.launcherViewController.setResults(merged)
          }
        }
      } catch is CancellationError {
        return
      } catch {
        self.logger.error("Provider search failed: \(error.localizedDescription, privacy: .public)")
        self.launcherViewController.setResults([])
      }
    }
  }

  private func perform(action: CommandActionDescriptor, for command: CommandDescriptor) {
    if command.requiredPermissions.contains(.eventPosting) {
      Task { [weak self] in
        guard let self else { return }
        let status = await self.permissionCenter.status(for: .eventPosting)
        if status == .authorized {
          self.performAuthorized(action: action, for: command)
        } else {
          self.showAccessibilityPermissionPrompt(action: action, command: command)
        }
      }
      return
    }
    performAuthorized(action: action, for: command)
  }

  private func performAuthorized(action: CommandActionDescriptor, for command: CommandDescriptor) {
    if case .scope(let scope) = command.kind {
      if scope == CoreUtilityScope.files {
        openFileSearch(initialQuery: "")
        return
      }
      launcherViewController.pushScope(
        scope,
        title: command.title,
        placeholder: placeholder(for: scope)
      )
      directInvocationTargetApplication = nil
      return
    }
    if action.id == CalculatorActionID.useAgain,
      case .calculator(let metadata) = command.kind
    {
      while launcherViewController.popScope() {}
      launcherViewController.setQuery(metadata.expression)
      return
    }
    if action.id == FileActionID.searchQuery,
      case .utility(let metadata) = command.kind,
      metadata.identifier == "file-search-query",
      let fileQuery = metadata.argument
    {
      openFileSearch(initialQuery: fileQuery)
      return
    }
    let query = launcherViewController.query
    let suspendsAutomaticDismiss = action.id == AIActionID.run
    if suspendsAutomaticDismiss {
      panelPresenter.suspendAutomaticDismiss()
    }
    let keepsLauncherVisible =
      action.id == ApplicationActionID.favorite
      || action.id == ApplicationActionID.unfavorite
      || action.id == ApplicationActionID.forceQuit
      || action.id == WindowLayoutActionID.apply
      || action.id == AIActionID.run
    if !keepsLauncherVisible {
      let actionActivatesAnotherApp =
        action.id == ApplicationActionID.open
        || action.id == ApplicationActionID.openNew
        || action.id == ApplicationActionID.reveal
        || action.id == SystemActionID.openSettings
      panelPresenter.hide(restoreTarget: !actionActivatesAnotherApp)
    }

    let executionID = UUID()
    if action.id == AIActionID.run {
      activeAIExecutionTask?.cancel()
      activeAIExecutionID = executionID
      lastAIInvocation = (action, command)
    }
    let task = Task { [weak self] in
      guard let self else { return }
      defer {
        self.directInvocationTargetApplication = nil
        if self.activeAIExecutionID == executionID {
          self.activeAIExecutionID = nil
          self.activeAIExecutionTask = nil
        }
        if suspendsAutomaticDismiss {
          self.panelPresenter.resumeAutomaticDismiss()
        }
      }
      do {
        let result = try await self.dispatcher.execute(action: action, for: command)
        if action.id == ApplicationActionID.open || action.id == ApplicationActionID.openNew {
          try await self.usageRepository.recordUse(commandID: command.id, query: query, at: Date())
        }
        switch result {
        case .dismiss:
          self.panelPresenter.hide()
        case .keepOpen:
          break
        case .refresh:
          await self.rebuildCommandSnapshot()
        case .pushScope(let scope):
          self.launcherViewController.pushScope(
            scope,
            title: command.title,
            placeholder: command.subtitle ?? "Search…"
          )
        case .replaceScope(let scope):
          self.launcherViewController.replaceScope(
            scope,
            title: command.title,
            placeholder: command.subtitle ?? "Search…"
          )
        case .report(let report):
          if !self.panel.isVisible {
            self.launcherViewController.prepareForPresentation()
            self.panelPresenter.show(
              size: self.preferences.panelSize.size,
              captureTarget: false
            )
            self.search(query: "")
          }
          self.launcherViewController.showExecutionReport(report)
          if report.disposition == .dismiss {
            self.panelPresenter.hide()
          }
        case .textualOutput(let output):
          if !self.panel.isVisible {
            self.panelPresenter.show(
              size: self.preferences.panelSize.size,
              captureTarget: false
            )
          }
          self.launcherViewController.showAIResponse(
            title: output.title,
            metadata: "Local command output",
            text: output.text,
            isStreaming: false
          )
        }
      } catch {
        self.present(error: error)
      }
    }
    if action.id == AIActionID.run {
      activeAIExecutionTask = task
    }
  }

  private func showAccessibilityPermissionPrompt(
    action: CommandActionDescriptor,
    command: CommandDescriptor
  ) {
    if !panel.isVisible {
      launcherViewController.prepareForPresentation()
      panelPresenter.show(
        size: preferences.panelSize.size,
        captureTarget: directInvocationTargetApplication == nil
      )
    }
    accessibilityPermissionTask?.cancel()
    launcherViewController.showPermissionPrompt(
      title: "Allow Hank to Control Your Mac",
      message:
        "One Accessibility grant unlocks window management, application menu search, selected text, and Hank's safe keyboard event posting. Hank requests it only because you invoked this feature.",
      onGrant: { [weak self] in
        guard let self else { return }
        self.launcherViewController.updatePermissionPrompt(
          message: "Grant Hank access in the macOS prompt or Accessibility settings. Hank will continue automatically after macOS confirms it.",
          isWaiting: true
        )
        self.accessibilityPermissionTask?.cancel()
        self.accessibilityPermissionTask = Task { [weak self] in
          guard let self else { return }
          _ = await self.permissionCenter.request(.eventPosting)
          for _ in 0..<120 {
            guard !Task.isCancelled else { return }
            if await self.permissionCenter.status(for: .eventPosting) == .authorized {
              self.launcherViewController.dismissPermissionPrompt()
              if !self.panel.isVisible, case .scope = command.kind {
                self.panelPresenter.show(
                  size: self.preferences.panelSize.size,
                  captureTarget: false
                )
              }
              await self.reloadAdvancedSettings()
              self.performAuthorized(action: action, for: command)
              return
            }
            try? await Task.sleep(for: .milliseconds(250))
          }
          self.launcherViewController.updatePermissionPrompt(
            message: "Hank is still not authorized. Enable the signed Hank app in System Settings → Privacy & Security → Accessibility, then choose Grant Access again.",
            isWaiting: false
          )
          await self.reloadAdvancedSettings()
        }
      },
      onCancel: { [weak self] in
        self?.accessibilityPermissionTask?.cancel()
        self?.accessibilityPermissionTask = nil
        self?.directInvocationTargetApplication = nil
        self?.launcherViewController.dismissPermissionPrompt()
      }
    )
  }

  private func openFileSearch(initialQuery: String) {
    guard !fileSearchAccessManager.hasEffectiveFolderAccess else {
      launcherViewController.pushScope(
        CoreUtilityScope.files,
        title: "Search Files",
        placeholder: placeholder(for: CoreUtilityScope.files),
        initialQuery: initialQuery
      )
      return
    }

    guard fileSearchAccessManager.requestFolderAccess() else {
      launcherViewController.prepareForPresentation()
      panelPresenter.show(size: preferences.panelSize.size)
      return
    }
    let roots = fileSearchAccessManager.searchRoots
    Task { [weak self] in
      guard let self else { return }
      await self.fileSearchScopeStore.update(roots: roots)
      self.launcherViewController.prepareForPresentation()
      self.panelPresenter.show(size: self.preferences.panelSize.size)
      self.launcherViewController.pushScope(
        CoreUtilityScope.files,
        title: "Search Files",
        placeholder: self.placeholder(for: CoreUtilityScope.files),
        initialQuery: initialQuery
      )
    }
  }

  private func placeholder(for scope: CommandScopeID) -> String {
    switch scope {
    case CoreUtilityScope.files: "Search files…"
    case CoreUtilityScope.calculatorHistory: "Search calculator history…"
    case CoreUtilityScope.quicklinks: "Enter a search query…"
    case ClipboardScope.history: "Search clipboard history…"
    case EmojiScope.search: "Search emoji and symbols…"
    case ColorScope.history: "Search color history…"
    case SnippetScope.search: "Search snippets…"
    case SystemUtilityScope.bluetooth: "Search paired Bluetooth devices…"
    case SystemUtilityScope.audioOutput: "Choose an audio output…"
    case SystemUtilityScope.audioInput: "Choose an audio input…"
    case SystemUtilityScope.displayResolution: "Choose a display resolution…"
    case SystemUtilityScope.shortcuts: "Search Shortcuts…"
    case SystemUtilityScope.volumes: "Choose a volume to eject…"
    case SystemUtilityScope.processes: "Search running processes…"
    case SystemUtilityScope.monitor: "System metrics"
    case AccessibilityScope.menuSearch: "Search the current application's menus…"
    case AIScope.ask: "Ask Hank AI…"
    default: "Search…"
    }
  }

  private func phase3TargetApplication() -> NSRunningApplication? {
    directInvocationTargetApplication ?? panelPresenter.capturedTargetApplication
  }

  private func targetApplicationContext() -> TargetApplicationContext? {
    guard let application = phase3TargetApplication(), !application.isTerminated else { return nil }
    return TargetApplicationContext(
      processIdentifier: Int32(application.processIdentifier),
      bundleIdentifier: application.bundleIdentifier,
      bundleURL: application.bundleURL
    )
  }

  private func present(error: Error) {
    logger.error("Command failed: \(error.localizedDescription, privacy: .public)")
    let alert = NSAlert(error: error)
    NSApp.activate()
    alert.runModal()
  }

  private func configureMenuBar() {
    guard preferences.menuBarEnabled || utilityActivityMessage != nil || !hotKeyAvailable else {
      if let statusItem {
        NSStatusBar.system.removeStatusItem(statusItem)
        self.statusItem = nil
      }
      return
    }
    if let statusItem {
      statusItem.button?.toolTip = utilityActivityMessage ?? "Hank"
      statusItem.button?.contentTintColor = utilityActivityMessage == nil ? nil : .systemOrange
      return
    }

    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = HankArtwork.monogramImage(size: 18, template: true)
    item.button?.imagePosition = .imageOnly
    item.button?.toolTip = utilityActivityMessage ?? "Hank"
    item.button?.contentTintColor = utilityActivityMessage == nil ? nil : .systemOrange
    let menu = NSMenu()
    menu.addItem(
      withTitle: "Open Hank", action: #selector(toggleLauncherFromMenu), keyEquivalent: "")
    menu.addItem(
      withTitle: "Settings…", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
    menu.addItem(.separator())
    menu.addItem(withTitle: "Quit Hank", action: #selector(quitFromMenu), keyEquivalent: "q")
    for menuItem in menu.items {
      menuItem.target = self
    }
    item.menu = menu
    statusItem = item
  }

  private func setUtilityActivity(_ message: String?) {
    utilityActivityMessage = message
    configureMenuBar()
  }

  private func registerHotKey(_ hotKey: HotKey, persistOnSuccess: Bool) {
    let previous = preferences.hotKey
    do {
      try hotKeyRegistrar.register(hotKey: hotKey) { [weak self] in
        Task { @MainActor in self?.toggleLauncher() }
      }
      hotKeyAvailable = true
      settingsModel.statusMessage = nil
      if persistOnSuccess {
        preferences.hotKey = hotKey
      }
    } catch {
      hotKeyAvailable = false
      if persistOnSuccess {
        do {
          try hotKeyRegistrar.register(hotKey: previous) { [weak self] in
            Task { @MainActor in self?.toggleLauncher() }
          }
          hotKeyAvailable = true
        } catch {
          logger.error("Previous shortcut could not be restored after a conflict")
        }
      }
      settingsModel.hotKey = previous
      settingsModel.statusMessage = error.localizedDescription
      preferences.menuBarEnabled = true
      settingsModel.menuBarEnabled = true
    }
    configureMenuBar()
  }

  private func configureSettingsCallbacks() {
    settingsModel.onHotKeyChanged = { [weak self] hotKey in
      self?.registerHotKey(hotKey, persistOnSuccess: true)
    }
    settingsModel.onMenuBarChanged = { [weak self] enabled in
      guard let self else { return }
      if !enabled, !self.hotKeyAvailable {
        self.settingsModel.menuBarEnabled = true
        self.settingsModel.statusMessage =
          "The menu-bar item must stay visible until a working global shortcut is registered."
        return
      }
      self.preferences.menuBarEnabled = enabled
      self.configureMenuBar()
    }
    settingsModel.onLaunchAtLoginChanged = { [weak self] enabled in
      self?.setLaunchAtLogin(enabled)
    }
    settingsModel.onDoubleTapModifierChanged = { [weak self] modifier in
      self?.configureDoubleTapModifier(modifier, requestPermission: modifier != .disabled)
    }
    settingsModel.onSpotlightSettingsOpened = {
      guard let url = URL(
        string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")
      else { return }
      NSWorkspace.shared.open(url)
    }
    settingsModel.onPerformanceHUDChanged = { [weak self] enabled in
      guard let self else { return }
      self.preferences.performanceHUDEnabled = enabled
      self.updateDiagnosticModel()
    }
    settingsModel.onDiagnosticsExportRequested = { [weak self] in
      self?.exportRedactedDiagnostics()
    }
    settingsModel.onAppearanceChanged = { [weak self] configuration in
      guard let self else { return }
      self.preferences.appearance = configuration.appearance
      self.preferences.textScale = configuration.textScale
      self.preferences.panelSize = configuration.panelSize
      self.launcherViewController.apply(configuration: configuration)
    }
    settingsModel.onCommandChanged = { [weak self] item in
      self?.saveCommandSettings(item)
    }
    settingsModel.onQuicklinkChanged = { [weak self] item in
      self?.saveQuicklinkSettings(item)
    }
    settingsModel.onQuicklinkCreated = { [weak self] in
      self?.createQuicklink()
    }
    settingsModel.onQuicklinkCreatedFromBrowser = { [weak self] in
      self?.createQuicklinkFromCurrentBrowserTab()
    }
    settingsModel.onQuicklinkDeleted = { [weak self] id in
      self?.deleteQuicklink(id: id)
    }
    settingsModel.onClipboardEnabledChanged = { [weak self] enabled in
      self?.setClipboardCapture(enabled)
    }
    settingsModel.onClipboardRetentionChanged = { [weak self] days in
      guard let self, let retention = ClipboardRetention(rawValue: days) else { return }
      self.preferences.clipboardRetention = retention
      self.clipboardMonitor.updateRetention(retention)
    }
    settingsModel.onFileSearchScopeChanged = { [weak self] wholeDisk in
      self?.preferences.fileSearchWholeDisk = wholeDisk
    }
    settingsModel.onFileSearchFoldersAdded = { [weak self] in
      guard let self else { return }
      _ = self.fileSearchAccessManager.addFolders()
      self.synchronizeFileSearchLocations()
    }
    settingsModel.onFileSearchDrivesAdded = { [weak self] in
      guard let self else { return }
      _ = self.fileSearchAccessManager.addExternalDrives()
      self.synchronizeFileSearchLocations()
    }
    settingsModel.onFileSearchLocationRemoved = { [weak self] path in
      guard let self else { return }
      self.fileSearchAccessManager.removeLocation(path: path)
      self.synchronizeFileSearchLocations()
    }
    settingsModel.onFileSearchLocationsRemovedAll = { [weak self] in
      guard let self else { return }
      let alert = NSAlert()
      alert.alertStyle = .warning
      alert.messageText = "Remove All File Search Access?"
      alert.informativeText =
        "Hank will forget every saved folder and external-drive grant. You can add them again later."
      alert.addButton(withTitle: "Remove All")
      alert.addButton(withTitle: "Cancel")
      guard alert.runModal() == .alertFirstButtonReturn else { return }
      self.fileSearchAccessManager.removeAllLocations()
      self.synchronizeFileSearchLocations()
    }
    settingsModel.onFullDiskAccessSettingsOpened = { [weak self] in
      guard let self else { return }
      self.preferences.fileSearchWholeDisk = true
      self.settingsModel.fileSearchWholeDisk = true
      self.openFullDiskAccessSettings()
    }
    settingsModel.onPasteRestoreDelayChanged = { [weak self] milliseconds in
      self?.preferences.pasteRestoreDelayMilliseconds = min(max(milliseconds, 100), 1_000)
    }
    settingsModel.onSnippetExpansionChanged = { [weak self] enabled in
      self?.setSnippetExpansion(enabled)
    }
    settingsModel.onSnippetShellChanged = { [weak self] enabled in
      self?.setSnippetShell(enabled)
    }
    settingsModel.onSnippetChanged = { [weak self] item in
      self?.saveSnippetSettings(item)
    }
    settingsModel.onSnippetCreated = { [weak self] in
      self?.createSnippet()
    }
    settingsModel.onSnippetDeleted = { [weak self] id in
      self?.deleteSnippet(id: id)
    }
    settingsModel.onSnippetFolderCreated = { [weak self] name in
      self?.createSnippetFolder(name: name)
    }
    settingsModel.onSnippetFolderChanged = { [weak self] folder in
      self?.saveSnippetFolder(folder)
    }
    settingsModel.onSnippetFolderDeleted = { [weak self] id in
      self?.deleteSnippetFolder(id: id)
    }
    settingsModel.onPermissionSettingsOpened = { [weak self] kind in
      self?.openPermissionSettings(kind)
    }
    settingsModel.onClipboardExclusionAdded = { [weak self] bundleID, name in
      self?.setClipboardExclusion(
        bundleIdentifier: bundleID,
        displayName: name.isEmpty ? bundleID : name,
        excluded: true
      )
    }
    settingsModel.onClipboardExclusionRemoved = { [weak self] bundleID in
      self?.setClipboardExclusion(
        bundleIdentifier: bundleID,
        displayName: bundleID,
        excluded: false
      )
    }
    settingsModel.onAccessibilityRequested = { [weak self] in
      self?.requestAccessibilityFromSettings()
    }
    settingsModel.onSelectionFallbackChanged = { [weak self] enabled in
      self?.preferences.selectionFallbackEnabled = enabled
    }
    settingsModel.onShowDisabledMenuItemsChanged = { [weak self] enabled in
      guard let self else { return }
      self.preferences.showDisabledMenuItems = enabled
      Task { await self.menuSearchCache.invalidateAll() }
    }
    settingsModel.onPopulateLazyMenusChanged = { [weak self] enabled in
      guard let self else { return }
      self.preferences.populateLazyMenus = enabled
      Task { await self.menuSearchCache.invalidateAll() }
    }
    settingsModel.onWindowLayoutCreated = { [weak self] in
      self?.createWindowLayout()
    }
    settingsModel.onWindowLayoutChanged = { [weak self] layout in
      self?.saveWindowLayout(layout)
    }
    settingsModel.onWindowLayoutEditRequested = { [weak self] id in
      self?.editWindowLayout(id: id)
    }
    settingsModel.onWindowLayoutDuplicated = { [weak self] id in
      self?.duplicateWindowLayout(id: id)
    }
    settingsModel.onWindowLayoutDeleted = { [weak self] id in
      self?.deleteWindowLayout(id: id)
    }
    settingsModel.onAIProviderChanged = { [weak self] item in
      self?.saveAIProvider(item)
    }
    settingsModel.onAICredentialChanged = { [weak self] providerID, value in
      self?.saveAICredential(value, providerID: providerID)
    }
    settingsModel.onAIProviderValidationRequested = { [weak self] providerID in
      self?.validateAIProvider(providerID)
    }
    settingsModel.onAIProviderModelsRequested = { [weak self] providerID in
      self?.refreshAIModels(providerID)
    }
    settingsModel.onAIProviderCreated = { [weak self] in
      self?.createCompatibleAIProvider()
    }
    settingsModel.onAIProviderDeleted = { [weak self] providerID in
      self?.deleteAIProvider(providerID)
    }
    settingsModel.onAICommandChanged = { [weak self] item in
      self?.saveAICommand(item)
    }
    settingsModel.onAICommandCreated = { [weak self] in
      self?.createAICommand()
    }
    settingsModel.onAICommandDeleted = { [weak self] id in
      self?.deleteAICommand(id)
    }
    settingsModel.onDefaultAIProviderChanged = { [weak self] rawValue in
      self?.preferences.defaultAIProviderID = rawValue.isEmpty
        ? nil : AIProviderID(rawValue: rawValue)
    }
    settingsModel.onAIPresetChanged = { [weak self] item in self?.saveAIPreset(item) }
    settingsModel.onAIPresetCreated = { [weak self] in self?.createAIPreset() }
    settingsModel.onAIPresetDeleted = { [weak self] id in self?.deleteAIPreset(id) }
    settingsModel.onAIPresetsImported = { [weak self] in self?.importAIPresets() }
    settingsModel.onAIPresetsExported = { [weak self] in self?.exportAIPresets() }
    settingsModel.onAIWebSearchCredentialChanged = { [weak self] provider, value in
      self?.saveAIWebSearchCredential(provider: provider, value: value)
    }
  }

  private func saveAIWebSearchCredential(provider: String, value: String) {
    Task { [weak self] in
      guard let self else { return }
      let secret: SecretID = provider == "brave"
        ? "ai.web.brave.api-key" : "ai.web.tavily.api-key"
      do {
        try await self.aiCredentialVault.set(value, for: secret)
        self.settingsModel.statusMessage = "\(provider.capitalized) search key saved in Keychain."
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
      }
    }
  }

  private func requestAccessibilityFromSettings() {
    Task { [weak self] in
      guard let self else { return }
      _ = await self.permissionCenter.request(.eventPosting)
      try? await Task.sleep(for: .milliseconds(400))
      await self.reloadAdvancedSettings()
      if await self.permissionCenter.status(for: .eventPosting) != .authorized {
        self.openPermissionSettings(.eventPosting)
      }
    }
  }

  private func configureDoubleTapModifier(
    _ modifier: DoubleTapModifier,
    requestPermission: Bool
  ) {
    doubleTapModifierMonitor.stop()
    guard modifier != .disabled else {
      preferences.doubleTapModifier = .disabled
      settingsModel.doubleTapModifier = .disabled
      return
    }
    Task { [weak self] in
      guard let self else { return }
      let status = requestPermission
        ? await self.permissionCenter.request(.inputMonitoring)
        : await self.permissionCenter.status(for: .inputMonitoring)
      guard status == .authorized else {
        self.preferences.doubleTapModifier = .disabled
        self.settingsModel.doubleTapModifier = .disabled
        self.settingsModel.statusMessage =
          "Double-tap shortcuts need Input Monitoring. Grant access, then enable the shortcut again."
        if requestPermission { self.openPermissionSettings(.inputMonitoring) }
        return
      }
      let started = self.doubleTapModifierMonitor.start(modifier: modifier) { [weak self] in
        Task { @MainActor in self?.toggleLauncher() }
      }
      guard started else {
        self.preferences.doubleTapModifier = .disabled
        self.settingsModel.doubleTapModifier = .disabled
        self.settingsModel.statusMessage = "Hank could not start the double-tap event monitor."
        return
      }
      self.preferences.doubleTapModifier = modifier
      self.settingsModel.doubleTapModifier = modifier
      self.settingsModel.statusMessage = nil
    }
  }

  private func setClipboardCapture(_ enabled: Bool) {
    if enabled, !preferences.clipboardEnabled {
      let alert = NSAlert()
      alert.messageText = "Enable Clipboard History?"
      alert.informativeText =
        "Hank will store copied text, images, file paths, and image OCR locally for 30 days. Password managers, secure input, and concealment markers are excluded."
      alert.addButton(withTitle: "Enable")
      alert.addButton(withTitle: "Cancel")
      guard alert.runModal() == .alertFirstButtonReturn else {
        settingsModel.clipboardEnabled = false
        return
      }
    }
    preferences.clipboardEnabled = enabled
    settingsModel.clipboardEnabled = enabled
    if enabled {
      clipboardMonitor.start()
    } else {
      clipboardMonitor.stop()
    }
  }

  private func setSnippetExpansion(_ enabled: Bool) {
    Task { [weak self] in
      guard let self else { return }
      let active =
        await self.snippetExpansionController?.setEnabled(
          enabled,
          requestPermissions: enabled
        ) ?? false
      self.preferences.snippetExpansionEnabled = active
      self.settingsModel.snippetExpansionEnabled = active
      if enabled, !active {
        self.openPermissionSettings(.inputMonitoring)
      }
    }
  }

  private func setSnippetShell(_ enabled: Bool) {
    if enabled, !preferences.snippetShellEnabled {
      let alert = NSAlert()
      alert.alertStyle = .warning
      alert.messageText = "Allow Shell Placeholders?"
      alert.informativeText =
        "A snippet containing {shell:…} can run any command with your user account. Enable this only for snippets you trust and review."
      alert.addButton(withTitle: "Enable")
      alert.addButton(withTitle: "Cancel")
      guard alert.runModal() == .alertFirstButtonReturn else {
        settingsModel.snippetShellEnabled = false
        return
      }
    }
    preferences.snippetShellEnabled = enabled
    settingsModel.snippetShellEnabled = enabled
  }

  private func openPermissionSettings(_ kind: PermissionKind) {
    guard let url = PermissionCenter.settingsURL(for: kind) else { return }
    NSWorkspace.shared.open(url)
  }

  private func openFullDiskAccessSettings() {
    guard
      let url = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
    else { return }
    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
      NSWorkspace.shared.open(url)
    }
  }

  private func synchronizeFileSearchLocations(refreshBookmarks: Bool = false) {
    if refreshBookmarks {
      fileSearchAccessManager.refresh()
    }
    let roots = fileSearchAccessManager.searchRoots
    settingsModel.fileSearchLocations = fileSearchAccessManager.searchLocationPaths
    settingsModel.unavailableFileSearchLocationCount =
      fileSearchAccessManager.unavailableLocationCount
    Task { [weak self] in
      await self?.fileSearchScopeStore.update(roots: roots)
    }
  }

  private func reloadAdvancedSettings() async {
    let snapshot = await permissionCenter.snapshot()
    let titles: [PermissionKind: String] = [
      .inputMonitoring: "Input Monitoring",
      .eventPosting: "Accessibility / Event Posting",
      .screenRecording: "Screen Recording",
      .microphone: "Microphone",
      .speechRecognition: "Speech Recognition",
      .automation: "Per-app Automation",
    ]
    settingsModel.permissions = PermissionKind.allCases.map { kind in
      let status = snapshot.statuses[kind] ?? .notDetermined
      return PermissionSettingsItem(
        id: kind,
        title: titles[kind] ?? kind.rawValue,
        status: kind == .automation ? "Requested per app" : status.rawValue
      )
    }
    settingsModel.accessibilityStatus =
      snapshot.statuses[.eventPosting] == .authorized ? "Authorized" : "Not granted"
    let exclusions = (try? await usageRepository.clipboardExclusions()) ?? [:]
    settingsModel.clipboardExclusions = exclusions.map {
      ClipboardExclusionSettingsItem(bundleIdentifier: $0.key, displayName: $0.value)
    }.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
  }

  private func configureAIProviders() async {
    do {
      try await usageRepository.ensureDefaultAIProviders()
      for configuration in try await usageRepository.aiProviderConfigurations() {
        do {
          let provider = try AIProviderFactory.make(configuration: configuration)
          await aiService.register(provider, configuration: configuration)
        } catch {
          logger.error(
            "AI provider \(configuration.id.rawValue, privacy: .public) could not be registered: \(error.localizedDescription, privacy: .public)"
          )
        }
      }
      await reloadAISettings()
    } catch {
      logger.error("AI provider setup failed: \(error.localizedDescription, privacy: .public)")
    }
  }

  private func reloadAISettings() async {
    guard let configurations = try? await usageRepository.aiProviderConfigurations() else {
      return
    }
    let existingStatus = Dictionary(
      uniqueKeysWithValues: settingsModel.aiProviders.map { ($0.id, $0.status) })
    var items: [AIProviderSettingsItem] = []
    for configuration in configurations {
      let hasKey = (try? await aiService.hasAPIKey(providerID: configuration.id)) ?? false
      let cachedModels =
        (try? await usageRepository.cachedAIModels(providerID: configuration.id)) ?? []
      let models = cachedModels.isEmpty
        ? AIModelCatalog.models(providerID: configuration.id)
        : cachedModels
      let proxy = configuration.proxy
      items.append(
        AIProviderSettingsItem(
          id: configuration.id,
          kind: configuration.kind,
          displayName: configuration.displayName,
          baseURL: configuration.baseURL.absoluteString,
          isEnabled: configuration.isEnabled,
          defaultModelID: configuration.defaultModelID?.rawValue ?? "",
          hasStoredCredential: hasKey,
          models: models,
          status: existingStatus[configuration.id] ?? nil,
          allowsInsecureHTTP: configuration.allowsInsecureHTTP,
          apiStyle: configuration.apiStyle,
          organizationID: configuration.organizationID ?? "",
          projectID: configuration.projectID ?? "",
          requestTimeoutSeconds: Int(configuration.requestTimeoutSeconds),
          nonSecretHeadersText: Self.headerText(configuration.nonSecretHeaders),
          secretHeadersText: configuration.secretHeaderNames.sorted().map { "\($0):" }
            .joined(separator: "\n"),
          proxyEnabled: proxy?.isEnabled ?? false,
          proxyKind: proxy?.kind ?? .https,
          proxyHost: proxy?.host ?? "",
          proxyPort: proxy?.port ?? 0,
          proxyUsername: proxy?.username ?? ""
        ))
    }
    settingsModel.aiProviders = items
    settingsModel.defaultAIProviderID = preferences.defaultAIProviderID?.rawValue ?? ""
    hasReadyAIProvider = false
    for item in items where item.isEnabled && !item.defaultModelID.isEmpty {
      if item.kind.requiresAPIKey && !item.hasStoredCredential { continue }
      if case .available = await aiService.availability(providerID: item.id) {
        hasReadyAIProvider = true
        break
      }
    }
    let commands = (try? await usageRepository.aiCommands()) ?? []
    settingsModel.aiCommands = commands.map {
      AICommandSettingsItem(
        id: $0.id.uuidString,
        name: $0.name,
        prompt: $0.prompt,
        systemPrompt: $0.systemPrompt ?? "",
        providerID: $0.providerID?.rawValue ?? "",
        modelID: $0.modelID?.rawValue ?? "",
        outputMode: $0.outputMode.rawValue,
        isEnabled: $0.isEnabled
      )
    }
    let presets = (try? await usageRepository.aiPresets()) ?? []
    settingsModel.aiPresets = presets.map {
      AIPresetSettingsItem(
        id: $0.id.uuidString,
        name: $0.name,
        providerID: $0.providerID.rawValue,
        modelID: $0.modelID.rawValue,
        systemPrompt: $0.systemPrompt ?? "",
        temperature: $0.temperature ?? 0.7,
        toolsEnabled: !$0.toolIDs.isEmpty,
        defaultContextsText: $0.defaultContexts.map(\.rawValue).joined(separator: ", ")
      )
    }
  }

  private func saveAIProvider(_ item: AIProviderSettingsItem) {
    Task { [weak self] in
      guard let self else { return }
      do {
        guard let baseURL = URL(string: item.baseURL) else {
          throw AIProviderError.invalidConfiguration("Enter a valid provider URL.")
        }
        let previous = try await self.usageRepository.aiProviderConfigurations()
          .first(where: { $0.id == item.id })
        let nonSecretHeaders = try Self.parseHeaders(item.nonSecretHeadersText)
        let parsedSecretHeaders = try Self.parseHeaders(
          item.secretHeadersText, allowsEmptyValues: true)
        let secretHeaderNames = parsedSecretHeaders.keys.sorted()
        let proxy: AIProxyConfiguration?
        if item.proxyEnabled {
          guard !item.proxyHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            (1...65_535).contains(item.proxyPort)
          else {
            throw AIProviderError.invalidConfiguration(
              "Proxy host and a port from 1 through 65535 are required.")
          }
          proxy = AIProxyConfiguration(
            isEnabled: true,
            kind: item.proxyKind,
            host: item.proxyHost.trimmingCharacters(in: .whitespacesAndNewlines),
            port: item.proxyPort,
            username: item.proxyUsername.trimmingCharacters(in: .whitespacesAndNewlines)
              .nilIfEmpty
          )
        } else {
          proxy = nil
        }
        let configuration = AIProviderConfiguration(
          id: item.id,
          kind: item.kind,
          displayName: item.displayName.trimmingCharacters(in: .whitespacesAndNewlines),
          baseURL: baseURL,
          isEnabled: item.isEnabled,
          defaultModelID: item.defaultModelID.trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty.map(AIModelID.init(rawValue:)),
          organizationID: item.organizationID.trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty,
          projectID: item.projectID.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
          secretHeaderNames: secretHeaderNames,
          requestTimeoutSeconds: Double(min(600, max(5, item.requestTimeoutSeconds))),
          allowsInsecureHTTP: item.allowsInsecureHTTP,
          apiStyle: item.apiStyle,
          nonSecretHeaders: nonSecretHeaders,
          proxy: proxy
        )
        let provider = try AIProviderFactory.make(configuration: configuration)
        for oldName in previous?.secretHeaderNames ?? [] where !secretHeaderNames.contains(oldName) {
          try await self.aiService.setSecretHeader(nil, name: oldName, providerID: item.id)
        }
        for (name, value) in parsedSecretHeaders where !value.isEmpty {
          try await self.aiService.setSecretHeader(value, name: name, providerID: item.id)
        }
        if !item.proxyPasswordInput.isEmpty {
          try await self.aiService.setProxyPassword(
            item.proxyPasswordInput, providerID: item.id)
        } else if !item.proxyEnabled {
          try await self.aiService.setProxyPassword(nil, providerID: item.id)
        }
        try await self.usageRepository.saveAIProviderConfiguration(configuration)
        await self.aiService.register(provider, configuration: configuration)
        self.settingsModel.statusMessage = nil
        await self.reloadAISettings()
        await self.rebuildCommandSnapshot()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
        self.setAIProviderStatus(item.id, message: error.localizedDescription)
      }
    }
  }

  private static func headerText(_ headers: [String: String]) -> String {
    headers.sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
      .map { "\($0.key): \($0.value)" }
      .joined(separator: "\n")
  }

  private static func parseHeaders(
    _ source: String,
    allowsEmptyValues: Bool = false
  ) throws -> [String: String] {
    var result: [String: String] = [:]
    for (offset, rawLine) in source.split(separator: "\n", omittingEmptySubsequences: false)
      .enumerated()
    {
      let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !line.isEmpty else { continue }
      guard let separator = line.firstIndex(of: ":") else {
        throw AIProviderError.invalidConfiguration(
          "Header line \(offset + 1) must use `Name: value`.")
      }
      let name = line[..<separator].trimmingCharacters(in: .whitespacesAndNewlines)
      let value = line[line.index(after: separator)...]
        .trimmingCharacters(in: .whitespacesAndNewlines)
      guard !name.isEmpty, allowsEmptyValues || !value.isEmpty else {
        throw AIProviderError.invalidConfiguration("Header line \(offset + 1) is incomplete.")
      }
      guard name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else {
        throw AIProviderError.invalidConfiguration(
          "Header name `\(name)` contains unsupported characters.")
      }
      result[name] = value
    }
    return result
  }

  private func saveAICredential(_ value: String, providerID: AIProviderID) {
    Task { [weak self] in
      guard let self else { return }
      do {
        try await self.aiService.setAPIKey(value, providerID: providerID)
        self.setAIProviderStatus(providerID, message: "Key saved in Keychain")
        await self.reloadAISettings()
      } catch {
        self.setAIProviderStatus(providerID, message: error.localizedDescription)
      }
    }
  }

  private func validateAIProvider(_ providerID: AIProviderID) {
    setAIProviderStatus(providerID, message: "Testing…")
    Task { [weak self] in
      guard let self else { return }
      do {
        try await self.aiService.validate(providerID: providerID)
        self.setAIProviderStatus(providerID, message: "Connected successfully")
      } catch {
        self.setAIProviderStatus(providerID, message: error.localizedDescription)
      }
    }
  }

  private func refreshAIModels(_ providerID: AIProviderID) {
    setAIProviderStatus(providerID, message: "Loading models…")
    Task { [weak self] in
      guard let self else { return }
      do {
        let models = try await self.aiService.models(providerID: providerID)
        try await self.usageRepository.saveAIModels(models, providerID: providerID)
        if var configuration = try await self.usageRepository.aiProviderConfigurations()
          .first(where: { $0.id == providerID }),
          configuration.defaultModelID == nil,
          let first = models.first
        {
          configuration.defaultModelID = first.id
          try await self.usageRepository.saveAIProviderConfiguration(configuration)
          let provider = try AIProviderFactory.make(configuration: configuration)
          await self.aiService.register(provider, configuration: configuration)
        }
        await self.reloadAISettings()
        self.setAIProviderStatus(
          providerID,
          message: "Connected · \(models.count) model\(models.count == 1 ? "" : "s")"
        )
      } catch {
        self.setAIProviderStatus(providerID, message: error.localizedDescription)
      }
    }
  }

  private func setAIProviderStatus(_ providerID: AIProviderID, message: String) {
    guard let index = settingsModel.aiProviders.firstIndex(where: { $0.id == providerID }) else {
      return
    }
    settingsModel.aiProviders[index].status = message
  }

  private func createCompatibleAIProvider() {
    let configuration = AIProviderConfiguration(
      id: AIProviderID(rawValue: "custom.\(UUID().uuidString.lowercased())"),
      kind: .openAICompatible,
      displayName: "Custom Provider",
      baseURL: URL(string: "https://api.example.com")!
    )
    Task { [weak self] in
      guard let self else { return }
      do {
        try await self.usageRepository.saveAIProviderConfiguration(configuration)
        let provider = try AIProviderFactory.make(configuration: configuration)
        await self.aiService.register(provider, configuration: configuration)
        await self.reloadAISettings()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
      }
    }
  }

  private func deleteAIProvider(_ providerID: AIProviderID) {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "Delete this AI provider?"
    alert.informativeText = "Its cached model list and Keychain API key will be removed. Conversation history is retained."
    alert.addButton(withTitle: "Delete")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    Task { [weak self] in
      guard let self else { return }
      do {
        try await self.aiService.setAPIKey(nil, providerID: providerID)
        await self.aiService.unregister(providerID)
        try await self.usageRepository.deleteAIProviderConfiguration(id: providerID)
        await self.reloadAISettings()
        await self.rebuildCommandSnapshot()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
      }
    }
  }

  private func saveAICommand(_ item: AICommandSettingsItem) {
    Task { [weak self] in
      guard let self else { return }
      do {
        guard let id = UUID(uuidString: item.id),
          let outputMode = AICommandOutputMode(rawValue: item.outputMode)
        else { throw AIProviderError.invalidConfiguration("The AI command is malformed.") }
        let existing = try await self.usageRepository.aiCommands().first(where: { $0.id == id })
        let provider = item.providerID.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = item.modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        let system = item.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let command = StoredAICommand(
          id: id,
          name: item.name,
          prompt: item.prompt,
          systemPrompt: system.nilIfEmpty,
          providerID: provider.nilIfEmpty.map(AIProviderID.init(rawValue:)),
          modelID: model.nilIfEmpty.map(AIModelID.init(rawValue:)),
          outputMode: outputMode,
          isEnabled: item.isEnabled,
          createdAt: existing?.createdAt ?? Date(),
          updatedAt: Date()
        )
        try await self.usageRepository.saveAICommand(command)
        self.settingsModel.statusMessage = nil
        await self.reloadAISettings()
        await self.rebuildCommandSnapshot()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
        await self.reloadAISettings()
      }
    }
  }

  private func createAICommand() {
    Task { [weak self] in
      guard let self else { return }
      do {
        let count = try await self.usageRepository.aiCommands().count
        try await self.usageRepository.saveAICommand(
          StoredAICommand(
            name: "New AI Command \(count + 1)",
            prompt: "Help me with: {argument}")
        )
        await self.reloadAISettings()
        await self.rebuildCommandSnapshot()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
      }
    }
  }

  private func deleteAICommand(_ id: String) {
    guard let commandID = UUID(uuidString: id) else { return }
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "Delete this AI command?"
    alert.informativeText = "Its alias and global hotkey will also be removed."
    alert.addButton(withTitle: "Delete")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    Task { [weak self] in
      guard let self else { return }
      do {
        try await self.usageRepository.deleteAICommand(id: commandID)
        await self.reloadAISettings()
        await self.rebuildCommandSnapshot()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
      }
    }
  }

  private func saveAIPreset(_ item: AIPresetSettingsItem) {
    Task { [weak self] in
      guard let self else { return }
      do {
        guard let id = UUID(uuidString: item.id),
          !item.providerID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          !item.modelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw AIProviderError.invalidConfiguration("Preset provider and model are required.") }
        let existing = try await self.usageRepository.aiPresets().first(where: { $0.id == id })
        let prompt = item.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        try await self.usageRepository.saveAIPreset(
          StoredAIPreset(
            id: id,
            name: item.name,
            providerID: AIProviderID(rawValue: item.providerID),
            modelID: AIModelID(rawValue: item.modelID),
            systemPrompt: prompt.nilIfEmpty,
            temperature: min(max(item.temperature, 0), 2),
            toolIDs: item.toolsEnabled
              ? [
                "search_files", "read_file", "search_clipboard", "calendar_lookup",
                "create_reminder", "web_search_brave", "web_search_tavily",
              ] : [],
            defaultContexts: item.defaultContextsText
              .split(separator: ",")
              .compactMap {
                AIAttachmentKind(
                  rawValue: $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
              },
            createdAt: existing?.createdAt ?? Date(),
            updatedAt: Date()
          ))
        self.settingsModel.statusMessage = nil
        await self.reloadAISettings()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
        await self.reloadAISettings()
      }
    }
  }

  private func createAIPreset() {
    Task { [weak self] in
      guard let self else { return }
      do {
        let configurations = try await self.usageRepository.aiProviderConfigurations()
        guard let configuration = configurations.first(where: {
          $0.isEnabled && $0.defaultModelID != nil
        }), let model = configuration.defaultModelID else {
          throw AIProviderError.unavailable("Configure an enabled provider and model first.")
        }
        let count = try await self.usageRepository.aiPresets().count
        try await self.usageRepository.saveAIPreset(
          StoredAIPreset(
            name: "New Preset \(count + 1)",
            providerID: configuration.id,
            modelID: model,
            systemPrompt: "Be accurate, helpful, and concise."
          ))
        await self.reloadAISettings()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
      }
    }
  }

  private func deleteAIPreset(_ id: String) {
    guard let presetID = UUID(uuidString: id) else { return }
    Task { [weak self] in
      guard let self else { return }
      do {
        try await self.usageRepository.deleteAIPreset(id: presetID)
        await self.reloadAISettings()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
      }
    }
  }

  private func exportAIPresets() {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "Hank-AI-Presets.json"
    panel.allowedContentTypes = [.json]
    guard panel.runModal() == .OK, let url = panel.url else { return }
    Task { [weak self] in
      guard let self else { return }
      do {
        let presets = try await self.usageRepository.aiPresets()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(presets).write(to: url, options: .atomic)
        self.settingsModel.statusMessage = "AI presets exported."
      } catch { self.settingsModel.statusMessage = error.localizedDescription }
    }
  }

  private func importAIPresets() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let url = panel.url else { return }
    Task { [weak self] in
      guard let self else { return }
      do {
        let presets = try JSONDecoder().decode(
          [StoredAIPreset].self, from: Data(contentsOf: url))
        guard presets.count <= 500 else {
          throw AIProviderError.invalidConfiguration("A preset import is limited to 500 entries.")
        }
        for preset in presets { try await self.usageRepository.saveAIPreset(preset) }
        await self.reloadAISettings()
        self.settingsModel.statusMessage = "Imported \(presets.count) AI presets."
      } catch { self.settingsModel.statusMessage = error.localizedDescription }
    }
  }

  private func reloadWindowLayoutSettings() async {
    settingsModel.windowLayouts = (try? await usageRepository.windowLayouts()) ?? []
    settingsModel.availableDisplayIdentifiers = NSScreen.screens.compactMap { screen -> String? in
      guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
        as? NSNumber
      else { return nil }
      let displayID = CGDirectDisplayID(number.uint32Value)
      guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID) else {
        return "display.\(displayID)"
      }
      return CFUUIDCreateString(nil, uuid.takeRetainedValue()) as String?
    }
  }

  private func createWindowLayout() {
    Task { [weak self] in
      guard let self else { return }
      do {
        let existing = try await self.usageRepository.windowLayouts()
        var suffix = existing.count + 1
        var name = "New Layout \(suffix)"
        let names = Set(existing.map { SearchNormalization.normalize($0.name) })
        while names.contains(SearchNormalization.normalize(name)) {
          suffix += 1
          name = "New Layout \(suffix)"
        }
        let layout = WindowLayout(
          name: name,
          slots: [
            WindowLayoutSlot(
              frame: NormalizedWindowFrame(x: 0, y: 0, width: 0.5, height: 1)
            )
          ]
        )
        try await self.usageRepository.saveWindowLayout(layout)
        await self.reloadWindowLayoutSettings()
        await self.rebuildCommandSnapshot()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
      }
    }
  }

  private func saveWindowLayout(_ layout: WindowLayout) {
    Task { [weak self] in
      guard let self else { return }
      do {
        guard !layout.slots.isEmpty, layout.slots.allSatisfy(\.frame.isValid) else {
          throw CommandExecutionError.actionFailed("Every layout region must remain inside its display.")
        }
        try await self.usageRepository.saveWindowLayout(layout)
        self.settingsModel.statusMessage = nil
        await self.reloadWindowLayoutSettings()
        await self.rebuildCommandSnapshot()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
        await self.reloadWindowLayoutSettings()
      }
    }
  }

  private func editWindowLayout(id: String) {
    Task { [weak self] in
      guard let self,
        let layout = try? await self.usageRepository.windowLayouts().first(where: { $0.id == id })
      else { return }
      self.windowLayoutEditorWindowController.edit(
        layout,
        displayIdentifiers: self.settingsModel.availableDisplayIdentifiers,
        onSave: { [weak self] layout in self?.saveWindowLayout(layout) }
      )
    }
  }

  private func duplicateWindowLayout(id: String) {
    Task { [weak self] in
      guard let self else { return }
      do {
        let layouts = try await self.usageRepository.windowLayouts()
        guard let source = layouts.first(where: { $0.id == id }) else { return }
        let names = Set(layouts.map { SearchNormalization.normalize($0.name) })
        var suffix = 2
        var name = "\(source.name) Copy"
        while names.contains(SearchNormalization.normalize(name)) {
          name = "\(source.name) Copy \(suffix)"
          suffix += 1
        }
        let duplicate = WindowLayout(
          name: name,
          isMultiWindow: source.isMultiWindow,
          slots: source.slots.enumerated().map { index, slot in
            WindowLayoutSlot(
              bundleIdentifier: slot.bundleIdentifier,
              titlePattern: slot.titlePattern,
              frame: slot.frame,
              displayIdentifier: slot.displayIdentifier,
              sortOrder: index
            )
          }
        )
        try await self.usageRepository.saveWindowLayout(duplicate)
        await self.reloadWindowLayoutSettings()
        await self.rebuildCommandSnapshot()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
      }
    }
  }

  private func deleteWindowLayout(id: String) {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "Delete this window layout?"
    alert.informativeText = "Its alias and global hotkey will also be removed."
    alert.addButton(withTitle: "Delete")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    Task { [weak self] in
      guard let self else { return }
      do {
        try await self.usageRepository.deleteWindowLayout(id: id)
        await self.reloadWindowLayoutSettings()
        await self.rebuildCommandSnapshot()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
      }
    }
  }

  private func setClipboardExclusion(
    bundleIdentifier: String,
    displayName: String,
    excluded: Bool
  ) {
    guard !bundleIdentifier.isEmpty else { return }
    Task { [weak self] in
      guard let self else { return }
      do {
        try await self.usageRepository.setClipboardExclusion(
          bundleIdentifier: bundleIdentifier,
          displayName: displayName,
          excluded: excluded
        )
        await self.reloadAdvancedSettings()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
      }
    }
  }

  private func reloadSnippetSettings() async {
    guard let snippets = try? await usageRepository.snippets() else { return }
    let folders = (try? await usageRepository.snippetFolders()) ?? []
    settingsModel.snippetFolders = folders.map {
      SnippetFolderSettingsItem(id: $0.id, name: $0.name)
    }
    var items: [SnippetSettingsItem] = []
    for snippet in snippets {
      let exclusions = (try? await usageRepository.snippetExclusions(snippetID: snippet.id)) ?? []
      items.append(
        SnippetSettingsItem(
          id: snippet.id,
          name: snippet.name,
          keyword: snippet.keyword,
          body: snippet.body,
          isEnabled: snippet.isEnabled,
          folderID: snippet.folderID ?? "",
          excludedBundleIdentifiers: exclusions.sorted().joined(separator: ", ")
        )
      )
    }
    settingsModel.snippets = items
    await snippetExpansionController?.refreshSnippets()
  }

  private func saveSnippetSettings(_ item: SnippetSettingsItem) {
    Task { [weak self] in
      guard let self else { return }
      do {
        let template = try SnippetTemplateParser.parse(item.body)
        if template.requiresShell {
          let confirmed = self.confirmShellSnippetSave(name: item.name)
          guard confirmed else {
            await self.reloadSnippetSettings()
            return
          }
        }
        let existing = try await self.usageRepository.snippets().first { $0.id == item.id }
        let snippet = Snippet(
          id: item.id,
          folderID: item.folderID.isEmpty ? nil : item.folderID,
          name: item.name.trimmingCharacters(in: .whitespacesAndNewlines),
          keyword: item.keyword.trimmingCharacters(in: .whitespacesAndNewlines),
          body: item.body,
          isEnabled: item.isEnabled,
          createdAt: existing?.createdAt ?? Date(),
          updatedAt: Date()
        )
        guard !snippet.name.isEmpty, !snippet.keyword.isEmpty else {
          throw CommandExecutionError.actionFailed("Snippet name and keyword are required.")
        }
        try await self.usageRepository.saveSnippet(snippet)
        let existingExclusions = try await self.usageRepository.snippetExclusions(
          snippetID: snippet.id)
        let desiredExclusions = Set(
          item.excludedBundleIdentifiers
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        )
        for bundleID in desiredExclusions.subtracting(existingExclusions) {
          try await self.usageRepository.setSnippetExclusion(
            snippetID: snippet.id,
            bundleIdentifier: bundleID,
            excluded: true
          )
        }
        for bundleID in existingExclusions.subtracting(desiredExclusions) {
          try await self.usageRepository.setSnippetExclusion(
            snippetID: snippet.id,
            bundleIdentifier: bundleID,
            excluded: false
          )
        }
        self.settingsModel.statusMessage = nil
        await self.reloadSnippetSettings()
        await self.rebuildCommandSnapshot()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
        await self.reloadSnippetSettings()
      }
    }
  }

  private func createSnippet() {
    Task { [weak self] in
      guard let self else { return }
      do {
        let count = try await self.usageRepository.snippets().count
        let snippet = Snippet(
          name: "New Snippet",
          keyword: "snippet\(count + 1)",
          body: "Your text here"
        )
        try await self.usageRepository.saveSnippet(snippet)
        await self.reloadSnippetSettings()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
      }
    }
  }

  private func createSnippetFolder(name: String) {
    Task { [weak self] in
      guard let self else { return }
      do {
        let order = try await self.usageRepository.snippetFolders().count
        try await self.usageRepository.saveSnippetFolder(
          SnippetFolder(name: name, sortOrder: order)
        )
        await self.reloadSnippetSettings()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
      }
    }
  }

  private func saveSnippetFolder(_ item: SnippetFolderSettingsItem) {
    Task { [weak self] in
      guard let self else { return }
      do {
        let existing = try await self.usageRepository.snippetFolders()
          .first(where: { $0.id == item.id })
        try await self.usageRepository.saveSnippetFolder(
          SnippetFolder(id: item.id, name: item.name, sortOrder: existing?.sortOrder ?? 0)
        )
        await self.reloadSnippetSettings()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
        await self.reloadSnippetSettings()
      }
    }
  }

  private func deleteSnippetFolder(id: String) {
    Task { [weak self] in
      guard let self else { return }
      do {
        try await self.usageRepository.deleteSnippetFolder(id: id)
        await self.reloadSnippetSettings()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
      }
    }
  }

  private func deleteSnippet(id: String) {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "Delete this snippet?"
    alert.addButton(withTitle: "Delete")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    Task { [weak self] in
      guard let self else { return }
      do {
        try await self.usageRepository.deleteSnippet(id: id)
        await self.reloadSnippetSettings()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
      }
    }
  }

  private func confirmShellSnippetSave(name: String) -> Bool {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "Save Shell Snippet “\(name)”?"
    alert.informativeText =
      "This snippet contains a shell command. Review it carefully; it will only execute while the global shell-placeholder gate is enabled."
    alert.addButton(withTitle: "Save")
    alert.addButton(withTitle: "Cancel")
    return alert.runModal() == .alertFirstButtonReturn
  }

  private func updateCommandSettings(
    commands: [CommandDescriptor],
    customizations: [CommandID: CommandCustomization]
  ) {
    settingsModel.commands =
      commands
      .filter {
        $0.id.rawValue.hasPrefix("builtin.") || $0.id.rawValue.hasPrefix("layout.")
          || $0.id.rawValue.hasPrefix("ai.command.")
      }
      .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
      .map { command in
        let customization = customizations[command.id]
        return CommandSettingsItem(
          id: command.id,
          title: command.title,
          isEnabled: customization?.isEnabled ?? true,
          alias: customization?.alias ?? "",
          hotKey: customization?.hotKey
        )
      }
  }

  private func saveCommandSettings(_ item: CommandSettingsItem) {
    Task { [weak self] in
      guard let self else { return }
      do {
        let customizations = try await self.usageRepository.commandCustomizations()
        if let hotKey = item.hotKey {
          guard hotKey != self.preferences.hotKey else {
            throw CommandExecutionError.actionFailed(
              "That shortcut is already Hank’s launcher shortcut."
            )
          }
          let conflictingCommand = customizations.first { commandID, customization in
            commandID != item.id && customization.hotKey == hotKey
          }
          if let conflictingCommand {
            throw CommandExecutionError.actionFailed(
              "That shortcut is already assigned to \(conflictingCommand.key.rawValue)."
            )
          }
        }
        let alias = item.alias.trimmingCharacters(in: .whitespacesAndNewlines)
        try await self.usageRepository.saveCommandCustomization(
          CommandCustomization(
            commandID: item.id,
            isEnabled: item.isEnabled,
            alias: alias.isEmpty ? nil : alias,
            hotKey: item.hotKey
          ))
        self.settingsModel.statusMessage = nil
        await self.rebuildCommandSnapshot()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
        await self.rebuildCommandSnapshot()
      }
    }
  }

  private func registerCommandHotKeys(
    customizations: [CommandID: CommandCustomization],
    commands: [CommandDescriptor]
  ) {
    let activeCommandIDs = Set(commands.map(\.id))
    let bindings: [CommandID: HotKey] = Dictionary(
      uniqueKeysWithValues: customizations.compactMap { commandID, customization in
        guard customization.isEnabled, activeCommandIDs.contains(commandID),
          let hotKey = customization.hotKey,
          hotKey != preferences.hotKey
        else { return nil }
        return (commandID, hotKey)
      })
    do {
      try commandHotKeyCenter.replace(bindings: bindings) { [weak self] commandID in
        Task { @MainActor in await self?.invokeCommandHotKey(commandID) }
      }
    } catch {
      settingsModel.statusMessage = error.localizedDescription
    }
  }

  private func invokeCommandHotKey(_ commandID: CommandID) async {
    guard let command = await registry.command(id: commandID) else { return }
    if case .scope = command.kind {
      if !panel.isVisible {
        launcherViewController.prepareForPresentation()
        panelPresenter.show(size: preferences.panelSize.size)
      }
      guard let action = command.primaryAction else { return }
      perform(action: action, for: command)
      return
    }
    guard let action = command.primaryAction else { return }
    directInvocationTargetApplication = NSWorkspace.shared.frontmostApplication
    perform(action: action, for: command)
  }

  private func reloadQuicklinkSettings() async {
    guard let links = try? await usageRepository.quicklinks() else { return }
    settingsModel.quicklinks = links.map {
      QuicklinkSettingsItem(
        id: $0.id,
        name: $0.name,
        template: $0.template,
        browserBundleIdentifier: $0.browserBundleIdentifier ?? "",
        isBuiltin: $0.isBuiltin
      )
    }
  }

  private func saveQuicklinkSettings(_ item: QuicklinkSettingsItem) {
    Task { [weak self] in
      guard let self else { return }
      do {
        guard
          var quicklink = try await self.usageRepository.quicklinks().first(where: {
            $0.id == item.id
          })
        else { return }
        _ = try URLTemplateResolver.resolve(
          template: item.template,
          query: "Hank validation",
          arguments: Dictionary(
            uniqueKeysWithValues: URLTemplateResolver.argumentNames(in: item.template).map {
              ($0, "value")
            })
        )
        quicklink.name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        quicklink.template = item.template
        quicklink.browserBundleIdentifier = item.browserBundleIdentifier
          .trimmingCharacters(in: .whitespacesAndNewlines)
        if quicklink.browserBundleIdentifier?.isEmpty == true {
          quicklink.browserBundleIdentifier = nil
        }
        try await self.usageRepository.saveQuicklink(quicklink)
        self.settingsModel.statusMessage = nil
        await self.reloadQuicklinkSettings()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
        await self.reloadQuicklinkSettings()
      }
    }
  }

  private func createQuicklink() {
    Task { [weak self] in
      guard let self else { return }
      do {
        let links = try await self.usageRepository.quicklinks()
        let quicklink = Quicklink(
          name: "New Quicklink",
          template: "https://www.google.com/search?q={query}",
          iconName: "link",
          sortOrder: (links.map(\.sortOrder).max() ?? -1) + 1
        )
        try await self.usageRepository.saveQuicklink(quicklink)
        await self.reloadQuicklinkSettings()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
      }
    }
  }

  private func createQuicklinkFromCurrentBrowserTab() {
    let supportedBrowsers: [(bundleID: String, name: String, safari: Bool)] = [
      ("com.apple.Safari", "Safari", true),
      ("com.google.Chrome", "Google Chrome", false),
      ("company.thebrowser.Browser", "Arc", false),
      ("com.brave.Browser", "Brave Browser", false),
    ]
    let capturedBundleID = panelPresenter.capturedTargetApplication?.bundleIdentifier
    let browser = supportedBrowsers.first { $0.bundleID == capturedBundleID }
      ?? supportedBrowsers.first { candidate in
        NSRunningApplication.runningApplications(
          withBundleIdentifier: candidate.bundleID
        ).contains { !$0.isTerminated }
      }
    guard let browser else {
      settingsModel.statusMessage =
        "Open Safari, Chrome, Arc, or Brave to create a quicklink from its current tab."
      return
    }

    let explanation = NSAlert()
    explanation.messageText = "Read the Current (browser.name) Tab?"
    explanation.informativeText =
      "Hank will ask macOS for Automation access only for this one browser, then read the active tab’s title and URL."
    explanation.addButton(withTitle: "Continue")
    explanation.addButton(withTitle: "Cancel")
    guard explanation.runModal() == .alertFirstButtonReturn else { return }

    let tabExpression = browser.safari ? "current tab of front window" : "active tab of front window"
    let source = """
      tell application id "\(browser.bundleID)"
        set hankTab to \(tabExpression)
        return (name of hankTab) & "|||HANK|||" & (URL of hankTab)
      end tell
      """
    var errorInfo: NSDictionary?
    guard
      let value = NSAppleScript(source: source)?.executeAndReturnError(&errorInfo).stringValue,
      let separator = value.range(of: "|||HANK|||"),
      let url = URL(string: String(value[separator.upperBound...]))
    else {
      let detail = errorInfo?[NSAppleScript.errorMessage] as? String
      settingsModel.statusMessage = detail.map { "Could not read the browser tab: \($0)" }
        ?? "Could not read the current browser tab. Check Automation access in System Settings."
      return
    }
    let title = String(value[..<separator.lowerBound]).trimmingCharacters(
      in: .whitespacesAndNewlines
    )

    Task { [weak self] in
      guard let self else { return }
      do {
        let links = try await self.usageRepository.quicklinks()
        let quicklink = Quicklink(
          name: title.isEmpty ? (url.host() ?? "Browser Tab") : title,
          template: url.absoluteString,
          iconName: "globe",
          browserBundleIdentifier: browser.bundleID,
          sortOrder: (links.map(\.sortOrder).max() ?? -1) + 1
        )
        try await self.usageRepository.saveQuicklink(quicklink)
        self.settingsModel.statusMessage = "Created a quicklink from the current \(browser.name) tab."
        await self.reloadQuicklinkSettings()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
      }
    }
  }

  private func deleteQuicklink(id: String) {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "Delete this quicklink?"
    alert.addButton(withTitle: "Delete")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    Task { [weak self] in
      guard let self else { return }
      do {
        try await self.usageRepository.deleteQuicklink(id: id)
        await self.reloadQuicklinkSettings()
      } catch {
        self.settingsModel.statusMessage = error.localizedDescription
      }
    }
  }

  private func setLaunchAtLogin(_ enabled: Bool) {
    do {
      if enabled {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
      settingsModel.launchAtLogin = SMAppService.mainApp.status == .enabled
      settingsModel.statusMessage = nil
    } catch {
      settingsModel.launchAtLogin = SMAppService.mainApp.status == .enabled
      settingsModel.statusMessage =
        "Launch at Login could not be changed: \(error.localizedDescription)"
    }
  }

  private func observeWorkspace() {
    let center = NSWorkspace.shared.notificationCenter
    for name in [
      NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
    ] {
      let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        Task { @MainActor in
          await self?.rebuildCommandSnapshot()
        }
      }
      workspaceObservers.append(observer)
    }
    let activationObserver = center.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification,
      object: nil,
      queue: .main
    ) { [weak self] notification in
      guard
        let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
          as? NSRunningApplication
      else { return }
      Task { @MainActor in
        guard let self else { return }
        await self.menuSearchCache.invalidate(
          processIdentifier: Int32(application.processIdentifier)
        )
        await self.accessibility.invalidateSessions(
          processIdentifier: Int32(application.processIdentifier)
        )
        if self.settingsWindowController.window?.isVisible == true {
          await self.reloadAdvancedSettings()
        }
      }
    }
    workspaceObservers.append(activationObserver)
    for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
      let observer = center.addObserver(forName: name, object: nil, queue: .main) {
        [weak self] _ in
        MainActor.assumeIsolated {
          self?.synchronizeFileSearchLocations(refreshBookmarks: true)
        }
      }
      workspaceObservers.append(observer)
    }
  }

  private func showWelcome() {
    let controller = WelcomeWindowController(
      onContinue: { [weak self] in
        guard let self else { return }
        self.preferences.completedOnboarding = true
        self.welcomeWindowController?.close()
        self.showFileSearchAccessOnboarding { [weak self] in
          self?.toggleLauncher()
        }
      },
      onOpenSettings: { [weak self] in
        guard let self else { return }
        self.preferences.completedOnboarding = true
        self.welcomeWindowController?.close()
        self.showFileSearchAccessOnboarding { [weak self] in
          self?.showSettings()
        }
      }
    )
    welcomeWindowController = controller
    controller.show()
  }

  private func showFileSearchAccessOnboarding(completion: (() -> Void)? = nil) {
    // Setup prompts are exercised manually from the stable signed app. XCTest's
    // generated runner cannot safely grant or dismiss Full Disk Access, and a
    // modal alert here would make unrelated launcher UI tests order-dependent.
    if ProcessInfo.processInfo.arguments.contains("--ui-testing") {
      preferences.completedFileSearchAccessOnboarding = true
      synchronizeFileSearchLocations()
      completion?()
      return
    }
    let choice = fileSearchAccessManager.requestInitialAccessSetup()
    if case .fullDiskAccess = choice {
      preferences.fileSearchWholeDisk = true
      settingsModel.fileSearchWholeDisk = true
    }
    preferences.completedFileSearchAccessOnboarding = true
    synchronizeFileSearchLocations()
    completion?()
  }

  private func showSettings() {
    panelPresenter.hide(restoreTarget: false)
    updateDiagnosticModel()
    Task { [weak self] in
      await self?.reloadAdvancedSettings()
      await self?.reloadAISettings()
    }
    settingsWindowController.show()
  }

  private func showAIChat() {
    let target = phase3TargetApplication()
    panelPresenter.hide(restoreTarget: false)
    if aiChatWindowController == nil {
      aiChatWindowController = AIChatWindowController(
        service: aiService,
        repository: usageRepository,
        toolRegistry: aiToolRegistry,
        toolAuthorizer: aiToolAuthorizer,
        attachmentDirectory: paths.aiAttachmentsURL,
        commandOutput: { [weak self] in
          guard let self else { throw AIProviderError.unavailable("Hank is unavailable.") }
          guard let command = await self.registry.candidates().map(\.command).first(where: {
            $0.id == SmallUtilityKind.systemOverview.commandID
          }), let action = command.primaryAction else {
            throw AIProviderError.unavailable("No safe textual command output is available.")
          }
          let result = try await self.dispatcher.execute(
            CommandInvocation(command: command, action: action, mode: .captureOnly))
          guard case .textualOutput(let output) = result else {
            throw AIProviderError.invalidResponse("The command returned no text output.")
          }
          return output
        },
        selectedText: { [weak self, weak target] in
          guard let self else { throw AIProviderError.unavailable("Hank is unavailable.") }
          return try await self.selectionService.capture(from: target).text
        }
      )
    }
    aiChatWindowController?.show()
  }

  private func showQuickAIResponse(
    title: String,
    metadata: String,
    text: String,
    isStreaming: Bool
  ) {
    if !panel.isVisible {
      panelPresenter.show(
        size: preferences.panelSize.size,
        captureTarget: false
      )
    }
    launcherViewController.showAIResponse(
      title: title,
      metadata: metadata,
      text: text,
      isStreaming: isStreaming
    )
  }

  private func updateDiagnosticModel() {
    settingsModel.indexedApplicationCount = performanceMetrics.indexedApplicationCount
    settingsModel.lastHotKeyMilliseconds = performanceMetrics.lastHotKeyToFrameMilliseconds
    settingsModel.lastQueryMilliseconds = performanceMetrics.lastQueryMilliseconds
    launcherViewController.setPerformanceHUD(
      enabled: preferences.performanceHUDEnabled,
      hotKeyMilliseconds: performanceMetrics.lastHotKeyToFrameMilliseconds,
      queryMilliseconds: performanceMetrics.lastQueryMilliseconds
    )
  }

  private func exportRedactedDiagnostics() {
    let panel = NSSavePanel()
    panel.title = "Export Redacted Hank Diagnostics"
    panel.nameFieldStringValue = "Hank-Diagnostics.json"
    panel.allowedContentTypes = [.json]
    guard panel.runModal() == .OK, let url = panel.url else { return }

    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let redactedPath: (String) -> String = { path in
      path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
    let snapshot = RedactedDiagnosticsSnapshot(
      generatedAt: Date(),
      hankVersion: settingsModel.version,
      hankBuild: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown",
      macOSVersion: ProcessInfo.processInfo.operatingSystemVersionString,
      hardwareArchitecture: "arm64",
      indexedApplicationCount: performanceMetrics.indexedApplicationCount,
      lastHotKeyToFrameMilliseconds: performanceMetrics.lastHotKeyToFrameMilliseconds,
      lastLocalQueryMilliseconds: performanceMetrics.lastQueryMilliseconds,
      menuBarEnabled: preferences.menuBarEnabled,
      launcherHotKeyAvailable: hotKeyAvailable,
      clipboardCaptureEnabled: preferences.clipboardEnabled,
      snippetExpansionEnabled: preferences.snippetExpansionEnabled,
      fileSearchWholeDiskEnabled: preferences.fileSearchWholeDisk,
      storageLocations: [
        redactedPath(paths.applicationSupport.path),
        redactedPath(paths.caches.path),
        redactedPath(paths.logs.path),
      ],
      privacyNotice:
        "No Keychain values, clipboard contents, selected text, AI prompts, or attachment bodies are included."
    )
    Task { [weak self] in
      do {
        try await self?.diagnosticCenter.export(snapshot, to: url)
        await MainActor.run { self?.settingsModel.statusMessage = "Diagnostics exported." }
      } catch {
        await MainActor.run { self?.settingsModel.statusMessage = error.localizedDescription }
      }
    }
  }
}

extension AppCoordinator: LauncherViewControllerDelegate {
  func launcher(_ launcher: LauncherViewController, queryDidChange query: String) {
    search(query: query)
  }

  func launcher(
    _ launcher: LauncherViewController,
    execute action: CommandActionDescriptor,
    for command: CommandDescriptor
  ) {
    perform(action: action, for: command)
  }

  func launcherDidRequestDismiss(_ launcher: LauncherViewController) {
    panelPresenter.hide()
  }
}
