import Foundation

public struct PasteboardSnapshot: Equatable, Sendable {
    public var types: [String]
    public var string: String?
    public var rtfData: Data?
    public var htmlData: Data?
    public var imageData: Data?
    public var urlTitle: String?
    public var sourceBundleID: String?

    public init(
        types: [String],
        string: String? = nil,
        rtfData: Data? = nil,
        htmlData: Data? = nil,
        imageData: Data? = nil,
        urlTitle: String? = nil,
        sourceBundleID: String? = nil
    ) {
        self.types = types
        self.string = string
        self.rtfData = rtfData
        self.htmlData = htmlData
        self.imageData = imageData
        self.urlTitle = urlTitle
        self.sourceBundleID = sourceBundleID
    }
}
