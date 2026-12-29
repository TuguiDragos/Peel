import Foundation

/// Velopack, an update framework, as its locator reads an app on macOS (`locator.rs` at 661998d9).
enum Velopack {
    /// Where it keeps each app's update packages, in a folder named for the app's Velopack id.
    static let place = "Library/Caches/velopack"

    /// Where it writes the log of the app with this id (`logging.rs` at f2edcbca).
    static func log(of id: String) -> String { "Library/Logs/velopack_\(id).log" }

    private static let largestManifest = 64 * 1_024

    /// What an app or a package declares: the text of the last element of each name, as Velopack takes it.
    struct Manifest {
        let id: String
        let title: String?
        let version: String?

        init?(_ data: Data) {
            let reader = Reader()
            let parser = XMLParser(data: data)
            parser.shouldProcessNamespaces = true
            parser.delegate = reader
            // One that breaks off later has still said what came before.
            _ = parser.parse()
            guard let id = reader.texts["id"], id != ".", id != "..", !id.contains("/") else { return nil }
            self.id = id
            title = reader.texts["title"]
            version = reader.texts["version"]
        }
    }

    /// The manifest of an app that carries Velopack's updater, `UpdateMac`: `sq.version` in `Contents/MacOS`, else in
    /// `Contents/Resources`. Nil for one whose id couldn't name a folder.
    static func manifest(in contents: URL) -> Manifest? {
        var info = stat()
        guard lstat(contents.appending(path: "MacOS/UpdateMac").path(percentEncoded: false), &info) == 0,
              info.st_mode & S_IFMT == S_IFREG
        else { return nil }
        for folder in ["MacOS", "Resources"] {
            let file = contents.appending(path: "\(folder)/sq.version")
            let manifest = BoundedRead.data(at: file, maximum: largestManifest).flatMap(Manifest.init)
            if let manifest { return manifest }
        }
        return nil
    }

    static func id(in contents: URL) -> String? {
        manifest(in: contents)?.id
    }

    /// Whether an app's folder holds an update package Velopack downloaded.
    static func holdsAnUpdate(_ folder: URL) -> Bool {
        packages(in: folder).contains { $0.lowercased().hasSuffix(".nupkg") }
    }

    static func updates(in folder: URL) -> [Manifest] {
        let place = folder.appending(path: "packages", directoryHint: .isDirectory)
        guard place.isRealFolder else { return [] }
        return packages(in: folder).filter { $0.lowercased().hasSuffix("-full.nupkg") }.compactMap { name in
            ZipDirectory.file(in: place.appending(path: name), maximum: largestManifest) { $0.hasSuffix(".nuspec") }
                .flatMap { Manifest($0.data) }
        }
    }

    private static func packages(in folder: URL) -> [String] {
        let place = folder.appending(path: "packages", directoryHint: .isDirectory).path(percentEncoded: false)
        return (try? FileManager.default.contentsOfDirectory(atPath: place)) ?? []
    }

    private final class Reader: NSObject, XMLParserDelegate {
        private(set) var texts: [String: String] = [:]
        private var open: [(name: String, text: String)] = []

        func parser(
            _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
            attributes: [String: String]
        ) {
            open.append((name, ""))
        }

        func parser(_ parser: XMLParser, foundCharacters text: String) {
            if !open.isEmpty { open[open.count - 1].text += text }
        }

        func parser(
            _ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?
        ) {
            guard let element = open.popLast() else { return }
            let text = element.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { texts[element.name] = text }
        }
    }
}
