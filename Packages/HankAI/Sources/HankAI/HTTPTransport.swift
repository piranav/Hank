import Foundation

public struct AIHTTPResponse: Sendable {
  public let statusCode: Int
  public let headers: [String: String]
  public let data: Data

  public init(statusCode: Int, headers: [String: String] = [:], data: Data) {
    self.statusCode = statusCode
    self.headers = headers
    self.data = data
  }
}

public enum AIHTTPStreamElement: Sendable {
  case response(statusCode: Int, headers: [String: String])
  case line(String)
}

public protocol AIHTTPTransport: Sendable {
  func data(for request: URLRequest) async throws -> AIHTTPResponse
  func lineStream(
    for request: URLRequest
  ) async -> AsyncThrowingStream<AIHTTPStreamElement, any Error>
}

/// `URLSession.AsyncBytes.lines` omits empty lines, but an empty line is the
/// record boundary in server-sent events. This decoder keeps those boundaries
/// intact while accepting both LF and CRLF HTTP bodies.
struct PreservingHTTPLineDecoder: Sendable {
  private var buffer = Data()

  mutating func consume(_ byte: UInt8) -> String? {
    guard byte == 0x0A else {
      buffer.append(byte)
      return nil
    }
    return drain()
  }

  mutating func finish() -> String? {
    guard !buffer.isEmpty else { return nil }
    return drain()
  }

  private mutating func drain() -> String {
    if buffer.last == 0x0D { buffer.removeLast() }
    let line = String(decoding: buffer, as: UTF8.self)
    buffer.removeAll(keepingCapacity: true)
    return line
  }
}

private final class SafeRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
  func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    guard let original = task.originalRequest?.url, let destination = request.url,
      AIEndpointPolicy.isSameOrigin(original, destination)
    else {
      completionHandler(nil)
      return
    }
    completionHandler(request)
  }
}

public actor URLSessionAITransport: AIHTTPTransport {
  private let session: URLSession

  public init(proxy: AIProxyConfiguration? = nil, proxyPassword: String? = nil) {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.urlCache = nil
    configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
    configuration.httpCookieStorage = nil
    configuration.httpShouldSetCookies = false
    configuration.waitsForConnectivity = false
    if let proxy, proxy.isEnabled, !proxy.host.isEmpty, proxy.port > 0 {
      var values: [AnyHashable: Any] = [:]
      switch proxy.kind {
      case .http:
        values["HTTPEnable"] = 1
        values["HTTPProxy"] = proxy.host
        values["HTTPPort"] = proxy.port
        if let username = proxy.username { values["HTTPUser"] = username }
        if let proxyPassword { values["HTTPPassword"] = proxyPassword }
      case .https:
        values["HTTPSEnable"] = 1
        values["HTTPSProxy"] = proxy.host
        values["HTTPSPort"] = proxy.port
        if let username = proxy.username { values["HTTPSUser"] = username }
        if let proxyPassword { values["HTTPSPassword"] = proxyPassword }
      case .socks5:
        values["SOCKSEnable"] = 1
        values["SOCKSProxy"] = proxy.host
        values["SOCKSPort"] = proxy.port
        if let username = proxy.username { values["SOCKSUser"] = username }
        if let proxyPassword { values["SOCKSPassword"] = proxyPassword }
      }
      configuration.connectionProxyDictionary = values
    }
    session = URLSession(
      configuration: configuration,
      delegate: SafeRedirectDelegate(),
      delegateQueue: nil
    )
  }

  public func data(for request: URLRequest) async throws -> AIHTTPResponse {
    do {
      let (data, response) = try await session.data(for: request)
      guard let response = response as? HTTPURLResponse else {
        throw AIProviderError.invalidResponse("The provider did not return an HTTP response.")
      }
      return AIHTTPResponse(
        statusCode: response.statusCode,
        headers: Self.headers(response),
        data: data
      )
    } catch let error as AIProviderError {
      throw error
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      throw AIProviderError.transport(error.localizedDescription)
    }
  }

  public func lineStream(
    for request: URLRequest
  ) -> AsyncThrowingStream<AIHTTPStreamElement, any Error> {
    let session = session
    return AsyncThrowingStream { continuation in
      let task = Task {
        do {
          let (bytes, response) = try await session.bytes(for: request)
          guard let response = response as? HTTPURLResponse else {
            throw AIProviderError.invalidResponse("The provider did not return an HTTP response.")
          }
          continuation.yield(
            .response(statusCode: response.statusCode, headers: Self.headers(response)))
          var lineDecoder = PreservingHTTPLineDecoder()
          for try await byte in bytes {
            try Task.checkCancellation()
            if let line = lineDecoder.consume(byte) {
              continuation.yield(.line(line))
            }
          }
          if let line = lineDecoder.finish() {
            continuation.yield(.line(line))
          }
          continuation.finish()
        } catch is CancellationError {
          continuation.finish(throwing: CancellationError())
        } catch let error as AIProviderError {
          continuation.finish(throwing: error)
        } catch {
          continuation.finish(throwing: AIProviderError.transport(error.localizedDescription))
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  private nonisolated static func headers(_ response: HTTPURLResponse) -> [String: String] {
    Dictionary(uniqueKeysWithValues: response.allHeaderFields.compactMap { key, value in
      guard let key = key as? String else { return nil }
      return (key.lowercased(), String(describing: value))
    })
  }
}

public enum AIHTTPStatusMapper {
  public static func validate(
    _ statusCode: Int,
    headers: [String: String],
    modelID: AIModelID? = nil
  ) throws {
    switch statusCode {
    case 200..<300: return
    case 401, 403: throw AIProviderError.unauthorized
    case 404:
      throw modelID.map { AIProviderError.modelUnavailable($0.rawValue) }
        ?? AIProviderError.invalidResponse("The provider endpoint was not found.")
    case 413: throw AIProviderError.contextWindowExceeded
    case 429:
      throw AIProviderError.rateLimited(
        retryAfterSeconds: headers["retry-after"].flatMap(Int.init))
    case 529: throw AIProviderError.overloaded
    default:
      throw AIProviderError.invalidResponse("The provider returned HTTP \(statusCode).")
    }
  }
}
