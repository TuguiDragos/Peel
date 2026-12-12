/// A path made shorter for a line too narrow for all of it: its middle names leave one at a time, from the end, and
/// "…" stands where they were, so every form keeps the path's first name and its last.
public enum ShortenedPath {
    /// `path` whole, then each shorter form, from the longest to the shortest.
    public static func forms(of path: String) -> [String] {
        var names = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        while names.count > 1, names.last == "" { names.removeLast() }
        let first = names.first == "" ? 1 : 0
        guard names.count - 2 > first else { return [path] }
        return [path] + stride(from: names.count - 3, through: first, by: -1).map { kept in
            (names[...kept] + ["…", names[names.count - 1]]).joined(separator: "/")
        }
    }
}
