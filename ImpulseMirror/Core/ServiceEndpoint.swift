import Foundation

/// Optional service configuration. A source checkout has no upstream backend.
/// Invalid or incomplete values disable the service instead of falling back.
enum ServiceEndpoint {
    static func url(_ raw: String?, allowLoopbackHTTP: Bool = false) -> URL? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let parts = URLComponents(string: raw),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/" else { return nil }
        let loopback = ["localhost", "127.0.0.1", "[::1]"].contains(host)
        guard parts.scheme == "https"
                || (allowLoopbackHTTP && parts.scheme == "http" && loopback) else { return nil }
        return parts.url
    }

    static func configured(_ key: String) -> URL? {
        #if DEBUG
        url(Bundle.main.object(forInfoDictionaryKey: key) as? String, allowLoopbackHTTP: true)
        #else
        url(Bundle.main.object(forInfoDictionaryKey: key) as? String)
        #endif
    }
}
