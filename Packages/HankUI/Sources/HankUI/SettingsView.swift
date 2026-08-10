import AppKit
import HankAX
import HankAI
import HankKernel
import HankWindowing
import SwiftUI

private extension AIProviderKind {
  var settingsTitle: String {
    switch self {
    case .appleOnDevice: "On-device"
    case .anthropic: "Claude API"
    case .openAI: "OpenAI API"
    case .gemini: "Gemini API"
    case .openAICompatible: "OpenAI-compatible"
    case .ollama: "Local Ollama"
    }
  }
}

public struct CommandSettingsItem: Identifiable, Hashable, Sendable {
  public let id: CommandID
  public let title: String
  public var isEnabled: Bool
  public var alias: String
  public var hotKey: HotKey?

  public init(
    id: CommandID,
    title: String,
    isEnabled: Bool,
    alias: String = "",
    hotKey: HotKey? = nil
  ) {
    self.id = id
    self.title = title
    self.isEnabled = isEnabled
    self.alias = alias
    self.hotKey = hotKey
  }
}

public struct QuicklinkSettingsItem: Identifiable, Hashable, Sendable {
  public let id: String
  public var name: String
  public var template: String
  public var browserBundleIdentifier: String
  public let isBuiltin: Bool

  public init(
    id: String,
    name: String,
    template: String,
    browserBundleIdentifier: String = "",
    isBuiltin: Bool
  ) {
    self.id = id
    self.name = name
    self.template = template
    self.browserBundleIdentifier = browserBundleIdentifier
    self.isBuiltin = isBuiltin
  }
}

public struct SnippetSettingsItem: Identifiable, Hashable, Sendable {
  public let id: String
  public var name: String
  public var keyword: String
  public var body: String
  public var isEnabled: Bool
  public var folderID: String
  public var excludedBundleIdentifiers: String

  public init(
    id: String,
    name: String,
    keyword: String,
    body: String,
    isEnabled: Bool,
    folderID: String = "",
    excludedBundleIdentifiers: String = ""
  ) {
    self.id = id
    self.name = name
    self.keyword = keyword
    self.body = body
    self.isEnabled = isEnabled
    self.folderID = folderID
    self.excludedBundleIdentifiers = excludedBundleIdentifiers
  }
}

public struct SnippetFolderSettingsItem: Identifiable, Hashable, Sendable {
  public let id: String
  public var name: String

  public init(id: String, name: String) {
    self.id = id
    self.name = name
  }
}

public struct PermissionSettingsItem: Identifiable, Hashable, Sendable {
  public let id: PermissionKind
  public let title: String
  public let status: String

  public init(id: PermissionKind, title: String, status: String) {
    self.id = id
    self.title = title
    self.status = status
  }
}

public struct ClipboardExclusionSettingsItem: Identifiable, Hashable, Sendable {
  public var id: String { bundleIdentifier }
  public let bundleIdentifier: String
  public let displayName: String

  public init(bundleIdentifier: String, displayName: String) {
    self.bundleIdentifier = bundleIdentifier
    self.displayName = displayName
  }
}

public struct AIProviderSettingsItem: Identifiable, Hashable, Sendable {
  public let id: AIProviderID
  public var kind: AIProviderKind
  public var displayName: String
  public var baseURL: String
  public var isEnabled: Bool
  public var defaultModelID: String
  public var apiKeyInput: String
  public var hasStoredCredential: Bool
  public var models: [AIModelDescriptor]
  public var status: String?
  public var allowsInsecureHTTP: Bool
  public var apiStyle: AIAPIStyle
  public var organizationID: String
  public var projectID: String
  public var requestTimeoutSeconds: Int
  public var nonSecretHeadersText: String
  public var secretHeadersText: String
  public var proxyEnabled: Bool
  public var proxyKind: AIProxyKind
  public var proxyHost: String
  public var proxyPort: Int
  public var proxyUsername: String
  public var proxyPasswordInput: String

  public init(
    id: AIProviderID,
    kind: AIProviderKind,
    displayName: String,
    baseURL: String,
    isEnabled: Bool,
    defaultModelID: String = "",
    apiKeyInput: String = "",
    hasStoredCredential: Bool = false,
    models: [AIModelDescriptor] = [],
    status: String? = nil,
    allowsInsecureHTTP: Bool = false,
    apiStyle: AIAPIStyle = .automatic,
    organizationID: String = "",
    projectID: String = "",
    requestTimeoutSeconds: Int = 60,
    nonSecretHeadersText: String = "",
    secretHeadersText: String = "",
    proxyEnabled: Bool = false,
    proxyKind: AIProxyKind = .https,
    proxyHost: String = "",
    proxyPort: Int = 0,
    proxyUsername: String = "",
    proxyPasswordInput: String = ""
  ) {
    self.id = id
    self.kind = kind
    self.displayName = displayName
    self.baseURL = baseURL
    self.isEnabled = isEnabled
    self.defaultModelID = defaultModelID
    self.apiKeyInput = apiKeyInput
    self.hasStoredCredential = hasStoredCredential
    self.models = models
    self.status = status
    self.allowsInsecureHTTP = allowsInsecureHTTP
    self.apiStyle = apiStyle
    self.organizationID = organizationID
    self.projectID = projectID
    self.requestTimeoutSeconds = requestTimeoutSeconds
    self.nonSecretHeadersText = nonSecretHeadersText
    self.secretHeadersText = secretHeadersText
    self.proxyEnabled = proxyEnabled
    self.proxyKind = proxyKind
    self.proxyHost = proxyHost
    self.proxyPort = proxyPort
    self.proxyUsername = proxyUsername
    self.proxyPasswordInput = proxyPasswordInput
  }
}

public struct AICommandSettingsItem: Identifiable, Hashable, Sendable {
  public let id: String
  public var name: String
  public var prompt: String
  public var systemPrompt: String
  public var providerID: String
  public var modelID: String
  public var outputMode: String
  public var isEnabled: Bool

  public init(
    id: String, name: String, prompt: String, systemPrompt: String = "",
    providerID: String = "", modelID: String = "", outputMode: String = "show",
    isEnabled: Bool = true
  ) {
    self.id = id
    self.name = name
    self.prompt = prompt
    self.systemPrompt = systemPrompt
    self.providerID = providerID
    self.modelID = modelID
    self.outputMode = outputMode
    self.isEnabled = isEnabled
  }
}

public struct AIPresetSettingsItem: Identifiable, Hashable, Sendable {
  public let id: String
  public var name: String
  public var providerID: String
  public var modelID: String
  public var systemPrompt: String
  public var temperature: Double
  public var toolsEnabled: Bool
  public var defaultContextsText: String

  public init(
    id: String, name: String, providerID: String, modelID: String,
    systemPrompt: String = "", temperature: Double = 0.7, toolsEnabled: Bool = false,
    defaultContextsText: String = ""
  ) {
    self.id = id
    self.name = name
    self.providerID = providerID
    self.modelID = modelID
    self.systemPrompt = systemPrompt
    self.temperature = temperature
    self.toolsEnabled = toolsEnabled
    self.defaultContextsText = defaultContextsText
  }
}

@MainActor
public final class SettingsViewModel: ObservableObject {
  @Published public var hotKey: HotKey
  @Published public var menuBarEnabled: Bool
  @Published public var launchAtLogin: Bool
  @Published public var doubleTapModifier: DoubleTapModifier
  @Published public var appearance: HankAppearance
  @Published public var textScale: Double
  @Published public var panelSize: HankPanelSize
  @Published public var statusMessage: String?
  @Published public var indexedApplicationCount: Int
  @Published public var lastHotKeyMilliseconds: Double?
  @Published public var lastQueryMilliseconds: Double?
  @Published public var commands: [CommandSettingsItem] = []
  @Published public var quicklinks: [QuicklinkSettingsItem] = []
  @Published public var clipboardEnabled = false
  @Published public var clipboardRetentionDays = 30
  @Published public var fileSearchWholeDisk = false
  @Published public var fileSearchLocations: [String] = []
  @Published public var unavailableFileSearchLocationCount = 0
  @Published public var pasteRestoreDelayMilliseconds = 150
  @Published public var snippetExpansionEnabled = false
  @Published public var snippetShellEnabled = false
  @Published public var snippets: [SnippetSettingsItem] = []
  @Published public var snippetFolders: [SnippetFolderSettingsItem] = []
  @Published public var permissions: [PermissionSettingsItem] = []
  @Published public var clipboardExclusions: [ClipboardExclusionSettingsItem] = []
  @Published public var accessibilityStatus = "Not granted"
  @Published public var selectionFallbackEnabled = true
  @Published public var showDisabledMenuItems = false
  @Published public var populateLazyMenus = false
  @Published public var windowLayouts: [WindowLayout] = []
  @Published public var availableDisplayIdentifiers: [String] = []
  @Published public var aiProviders: [AIProviderSettingsItem] = []
  @Published public var aiCommands: [AICommandSettingsItem] = []
  @Published public var defaultAIProviderID = ""
  @Published public var aiPresets: [AIPresetSettingsItem] = []
  @Published public var braveSearchKeyInput = ""
  @Published public var tavilySearchKeyInput = ""
  @Published public var performanceHUDEnabled = false

  public let applicationSupportPath: String
  public let cachePath: String
  public let logsPath: String
  public let version: String
  public let picturesCapturePath: String
  public let movieRecordingsPath: String
  public let audioRecordingsPath: String

  public var onHotKeyChanged: ((HotKey) -> Void)?
  public var onMenuBarChanged: ((Bool) -> Void)?
  public var onLaunchAtLoginChanged: ((Bool) -> Void)?
  public var onDoubleTapModifierChanged: ((DoubleTapModifier) -> Void)?
  public var onSpotlightSettingsOpened: (() -> Void)?
  public var onAppearanceChanged: ((HankVisualConfiguration) -> Void)?
  public var onCommandChanged: ((CommandSettingsItem) -> Void)?
  public var onQuicklinkChanged: ((QuicklinkSettingsItem) -> Void)?
  public var onQuicklinkCreated: (() -> Void)?
  public var onQuicklinkCreatedFromBrowser: (() -> Void)?
  public var onQuicklinkDeleted: ((String) -> Void)?
  public var onClipboardEnabledChanged: ((Bool) -> Void)?
  public var onClipboardRetentionChanged: ((Int) -> Void)?
  public var onFileSearchScopeChanged: ((Bool) -> Void)?
  public var onFileSearchFoldersAdded: (() -> Void)?
  public var onFileSearchDrivesAdded: (() -> Void)?
  public var onFileSearchLocationRemoved: ((String) -> Void)?
  public var onFileSearchLocationsRemovedAll: (() -> Void)?
  public var onFullDiskAccessSettingsOpened: (() -> Void)?
  public var onPasteRestoreDelayChanged: ((Int) -> Void)?
  public var onSnippetExpansionChanged: ((Bool) -> Void)?
  public var onSnippetShellChanged: ((Bool) -> Void)?
  public var onSnippetChanged: ((SnippetSettingsItem) -> Void)?
  public var onSnippetCreated: (() -> Void)?
  public var onSnippetDeleted: ((String) -> Void)?
  public var onSnippetFolderCreated: ((String) -> Void)?
  public var onSnippetFolderChanged: ((SnippetFolderSettingsItem) -> Void)?
  public var onSnippetFolderDeleted: ((String) -> Void)?
  public var onPermissionSettingsOpened: ((PermissionKind) -> Void)?
  public var onClipboardExclusionAdded: ((String, String) -> Void)?
  public var onClipboardExclusionRemoved: ((String) -> Void)?
  public var onAccessibilityRequested: (() -> Void)?
  public var onSelectionFallbackChanged: ((Bool) -> Void)?
  public var onShowDisabledMenuItemsChanged: ((Bool) -> Void)?
  public var onPopulateLazyMenusChanged: ((Bool) -> Void)?
  public var onWindowLayoutCreated: (() -> Void)?
  public var onWindowLayoutChanged: ((WindowLayout) -> Void)?
  public var onWindowLayoutEditRequested: ((String) -> Void)?
  public var onWindowLayoutDuplicated: ((String) -> Void)?
  public var onWindowLayoutDeleted: ((String) -> Void)?
  public var onAIProviderChanged: ((AIProviderSettingsItem) -> Void)?
  public var onAICredentialChanged: ((AIProviderID, String) -> Void)?
  public var onAIProviderValidationRequested: ((AIProviderID) -> Void)?
  public var onAIProviderModelsRequested: ((AIProviderID) -> Void)?
  public var onAIProviderCreated: (() -> Void)?
  public var onAIProviderDeleted: ((AIProviderID) -> Void)?
  public var onAICommandChanged: ((AICommandSettingsItem) -> Void)?
  public var onAICommandCreated: (() -> Void)?
  public var onAICommandDeleted: ((String) -> Void)?
  public var onDefaultAIProviderChanged: ((String) -> Void)?
  public var onAIWebSearchCredentialChanged: ((String, String) -> Void)?
  public var onAIPresetChanged: ((AIPresetSettingsItem) -> Void)?
  public var onAIPresetCreated: (() -> Void)?
  public var onAIPresetDeleted: ((String) -> Void)?
  public var onAIPresetsImported: (() -> Void)?
  public var onAIPresetsExported: (() -> Void)?
  public var onPerformanceHUDChanged: ((Bool) -> Void)?
  public var onDiagnosticsExportRequested: (() -> Void)?

  public init(
    hotKey: HotKey,
    menuBarEnabled: Bool,
    launchAtLogin: Bool,
    doubleTapModifier: DoubleTapModifier = .disabled,
    appearance: HankAppearance,
    textScale: Double,
    panelSize: HankPanelSize,
    applicationSupportPath: String,
    cachePath: String,
    logsPath: String,
    version: String,
    picturesCapturePath: String,
    movieRecordingsPath: String,
    audioRecordingsPath: String
  ) {
    self.hotKey = hotKey
    self.menuBarEnabled = menuBarEnabled
    self.launchAtLogin = launchAtLogin
    self.doubleTapModifier = doubleTapModifier
    self.appearance = appearance
    self.textScale = textScale
    self.panelSize = panelSize
    self.applicationSupportPath = applicationSupportPath
    self.cachePath = cachePath
    self.logsPath = logsPath
    self.version = version
    self.picturesCapturePath = picturesCapturePath
    self.movieRecordingsPath = movieRecordingsPath
    self.audioRecordingsPath = audioRecordingsPath
    indexedApplicationCount = 0
  }

  public func visualConfigurationChanged() {
    onAppearanceChanged?(
      HankVisualConfiguration(
        appearance: appearance,
        textScale: textScale,
        panelSize: panelSize
      )
    )
  }
}

public struct SettingsRootView: View {
  @ObservedObject private var model: SettingsViewModel
  @State private var exclusionBundleIdentifier = ""
  @State private var exclusionDisplayName = ""
  @State private var newSnippetFolderName = ""

  public init(model: SettingsViewModel) {
    self.model = model
  }

  public var body: some View {
    TabView {
      general
        .tabItem { Label("General", systemImage: "gearshape") }
      appearance
        .tabItem { Label("Appearance", systemImage: "paintpalette") }
      commandsView
        .tabItem { Label("Commands", systemImage: "command") }
      snippetsView
        .tabItem { Label("Snippets", systemImage: "text.badge.plus") }
      windowsView
        .tabItem { Label("Windows", systemImage: "rectangle.3.group") }
      aiView
        .tabItem { Label("AI", systemImage: "sparkles") }
      advanced
        .tabItem { Label("Advanced", systemImage: "slider.horizontal.3") }
      diagnostics
        .tabItem { Label("About", systemImage: "info.circle") }
    }
    .frame(width: 820, height: 580)
    .padding(18)
  }

  private var aiView: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        HStack(alignment: .firstTextBaseline) {
          VStack(alignment: .leading, spacing: 4) {
            Text("AI Providers")
              .font(.title2.bold())
            Text("Use Apple's on-device model or bring your own key. Secrets stay in your Mac's Keychain and are loaded only for a request.")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          Spacer()
          Button("Add Compatible Provider") { model.onAIProviderCreated?() }
        }

        Picker(
          "Default for Quick AI",
          selection: Binding(
            get: { model.defaultAIProviderID },
            set: {
              model.defaultAIProviderID = $0
              model.onDefaultAIProviderChanged?($0)
            }
          )
        ) {
          Text("Automatic (prefer on-device)").tag("")
          ForEach(model.aiProviders.filter(\.isEnabled)) { provider in
            Text(provider.displayName).tag(provider.id.rawValue)
          }
        }

        ForEach($model.aiProviders) { $provider in
          GroupBox {
            VStack(alignment: .leading, spacing: 10) {
              HStack {
                Toggle(
                  "Enabled",
                  isOn: Binding(
                    get: { provider.isEnabled },
                    set: {
                      provider.isEnabled = $0
                      model.onAIProviderChanged?(provider)
                    }
                  )
                )
                .toggleStyle(.switch)
                Spacer()
                Text(provider.kind.settingsTitle)
                  .font(.caption)
                  .foregroundStyle(.secondary)
                if provider.id.rawValue.hasPrefix("custom.") {
                  Button(role: .destructive) {
                    model.onAIProviderDeleted?(provider.id)
                  } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                }
              }

              HStack {
                TextField("Provider name", text: $provider.displayName)
                  .frame(width: 190)
                TextField("Base URL", text: $provider.baseURL)
                  .textFieldStyle(.roundedBorder)
                Button("Save") { model.onAIProviderChanged?(provider) }
              }

              if provider.id.rawValue.hasPrefix("custom.") {
                Toggle(
                  "I explicitly allow unencrypted HTTP for this custom endpoint",
                  isOn: $provider.allowsInsecureHTTP
                )
                .font(.caption)
                .foregroundStyle(provider.allowsInsecureHTTP ? Color.orange : Color.secondary)
              }

              HStack {
                TextField("Model ID", text: $provider.defaultModelID)
                  .textFieldStyle(.roundedBorder)
                if !provider.models.isEmpty {
                  Menu("Models") {
                    ForEach(provider.models) { aiModel in
                      Button(aiModel.displayName) {
                        provider.defaultModelID = aiModel.id.rawValue
                        model.onAIProviderChanged?(provider)
                      }
                    }
                  }
                }
                Button("Refresh Models") {
                  model.onAIProviderModelsRequested?(provider.id)
                }
              }

              if provider.kind.requiresAPIKey {
                HStack {
                  SecureField(
                    provider.hasStoredCredential ? "Replace stored API key" : "API key",
                    text: $provider.apiKeyInput
                  )
                  .textFieldStyle(.roundedBorder)
                  Button(provider.hasStoredCredential ? "Replace Key" : "Save Key") {
                    model.onAICredentialChanged?(provider.id, provider.apiKeyInput)
                    provider.apiKeyInput = ""
                  }
                  .disabled(provider.apiKeyInput.isEmpty)
                  if provider.hasStoredCredential {
                    Button("Remove Key", role: .destructive) {
                      model.onAICredentialChanged?(provider.id, "")
                    }
                  }
                }
              }

              DisclosureGroup("Advanced connection") {
                VStack(alignment: .leading, spacing: 9) {
                  if provider.kind == .openAI {
                    Picker("OpenAI API", selection: $provider.apiStyle) {
                      Text("Automatic").tag(AIAPIStyle.automatic)
                      Text("Responses").tag(AIAPIStyle.responses)
                      Text("Chat Completions").tag(AIAPIStyle.chatCompletions)
                    }
                    .pickerStyle(.segmented)
                  }
                  HStack {
                    TextField("Organization ID", text: $provider.organizationID)
                    TextField("Project ID", text: $provider.projectID)
                    TextField(
                      "Timeout (seconds)",
                      value: $provider.requestTimeoutSeconds,
                      format: .number
                    )
                    .frame(width: 140)
                  }
                  Text("Non-secret headers (one `Name: value` per line)")
                    .font(.caption).foregroundStyle(.secondary)
                  TextEditor(text: $provider.nonSecretHeadersText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(height: 48)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(.quaternary))
                  Text("Secret headers (values are saved to Keychain and never shown again)")
                    .font(.caption).foregroundStyle(.secondary)
                  TextEditor(text: $provider.secretHeadersText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(height: 48)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(.quaternary))
                  Toggle("Use proxy", isOn: $provider.proxyEnabled)
                  if provider.proxyEnabled {
                    HStack {
                      Picker("Type", selection: $provider.proxyKind) {
                        Text("HTTP").tag(AIProxyKind.http)
                        Text("HTTPS").tag(AIProxyKind.https)
                        Text("SOCKS5").tag(AIProxyKind.socks5)
                      }
                      .frame(width: 150)
                      TextField("Host", text: $provider.proxyHost)
                      TextField("Port", value: $provider.proxyPort, format: .number)
                        .frame(width: 90)
                      TextField("Username", text: $provider.proxyUsername)
                      SecureField("Password", text: $provider.proxyPasswordInput)
                    }
                  }
                  HStack {
                    Spacer()
                    Button("Save Advanced Settings") {
                      model.onAIProviderChanged?(provider)
                    }
                  }
                }
                .padding(.top, 6)
              }

              HStack {
                Button("Test Connection") {
                  model.onAIProviderValidationRequested?(provider.id)
                }
                if let status = provider.status {
                  Text(status)
                    .font(.caption)
                    .foregroundStyle(status.hasPrefix("Connected") ? .green : .orange)
                    .textSelection(.enabled)
                } else if provider.hasStoredCredential {
                  Label("Key stored", systemImage: "key.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
              }
            }
            .padding(7)
          } label: {
            Text(provider.displayName).font(.headline)
          }
        }

        GroupBox("Custom AI Commands") {
          VStack(alignment: .leading, spacing: 10) {
            HStack {
              Text("Use {selection}, {clipboard}, {browser_tab}, or {argument} in prompts. AI command aliases and hotkeys appear in Commands after saving.")
                .font(.caption)
                .foregroundStyle(.secondary)
              Spacer()
              Button("New AI Command") { model.onAICommandCreated?() }
            }

            ForEach($model.aiCommands) { $command in
              Divider()
              VStack(alignment: .leading, spacing: 7) {
                HStack {
                  Toggle("", isOn: $command.isEnabled).labelsHidden()
                  TextField("Name", text: $command.name).frame(width: 180)
                  TextField("Provider (optional)", text: $command.providerID).frame(width: 150)
                  TextField("Model (optional)", text: $command.modelID)
                  Picker("", selection: $command.outputMode) {
                    Text("Show").tag("show")
                    Text("Copy").tag("copy")
                    Text("Paste").tag("paste")
                    Text("Replace Selection").tag("replaceSelection")
                    Text("Append").tag("append")
                  }
                  .labelsHidden()
                  .frame(width: 150)
                  Button("Save") { model.onAICommandChanged?(command) }
                  Button(role: .destructive) {
                    model.onAICommandDeleted?(command.id)
                  } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                }
                TextField("System prompt (optional)", text: $command.systemPrompt)
                  .textFieldStyle(.roundedBorder)
                TextEditor(text: $command.prompt)
                  .font(.system(.body, design: .monospaced))
                  .frame(minHeight: 54, maxHeight: 90)
                  .overlay(RoundedRectangle(cornerRadius: 5).stroke(.quaternary))
              }
            }
          }
          .padding(8)
        }

        GroupBox("Chat Presets") {
          VStack(alignment: .leading, spacing: 10) {
            HStack {
              Text("Presets choose a provider, model, system prompt, creativity, and whether confirmation-gated local tools are available.")
                .font(.caption)
                .foregroundStyle(.secondary)
              Spacer()
              Button("Import JSON…") { model.onAIPresetsImported?() }
              Button("Export JSON…") { model.onAIPresetsExported?() }
              Button("New Preset") { model.onAIPresetCreated?() }
            }
            ForEach($model.aiPresets) { $preset in
              Divider()
              VStack(alignment: .leading, spacing: 7) {
                HStack {
                  TextField("Name", text: $preset.name).frame(width: 170)
                  TextField("Provider", text: $preset.providerID).frame(width: 130)
                  TextField("Model", text: $preset.modelID)
                  Toggle("Tools", isOn: $preset.toolsEnabled)
                  Button("Save") { model.onAIPresetChanged?(preset) }
                  Button(role: .destructive) {
                    model.onAIPresetDeleted?(preset.id)
                  } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                }
                TextField(
                  "Default contexts: file, clipboard, selection, browser, screen, command",
                  text: $preset.defaultContextsText
                )
                .textFieldStyle(.roundedBorder)
                HStack {
                  TextField("System prompt", text: $preset.systemPrompt)
                    .textFieldStyle(.roundedBorder)
                  Slider(value: $preset.temperature, in: 0...2, step: 0.1)
                    .frame(width: 120)
                  Text(String(format: "%.1f", preset.temperature))
                    .font(.caption.monospacedDigit()).frame(width: 28)
                }
              }
            }
          }
          .padding(8)
        }

        GroupBox("AI Web Search Keys") {
          VStack(alignment: .leading, spacing: 9) {
            Text("Optional BYOK credentials for confirmation-gated Brave and Tavily chat tools. Keys are device-local Keychain items; tools remain off on every launch.")
              .font(.caption)
              .foregroundStyle(.secondary)
            HStack {
              SecureField("Brave Search API key", text: $model.braveSearchKeyInput)
              Button("Save Brave Key") {
                model.onAIWebSearchCredentialChanged?("brave", model.braveSearchKeyInput)
                model.braveSearchKeyInput = ""
              }
              .disabled(model.braveSearchKeyInput.isEmpty)
            }
            HStack {
              SecureField("Tavily API key", text: $model.tavilySearchKeyInput)
              Button("Save Tavily Key") {
                model.onAIWebSearchCredentialChanged?("tavily", model.tavilySearchKeyInput)
                model.tavilySearchKeyInput = ""
              }
              .disabled(model.tavilySearchKeyInput.isEmpty)
            }
          }
          .padding(8)
        }

        Text("Hank sends only the prompt and context you explicitly submit. Provider requests are never used for telemetry, and API keys are never written to Hank's SQLite database or logs.")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      .padding(.vertical, 4)
    }
  }

  private var general: some View {
    Form {
      Section("Launcher") {
        LabeledContent("Global shortcut") {
          HotKeyRecorderRepresentable(
            hotKey: model.hotKey,
            onChange: { hotKey in
              model.hotKey = hotKey
              model.onHotKeyChanged?(hotKey)
            },
            onRejected: { model.statusMessage = $0 }
          )
          .frame(width: 150, height: 30)
        }

        Toggle(
          "Show Hank in the menu bar",
          isOn: Binding(
            get: { model.menuBarEnabled },
            set: {
              model.menuBarEnabled = $0
              model.onMenuBarChanged?($0)
            }
          ))

        Picker(
          "Double-tap shortcut",
          selection: Binding(
            get: { model.doubleTapModifier },
            set: {
              model.doubleTapModifier = $0
              model.onDoubleTapModifierChanged?($0)
            }
          )
        ) {
          ForEach(DoubleTapModifier.allCases) { modifier in
            Text(modifier.title).tag(modifier)
          }
        }

        HStack {
          Text("Spotlight using your preferred shortcut?")
            .font(.caption)
            .foregroundStyle(.secondary)
          Spacer()
          Button("Open Keyboard Shortcuts…") {
            model.onSpotlightSettingsOpened?()
          }
        }

        Toggle(
          "Launch Hank at login",
          isOn: Binding(
            get: { model.launchAtLogin },
            set: {
              model.launchAtLogin = $0
              model.onLaunchAtLoginChanged?($0)
            }
          ))
      }

      if let statusMessage = model.statusMessage {
        Text(statusMessage)
          .font(.callout)
          .foregroundStyle(.orange)
          .textSelection(.enabled)
      }

      Section("Privacy") {
        Text(
          "Hank stores preferences and usage locally. Protected features request permission only when you explicitly enable or invoke them."
        )
        .foregroundStyle(.secondary)
      }
    }
    .formStyle(.grouped)
  }

  private var appearance: some View {
    Form {
      Picker(
        "Theme",
        selection: Binding(
          get: { model.appearance },
          set: {
            model.appearance = $0
            model.visualConfigurationChanged()
          }
        )
      ) {
        ForEach(HankAppearance.allCases) { appearance in
          Text(appearance.title).tag(appearance)
        }
      }

      Picker(
        "Panel size",
        selection: Binding(
          get: { model.panelSize },
          set: {
            model.panelSize = $0
            model.visualConfigurationChanged()
          }
        )
      ) {
        ForEach(HankPanelSize.allCases) { size in
          Text(size.title).tag(size)
        }
      }

      LabeledContent("Text size") {
        Slider(
          value: Binding(
            get: { model.textScale },
            set: {
              model.textScale = $0
              model.visualConfigurationChanged()
            }
          ), in: 0.9...1.2, step: 0.05
        )
        .frame(width: 190)
      }

      HStack(spacing: 12) {
        Image(nsImage: HankArtwork.monogramImage(size: 56))
          .resizable()
          .frame(width: 56, height: 56)
        VStack(alignment: .leading, spacing: 4) {
          Text("Warm, focused, and unmistakably Hank")
            .font(.headline)
          Text("Charcoal materials with a restrained amber accent.")
            .foregroundStyle(.secondary)
        }
      }
      .padding(.vertical, 12)
    }
    .formStyle(.grouped)
  }

  private var diagnostics: some View {
    Form {
      Section("Hank") {
        LabeledContent("Version", value: model.version)
        LabeledContent("Indexed applications", value: "\(model.indexedApplicationCount)")
      }

      Section("Last measured performance") {
        LabeledContent("Hotkey to panel", value: formatted(model.lastHotKeyMilliseconds))
        LabeledContent("Local query", value: formatted(model.lastQueryMilliseconds))
      }

      Section("Local data") {
        pathRow(title: "Application Support", path: model.applicationSupportPath)
        pathRow(title: "Caches", path: model.cachePath)
        pathRow(title: "Logs", path: model.logsPath)
      }

      Section("Engineering") {
        Toggle(
          "Show performance HUD in launcher",
          isOn: Binding(
            get: { model.performanceHUDEnabled },
            set: {
              model.performanceHUDEnabled = $0
              model.onPerformanceHUDChanged?($0)
            }
          )
        )
        Button("Export Redacted Diagnostics…") {
          model.onDiagnosticsExportRequested?()
        }
        Text(
          "The export contains build, platform, settings state, paths, and timings only. It never includes credentials, clipboard or selection contents, AI prompts, or attachment bodies."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }
    }
    .formStyle(.grouped)
  }

  private var advanced: some View {
    Form {
      Section("Clipboard privacy") {
        Toggle(
          "Capture clipboard history",
          isOn: Binding(
            get: { model.clipboardEnabled },
            set: {
              model.clipboardEnabled = $0
              model.onClipboardEnabledChanged?($0)
            }
          )
        )
        Text(
          "Off by default. Concealed, transient, secure-input, and excluded-app content is never saved."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
        Picker(
          "Retention",
          selection: Binding(
            get: { model.clipboardRetentionDays },
            set: {
              model.clipboardRetentionDays = $0
              model.onClipboardRetentionChanged?($0)
            }
          )
        ) {
          Text("7 days").tag(7)
          Text("30 days").tag(30)
          Text("90 days").tag(90)
          Text("Forever").tag(0)
        }
        .disabled(!model.clipboardEnabled)

        ForEach(model.clipboardExclusions) { exclusion in
          HStack {
            VStack(alignment: .leading) {
              Text(exclusion.displayName)
              Text(exclusion.bundleIdentifier).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Remove") {
              model.onClipboardExclusionRemoved?(exclusion.bundleIdentifier)
            }
            .disabled(
              [
                "com.apple.Passwords", "com.apple.keychainaccess", "com.agilebits.onepassword7",
                "com.1password.1password", "com.bitwarden.desktop",
              ]
              .contains(exclusion.bundleIdentifier)
            )
          }
        }
        HStack {
          TextField("App name", text: $exclusionDisplayName)
          TextField("Bundle identifier", text: $exclusionBundleIdentifier)
          Button("Exclude") {
            model.onClipboardExclusionAdded?(
              exclusionBundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines),
              exclusionDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            exclusionBundleIdentifier = ""
            exclusionDisplayName = ""
          }
          .disabled(
            exclusionBundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }

      Section("Permissions") {
        ForEach(model.permissions) { permission in
          HStack {
            Text(permission.title)
            Spacer()
            Text(permission.status).foregroundStyle(.secondary)
            Button("System Settings") {
              model.onPermissionSettingsOpened?(permission.id)
            }
          }
        }
        Text("Hank requests permissions only when you invoke or enable the related feature.")
          .font(.caption)
          .foregroundStyle(.secondary)
      }

      Section("Application menu search") {
        Toggle(
          "Show disabled menu commands",
          isOn: Binding(
            get: { model.showDisabledMenuItems },
            set: {
              model.showDisabledMenuItems = $0
              model.onShowDisabledMenuItemsChanged?($0)
            }
          )
        )
        Toggle(
          "Populate lazy menus (may briefly open a menu)",
          isOn: Binding(
            get: { model.populateLazyMenus },
            set: {
              model.populateLazyMenus = $0
              model.onPopulateLazyMenusChanged?($0)
            }
          )
        )
      }

      Section("File search") {
        Button("Enable Full Disk Access…") {
          model.onFullDiskAccessSettingsOpened?()
        }
        .buttonStyle(.borderedProminent)
        Text(
          "Recommended: one macOS permission lets Hank search your Mac and connected drives. Hank prepares its app icon in Finder so it is easy to add with the + button."
        )
        .font(.caption)
        .foregroundStyle(.secondary)

        Toggle(
          "Include all mounted disks when permitted",
          isOn: Binding(
            get: { model.fileSearchWholeDisk },
            set: {
              model.fileSearchWholeDisk = $0
              model.onFileSearchScopeChanged?($0)
            }
          )
        )
        Text(
          "Full Disk Access must be confirmed in System Settings and may require relaunching Hank."
        )
        .font(.caption)
        .foregroundStyle(.secondary)

        DisclosureGroup("Use selected locations instead") {
          if model.fileSearchLocations.isEmpty {
            Text("No explicitly allowed folders or drives.")
              .foregroundStyle(.secondary)
          } else {
            ForEach(model.fileSearchLocations, id: \.self) { path in
              HStack {
                Image(systemName: "folder.fill")
                  .foregroundStyle(.secondary)
                Text(path)
                  .lineLimit(1)
                  .truncationMode(.middle)
                Spacer()
                Button("Remove") {
                  model.onFileSearchLocationRemoved?(path)
                }
              }
            }
          }

          if model.unavailableFileSearchLocationCount > 0 {
            Text(
              "\(model.unavailableFileSearchLocationCount) saved location\(model.unavailableFileSearchLocationCount == 1 ? " is" : "s are") currently unavailable. Hank will retry when drives reconnect."
            )
            .font(.caption)
            .foregroundStyle(.orange)
          }

          HStack {
            Button("Add Folders…") {
              model.onFileSearchFoldersAdded?()
            }
            Button("Add External Drive…") {
              model.onFileSearchDrivesAdded?()
            }
            if !model.fileSearchLocations.isEmpty
              || model.unavailableFileSearchLocationCount > 0
            {
              Button("Remove All", role: .destructive) {
                model.onFileSearchLocationsRemovedAll?()
              }
            }
          }
        }
      }

      Section("Pasteboard restoration") {
        Stepper(
          "Restore delay: \(model.pasteRestoreDelayMilliseconds) ms",
          value: Binding(
            get: { model.pasteRestoreDelayMilliseconds },
            set: {
              model.pasteRestoreDelayMilliseconds = $0
              model.onPasteRestoreDelayChanged?($0)
            }
          ),
          in: 100...1_000,
          step: 50
        )
        Text(
          "Hank restores the previous clipboard only if nothing newer replaced its temporary paste payload."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }

      Section("Global snippet expansion") {
        Toggle(
          "Expand snippet keywords after a delimiter",
          isOn: Binding(
            get: { model.snippetExpansionEnabled },
            set: {
              model.snippetExpansionEnabled = $0
              model.onSnippetExpansionChanged?($0)
            }
          )
        )
        Text(
          "Requires Input Monitoring and Accessibility event-posting access. Hank never enables it automatically."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
        Toggle(
          "Allow {shell:…} placeholders",
          isOn: Binding(
            get: { model.snippetShellEnabled },
            set: {
              model.snippetShellEnabled = $0
              model.onSnippetShellChanged?($0)
            }
          )
        )
        Text(
          "Shell placeholders execute local commands with your user account. Keep this disabled unless you trust every saved snippet."
        )
        .font(.caption)
        .foregroundStyle(.orange)
      }

      Section("Media folders") {
        pathRow(title: "Screenshots", path: model.picturesCapturePath)
        pathRow(title: "Screen recordings", path: model.movieRecordingsPath)
        pathRow(title: "Audio recordings", path: model.audioRecordingsPath)
      }
    }
    .formStyle(.grouped)
  }

  private var snippetsView: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Snippets")
          .font(.title2.bold())
        Spacer()
        Button("New Snippet") { model.onSnippetCreated?() }
      }
      Text(
        "Placeholders: {clipboard}, {selection}, {date:yyyy-MM-dd|+1d}, {time:HH:mm}, {cursor}, {argument:name|default}, {uuid}, and opt-in {shell:command}. Attribute syntax such as {argument name=\"customer\" default=\"friend\"} also works."
      )
      .font(.caption)
      .foregroundStyle(.secondary)

      GroupBox("Folders") {
        VStack(alignment: .leading, spacing: 7) {
          ForEach($model.snippetFolders) { $folder in
            HStack {
              TextField("Folder name", text: $folder.name)
              Button("Save") { model.onSnippetFolderChanged?(folder) }
              Button(role: .destructive) {
                model.onSnippetFolderDeleted?(folder.id)
              } label: { Image(systemName: "trash") }
            }
          }
          HStack {
            TextField("New folder", text: $newSnippetFolderName)
            Button("Add Folder") {
              let name = newSnippetFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
              guard !name.isEmpty else { return }
              model.onSnippetFolderCreated?(name)
              newSnippetFolderName = ""
            }
          }
        }
      }

      List {
        ForEach($model.snippets) { $snippet in
          VStack(alignment: .leading, spacing: 7) {
            HStack {
              Toggle("", isOn: $snippet.isEnabled)
                .labelsHidden()
              TextField("Name", text: $snippet.name)
                .frame(width: 170)
              TextField("Keyword", text: $snippet.keyword)
                .frame(width: 130)
              Spacer()
              Button("Save") { model.onSnippetChanged?(snippet) }
              Button {
                model.onSnippetDeleted?(snippet.id)
              } label: {
                Image(systemName: "trash")
              }
            }
            TextEditor(text: $snippet.body)
              .font(.system(.body, design: .monospaced))
              .frame(minHeight: 58, maxHeight: 90)
              .overlay(RoundedRectangle(cornerRadius: 5).stroke(.quaternary))
            HStack {
              Picker("Folder", selection: $snippet.folderID) {
                Text("No Folder").tag("")
                ForEach(model.snippetFolders) { folder in
                  Text(folder.name).tag(folder.id)
                }
              }
              .frame(width: 240)
              TextField(
                "Excluded app bundle IDs (comma separated)",
                text: $snippet.excludedBundleIdentifiers
              )
              .textFieldStyle(.roundedBorder)
            }
          }
          .padding(.vertical, 5)
        }
      }
      if let statusMessage = model.statusMessage {
        Text(statusMessage)
          .font(.callout)
          .foregroundStyle(.orange)
      }
    }
    .padding(8)
  }

  private var commandsView: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        GroupBox("Commands") {
          VStack(spacing: 0) {
            HStack {
              Text("Command").frame(maxWidth: .infinity, alignment: .leading)
              Text("Alias").frame(width: 130, alignment: .leading)
              Text("Global shortcut").frame(width: 180, alignment: .leading)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.bottom, 7)

            ForEach($model.commands) { $item in
              Divider()
              HStack(spacing: 10) {
                Toggle(
                  item.title,
                  isOn: Binding(
                    get: { item.isEnabled },
                    set: {
                      item.isEnabled = $0
                      model.onCommandChanged?(item)
                    }
                  )
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                TextField("Optional", text: $item.alias)
                  .textFieldStyle(.roundedBorder)
                  .frame(width: 130)
                  .onSubmit { model.onCommandChanged?(item) }

                HStack(spacing: 4) {
                  OptionalHotKeyRecorderRepresentable(
                    hotKey: item.hotKey,
                    onChange: {
                      item.hotKey = $0
                      model.onCommandChanged?(item)
                    },
                    onRejected: { model.statusMessage = $0 }
                  )
                  .frame(width: 132, height: 28)
                  Button {
                    item.hotKey = nil
                    model.onCommandChanged?(item)
                  } label: {
                    Image(systemName: "xmark.circle.fill")
                  }
                  .buttonStyle(.borderless)
                  .help("Clear shortcut")
                }
                .frame(width: 180)
              }
              .padding(.vertical, 6)
            }
          }
          .padding(8)
        }

        GroupBox("Quicklinks") {
          VStack(spacing: 8) {
            ForEach($model.quicklinks) { $quicklink in
              HStack {
                TextField("Name", text: $quicklink.name)
                  .frame(width: 130)
                TextField("URL template", text: $quicklink.template)
                  .textFieldStyle(.roundedBorder)
                TextField("Browser bundle ID", text: $quicklink.browserBundleIdentifier)
                  .textFieldStyle(.roundedBorder)
                  .frame(width: 145)
                Button("Save") { model.onQuicklinkChanged?(quicklink) }
                Button {
                  model.onQuicklinkDeleted?(quicklink.id)
                } label: {
                  Image(systemName: "trash")
                }
                .disabled(quicklink.isBuiltin)
                .help(
                  quicklink.isBuiltin
                    ? "Built-in quicklinks can be disabled, but not deleted." : "Delete")
              }
            }
            HStack {
              Button("Create Quicklink") { model.onQuicklinkCreated?() }
              Button("Create from Current Browser Tab") {
                model.onQuicklinkCreatedFromBrowser?()
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }
          .padding(8)
        }

        Text(
          "Templates support {query} and named arguments such as {project}. Leave Browser bundle ID empty to use the default handler."
        )
        .font(.caption)
        .foregroundStyle(.secondary)

        if let statusMessage = model.statusMessage {
          Text(statusMessage)
            .font(.callout)
            .foregroundStyle(.orange)
            .textSelection(.enabled)
        }
      }
      .padding(.vertical, 4)
    }
  }

  private var windowsView: some View {
    VStack(alignment: .leading, spacing: 14) {
      GroupBox("Accessibility") {
        HStack {
          VStack(alignment: .leading, spacing: 4) {
            Text("Status: \(model.accessibilityStatus)")
              .font(.headline)
            Text("One macOS grant unlocks window management, menu search, selected text, and event posting.")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          Spacer()
          Button("Grant or Recheck…") { model.onAccessibilityRequested?() }
            .buttonStyle(.borderedProminent)
        }
        .padding(8)
      }

      Toggle(
        "Use a temporary Command-C fallback when an app does not expose selected text",
        isOn: Binding(
          get: { model.selectionFallbackEnabled },
          set: {
            model.selectionFallbackEnabled = $0
            model.onSelectionFallbackChanged?($0)
          }
        )
      )
      Text("The fallback pauses clipboard capture and restores the previous pasteboard unless something newer replaces it.")
        .font(.caption)
        .foregroundStyle(.secondary)

      HStack {
        Text("Custom Layouts")
          .font(.title2.bold())
        Spacer()
        Button("New Layout") { model.onWindowLayoutCreated?() }
      }

      List(model.windowLayouts) { layout in
        HStack {
          Image(systemName: layout.isMultiWindow ? "rectangle.3.group" : "rectangle.inset.filled")
            .foregroundStyle(.secondary)
          VStack(alignment: .leading) {
            Text(layout.name)
            Text(layout.isMultiWindow ? "\(layout.slots.count) application regions" : "Single-window region")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          Spacer()
          Button("Edit") { model.onWindowLayoutEditRequested?(layout.id) }
          Button("Duplicate") { model.onWindowLayoutDuplicated?(layout.id) }
          Button {
            model.onWindowLayoutDeleted?(layout.id)
          } label: {
            Image(systemName: "trash")
          }
        }
        .padding(.vertical, 4)
      }

      Text("Every saved layout becomes a searchable command and can use Hank's existing aliases and global hotkeys.")
        .font(.caption)
        .foregroundStyle(.secondary)
    }
    .padding(8)
  }

  private func pathRow(title: String, path: String) -> some View {
    LabeledContent(title) {
      Button("Reveal") {
        NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
      }
      .help(path)
    }
  }

  private func formatted(_ milliseconds: Double?) -> String {
    guard let milliseconds else { return "Not measured" }
    return String(format: "%.1f ms", milliseconds)
  }
}

public struct WindowLayoutEditorView: View {
  @State private var layout: WindowLayout
  let displayIdentifiers: [String]
  let onSave: (WindowLayout) -> Void
  let onCancel: () -> Void

  public init(
    layout: WindowLayout,
    displayIdentifiers: [String],
    onSave: @escaping (WindowLayout) -> Void,
    onCancel: @escaping () -> Void
  ) {
    _layout = State(initialValue: layout)
    self.displayIdentifiers = displayIdentifiers
    self.onSave = onSave
    self.onCancel = onCancel
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("Window Layout")
          .font(.title2.bold())
        Spacer()
        TextField("Layout name", text: $layout.name)
          .textFieldStyle(.roundedBorder)
          .frame(width: 260)
        Toggle("Multiple apps", isOn: $layout.isMultiWindow)
      }

      GeometryReader { geometry in
        ZStack {
          RoundedRectangle(cornerRadius: 12)
            .fill(Color(nsColor: .windowBackgroundColor).opacity(0.6))
          RoundedRectangle(cornerRadius: 12)
            .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
          ForEach($layout.slots) { $slot in
            LayoutRegionPreview(slot: $slot, canvasSize: geometry.size)
          }
        }
      }
      .frame(height: 220)

      ScrollView {
        VStack(spacing: 10) {
          ForEach($layout.slots) { $slot in
            HStack(spacing: 8) {
              if layout.isMultiWindow {
                TextField("Bundle identifier", text: optionalBinding($slot.bundleIdentifier))
                  .frame(minWidth: 150)
                TextField("Window title glob", text: optionalBinding($slot.titlePattern))
                  .frame(minWidth: 120)
              }
              metricField("x", value: $slot.frame.x)
              metricField("y", value: $slot.frame.y)
              metricField("w", value: $slot.frame.width)
              metricField("h", value: $slot.frame.height)
              Picker("Display", selection: optionalBinding($slot.displayIdentifier)) {
                Text("Target").tag("")
                ForEach(displayIdentifiers, id: \.self) { identifier in
                  Text(identifier).tag(identifier)
                }
              }
              .labelsHidden()
              .frame(width: 130)
              Button {
                layout.slots.removeAll { $0.id == slot.id }
              } label: {
                Image(systemName: "minus.circle")
              }
              .disabled(layout.slots.count == 1)
            }
          }
        }
      }

      HStack {
        Button("Add Region") {
          layout.slots.append(
            WindowLayoutSlot(
              frame: NormalizedWindowFrame(x: 0.1, y: 0.1, width: 0.4, height: 0.8),
              sortOrder: layout.slots.count
            ))
        }
        Spacer()
        Button("Cancel", action: onCancel)
        Button("Save") {
          layout.updatedAt = Date()
          onSave(layout)
        }
        .buttonStyle(.borderedProminent)
        .disabled(
          layout.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || layout.slots.isEmpty
            || !layout.slots.allSatisfy(\.frame.isValid)
            || (layout.isMultiWindow
              && layout.slots.contains {
                ($0.bundleIdentifier ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              })
        )
      }
    }
    .padding(20)
    .frame(minWidth: 720, idealWidth: 860, minHeight: 500, idealHeight: 590)
  }

  private func metricField(_ label: String, value: Binding<Double>) -> some View {
    HStack(spacing: 3) {
      Text(label).font(.caption).foregroundStyle(.secondary)
      TextField(label, value: value, format: .number.precision(.fractionLength(2)))
        .textFieldStyle(.roundedBorder)
        .frame(width: 54)
    }
  }

  private func optionalBinding(_ value: Binding<String?>) -> Binding<String> {
    Binding(
      get: { value.wrappedValue ?? "" },
      set: { value.wrappedValue = $0.isEmpty ? nil : $0 }
    )
  }
}

private struct LayoutRegionPreview: View {
  @Binding var slot: WindowLayoutSlot
  let canvasSize: CGSize
  @State private var dragStart: NormalizedWindowFrame?
  @State private var resizeStart: NormalizedWindowFrame?

  var body: some View {
    let rect = CGRect(
      x: slot.frame.x * canvasSize.width,
      y: (1 - slot.frame.y - slot.frame.height) * canvasSize.height,
      width: slot.frame.width * canvasSize.width,
      height: slot.frame.height * canvasSize.height
    )
    ZStack(alignment: .bottomTrailing) {
      RoundedRectangle(cornerRadius: 7)
        .fill(Color.orange.opacity(0.28))
      RoundedRectangle(cornerRadius: 7)
        .stroke(Color.orange, lineWidth: 2)
      Text(slot.bundleIdentifier?.split(separator: ".").last.map(String.init) ?? "Window")
        .font(.caption.bold())
        .lineLimit(1)
      Circle()
        .fill(Color.orange)
        .frame(width: 13, height: 13)
        .padding(3)
        .gesture(resizeGesture)
    }
    .frame(width: max(16, rect.width), height: max(16, rect.height))
    .position(x: rect.midX, y: rect.midY)
    .gesture(moveGesture)
  }

  private var moveGesture: some Gesture {
    DragGesture()
      .onChanged { value in
        if dragStart == nil { dragStart = slot.frame }
        guard let start = dragStart else { return }
        slot.frame.x = min(max(0, start.x + value.translation.width / canvasSize.width), 1 - slot.frame.width)
        slot.frame.y = min(max(0, start.y - value.translation.height / canvasSize.height), 1 - slot.frame.height)
      }
      .onEnded { _ in dragStart = nil }
  }

  private var resizeGesture: some Gesture {
    DragGesture()
      .onChanged { value in
        if resizeStart == nil { resizeStart = slot.frame }
        guard let start = resizeStart else { return }
        slot.frame.width = min(max(0.05, start.width + value.translation.width / canvasSize.width), 1 - slot.frame.x)
        slot.frame.height = min(max(0.05, start.height - value.translation.height / canvasSize.height), 1 - slot.frame.y)
      }
      .onEnded { _ in resizeStart = nil }
  }
}

private struct OptionalHotKeyRecorderRepresentable: NSViewRepresentable {
  let hotKey: HotKey?
  let onChange: (HotKey) -> Void
  let onRejected: (String) -> Void

  func makeNSView(context: Context) -> HotKeyRecorderView {
    let recorder = HotKeyRecorderView(hotKey: hotKey ?? .optionSpace)
    recorder.isUnassigned = hotKey == nil
    recorder.onChange = onChange
    recorder.onRejected = onRejected
    return recorder
  }

  func updateNSView(_ nsView: HotKeyRecorderView, context: Context) {
    if let hotKey, nsView.hotKey != hotKey {
      nsView.hotKey = hotKey
    }
    nsView.isUnassigned = hotKey == nil
    nsView.onChange = onChange
    nsView.onRejected = onRejected
  }
}

private struct HotKeyRecorderRepresentable: NSViewRepresentable {
  let hotKey: HotKey
  let onChange: (HotKey) -> Void
  let onRejected: (String) -> Void

  func makeNSView(context: Context) -> HotKeyRecorderView {
    let recorder = HotKeyRecorderView(hotKey: hotKey)
    recorder.onChange = onChange
    recorder.onRejected = onRejected
    return recorder
  }

  func updateNSView(_ nsView: HotKeyRecorderView, context: Context) {
    if nsView.hotKey != hotKey {
      nsView.hotKey = hotKey
    }
    nsView.onChange = onChange
    nsView.onRejected = onRejected
  }
}
