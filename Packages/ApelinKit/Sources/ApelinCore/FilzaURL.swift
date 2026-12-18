import Foundation

public enum FilzaURL {
    public static func viewURL(for path: String) -> URL? {
        guard path.hasPrefix("/"), !path.utf8.contains(0) else { return nil }
        var components = URLComponents()
        components.scheme = "filza"
        components.host = "view"
        components.path = path
        return components.url
    }
}
