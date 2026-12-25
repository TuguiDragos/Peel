import Darwin
import Foundation
import Synchronization

/// The exclusions saved in Peel's folder now, beside those a service was given, read again whenever their file
/// changes: an exclusion saved since, as by `peel exclusions add` while a page moves things or before a Put Back,
/// keeps what has not moved yet. So does a place a silent disk has named since.
final class SavedExclusions: Sendable {
    /// The file as it was when it was last read, nil while it is not there.
    private struct Stamp: Equatable {
        let device: dev_t
        let inode: ino_t
        let size: off_t
        let seconds: Int
        let nanoseconds: Int

        init?(of file: URL) {
            var info = stat()
            guard stat(file.path(percentEncoded: false), &info) == 0 else { return nil }
            device = info.st_dev
            inode = info.st_ino
            size = info.st_size
            seconds = info.st_mtimespec.tv_sec
            nanoseconds = info.st_mtimespec.tv_nsec
        }
    }

    private let file: URL
    private let given: Exclusions
    private let environment: SearchEnvironment
    /// The guard of the given exclusions with those saved beyond them, nil while nothing is saved beyond them.
    private let read = Mutex<(stamp: Stamp?, lateAnswers: Int, judge: RemovalGuard?)?>(nil)

    init(given: Exclusions, environment: SearchEnvironment) {
        self.given = given
        self.environment = environment
        file = ExclusionStore.url(inHome: environment.homeDirectory)
    }

    /// `given` with what is saved for `home` now beyond it, or the saved list as it is when it can't be read, for a
    /// change judged once, at its moment.
    static func adding(to given: Exclusions, home: URL) -> Exclusions {
        let saved = ExclusionStore(url: ExclusionStore.url(inHome: home)).read()
        return saved.isUnreadable ? saved : given.adding(saved)
    }

    func refusal(of url: URL) -> GuardRefusal? {
        judge?.refusal(of: url)
    }

    func refusal(ofPuttingBack trashed: URL, at original: URL) -> GuardRefusal? {
        judge?.refusal(ofPuttingBack: trashed, at: original)
    }

    func excludes(_ app: InstalledApp) -> Bool {
        judge?.excludes(app) == true
    }

    func excludes(ownerOf item: BackgroundItem) -> Bool {
        judge?.excludes(ownerOf: item) == true
    }

    private var judge: RemovalGuard? {
        let stamp = Stamp(of: file), lateAnswers = FollowedPath.lateAnswerCount
        if let known = read.withLock({ $0 }), known.stamp == stamp, known.lateAnswers == lateAnswers {
            return known.judge
        }
        let saved = ExclusionStore(url: file).read()
        let given = self.given.withLateAnswers()
        let isNothingMore = given == self.given && saved.paths.isSubset(of: given.paths)
            && saved.bundleIdentifiers.isSubset(of: given.bundleIdentifiers)
        // A list that can't be read is judged as it is, so nothing that has not moved yet moves.
        let judge: RemovalGuard? = if saved.isUnreadable {
            RemovalGuard(environment: environment, exclusions: saved)
        } else if isNothingMore {
            nil
        } else {
            RemovalGuard(environment: environment, exclusions: given.adding(saved))
        }
        read.withLock { $0 = (stamp, lateAnswers, judge) }
        return judge
    }
}
