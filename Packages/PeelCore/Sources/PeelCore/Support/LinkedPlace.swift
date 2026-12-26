public import Foundation
internal import PeelPrivileged

/// A place a scan leaves out because Peel reaches it through a link, which Peel does not look through, with that link
/// and where it leads, so the person can find what was not searched, or because the disk mounted there does not answer.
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
    /// True when `link` is no link, but where a disk that does not answer is mounted.
    public let isOnASilentDisk: Bool

    /// Nothing past the link is asked about: its disk may never answer.
    public init(_ url: URL, home: URL) {
        let link = TrashService.firstLinkOnTheWay(url, below: home) ?? url
        isOnASilentDisk = link.isOnASilentDisk
        let spelledLink = isOnASilentDisk ? link : PathPattern.spelledOnDisk(link)
        let names = [url, link].map { PathComponents.of($0.path(percentEncoded: false)) }
        self.url = url
        spelled = names[0].dropFirst(names[1].count).reduce(spelledLink) { $0.appending(path: $1) }
        self.link = URL(filePath: PathPattern.comparablePath(of: spelledLink), directoryHint: .notDirectory)
        target = (try? FileManager.default.destinationOfSymbolicLink(atPath: PathPattern.comparablePath(of: link)))
            .map { said in
                said.hasPrefix("/")
                    ? URL(filePath: said, directoryHint: .notDirectory)
                    : link.deletingLastPathComponent().appending(path: said, directoryHint: .notDirectory).standardized
            }
    }

    /// The places among `urls` kept behind a link in `home`: each one there, or on a disk that does not answer.
    static func places(among urls: [URL], home: URL) async -> [URL] {
        var linked: [URL] = []
        for place in urls where place.isBehindALink(in: home) {
            // With no link on the way it is one itself, so it is there wherever it leads.
            if let link = TrashService.firstLinkOnTheWay(place, below: home),
               await SlowRead.answer(about: PathPattern.comparablePath(of: link), { place.isThere }) == false {
                continue
            }
            linked.append(place)
        }
        return linked
    }

    /// True when the place is the link itself, rather than a place inside a folder that is one.
    public var isTheLink: Bool {
        PathPattern.comparablePath(of: link) == PathPattern.comparablePath(of: spelled)
    }
}
