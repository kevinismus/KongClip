import Foundation

public enum ClipKind: Codable, Equatable, Sendable {
    case text(plain: String, rtfData: Data?, htmlData: Data?)
    case url(urlString: String, title: String?)
    case code(snippet: String)
    case image(filename: String, width: Int, height: Int, byteCount: Int, format: String)
    case files(paths: [String])
}
