import Foundation

public enum AIEndpointPolicy {
  public static func validate(_ configuration: AIProviderConfiguration) throws -> URL {
    let url = configuration.baseURL
    guard url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else {
      throw AIProviderError.invalidConfiguration(
        "Provider URLs cannot contain credentials, query parameters, or fragments."
      )
    }
    if configuration.kind == .appleOnDevice {
      guard url.scheme == "hank-local" else {
        throw AIProviderError.invalidConfiguration("The Apple provider must remain local.")
      }
      return url
    }
    guard let scheme = url.scheme?.lowercased(), let host = url.host, !host.isEmpty else {
      throw AIProviderError.invalidConfiguration("Enter a complete provider URL.")
    }
    if scheme == "https" { return normalized(url) }
    if scheme == "http", configuration.allowsInsecureHTTP {
      guard isLocalNetworkHost(host) else {
        throw AIProviderError.invalidConfiguration(
          "Unencrypted HTTP is limited to localhost and private-network AI servers.")
      }
      return normalized(url)
    }
    throw AIProviderError.invalidConfiguration(
      "Provider URLs must use HTTPS. Explicitly approve insecure HTTP only for a trusted local endpoint."
    )
  }

  public static func appending(_ path: String, to baseURL: URL) -> URL {
    var url = baseURL
    for component in path.split(separator: "/") {
      url.append(path: String(component))
    }
    return url
  }

  public static func isSameOrigin(_ first: URL, _ second: URL) -> Bool {
    first.scheme?.lowercased() == second.scheme?.lowercased()
      && first.host?.lowercased() == second.host?.lowercased()
      && effectivePort(first) == effectivePort(second)
  }

  private static func normalized(_ url: URL) -> URL {
    guard url.path != "/" else {
      var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
      components?.path = ""
      return components?.url ?? url
    }
    return url
  }

  private static func isLocalNetworkHost(_ host: String) -> Bool {
    let host = host.lowercased()
    if host == "localhost" || host == "::1" || host.hasSuffix(".local") { return true }
    if host.hasPrefix("127.") || host.hasPrefix("10.") || host.hasPrefix("192.168.") {
      return true
    }
    let parts = host.split(separator: ".").compactMap { Int($0) }
    return parts.count == 4 && parts[0] == 172 && (16...31).contains(parts[1])
  }

  private static func effectivePort(_ url: URL) -> Int? {
    if let port = url.port { return port }
    switch url.scheme?.lowercased() {
    case "https": return 443
    case "http": return 80
    default: return nil
    }
  }
}
