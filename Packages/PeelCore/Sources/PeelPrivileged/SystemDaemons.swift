public import Foundation

/// The daemons macOS ships. Their file names prove nothing (`ssh.plist` declares `com.openssh.sshd`),
/// so the `Label` inside each one is read, and none of them is ever the helper's to stop or unload.
public enum SystemDaemons {
    static let directory = "/System/Library/LaunchDaemons"
    /// Where system updates install more of Apple's daemons, such as `com.apple.usbmuxd`.
    static let deliveredByUpdates = "/Library/Apple/System/Library/LaunchDaemons"
    /// The folders macOS keeps the files of its daemons in.
    public static let folders = [directory, deliveredByUpdates]

    /// The labels of the daemons macOS ships. Empty when the sealed folder cannot be read, whatever the second
    /// folder holds, and `allowsDaemon` then refuses every label.
    public static let shipped: Set<String> = {
        let sealed = labels(in: directory)
        return sealed.isEmpty ? [] : sealed.union(labels(in: deliveredByUpdates))
    }()

    /// Where other vendors' daemons are installed.
    public static let installed = "/Library/LaunchDaemons"

    /// True for one of `labels`, or for an instance of one: launchd runs a job started as inetd would start it
    /// (`inetdCompatibility` in `man launchd.plist`) once for each connection, under its label, a dot, and a UUID.
    public static func belongs(_ label: String, to labels: Set<String>) -> Bool {
        if labels.contains(label) { return true }
        guard let dot = label.lastIndex(of: "."), UUID(uuidString: String(label[label.index(after: dot)...])) != nil
        else { return false }
        return labels.contains(String(label[..<dot]))
    }

    /// The files in `directory` that declare `label`, two at most: a job is loaded only from the one file that
    /// declares it, since a file's name usually repeats its label but need not. A link counts only while it and what
    /// it leads to are `owners`' alone (`ClosedChain`), since root starts the job from what it leads to.
    public static func files(
        declaring label: String, in directory: String = installed, trusting owners: Set<uid_t> = [0]
    ) -> [String] {
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
        let declaring = contents.lazy
            .filter { $0.hasSuffix(".plist") }
            .map { (directory as NSString).appendingPathComponent($0) }
            .filter { path in
                var info = stat()
                guard lstat(path, &info) == 0 else { return false }
                if info.st_mode & S_IFMT == S_IFLNK {
                    guard ClosedChain.isClosed(URL(filePath: path), toAllBut: owners), stat(path, &info) == 0 else {
                        return false
                    }
                }
                guard info.st_mode & S_IFMT == S_IFREG, info.st_size <= 1_024 * 1_024 else { return false }
                guard
                    let data = FileManager.default.contents(atPath: path),
                    let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
                else { return false }
                return plist["Label"] as? String == label
            }
        return Array(declaring.prefix(2))
    }

    public static func labels(in directory: String) -> Set<String> {
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
        return Set(contents.lazy.filter { $0.hasSuffix(".plist") }.map { name in
            let path = (directory as NSString).appendingPathComponent(name)
            var info = stat()
            guard
                lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= 1_024 * 1_024,
                let data = FileManager.default.contents(atPath: path),
                let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                let label = plist["Label"] as? String
            else {
                // A file that cannot be read still refuses the name it usually declares.
                return String(name.dropLast(".plist".count))
            }
            return label
        })
    }
}

/// The agents macOS ships, read the same way as its daemons. One of them, `com.openssh.ssh-agent`, has a label that
/// says nothing about Apple, so the labels are read rather than guessed from a prefix.
public enum SystemAgents {
    static let directory = "/System/Library/LaunchAgents"
    /// Where system updates install more of Apple's agents.
    static let deliveredByUpdates = "/Library/Apple/System/Library/LaunchAgents"
    /// The folders macOS keeps the files of its agents in.
    public static let folders = [directory, deliveredByUpdates]

    /// The labels of the agents macOS ships. Empty when the sealed folder cannot be read.
    public static let shipped: Set<String> = {
        let sealed = SystemDaemons.labels(in: directory)
        return sealed.isEmpty ? [] : sealed.union(SystemDaemons.labels(in: deliveredByUpdates))
    }()
}
