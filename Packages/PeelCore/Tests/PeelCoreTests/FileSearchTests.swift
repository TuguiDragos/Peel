import CoreServices
import Foundation
import Synchronization
@testable import PeelCore
import Testing
import UniformTypeIdentifiers

struct FileSearchTests {
    /// What an app keeps in a Library folder is listed last and never selected by Select All, whatever its name
    /// begins with: to a comparison of characters, a name beginning with a combining mark was outside its folder.
    @Test func whatSitsInALibraryFolderIsAppDataWhateverItsNameBeginsWith() {
        let appData = FileSearch.AppDataFolders(home: URL(filePath: "/Users/x", directoryHint: .isDirectory))

        #expect(appData.holds("/Users/x/Library/\u{301}cache.db"))
        #expect(appData.holds("/Library/\u{301}cache.db"))
        #expect(!appData.holds("/Users/x/Libraryish/cache.db"))
    }

    /// A search is stopped like any scan: it comes back at once and reads nothing more.
    @Test func aStoppedSearchStops() async throws {
        let unanswered = Unanswered()
        var search = FileSearchCriteria()
        search.name = "report"
        let criteria = search

        let stop = try await unanswered.stop {
            _ = await FileSearch.run(criteria, gather: unanswered.gather)
        }

        #expect(stop.took < Unanswered.returnsForTheCancel)
        #expect(stop.askedBefore == 1)
        #expect(stop.askedAfter == 0)
    }

    /// On macOS 27 a query's start waits for the Spotlight server, so a start that never returns ends the search once
    /// Spotlight has been silent for the search's budget.
    @Test func aSearchSpotlightNeverAnswersEndsAfterItsSilence() async throws {
        let start = SilentStart()
        let gathering = SpotlightGathering(
            try Self.query(), readsTypes: false, silence: .milliseconds(200), queue: DispatchQueue(label: "test"),
            execute: start.execute
        )

        let found = await gathering.found()
        let startHadReturned = start.hasReturned
        start.released.signal()

        #expect(found == nil)
        #expect(!startHadReturned)
    }

    @Test func searchesGatherOnAQueueOfUserInitiatedQuality() {
        #expect(SpotlightGathering.queue.qos.qosClass == .userInitiated)
    }

    @Test func stoppingASearchAnswersWhileSpotlightIsSilent() async throws {
        let start = SilentStart()
        let gathering = SpotlightGathering(
            try Self.query(), readsTypes: false, silence: .seconds(3_600), queue: DispatchQueue(label: "test"),
            execute: start.execute
        )
        let searching = Task { await gathering.found() }
        for await _ in start.started { break }

        searching.cancel()
        let found = await searching.value
        let startHadReturned = start.hasReturned
        start.released.signal()

        #expect(found == nil)
        #expect(!startHadReturned)
    }

    /// A Spotlight server that never answers holds one thread: a search waiting behind it never asks.
    @Test func aSearchBehindOneSpotlightNeverStartedAsksNothing() async throws {
        let start = SilentStart()
        let queue = DispatchQueue(label: "test")
        let asked = Mutex(0)
        let first = SpotlightGathering(
            try Self.query(), readsTypes: false, silence: .seconds(3_600), queue: queue, execute: start.execute
        )
        let second = SpotlightGathering(
            try Self.query(), readsTypes: false, silence: .milliseconds(200), queue: queue, execute: { _ in
                asked.withLock { $0 += 1 }
                return false
            }
        )
        let firstSearch = Task { await first.found() }
        for await _ in start.started { break }

        let found = await second.found()
        start.released.signal()
        _ = await firstSearch.value
        await withCheckedContinuation { continuation in queue.async { continuation.resume() } }

        #expect(found == nil)
        #expect(asked.withLock { $0 } == 0)
    }

    private static func query() throws -> MDQuery {
        var criteria = FileSearchCriteria()
        criteria.name = "report"
        return try #require(FileSearch.makeQuery(for: criteria))
    }

    @Test func aFileLockedInFinderIsListedAndLeftAlone() throws {
        let directory = try TemporaryDirectory()
        let paths = try ["free.txt", "locked.txt"].map {
            try directory.file("home/\($0)", bytes: 16).path(percentEncoded: false)
        }
        #expect(chflags(paths[1], UInt32(UF_IMMUTABLE)) == 0)
        defer { chflags(paths[1], 0) }
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url
        )

        let results = FileSearch.results(from: paths, environment: environment, refusal: { _ in nil })

        let found = Dictionary(uniqueKeysWithValues: results.files.map { ($0.url.lastPathComponent, $0) })
        #expect(found.mapValues(\.whyNobodyCanMove) == ["free.txt": nil, "locked.txt": .locked])
        #expect(found["locked.txt"]?.isLeftAlone == true && found["free.txt"]?.isLeftAlone == false)
    }

    @Test func aStoppedSearchStopsJudgingWhatItFound() async throws {
        let directory = try TemporaryDirectory()
        let paths = try (1...5).map { try directory.file("home/file\($0).txt", bytes: 16).path(percentEncoded: false) }
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url
        )
        let judged = Mutex(0)

        let searching = Task {
            FileSearch.results(from: paths, environment: environment, refusal: { _ in
                judged.withLock { $0 += 1 }
                withUnsafeCurrentTask { $0?.cancel() }
                return nil
            })
        }
        let results = await searching.value

        #expect(judged.withLock { $0 } == 1)
        #expect(!results.didRun)
    }

    @Test func anEmptySearchNamesTheDisksSpotlightDoesNotIndex() async throws {
        var criteria = FileSearchCriteria()
        criteria.name = "report"
        let disks = [
            SpotlightIndex.Disk(volume: URL(filePath: "/System/Volumes/Data"), name: "Macintosh HD"),
            SpotlightIndex.Disk(volume: URL(filePath: "/Volumes/Backup"), name: "Backup"),
        ]
        func search(indexing: Set<String>, finding paths: [String] = []) async -> FileSearchResults {
            await FileSearch.run(
                criteria, gather: { _ in FileSearch.Found(paths: paths) }, disks: { _ in disks },
                indexState: { indexing.contains($0.path) ? .indexing : .notIndexing }
            )
        }
        let directory = try TemporaryDirectory()
        let file = try directory.file("report.txt")

        let some = await search(indexing: ["/System/Volumes/Data"])
        let none = await search(indexing: [])
        let every = await search(indexing: ["/System/Volumes/Data", "/Volumes/Backup"])
        let found = await search(indexing: [], finding: [file.path(percentEncoded: false)])

        #expect(some.unindexedDisks == ["Backup"] && !some.isNothingIndexed)
        #expect(none.unindexedDisks == ["Macintosh HD", "Backup"] && none.isNothingIndexed)
        #expect(every.unindexedDisks.isEmpty && !every.isNothingIndexed)
        #expect(found.files.count == 1 && found.unindexedDisks.isEmpty)
    }

    @Test func listsAFilePutBackBeforeSpotlightFindsIt() async throws {
        let directory = try TemporaryDirectory()
        let back = try directory.file("report.txt"), known = try directory.file("report 2.txt")
        let stillGone = directory.url.appending(path: "report 3.txt")
        var criteria = FileSearchCriteria()
        criteria.name = "report"

        let results = await FileSearch.run(
            criteria, alsoAt: [back, known, stillGone],
            gather: { _ in FileSearch.Found(paths: [known.path(percentEncoded: false)]) }, disks: { _ in [] }
        )

        #expect(results.files.map(\.url.lastPathComponent).sorted() == ["report 2.txt", "report.txt"])
    }

    @Test func aSearchThatFindsFilesNamesADiskWhoseIndexIsReadOnly() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.file("report.txt")
        var criteria = FileSearchCriteria()
        criteria.name = "report"
        let disks = [SpotlightIndex.Disk(volume: URL(filePath: "/System/Volumes/Data"), name: "Macintosh HD")]

        let results = await FileSearch.run(
            criteria, gather: { _ in FileSearch.Found(paths: [file.path(percentEncoded: false)]) },
            disks: { _ in disks }, indexState: { _ in .readOnly }
        )

        #expect(results.files.count == 1)
        #expect(results.staleDisks == ["Macintosh HD"] && results.unindexedDisks.isEmpty)
    }

    /// While a network disk is silent `mdutil` says nothing until its wait ends, whatever disk it is asked about.
    @Test func aSearchAsksAboutEveryIndexAtOnce() async throws {
        var criteria = FileSearchCriteria()
        criteria.name = "report"
        let disks = ["One", "Two", "Three"].map {
            SpotlightIndex.Disk(volume: URL(filePath: "/Volumes/\($0)"), name: $0)
        }
        let asked = Mutex(0)

        let results = await FileSearch.run(
            criteria, gather: { _ in FileSearch.Found() }, disks: { _ in disks },
            indexState: { _ in
                asked.withLock { $0 += 1 }
                let end = ContinuousClock.now + .seconds(5)
                while asked.withLock({ $0 < disks.count }), .now < end { try? await Task.sleep(for: .milliseconds(1)) }
                return asked.withLock { $0 == disks.count } ? .readOnly : nil
            }
        )

        #expect(results.staleDisks == ["One", "Two", "Three"])
    }

    @Test func aSearchKnowsWhenFullDiskAccessMayBeMissing() async throws {
        let directory = try TemporaryDirectory()
        let report = try directory.file("report.txt").path(percentEncoded: false)
        var criteria = FileSearchCriteria()
        criteria.name = "report"
        func search() async -> FileSearchResults {
            await FileSearch.run(criteria, gather: { _ in FileSearch.Found(paths: [report]) }, disks: { _ in [] })
        }

        let without = await FullDiskAccess.$listing.withValue({ _ in .privacy }) { await search() }
        let with = await FullDiskAccess.$listing.withValue({ _ in nil }) { await search() }

        #expect(without.files.count == 1 && without.needsFullDiskAccess)
        #expect(with.files.count == 1 && !with.needsFullDiskAccess)
    }

    @Test func aSearchOfThisMacNamesTheDisksSpotlightDoesNotIndexWhateverItFinds() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.file("report.txt")
        var criteria = FileSearchCriteria()
        criteria.name = "report"
        criteria.scope = .computer
        let disks = [
            SpotlightIndex.Disk(volume: URL(filePath: "/System/Volumes/Data"), name: "Macintosh HD"),
            SpotlightIndex.Disk(volume: URL(filePath: "/Volumes/Backup"), name: "Backup"),
        ]
        func search(indexing: Set<String>) async -> FileSearchResults {
            await FileSearch.run(
                criteria, gather: { _ in FileSearch.Found(paths: [file.path(percentEncoded: false)]) },
                disks: { _ in disks },
                indexState: { indexing.contains($0.path) ? .indexing : .notIndexing }
            )
        }

        let some = await search(indexing: ["/System/Volumes/Data"])
        let none = await search(indexing: [])

        #expect(some.files.count == 1 && some.unindexedDisks == ["Backup"] && !some.isNothingIndexed)
        #expect(none.files.count == 1 && none.unindexedDisks.count == 2 && !none.isNothingIndexed)
    }

    @Test func buildsQueryFromCriteria() {
        var criteria = FileSearchCriteria()
        criteria.name = " Budget "
        criteria.minimumSize = 100_000_000
        criteria.unmodifiedDays = 180
        criteria.kind = .diskImages

        #expect(FileSearch.queryString(for: criteria) == #"kMDItemContentTypeTree != "public.directory" && kMDItemFSName == "*Budget*"cd && kMDItemFSSize >= 100000000 && kMDItemFSContentChangeDate < $time.today(-180) && (kMDItemContentTypeTree == "public.disk-image")"#)
        #expect(FileSearch.makeQuery(for: criteria) != nil)
    }

    /// Spotlight folds case by the Mac's first language. With case and diacritics ignored, `i` matches `i`, `I`, and
    /// `İ` on a Mac in English and `ı` matches `I`, `İ`, and `ı`, while in Turkish `i` matches `i` and `İ`, and `ı`
    /// matches `I` and `ı`.
    @Test func asksForEachILetterWithAndWithoutItsDot() throws {
        #expect(FileSearch.nameClause("Budget") == #"kMDItemFSName == "*Budget*"cd"#)
        #expect(FileSearch.nameClause("iina") == #"(kMDItemFSName == "*iina*"cd || kMDItemFSName == "*iına*"cd || kMDItemFSName == "*ıina*"cd || kMDItemFSName == "*ıına*"cd)"#)
        let turkish = FileSearch.nameClause("KIRMIZI")
        #expect(turkish.hasPrefix(#"(kMDItemFSName == "*KIRMIZI*"cd || "#), "the name as typed comes first")
        #expect(turkish.contains(#""*KıRMıZı*"cd"#) && turkish.contains(#""*KiRMiZi*"cd"#))
        #expect(FileSearch.nameClause("iiiii") == #"kMDItemFSName == "*iiiii*"cd"#, "past four letters, as typed")
        var criteria = FileSearchCriteria()
        criteria.name = "iina"
        #expect(FileSearch.makeQuery(for: criteria) != nil)
    }

    /// On a Mac with a 12-hour clock, macOS writes a narrow no-break space before AM in the name of a screenshot.
    @Test func asksForEachWordOfANameOnItsOwn() {
        #expect(FileSearch.nameClause("budget 2024") == #"kMDItemFSName == "*budget*"cd && kMDItemFSName == "*2024*"cd"#)
        #expect(FileSearch.nameClause("10.15.32\u{202F}AM") == #"kMDItemFSName == "*10.15.32*"cd && kMDItemFSName == "*AM*"cd"#)
        #expect(FileSearch.nameClause("iiiii in") == #"kMDItemFSName == "*iiiii*"cd && (kMDItemFSName == "*in*"cd || kMDItemFSName == "*ın*"cd)"#, "the letters are counted in each word")
        var criteria = FileSearchCriteria()
        criteria.name = "budget in 2024"
        #expect(FileSearch.makeQuery(for: criteria) != nil)
    }

    @Test func documentsLeaveOutSourceCode() {
        var criteria = FileSearchCriteria()
        criteria.kind = .documents

        #expect(FileSearch.queryString(for: criteria) == #"kMDItemContentTypeTree != "public.directory" && ((kMDItemContentTypeTree == "public.composite-content" || kMDItemContentTypeTree == "public.text") && kMDItemContentTypeTree != "public.source-code")"#)
        #expect(FileSearch.makeQuery(for: criteria) != nil)
    }

    @Test func escapesUserTextSoItCannotChangeTheQuery() {
        #expect(FileSearch.escaped(#"a" || kMDItemFSName == "*"#) == #"a\" || kMDItemFSName == \"\*"#)
        #expect(FileSearch.escaped(#"back\slash?"#) == #"back\\slash\?"#)

        var criteria = FileSearchCriteria()
        criteria.name = #"a" || kMDItemFSName == "*\"#
        #expect(FileSearch.makeQuery(for: criteria) != nil)
    }

    @Test func requiresSomethingToNarrowTheSearch() {
        var criteria = FileSearchCriteria()
        #expect(!criteria.isSearchable)
        criteria.unmodifiedDays = 365
        #expect(!criteria.isSearchable)
        criteria.name = "  "
        #expect(!criteria.isSearchable)
        criteria.minimumSize = 1
        #expect(criteria.isSearchable)
    }

    @Test func countsAndClearsTheFiltersThatNarrowTheSearch() {
        var criteria = FileSearchCriteria()
        criteria.name = "report"
        criteria.scope = .computer
        #expect(criteria.narrowingFilters == 0)
        criteria.kind = .movies
        criteria.minimumSize = 1_000_000_000
        criteria.unmodifiedDays = 730
        #expect(criteria.narrowingFilters == 3)

        let cleared = criteria.clearingFilters()
        #expect(cleared.narrowingFilters == 0)
        #expect(cleared.kind == .any && cleared.minimumSize == 0 && cleared.unmodifiedDays == 0)
        #expect(cleared.name == "report" && cleared.scope == .computer)
    }

    @Test func fileKindsMatchContentTypes() throws {
        let docx = try #require(UTType(filenameExtension: "docx"))
        let markdown = try #require(UTType(filenameExtension: "md"))
        let swift = try #require(UTType(filenameExtension: "swift"))
        let dmg = try #require(UTType(filenameExtension: "dmg"))

        #expect(FileKind.documents.includes(docx))
        #expect(FileKind.documents.includes(markdown))
        #expect(!FileKind.documents.includes(swift))
        #expect(!FileKind.documents.includes(.jpeg))
        #expect(FileKind.images.includes(.heic))
        #expect(FileKind.archives.includes(dmg))
        #expect(FileKind.diskImages.includes(dmg))
        #expect(!FileKind.diskImages.includes(.zip))
        #expect(FileKind.any.includes(swift))
    }

    @Test func archivesLeaveOutTheTypeMacOSGivesEveryBinFile() throws {
        let bin = try #require(UTType(filenameExtension: "bin"))

        #expect(bin.conforms(to: .archive))
        #expect(!FileKind.archives.includes(bin))
        #expect(FileKind.archives.includes(.zip))
        #expect(FileSearch.queryString(for: {
            var criteria = FileSearchCriteria()
            criteria.kind = .archives
            return criteria
        }()).contains(#"kMDItemContentTypeTree != "\#(bin.identifier)""#))
    }

    /// Each path Spotlight returns is checked on the disk. Only regular files the removal guard allows are listed,
    /// files an app keeps in a Library folder come last, and the largest come first within each part.
    @Test func listsOnlyRegularFilesOutsideProtectedLocations() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let small = try directory.file("home/Documents/small.png", bytes: 1_000)
        let large = try directory.file("home/Documents/large.png", bytes: 9_000)
        let appData = try directory.file("home/Library/Application Support/Thing/huge.png", bytes: 90_000)
        let folder = try directory.directory("home/Documents/folder.png")
        let keychains = try directory.file("home/Library/Keychains/login.keychain-db", bytes: 4_000)

        let results = FileSearch.results(
            from: [small, large, appData, folder, keychains].map { $0.path(percentEncoded: false) } + ["/nowhere/gone.png"],
            environment: SearchEnvironment(homeDirectory: home, rootDirectory: directory.url)
        )

        #expect(results.files.map(\.url.lastPathComponent) == ["large.png", "small.png", "huge.png"])
        #expect(results.files.last?.belongsToAnApp == true)
        #expect(!results.isTruncated)
        #expect(results.leftOut == [.protected: 1])
    }

    @Test func moviesLeaveOutTypeScriptThatMacOSTypesAsATransportStream() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let code = try directory.file("home/Projects/app/index.ts", contents: Data("export const answer = 42\n".utf8))
        var packets = [UInt8](repeating: 0xFF, count: 188 * 3)
        for start in stride(from: 0, to: packets.count, by: 188) { packets[start] = 0x47 }
        let clip = try directory.file("home/Movies/clip.ts", contents: Data(packets))
        var blueRay = [UInt8](repeating: 0xFF, count: 192 * 3)
        for start in stride(from: 4, to: blueRay.count, by: 192) { blueRay[start] = 0x47 }
        let recording = try directory.file("home/Movies/recording.ts", contents: Data(blueRay))
        let paths = [code, clip, recording].map { $0.path(percentEncoded: false) }
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: directory.url)

        let movies = FileSearch.results(
            from: paths, transportStreams: Set(paths), environment: environment, refusal: { _ in nil }
        )
        let anything = FileSearch.results(from: paths, environment: environment, refusal: { _ in nil })

        #expect(Set(movies.files.map(\.url.lastPathComponent)) == ["clip.ts", "recording.ts"])
        #expect(Set(anything.files.map(\.url.lastPathComponent)) == ["index.ts", "clip.ts", "recording.ts"])
    }

    @Test func holdsBackWhatMayExistNowhereElseFoundOnItsOwn() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let files = try ["wallet.dat", "Passwords.kdbx", "monero.keys", "terraform.tfstate", "notes.txt"].map {
            try directory.file("home/Backups/\($0)", bytes: 10)
        }
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: directory.url)

        let results = FileSearch.results(
            from: files.map { $0.path(percentEncoded: false) }, environment: environment, refusal: { _ in nil }
        )
        let heldBack = Dictionary(uniqueKeysWithValues: results.files.map { ($0.url.lastPathComponent, $0.heldBack) })

        #expect(heldBack["wallet.dat"] == .isAWallet)
        #expect(heldBack["Passwords.kdbx"] == .isAPasswordDatabase)
        #expect(heldBack["monero.keys"] == .isAWallet)
        #expect(heldBack["terraform.tfstate"] == .holdsTerraformState)
        #expect(heldBack["notes.txt"] == .some(nil))
    }

    @Test func holdsBackWhatAnAppKeepsInAPlainFolder() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let kept: [String: HoldBack] = [
            "home/VirtualBox VMs/Win/Win.vdi": .holdsVirtualMachines,
            "home/Virtual Machines.localized/Win.vmwarevm/disk.vmdk": .holdsVirtualMachines,
            "home/Machines/Linux.utm/Data/efi_vars.fd": .holdsVirtualMachines,
            "home/Downloads/Win.qcow2": .holdsVirtualMachines,
            "home/Documents/NoMachine/Office.nxs": .holdsWorkMadeWithTheApp,
            "home/Documents/superwhisper/recordings/1/output.wav": .holdsWorkMadeWithTheApp,
            "home/Documents/Novel.scriv/Files/Data/1/content.rtf": .keptByAnApp,
            "home/Music/Song.logicx/Media/Audio Files/voice.wav": .keptByAnApp,
            "home/Music/Music/Media.localized/Music/A/B/01.m4a": .keptByAnApp,
            "home/Movies/TV/Media.localized/Movies/Film.m4v": .keptByAnApp,
            "home/Notes/Attachments/photo.heic": .keptByAnApp,
            "Volumes/Games/SteamLibrary/steamapps/common/Game/data.pak": .keptByAnApp,
            "Applications/Unity/Hub/Editor/6000.0/PlaybackEngines/engine.a": .keptByAnApp,
            "home/Library/Group Containers/6N38VWS5BX.ru.keepcoder.Telegram/media.mp4": .holdsMessageHistory,
        ]
        // The last one is known to be an app's by its Library folder already.
        let plain = [
            "home/Documents/report.pdf", "home/Music/voice memo.m4a", "home/Movies/trip.mov",
            "home/Documents/Backups/site.zip", "home/Documents/disk.img",
            "home/Library/Application Support/Steam/steamapps/common/Game/data.pak",
        ]
        try directory.directory("home/Notes/.obsidian")
        let files = try (kept.keys + plain).map { try directory.file($0, bytes: 10) }

        let results = FileSearch.results(
            from: files.map { $0.path(percentEncoded: false) },
            environment: SearchEnvironment(homeDirectory: home, rootDirectory: directory.url), refusal: { _ in nil }
        )

        #expect(results.files.count == kept.count + plain.count)
        for file in results.files {
            let name = file.url.path(percentEncoded: false).replacing(directory.url.path(percentEncoded: false), with: "")
            #expect(file.heldBack == kept[name], "\(name)")
        }
    }

    @Test func holdsBackWhatIsOpenEncryptedOrMayStillArrive() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let encrypted = Data("encrcdsa".utf8) + Data(count: 100)
        let recording = try directory.file("home/Movies/recording.mov", bytes: 10)
        let files = try [
            recording, directory.file("home/Documents/letters.sparseimage", contents: encrypted),
            directory.file("home/Documents/setup.dmg", bytes: 100),
            directory.file("home/Documents/attached.dmg", bytes: 100),
            directory.file("home/Downloads/new.mkv.crdownload", bytes: 10),
            directory.file("home/Downloads/old.mkv.crdownload", bytes: 10),
            directory.file("home/Downloads/old.iso.part", bytes: 10),
        ]
        let old: [FileAttributeKey: Any] = [.modificationDate: Date.now.addingTimeInterval(-3 * 24 * 60 * 60)]
        for file in files where file.lastPathComponent.hasPrefix("old") {
            try FileManager.default.setAttributes(old, ofItemAtPath: file.path(percentEncoded: false))
        }
        func holdingOpen(_ url: URL) -> OpenFiles {
            OpenFiles(holdingOpen: [PathPattern.canonical(url).path(percentEncoded: false)])
        }
        func results(_ openFiles: OpenFiles) -> [String: FoundFile] {
            let found = FileSearch.results(
                from: files.map { $0.path(percentEncoded: false) },
                environment: SearchEnvironment(homeDirectory: home, rootDirectory: directory.url),
                refusal: { _ in nil }, openFiles: openFiles
            )
            return Dictionary(uniqueKeysWithValues: found.files.map { ($0.url.lastPathComponent, $0) })
        }

        let held = results(holdingOpen(recording))
        let attached = results(OpenFiles(attachedImages: [files[3].path(percentEncoded: false)]))

        #expect(held["recording.mov"]?.heldBack == .openInAProgram)
        #expect(held["recording.mov"]?.openBy == ["Probe"])
        #expect(held["letters.sparseimage"]?.heldBack == .encryptedImage)
        #expect(held["new.mkv.crdownload"]?.heldBack == .changedRecently)
        #expect(held["old.iso.part"]?.heldBack == .mayStillBeResumed)
        #expect(Set(held.values.filter(\.isRecommended).map(\.url.lastPathComponent))
            == ["setup.dmg", "attached.dmg", "old.mkv.crdownload"])
        #expect(attached["attached.dmg"]?.heldBack == .attachedDiskImage)
        #expect(attached["recording.mov"]?.isRecommended == true)
    }

    @Test func holdsBackTheLayersOfAnOllamaStoreWhereverItIs() throws {
        let directory = try TemporaryDirectory()
        let digest = "sha256-" + String(repeating: "3f", count: 32)
        try directory.directory("Volumes/Models/ollama/manifests/registry.ollama.ai/library/llama3")
        let layer = try directory.file("Volumes/Models/ollama/blobs/\(digest)", bytes: 10)
        let note = try directory.file("Volumes/Models/ollama/blobs/notes.txt", bytes: 10)
        let lookalike = try directory.file("home/Downloads/blobs/\(digest)", bytes: 10)
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory), rootDirectory: directory.url
        )

        let results = FileSearch.results(
            from: [layer, note, lookalike].map { $0.path(percentEncoded: false) }, environment: environment,
            refusal: { _ in nil }
        )
        let heldBack = Dictionary(uniqueKeysWithValues: results.files.map { ($0.url, $0.heldBack) })

        #expect(heldBack[layer] == .holdsModels)
        #expect(heldBack[note] == .some(nil))
        #expect(heldBack[lookalike] == .some(nil))
    }

    @Test func moviesLeaveOutTypeScriptModulesMacOSTypesAsAnAVCHDStream() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let module = try directory.file("home/Projects/app/lib.mts", contents: Data("export const answer = 42\n".utf8))
        let types = try directory.file("home/Projects/app/index.d.mts", contents: Data("export {}\n".utf8))
        var packets = [UInt8](repeating: 0xFF, count: 192 * 3)
        for start in stride(from: 4, to: packets.count, by: 192) { packets[start] = 0x47 }
        let camera = try directory.file("home/Movies/00001.mts", contents: Data(packets))
        let blueRay = try directory.file("home/Movies/00002.m2ts", contents: Data(packets))
        let paths = [module, types, camera, blueRay].map { $0.path(percentEncoded: false) }
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: directory.url)

        let movies = FileSearch.results(
            from: paths, transportStreams: Set(paths), environment: environment, refusal: { _ in nil }
        )

        #expect(Set(movies.files.map(\.url.lastPathComponent)) == ["00001.mts", "00002.m2ts"])
        #expect(FileSearch.isATransportStream(type: "public.mpeg-2-transport-stream"))
        #expect(FileSearch.isATransportStream(type: "public.avchd-mpeg-2-transport-stream"))
        #expect(!FileSearch.isATransportStream(type: "public.mpeg-4"))
    }

    @Test func aTransportStreamBeginsWithThreePacketsInARow() throws {
        let directory = try TemporaryDirectory()
        func file(_ name: String, syncAt places: [Int], bytes: Int = 1_000) throws -> URL {
            var contents = [UInt8](repeating: 0xFF, count: bytes)
            for place in places { contents[place] = 0x47 }
            return try directory.file(name, contents: Data(contents))
        }

        let plain = try file("plain.ts", syncAt: [0, 188, 376])
        let blueRay = try file("blueray.ts", syncAt: [4, 196, 388])
        let broadcast = try file("broadcast.ts", syncAt: [0, 204, 408])
        let textWithTwoLetters = try file("note.ts", syncAt: [0, 188])
        let tooShort = try file("short.ts", syncAt: [0, 188], bytes: 300)

        #expect(FileSearch.beginsAsATransportStream(plain) == true)
        #expect(FileSearch.beginsAsATransportStream(blueRay) == true)
        #expect(FileSearch.beginsAsATransportStream(broadcast) == true)
        #expect(FileSearch.beginsAsATransportStream(textWithTwoLetters) == false)
        #expect(FileSearch.beginsAsATransportStream(tooShort) == false)
    }

    @Test func goesByTheTypeSpotlightIndexedAndNotTheExtension() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let indexedAsCode = try directory.file("home/Projects/app/index.ts", contents: Data("export {}\n".utf8))
        let indexedAsAStream = try directory.file("home/Movies/notes.dat", contents: Data("export {}\n".utf8))
        let paths = [indexedAsCode, indexedAsAStream].map { $0.path(percentEncoded: false) }

        let movies = FileSearch.results(
            from: paths, transportStreams: [indexedAsAStream.path(percentEncoded: false)],
            environment: SearchEnvironment(homeDirectory: home, rootDirectory: directory.url), refusal: { _ in nil }
        )

        #expect(movies.files.map(\.url.lastPathComponent) == ["index.ts"])
    }

    @Test(.permissionsHold) func countsAFileIndexedAsAStreamThatCouldNotBeRead() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let clip = try directory.file("home/Movies/clip.ts", bytes: 2_000)
        try directory.setPermissions(0, of: clip)

        let movies = FileSearch.results(
            from: [clip.path(percentEncoded: false)], transportStreams: [clip.path(percentEncoded: false)],
            environment: SearchEnvironment(homeDirectory: home, rootDirectory: directory.url), refusal: { _ in nil }
        )

        #expect(movies.files.isEmpty)
        #expect(movies.leftOut == [.couldNotBeRead: 1])
    }

    @Test func neverListsAFileThatSyncsToTheCloud() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let synced = try directory.file("home/Documents/Report.pdf", bytes: 9_000)
        let local = try directory.file("home/Downloads/Setup.dmg", bytes: 1_000)
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: directory.url)
        let guardian = RemovalGuard(
            environment: environment, syncKeeper: { $0.lastPathComponent == "Report.pdf" ? .cloud : nil }
        )

        let results = FileSearch.results(
            from: [synced, local].map { $0.path(percentEncoded: false) },
            environment: environment,
            refusal: guardian.refusal(of:)
        )

        #expect(results.files.map(\.url.lastPathComponent) == ["Setup.dmg"])
        #expect(results.leftOut == [.syncs: 1])
    }

    @Test(.noSyncAppOnThisMac) func listsWhatAFolderWhoseSyncAppIsGoneHolds() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        try directory.file("home/Sync/.megaignore")
        let synced = try directory.file("home/Sync/Report.pdf")

        let results = FileSearch.results(
            from: [synced.path(percentEncoded: false)],
            environment: SearchEnvironment(homeDirectory: home, rootDirectory: directory.url)
        )

        #expect(results.files.map(\.url.lastPathComponent) == ["Report.pdf"])
        #expect(results.leftOut.isEmpty)
        #expect(results.syncedBy.isEmpty)
    }

    @Test(.everySyncAppOnThisMac) func namesTheAppThatSyncsWhatItLeftOut() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        try directory.file("home/Sync/.megaignore")
        let synced = try directory.file("home/Sync/Report.pdf")
        let local = try directory.file("home/Desktop/Setup.dmg")

        let results = FileSearch.results(
            from: [synced, local].map { $0.path(percentEncoded: false) },
            environment: SearchEnvironment(homeDirectory: home, rootDirectory: directory.url)
        )

        #expect(results.files.map(\.url.lastPathComponent) == ["Setup.dmg"])
        #expect(results.leftOut == [.syncs: 1])
        #expect(results.syncedBy == [.app(.mega, marker: directory.url.appending(path: "home/Sync/.megaignore"))])
    }

    @Test func aRefusedFileThatSyncsIsCountedAsSyncing() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let inICloudDrive = try directory.file("home/Library/Mobile Documents/com~apple~CloudDocs/Report.pdf")
        let keychain = try directory.file("home/Library/Keychains/login.keychain-db")

        let results = FileSearch.results(
            from: [inICloudDrive, keychain].map { $0.path(percentEncoded: false) },
            environment: SearchEnvironment(homeDirectory: home, rootDirectory: directory.url),
            syncKeeper: { $0.lastPathComponent == "Report.pdf" ? .cloud : nil }
        )

        #expect(results.files.isEmpty)
        #expect(results.leftOut == [.syncs: 1, .protected: 1])
    }

    @Test func aFileOnlyInTheCloudIsCountedAsSyncingAndNeverRead() throws {
        let directory = try TemporaryDirectory()
        var packets = [UInt8](repeating: 0xFF, count: 188 * 3)
        for start in stride(from: 0, to: packets.count, by: 188) { packets[start] = 0x47 }
        let clip = try directory.file("clip.ts", contents: Data(packets))
        var info = stat()
        info.st_mode = S_IFREG
        info.st_flags = UInt32(SF_DATALESS)
        func judged(isTypedAsAStream: Bool) -> FileSearch.Judgment {
            FileSearch.judge(
                clip, info: info, isTypedAsAStream: isTypedAsAStream, refusal: { _ in nil }, syncKeeper: { _ in nil }
            )
        }

        #expect(judged(isTypedAsAStream: false) == .leftOut(.syncs))
        #expect(judged(isTypedAsAStream: true) == .skipped)
    }

    @Test func countsWhatItCannotCheckAgainstExclusionsNotYetRead() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let file = try directory.file("home/Documents/kept.png")

        let results = FileSearch.results(
            from: [file.path(percentEncoded: false)],
            environment: SearchEnvironment(homeDirectory: home, rootDirectory: directory.url),
            exclusions: .notYetRead
        )

        #expect(results.files.isEmpty)
        #expect(results.leftOut == [.exclusionsNotKnown: 1])
    }

    @Test(.permissionsHold) func countsAFileMacOSWouldNotLetItLookAt() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let closed = try directory.file("home/Closed/Report.pdf")
        let gone = directory.url.appending(path: "home/Documents/gone.pdf")
        try directory.setPermissions(0o000, of: "home/Closed")
        defer { try? directory.setPermissions(0o755, of: "home/Closed") }

        let results = FileSearch.results(
            from: [closed, gone].map { $0.path(percentEncoded: false) },
            environment: SearchEnvironment(homeDirectory: home, rootDirectory: directory.url)
        )

        #expect(results.files.isEmpty)
        #expect(results.leftOut == [.couldNotBeRead: 1])
    }

    /// A file whose contents live only in the cloud (`SF_DATALESS`) takes no room on this Mac, so moving it frees
    /// nothing here and removes it everywhere. It is never listed.
    @Test func aFileOnlyInTheCloudIsNeverListed() {
        var info = stat()
        info.st_mode = S_IFREG
        #expect(FileSearch.holdsItsContentsHere(info))
        info.st_flags = UInt32(SF_DATALESS)
        #expect(!FileSearch.holdsItsContentsHere(info))
    }

    /// `MDQuery.h` promises no order, so the results are sorted before the cap applies. Cutting first would keep
    /// an arbitrary set of files and call them the largest. The guard allows every file here, since the order is
    /// what is checked; `listsOnlyRegularFilesOutsideProtectedLocations` asks the real one.
    @Test func keepsTheLargestFilesWhenThereAreMoreThanTheCap() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        var paths: [String] = []
        for index in 0..<(FileSearch.maximumResults + 5) {
            paths.append(try directory.file("home/Documents/file\(index).png", bytes: 16).path(percentEncoded: false))
        }
        let biggest = try directory.file("home/Documents/zzz-biggest.png", bytes: 40_000)

        let results = FileSearch.results(
            from: paths + [biggest.path(percentEncoded: false)],
            environment: SearchEnvironment(homeDirectory: home, rootDirectory: directory.url),
            refusal: { _ in nil }
        )

        #expect(results.files.count == FileSearch.maximumResults)
        #expect(results.files.first?.url == biggest)
        #expect(results.isTruncated)
    }

    @Test func countsOnlyWhatTheListHadRoomFor() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        var paths: [String] = []
        for index in 0..<FileSearch.maximumResults {
            paths.append(try directory.file("home/Documents/file\(index).png", bytes: 100).path(percentEncoded: false))
        }
        let bigRefused = try directory.file("home/Documents/refused-big.png", bytes: 1_000)
        let smallRefused = try directory.file("home/Documents/refused-small.png", bytes: 50)
        let last = try directory.file("home/Documents/last.png", bytes: 10)

        let results = FileSearch.results(
            from: paths + [bigRefused, smallRefused, last].map { $0.path(percentEncoded: false) },
            environment: SearchEnvironment(homeDirectory: home, rootDirectory: directory.url),
            refusal: { $0.lastPathComponent.hasPrefix("refused") ? .protectedLocation : nil },
            syncKeeper: { _ in nil }
        )

        #expect(results.files.count == FileSearch.maximumResults)
        #expect(results.isTruncated)
        #expect(results.leftOut == [.protected: 1])
    }

    @Test func sizesEachFileByWhatMovingItFrees() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let random = { (count: Int) in Data((0..<count).map { _ in UInt8.random(in: 0...255) }) }
        let original = try directory.file("home/Documents/original.mov", contents: random(1_048_576))
        let handle = try FileHandle(forWritingTo: original)
        try handle.synchronize()
        try handle.close()
        let clone = home.appending(path: "Documents/clone.mov")
        try #require(clonefile(original.path(percentEncoded: false), clone.path(percentEncoded: false), 0) == 0)
        let small = try directory.file("home/Documents/small.mov", contents: random(200_000))

        let results = FileSearch.results(
            from: [original, clone, small].map { $0.path(percentEncoded: false) },
            environment: SearchEnvironment(homeDirectory: home, rootDirectory: directory.url)
        )

        let files = Dictionary(uniqueKeysWithValues: results.files.map { ($0.url.lastPathComponent, $0) })
        #expect(files["clone.mov"]?.length == 1_048_576)
        #expect(try #require(files["clone.mov"]?.size) < 1_048_576 / 2)
        #expect(files["clone.mov"]?.freesLessThanItsLength == true)
        #expect(files["small.mov"]?.freesLessThanItsLength == false)
        #expect(results.files.first?.url.lastPathComponent == "small.mov")
    }

    @Test func holdsBackWhatIsInARepositoryOrShared() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        try directory.directory("home/Code/app/.git")
        let inRepository = try directory.file("home/Code/app/assets/intro.mov", bytes: 2_000)
        let shared = try directory.file("Users/Shared/trip.mov", bytes: 2_000)
        let plain = try directory.file("home/Movies/trip.mov", bytes: 2_000)

        let results = FileSearch.results(
            from: [inRepository, shared, plain].map { $0.path(percentEncoded: false) },
            environment: SearchEnvironment(homeDirectory: home, rootDirectory: directory.url),
            refusal: { _ in nil }
        )

        let held = Dictionary(uniqueKeysWithValues: results.files.map {
            ($0.url.deletingLastPathComponent().lastPathComponent, $0.heldBack)
        })
        #expect(held["assets"] == .inARepository)
        #expect(held["Shared"] == .sharedWithEveryone)
        #expect(held["Movies"] == .some(nil))
    }

    @Test func neverAsksTheGuardAboutWhatMacOSKeepsInItsOwnFolders() throws {
        let macOSsOwn = [
            "/System/Library/CoreServices/SystemVersion.plist", "/usr/bin/true", "/bin/ls", "/sbin/mount",
        ]
        let asked = Mutex(0)

        let results = FileSearch.results(from: macOSsOwn, refusal: { _ in
            asked.withLock { $0 += 1 }
            return nil
        })

        let timesAsked = asked.withLock { $0 }
        #expect(timesAsked == 0)
        #expect(results.files.isEmpty)
        #expect(results.leftOut == [.protected: macOSsOwn.count])
        for path in macOSsOwn {
            #expect(RemovalGuard(environment: .current).refusal(of: URL(filePath: path)) == .protectedLocation)
        }
    }

    /// The guard is asked only about the files that can make the list: the largest first, and no further once
    /// the list is full and one more file shows it had to be cut.
    @Test func asksTheGuardOnlyAboutFilesThatCanMakeTheList() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        var paths: [String] = []
        for index in 0..<(FileSearch.maximumResults + 50) {
            paths.append(try directory.file("home/Documents/file\(index).png", bytes: index + 1).path(percentEncoded: false))
        }
        let asked = Mutex(0)

        let results = FileSearch.results(
            from: paths,
            environment: SearchEnvironment(homeDirectory: home, rootDirectory: directory.url),
            refusal: { _ in
                asked.withLock { $0 += 1 }
                return nil
            }
        )

        #expect(results.files.count == FileSearch.maximumResults)
        #expect(results.isTruncated)
        #expect(results.files.first?.length == Int64(FileSearch.maximumResults + 50))
        #expect(asked.withLock { $0 } == FileSearch.maximumResults + 1)
    }

    /// An excluded file is never listed, whatever Spotlight says about it.
    @Test func leavesOutWhatTheUserExcluded() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let kept = try directory.file("home/Documents/kept.png", bytes: 1_000)
        let other = try directory.file("home/Documents/other.png", bytes: 1_000)

        let results = FileSearch.results(
            from: [kept, other].map { $0.path(percentEncoded: false) },
            environment: SearchEnvironment(homeDirectory: home, rootDirectory: directory.url),
            exclusions: Exclusions(paths: [kept])
        )

        #expect(results.files.map(\.url) == [other])
        #expect(results.leftOut == [.excluded: 1])
    }

    @Test func movesTheFilesItListedAsOneRemoval() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let first = try directory.file("home/Documents/first.txt")
        let second = try directory.file("home/Documents/second.txt")
        let files = [first, second].map {
            FoundFile(
                url: $0, size: 16, length: 16, modificationDate: .now, requiresPrivileges: false,
                identity: FileIdentity.of($0)
            )
        }
        let journal = RemovalJournal(beside: home.appending(path: "removals.json"))
        let trash = try directory.directory("Trash")
        let environment = SearchEnvironment(
            homeDirectory: home, rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let service = TrashService(environment: environment, journal: journal) { url in
            let destination = trash.appending(path: UUID().uuidString)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }

        let result = await FileSearch.trash(files, using: service)

        #expect(result.trashed.count == 2)
        #expect(result.failures.isEmpty)
        #expect(Set(journal.entries().map(\.batch)).count == 1)
    }
}


/// A query's start that waits, as `MDQueryExecute` does while the Spotlight server doesn't answer, until the test lets
/// it go. It lets itself go after an hour, so a search that answers only once its start returns shows it.
private final class SilentStart: Sendable {
    let released = DispatchSemaphore(value: 0)
    let started: AsyncStream<Void>
    private let starting: AsyncStream<Void>.Continuation
    private let returned = Atomic(false)

    init() {
        (started, starting) = AsyncStream.makeStream()
    }

    var hasReturned: Bool { returned.load(ordering: .relaxed) }

    func execute(_ query: MDQuery) -> Bool {
        starting.yield()
        _ = released.wait(timeout: .now() + 3_600)
        returned.store(true, ordering: .relaxed)
        return false
    }
}
