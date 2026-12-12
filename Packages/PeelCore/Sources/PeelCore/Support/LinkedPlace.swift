public import Foundation

/// A place a scan leaves out because Peel reaches it through a link, which Peel does not look through, with that link
/// and where it leads, so the person can find what was not searched.
public struct LinkedPlace: Sendable, Hashable {
    /// The place left out, as the scan names it.
    public let url: URL
    /// The place as the disk writes its names.
    public let spelled: URL
    /// The link on the way: the place itself, or the first folder of the home above it that is a link. It is named
    /// without a slash at its end, so Finder shows the link itself rather than where it leads.
    public let link: URL
    /// Where the link leads as `readlink` says it, which opens nothing, so a disk not connected is named too; put on
    /// the folder of the link when relative, and nil when the link cannot be read.
    public let target: URL?

    public init(_ url: URL, home: URL) {
        let link = url.isSymbolicLink ? url : TrashService.firstLinkOnTheWay(url, below: home) ?? url
        self.url = url
        spelled = PathPattern.spelledOnDisk(url)
        self.link = URL(
            filePath: PathPattern.comparablePath(of: PathPattern.spelledOnDisk(link)), directoryHint: .notDirectory
        )
        target = (try? FileManager.default.destinationOfSymbolicLink(atPath: PathPattern.comparablePath(of: link)))
            .map { said in
                said.hasPrefix("/")
                    ? URL(filePath: said, directoryHint: .notDirectory)
                    : link.deletingLastPathComponent().appending(path: said, directoryHint: .notDirectory).standardized
            }
    }

    /// True when the place is the link itself, rather than a place inside a folder that is one.
    public var isTheLink: Bool {
        PathPattern.comparablePath(of: link) == PathPattern.comparablePath(of: spelled)
    }
}
