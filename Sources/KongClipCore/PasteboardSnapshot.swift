import Foundation

public struct PasteboardSnapshot: Equatable, Sendable {
    public var types: [String]
    public var string: String?
    public var rtfData: Data?
    public var htmlData: Data?
    public var imageData: Data?
    public var imageTitle: String?
    public var urlTitle: String?
    public var filePaths: [String]?
    public var sourceBundleID: String?

    public init(
        types: [String],
        string: String? = nil,
        rtfData: Data? = nil,
        htmlData: Data? = nil,
        imageData: Data? = nil,
        imageTitle: String? = nil,
        urlTitle: String? = nil,
        filePaths: [String]? = nil,
        sourceBundleID: String? = nil
    ) {
        self.types = types
        self.string = string
        self.rtfData = rtfData
        self.htmlData = htmlData
        self.imageData = imageData
        self.imageTitle = imageTitle
        self.urlTitle = urlTitle
        self.filePaths = filePaths
        self.sourceBundleID = sourceBundleID
    }
}
