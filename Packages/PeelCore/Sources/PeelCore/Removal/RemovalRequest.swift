public import Foundation

/// What a confirmation asks about: the selection as it was when the question appeared, and the sizes the scan
/// measured for it. The move takes exactly that, and History records those sizes.
public struct RemovalRequest: Sendable, Equatable {
    public let urls: Set<URL>
    /// The size of each item the scan measured. An item missing here was not measured.
    public let sizes: [URL: Int64]
    public let sharingStorage: Set<URL>
    /// What else the removal does for the apps that go, unless the person deselected it in the question.
    public var resetsPrivacy = true
    public var removesFromTheDock = true

    public init(urls: Set<URL>, sizes: [URL: Int64], sharingStorage: Set<URL> = []) {
        self.urls = urls
        self.sizes = sizes
        self.sharingStorage = sharingStorage.intersection(urls)
    }

    public var total: SizeTotal {
        SizeTotal(movingItemsAt: Dictionary(uniqueKeysWithValues: urls.map { ($0, sizes[$0]) }))
    }
}
