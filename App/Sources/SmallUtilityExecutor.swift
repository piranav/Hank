@preconcurrency import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreServices
import HankBuiltins
import HankKernel
import HankSecrets
import HankStore
import UserNotifications
import Vision

@MainActor
final class SmallUtilityExecutor: CommandExecutor {
  private let repository: GRDBUsageRepository
  private let credentials: any CredentialVault
  private let cacheDirectory: URL
  private let timerController: UtilityTimerController
  private var scratchpadController: ScratchpadWindowController?
  private var typingController: TypingPracticeWindowController?
  private var translationController: TranslationWindowController?

  init(
    repository: GRDBUsageRepository,
    credentials: any CredentialVault,
    cacheDirectory: URL,
    activityChanged: @escaping @MainActor (String?) -> Void
  ) {
    self.repository = repository
    self.credentials = credentials
    self.cacheDirectory = cacheDirectory
    timerController = UtilityTimerController(
      repository: repository,
      activityChanged: activityChanged
    )
    Task { await timerController.restore() }
  }

  func execute(
    action: CommandActionDescriptor,
    for command: CommandDescriptor
  ) async throws -> CommandExecutionResult {
    guard action.id == SmallUtilityActionID.run,
      case .utility(let metadata) = command.kind,
      metadata.identifier.hasPrefix("small."),
      let kind = SmallUtilityKind(rawValue: String(metadata.identifier.dropFirst(6)))
    else { throw CommandExecutionError.unsupportedAction(action.id) }

    switch kind {
    case .scratchpad:
      if scratchpadController == nil {
        scratchpadController = ScratchpadWindowController(repository: repository)
      }
      scratchpadController?.show()
    case .timer:
      try await timerController.createTimer()
    case .alarm:
      try await timerController.createAlarm()
    case .weather:
      try await showWeather()
    case .giphy, .tenor:
      try await searchGIF(provider: kind)
    case .password:
      let length = promptInteger(title: "Generate Password", label: "Length", defaultValue: 24)
      guard let length else { return .keepOpen }
      showResult(
        title: "Secure Password",
        message: "Generated locally with macOS secure random bytes.",
        value: try SmallUtilityTransforms.password(length: length))
    case .uuid:
      showResult(title: "UUID", message: "Generated locally.", value: UUID().uuidString.lowercased())
    case .lorem:
      let count = promptInteger(title: "Lorem Ipsum", label: "Paragraphs", defaultValue: 1)
      guard let count else { return .keepOpen }
      showResult(
        title: "Lorem Ipsum", message: "Generated locally.",
        value: SmallUtilityTransforms.lorem(paragraphs: count))
    case .sha256, .sha512, .md5:
      guard let input = promptText(
        title: command.title,
        message: kind == .md5
          ? "MD5 is broken for security use. Generate it only for legacy compatibility."
          : "The input never leaves your Mac."
      ) else { return .keepOpen }
      showResult(
        title: command.title, message: kind == .md5 ? "Legacy digest — not secure." : "Digest",
        value: SmallUtilityTransforms.hash(input, kind: kind))
    case .base64Encode, .base64Decode, .jwtDecode, .urlEncode, .urlDecode,
      .jsonFormat, .jsonMinify, .sqlFormat:
      try runTextTransform(kind: kind, title: command.title)
    case .qrGenerate:
      try generateQR()
    case .qrRead:
      try await readQRFromClipboard()
    case .dictionary:
      try defineWord()
    case .translation:
      if translationController == nil { translationController = TranslationWindowController() }
      translationController?.show()
    case .typingPractice:
      if typingController == nil {
        typingController = TypingPracticeWindowController(repository: repository)
      }
      typingController?.show()
    case .confetti:
      ConfettiOverlay.show()
    case .systemOverview:
      return .textualOutput(
        CommandTextualOutput(
          title: "System Overview", text: SmallUtilityTransforms.systemOverview()))
    }
    return .dismiss
  }

  private func runTextTransform(kind: SmallUtilityKind, title: String) throws {
    guard let input = promptText(
      title: title,
      message: kind == .jwtDecode
        ? "Hank decodes the header and payload only. It does not verify the signature."
        : "Processed locally on this Mac."
    ) else { return }
    let output: String
    switch kind {
    case .base64Encode: output = SmallUtilityTransforms.base64Encode(input)
    case .base64Decode: output = try SmallUtilityTransforms.base64Decode(input)
    case .jwtDecode: output = try SmallUtilityTransforms.jwtDecode(input)
    case .urlEncode: output = SmallUtilityTransforms.urlEncode(input)
    case .urlDecode: output = try SmallUtilityTransforms.urlDecode(input)
    case .jsonFormat: output = try SmallUtilityTransforms.json(input, pretty: true)
    case .jsonMinify: output = try SmallUtilityTransforms.json(input, pretty: false)
    case .sqlFormat: output = SmallUtilityTransforms.sql(input)
    default: return
    }
    showResult(title: title, message: "Result", value: output)
  }

  private func generateQR() throws {
    guard let value = promptText(title: "Generate QR Code", message: "Enter text or a URL.")
    else { return }
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(value.utf8)
    filter.correctionLevel = "M"
    guard let image = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
    else { throw CommandExecutionError.actionFailed("The QR code could not be generated.") }
    let representation = NSCIImageRep(ciImage: image)
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil,
      pixelsWide: representation.pixelsWide,
      pixelsHigh: representation.pixelsHigh,
      bitsPerSample: 8,
      samplesPerPixel: 4,
      hasAlpha: true,
      isPlanar: false,
      colorSpaceName: .deviceRGB,
      bitmapFormat: [],
      bytesPerRow: 0,
      bitsPerPixel: 0
    )
    guard let bitmap else {
      throw CommandExecutionError.actionFailed("The QR PNG could not be created.")
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: bitmap.pixelsWide, height: bitmap.pixelsHigh).fill()
    representation.draw(in: NSRect(x: 0, y: 0, width: bitmap.pixelsWide, height: bitmap.pixelsHigh))
    NSGraphicsContext.restoreGraphicsState()
    guard let data = bitmap.representation(using: .png, properties: [:]) else {
      throw CommandExecutionError.actionFailed("The QR PNG could not be encoded.")
    }
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "Hank-QR.png"
    panel.allowedContentTypes = [.png]
    guard panel.runModal() == .OK, let url = panel.url else { return }
    try data.write(to: url, options: .atomic)
  }

  private func readQRFromClipboard() async throws {
    guard let image = NSImage(pasteboard: NSPasteboard.general),
      let data = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: data),
      let cgImage = bitmap.cgImage
    else {
      throw CommandExecutionError.actionFailed("Copy an image containing a QR code first.")
    }
    let payloads: [String] = try await Task.detached {
      let request = VNDetectBarcodesRequest()
      request.symbologies = [.qr]
      let handler = VNImageRequestHandler(cgImage: cgImage)
      try handler.perform([request])
      return (request.results ?? []).compactMap(\.payloadStringValue)
    }.value
    guard !payloads.isEmpty else {
      throw CommandExecutionError.actionFailed("No readable QR code was found in the clipboard image.")
    }
    showResult(title: "QR Code", message: "Recognized locally with Vision.", value: payloads.joined(separator: "\n"))
  }

  private func defineWord() throws {
    guard let word = promptText(title: "Define a Word", message: "Uses the macOS system dictionary."),
      !word.isEmpty
    else { return }
    let range = CFRange(location: 0, length: word.utf16.count)
    guard let definition = DCSCopyTextDefinition(nil, word as CFString, range)?.takeRetainedValue()
    else { throw CommandExecutionError.actionFailed("No system dictionary definition was found for “\(word)”.") }
    showResult(title: word, message: "macOS Dictionary", value: definition as String)
  }

  private func showWeather() async throws {
    guard let location = promptText(
      title: "Check Weather", message: "Hank contacts Open-Meteo only for this search.")
    else { return }
    let summary = try await WeatherLookup.fetch(location: location, cacheDirectory: cacheDirectory)
    showResult(title: summary.location, message: "Open-Meteo · cached locally", value: summary.text)
  }

  private func searchGIF(provider: SmallUtilityKind) async throws {
    let secretID: SecretID = provider == .giphy ? "utility.giphy.api-key" : "utility.tenor.api-key"
    var key = try await credentials.value(for: secretID)
    if key == nil {
      guard let entered = promptText(
        title: "Save \(provider == .giphy ? "Giphy" : "Tenor") API Key",
        message: "Stored device-locally in Keychain. Hank bundles no API credentials."
      ), !entered.isEmpty else { return }
      try await credentials.set(entered, for: secretID)
      key = entered
    }
    guard let query = promptText(
      title: "Search \(provider == .giphy ? "Giphy" : "Tenor")",
      message: "This explicit search contacts the selected GIF provider."
    ), let key else { return }
    let url = try await GIFLookup.firstResult(provider: provider, query: query, apiKey: key)
    let alert = NSAlert()
    alert.messageText = "GIF Found"
    alert.informativeText = url.absoluteString
    alert.addButton(withTitle: "Open")
    alert.addButton(withTitle: "Copy URL")
    alert.addButton(withTitle: "Cancel")
    switch alert.runModal() {
    case .alertFirstButtonReturn: NSWorkspace.shared.open(url)
    case .alertSecondButtonReturn:
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(url.absoluteString, forType: .string)
    default: break
    }
  }

  private func promptText(title: String, message: String) -> String? {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = message
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 500, height: 115))
    let textView = NSTextView(frame: scroll.bounds)
    textView.isRichText = false
    textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
    scroll.documentView = textView
    scroll.hasVerticalScroller = true
    alert.accessoryView = scroll
    alert.addButton(withTitle: "Continue")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = textView
    guard alert.runModal() == .alertFirstButtonReturn else { return nil }
    return textView.string
  }

  private func promptInteger(
    title: String,
    label: String,
    defaultValue: Int
  ) -> Int? {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = label
    let input = NSTextField(string: String(defaultValue))
    input.frame = NSRect(x: 0, y: 0, width: 180, height: 24)
    alert.accessoryView = input
    alert.addButton(withTitle: "Continue")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return nil }
    return Int(input.stringValue)
  }

  private func showResult(title: String, message: String, value: String) {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = message
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 520, height: 190))
    let output = NSTextView(frame: scroll.bounds)
    output.string = value
    output.isEditable = false
    output.isSelectable = true
    output.font = .monospacedSystemFont(ofSize: 12.5, weight: .regular)
    scroll.documentView = output
    scroll.hasVerticalScroller = true
    alert.accessoryView = scroll
    alert.addButton(withTitle: "Copy")
    alert.addButton(withTitle: "Done")
    if alert.runModal() == .alertFirstButtonReturn {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(value, forType: .string)
    }
  }
}

private struct WeatherSummary {
  let location: String
  let text: String
}

private enum WeatherLookup {
  private struct Geocoding: Decodable {
    struct Place: Decodable { let name: String; let country: String?; let latitude: Double; let longitude: Double }
    let results: [Place]?
  }
  private struct Forecast: Decodable {
    struct Current: Decodable {
      let temperature_2m: Double
      let apparent_temperature: Double
      let relative_humidity_2m: Double
      let wind_speed_10m: Double
      let weather_code: Int
    }
    let current: Current
  }

  static func fetch(location: String, cacheDirectory: URL) async throws -> WeatherSummary {
    var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
    components.queryItems = [
      URLQueryItem(name: "name", value: location), URLQueryItem(name: "count", value: "1"),
      URLQueryItem(name: "language", value: "en"), URLQueryItem(name: "format", value: "json"),
    ]
    let (geoData, _) = try await URLSession.shared.data(from: components.url!)
    guard let place = try JSONDecoder().decode(Geocoding.self, from: geoData).results?.first else {
      throw CommandExecutionError.actionFailed("Open-Meteo could not find that location.")
    }
    var forecast = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
    forecast.queryItems = [
      URLQueryItem(name: "latitude", value: String(place.latitude)),
      URLQueryItem(name: "longitude", value: String(place.longitude)),
      URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code"),
      URLQueryItem(name: "temperature_unit", value: Locale.current.measurementSystem == .us ? "fahrenheit" : "celsius"),
      URLQueryItem(name: "wind_speed_unit", value: Locale.current.measurementSystem == .us ? "mph" : "kmh"),
    ]
    let (data, _) = try await URLSession.shared.data(from: forecast.url!)
    let current = try JSONDecoder().decode(Forecast.self, from: data).current
    try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    try? data.write(to: cacheDirectory.appending(path: "weather-latest.json"), options: .atomic)
    let degree = Locale.current.measurementSystem == .us ? "°F" : "°C"
    let wind = Locale.current.measurementSystem == .us ? "mph" : "km/h"
    return WeatherSummary(
      location: [place.name, place.country].compactMap { $0 }.joined(separator: ", "),
      text: "Temperature: \(current.temperature_2m.formatted())\(degree)\nFeels like: \(current.apparent_temperature.formatted())\(degree)\nHumidity: \(current.relative_humidity_2m.formatted())%\nWind: \(current.wind_speed_10m.formatted()) \(wind)\nWeather code: \(current.weather_code)"
    )
  }
}

private enum GIFLookup {
  private struct GiphyResponse: Decodable {
    struct GIF: Decodable { struct Images: Decodable { struct Original: Decodable { let url: URL }; let original: Original }; let images: Images }
    let data: [GIF]
  }
  private struct TenorResponse: Decodable {
    struct GIF: Decodable { struct Media: Decodable { let url: URL }; let media_formats: [String: Media] }
    let results: [GIF]
  }

  static func firstResult(provider: SmallUtilityKind, query: String, apiKey: String) async throws -> URL {
    var components: URLComponents
    if provider == .giphy {
      components = URLComponents(string: "https://api.giphy.com/v1/gifs/search")!
      components.queryItems = [URLQueryItem(name: "api_key", value: apiKey), URLQueryItem(name: "q", value: query), URLQueryItem(name: "limit", value: "1")]
    } else {
      components = URLComponents(string: "https://tenor.googleapis.com/v2/search")!
      components.queryItems = [URLQueryItem(name: "key", value: apiKey), URLQueryItem(name: "q", value: query), URLQueryItem(name: "limit", value: "1")]
    }
    let (data, _) = try await URLSession.shared.data(from: components.url!)
    if provider == .giphy,
      let url = try JSONDecoder().decode(GiphyResponse.self, from: data).data.first?.images.original.url
    { return url }
    if provider == .tenor,
      let result = try JSONDecoder().decode(TenorResponse.self, from: data).results.first,
      let url = result.media_formats["gif"]?.url ?? result.media_formats.values.first?.url
    { return url }
    throw CommandExecutionError.actionFailed("No GIF result was returned.")
  }
}
