import AppKit
import CoreText
@testable import PeelCore
import SwiftUI
import Testing

/// Every step line a notice shows breaks where a person would, in every language, at the window's default size: a
/// page's notice 660 points wide less what a language adds to the sidebar, a card of Home 632.
@MainActor
struct StepLinesInEveryLanguageTests {
    enum Fill {
        /// The name of something macOS shows, kept whole as `MacOSName.kept` keeps it.
        case name(String)
        /// A path or a command, kept whole by spaces that do not break.
        case whole(String)
    }

    /// A button of a note, by the key of its words. One that copies is a `CopyButton`: its symbol beside the words, and
    /// room for the word Copied.
    struct Action: ExpressibleByStringLiteral {
        let key: String
        var copies = false

        init(stringLiteral key: String) {
            self.key = key
        }

        static func copy(_ key: String) -> Self {
            var action = Self(stringLiteral: key)
            action.copies = true
            return action
        }
    }

    struct Note {
        let key: String
        var fills: [Fill] = []
        let buttons: [Action]
        var isAlbum = false
        var title = ""
        var titleFills: [Fill] = []
        /// True for a note with a detail, which the circled i beside its title opens.
        var hasACircledI = false
    }

    static let administratorKey = "Only an administrator can move these, and the Peel\u{00A0}helper cannot. To remove one, "
        + "show it in Finder, drag it to the Trash, and enter an administrator name and password. Finder can delete it for "
        + "good instead of keeping it in the Trash, and asks first."

    /// The Peel helper as that step names it, kept whole in a language that puts spaces between its words. Chinese and
    /// Japanese break where the system lets a line break.
    static let helperNames = [
        "en": "Peel helper", "cs": "pomocník Peelu", "de": "Hilfsprogramm von Peel", "es": "asistente de Peel",
        "fr": "utilitaire de Peel", "it": "assistente di Peel", "ko": "Peel 보조 프로그램", "nl": "hulpprogramma van Peel",
        "pl": "pomocnik Peel", "pt": "auxiliar do Peel", "ro": "instrumentul de ajutor Peel", "ru": "помощник Peel",
        "sv": "Peels hjälpprogram", "tr": "Peel’in yardımcısı", "uk": "помічник Peel",
    ]

    /// The helper's steps as a page shows them, with the circled i of what needs the helper.
    static let helperSteps = [
        Note(
            key: "It moves what needs an administrator. macOS asks you to allow it once.", buttons: ["Install"],
            title: "Install the Peel helper", hasACircledI: true
        ),
        Note(
            key: "It moves what needs an administrator. Peel first asks for an administrator name and password.",
            buttons: ["Install"], title: "Install the Peel helper", hasACircledI: true
        ),
        Note(
            key: "It moves what needs an administrator. macOS asks for an administrator name and password.",
            buttons: ["Install"], title: "Install the Peel helper", hasACircledI: true
        ),
        Note(
            key: "In the list that opens, under %@, turn on the switch beside Peel.",
            fills: [.name("Background App Activity (macOS section)")], buttons: ["Open Login Items & Extensions"],
            title: "Allow the Peel helper", hasACircledI: true
        ),
        Note(
            key: "In the list that opens, turn on the switch beside Peel.", buttons: ["Open Login Items & Extensions"],
            title: "Allow the Peel helper", hasACircledI: true
        ),
        Note(
            key: "If the switch beside Peel is already on, restart your Mac.", buttons: ["Open Login Items & Extensions"],
            title: "The Peel helper is still waiting", hasACircledI: true
        ),
        Note(
            key: "If the switch beside Peel is on, run the command below in Terminal, then restart.\nIt also turns on every background item you turned off.",
            buttons: ["Open Login Items & Extensions"], title: "Still waiting after a restart", hasACircledI: true
        ),
        Note(
            key: "If the switch beside Peel is on, run the command below in Terminal, enter an administrator name and password, then restart.\nIt also turns on every background item you turned off.",
            buttons: ["Open Login Items & Extensions"], title: "Still waiting after a restart", hasACircledI: true
        ),
        Note(
            key: "Repair installs the helper that matches this version of Peel.", buttons: ["Repair"],
            title: "The Peel helper is not answering", hasACircledI: true
        ),
        Note(
            key: "This copy cannot use it. Open the copy that installed it.", buttons: [],
            title: "Another copy of Peel installed the helper", hasACircledI: true
        ),
    ]

    static let pageNotes = helperSteps + ["/etc/anydesk", "/Library/Application Support/ClamXAV"].map { place in
        Note(
            key: "This step deletes everything in %@ for good, so back up what you keep there first.",
            fills: [.whole(place)], buttons: [.copy("Copy Command"), "Open Terminal"], title: "Use its own uninstaller",
            hasACircledI: true
        )
    } + [
        Note(key: administratorKey, buttons: ["Show in Finder"], title: "Needs an Administrator"),
        Note(
            key: "Give it back to this account by running this in Terminal: %@",
            fills: [.whole("sudo chown -R 'gardos' '/opt/homebrew'")], buttons: [.copy("Copy")],
            title: "Homebrew cannot change %@", titleFills: [.whole("/opt/homebrew")], hasACircledI: true
        ),
        Note(
            key: "Let this account write to it by running this in Terminal: %@",
            fills: [.whole("chmod u+w '/opt/homebrew'")], buttons: [.copy("Copy")],
            title: "Homebrew cannot change %@", titleFills: [.whole("/opt/homebrew")], hasACircledI: true
        ),
        Note(
            key: "An administrator runs this in Terminal, or you run it after `su` and the short name of an administrator: %@",
            fills: [.whole("sudo chown -R 'gardos' '/opt/homebrew'")], buttons: [.copy("Copy")],
            title: "Homebrew cannot change %@", titleFills: [.whole("/opt/homebrew")], hasACircledI: true
        ),
    ]

    static let homeCards = helperSteps.map { step in
        Note(key: step.key, fills: step.fills, buttons: step.buttons, isAlbum: true, title: step.title)
    } + [
        Note(
            key: "Click %@ and turn on Peel.\nWhen macOS offers folders, click %@, then %@.",
            fills: [
                .name("Full Disk Access"), .name("Bypass System Protections (macOS button)"),
                .name("Turn On Full Disk Access (macOS button)"),
            ],
            buttons: ["Open System Settings"], isAlbum: true, title: "Turn on Full Disk Access"
        ),
        Note(
            key: "In the list that opens, turn on Peel. If macOS asks, click %@.",
            fills: [.name("Quit & Reopen (macOS button)")], buttons: ["Open System Settings"], isAlbum: true,
            title: "Turn on Full Disk Access"
        ),
        Note(
            key: "If you turned on %@, macOS gives it to Peel only after Peel reopens.",
            fills: [.name("Full Disk Access")], buttons: ["Reopen Peel"], isAlbum: true, title: "Reopen Peel to finish"
        ),
        Note(
            key: "If you chose folders, Peel did not get it. Try again and click %@.",
            fills: [.name("Bypass System Protections (macOS button)")], buttons: ["Open System Settings"], isAlbum: true,
            title: "Full Disk Access is still off"
        ),
        Note(
            key: "Turn on Peel under %@, or add it with +. Then click %@ and try again.",
            fills: [.name("App Management"), .name("Quit & Reopen (macOS button)")],
            buttons: ["Open System Settings"], isAlbum: true, title: "macOS did not let Peel move an app"
        ),
    ]

    @Test func everyStepLineBreaksWhereAPersonWould() throws {
        let catalog = try StringCatalogTests.localizable()
        var problems: [String] = []
        for language in try ["en"] + StringCatalogTests.declaredLanguages() {
            for note in Self.pageNotes + Self.homeCards {
                problems += try Self.problems(of: note, in: language, catalog)
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    @Test func aCardOfHomeHasTheRoomItsStickerLeaves() throws {
        let catalog = try StringCatalogTests.localizable()
        let fullDiskAccess = try #require(Self.homeCards.first { $0.key.contains("turn on Peel. If macOS asks") })
        let appManagement = try #require(Self.homeCards.first { $0.key.hasPrefix("Turn on Peel under %@") })
        let cards: [(Note, String, [String])] = [
            (fullDiskAccess, "uk", [
                "У списку, що відкриється, увімкніть Peel. Якщо macOS",
                "запитає, клацніть «Завершити й відкрити знову».",
            ]),
            (appManagement, "ru", [
                "Включите Peel в разделе «Управление приложениями» или добавьте его кнопкой +.",
                "Затем нажмите «Перезапустить» и повторите попытку.",
            ]),
        ]
        for (note, language, lines) in cards {
            #expect(try Self.step(of: note, in: language, catalog).lines?.map(Self.plain) == lines, "\(language)")
        }
    }

    @Test func aBreakBetweenWordsComesRightAfterANameThatEndsItsPhrase() throws {
        let catalog = try StringCatalogTests.localizable()
        let allow = try #require(Self.homeCards.first { $0.key.hasPrefix("In the list that opens, under %@") })
        let allowOnAPage = try #require(Self.pageNotes.first { $0.key.hasPrefix("In the list that opens, under %@") })
        let fullDiskAccess = try #require(Self.homeCards.first { $0.key.hasPrefix("Click %@ and turn on Peel.") })
        let steps: [(Note, String, [String])] = [
            (allow, "nl", [
                "In de lijst die verschijnt,",
                "zet je onder 'App-activiteit op achtergrond'",
                "de schakelaar naast Peel aan.",
            ]),
            (allow, "uk", [
                "У списку, що відкриється,",
                "у розділі «Фонова активність програм»",
                "увімкніть перемикач біля Peel.",
            ]),
            (fullDiskAccess, "de", [
                "Klicke auf „Festplattenvollzugriff“ und aktiviere Peel.",
                "Wenn macOS anbietet, Ordner auszuwählen,",
                "klicke auf „Schutzfunktionen des Systems umgehen“",
                "und dann auf „Festplattenvollzugriff aktivieren“.",
            ]),
            (allowOnAPage, "tr", [
                "Açılan listede, Arka Plan Uygulama Etkinliği bölümünde",
                "Peel’in yanındaki düğmeyi açın.",
            ]),
        ]
        for (note, language, lines) in steps {
            #expect(try Self.step(of: note, in: language, catalog).lines?.map(Self.plain) == lines, "\(language)")
        }
    }

    @Test func aNoteOfAPageHasTheRoomItsButtonsLeave() throws {
        let catalog = try StringCatalogTests.localizable()
        let maker = try #require(Self.pageNotes.first { $0.key.hasPrefix("This step deletes everything in %@") })
        let giveBack = try #require(Self.pageNotes.first { $0.key.hasPrefix("Give it back to this account") })
        let notes: [(Note, String, [String])] = [
            (maker, "de", [
                "Dieser Schritt löscht alles in /etc/anydesk endgültig,",
                "sichere also zuerst, was du dort aufbewahrst.",
            ]),
            (giveBack, "it", [
                "Restituiscila a questo account eseguendo questo comando in Terminale:",
                "sudo chown -R 'gardos' '/opt/homebrew'",
            ]),
            (giveBack, "pl", [
                "Oddaj go temu kontu, uruchamiając w Terminalu to polecenie:",
                "sudo chown -R 'gardos' '/opt/homebrew'",
            ]),
        ]
        for (note, language, lines) in notes {
            #expect(try Self.step(of: note, in: language, catalog).lines?.map(Self.plain) == lines, "\(language)")
        }
    }

    @Test func aLineBeforeTheLastKeepsMoreThanAWordOrTwoWhereItCan() throws {
        let catalog = try StringCatalogTests.localizable()
        let maker = try #require(Self.pageNotes.first { $0.key.hasPrefix("This step deletes everything in %@") })
        let stillWaiting = try #require(Self.homeCards.first { $0.key.hasPrefix("If the switch beside Peel is already") })
        let steps: [(Note, String, [String])] = [
            (maker, "sv", [
                "Det här steget raderar allt",
                "i /etc/anydesk permanent,",
                "så säkerhetskopiera det du sparar där först.",
            ]),
            (stillWaiting, "pl", ["Jeśli przełącznik obok Peel", "jest już włączony,", "uruchom ponownie Maca."]),
        ]
        for (note, language, lines) in steps {
            #expect(try Self.step(of: note, in: language, catalog).lines?.map(Self.plain) == lines, "\(language)")
        }
    }

    /// The words of `note`, the font and the room of its step at the window's default size, and the lines shown there.
    static func step(of note: Note, in language: String, _ catalog: [String: [String: Any]]) throws
        -> (text: String, font: NSFont, room: CGFloat, lines: [String]?) {
        let text = try words(of: note, in: language, catalog)
        let font = StringCatalogTests.font(
            note.isAlbum ? NSFont.systemFont(ofSize: 11) : NSFont.preferredFont(forTextStyle: .caption1), in: language
        )
        let plan = try plan(of: note, in: language, catalog, step: { width in
            guard let width else { return size(of: text.components(separatedBy: "\n"), font) }
            guard let lines = shown(text, in: language, font: font, room: width) else {
                // As the notice does, a step no lines of the rules fit says it is wider, so its buttons go under it.
                let wrapped = self.lines(of: text, font: font, width: width)
                return CGSize(width: width + 1, height: lineHeight(font) * CGFloat(wrapped.count))
            }
            return size(of: lines, font)
        }, buttons: buttonsWidth(note, in: language, catalog))
        let room = plan.detail.width
        return (text, font, room, shown(text, in: language, font: font, room: room))
    }

    /// What is wrong with the lines `note` takes in `language`, read from the lines alone.
    static func problems(of note: Note, in language: String, _ catalog: [String: [String: Any]]) throws -> [String] {
        let (text, font, room, shownLines) = try step(of: note, in: language, catalog)
        let what = "\(language), \(note.isAlbum ? "Home" : "page") at \(Int(room)): \(text.debugDescription)"
        guard let lines = shownLines else {
            return ["\(what) has no lines that keep the rules"]
        }
        var problems: [String] = []
        var kept = note.fills.map { fill in
            switch fill {
            case .name(let key): name(key, in: language, catalog)
            case .whole(let words): words
            }
        }
        if note.key == administratorKey, let helper = helperNames[language],
           let translation = StringCatalogTests.value(of: note.key, in: language, catalog) {
            kept.append(helper)
            let written = helper.replacingOccurrences(of: " ", with: "\u{00A0}")
            if !translation.contains(written) {
                problems.append("\(what) does not keep \(helper.debugDescription) whole in its catalog")
            }
        }
        for name in kept.map(plain) where !lines.contains(where: { plain($0).contains(name) }) {
            problems.append("\(what) breaks \(name.debugDescription) across two lines: \(lines)")
        }
        let paragraphs = self.paragraphs(of: lines, in: text)
        for paragraph in paragraphs where paragraph.count > 1 {
            if let last = paragraph.last, wordCount(last) <= 2 {
                problems.append("\(what) leaves \(last.debugDescription) alone on its last line: \(lines)")
            }
            for line in paragraph.dropLast() where endsWithAShortWord(line) {
                problems.append("\(what) ends a line with a short word: \(line.debugDescription)")
            }
        }
        guard !text.contains(where: isCJK) else { return problems }
        let fits = { (line: String) in width(line, font) <= room }
        let fewest = fewestLines(of: text, fits: fits) { !endsWithAShortWord($0) }
        if let fewest, lines.count > fewest {
            problems.append("\(what) takes \(lines.count) lines where \(fewest) keep the rules: \(lines)")
        }
        let breaksBetweenWords = paragraphs.contains { $0.dropLast().contains { !endsWithAMark($0) } }
        if breaksBetweenWords, let atMarks = fewestLines(of: text, fits: fits, mayEnd: endsWithAMark),
           atMarks <= lines.count {
            problems.append("\(what) breaks inside a sentence, though \(atMarks) lines broken at its marks fit: \(lines)")
        }
        return problems
    }

    /// The lines `StepText` shows at `room`: of the layouts its pieces give, measured as it measures them, the first
    /// whose every line fits when measured whole as the text draws it. Nil where none fits.
    static func shown(_ text: String, in language: String, font: NSFont, room: CGFloat) -> [String]? {
        let pieces = StepLines.pieces(of: text, language: language)
        let widths = pieces.map { typographic(String(text[$0.range]), font) }
        return StepLines.layouts(of: pieces, widths: widths, space: typographic(" ", font)).lazy.map { layout in
            layout.lines.map { line in
                String(text[pieces[line.lowerBound].range.lowerBound..<pieces[line.upperBound - 1].range.upperBound])
            }
        }.first { $0.allSatisfy { width($0, font) <= room } }
    }

    /// `lines` in the paragraphs of `text` they belong to, a paragraph ending where the text breaks its own line.
    static func paragraphs(of lines: [String], in text: String) -> [[String]] {
        var paragraphs: [[String]] = [[]]
        var cursor = text.startIndex
        for line in lines {
            guard let range = text.range(of: line, range: cursor..<text.endIndex) else { continue }
            paragraphs[paragraphs.count - 1].append(line)
            cursor = range.upperBound
            if cursor < text.endIndex, text[cursor].isNewline { paragraphs.append([]) }
        }
        return paragraphs.filter { !$0.isEmpty }
    }

    /// The fewest lines `text` takes when each `fits`, ends after a word `mayEnd` takes or a break of the text, and a
    /// paragraph of more than one line ends with more than two words. Nil when no lines do.
    static func fewestLines(of text: String, fits: (String) -> Bool, mayEnd: (String) -> Bool) -> Int? {
        var total = 0
        for paragraph in text.components(separatedBy: "\n") {
            let words = paragraph.components(separatedBy: " ").filter { !$0.isEmpty }
            var fewest = [Int?](repeating: nil, count: words.count + 1)
            fewest[words.count] = 0
            for start in words.indices.reversed() {
                for end in start..<words.count {
                    let line = words[start...end].joined(separator: " ")
                    guard fits(line) else { break }
                    let isLast = end == words.count - 1
                    guard isLast ? start == 0 || wordCount(line) > 2 : mayEnd(words[end]),
                          let rest = fewest[end + 1]
                    else { continue }
                    fewest[start] = min(fewest[start] ?? .max, rest + 1)
                }
            }
            guard let lines = fewest[0] else { return nil }
            total += lines
        }
        return total
    }

    /// Whether `line` ends with a word of at most three letters and no mark after it, as a preposition does.
    static func endsWithAShortWord(_ line: String) -> Bool {
        guard let word = line.components(separatedBy: " ").last, let last = word.last, last.isLetter || last.isNumber,
              !word.contains(where: isCJK)
        else { return false }
        return word.filter(\.isLetter).count <= 3
    }

    static func endsWithAMark(_ line: String) -> Bool {
        line.last.map { ".!?…,:;".contains($0) } ?? false
    }

    static func isCJK(_ character: Character) -> Bool {
        character.unicodeScalars.contains {
            (0x3000...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value)
                || (0xFF00...0xFFEF).contains($0.value)
        }
    }

    /// `text` as a person reads it: the name macOS writes, without what keeps it whole.
    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{2060}", with: "").replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{2011}", with: "-")
    }

    /// Where `NoticePlan` puts the parts of `note`: its title, in the font it is drawn in and with a circled i when the
    /// note has one, beside its mark, its step as `step` sizes it, and its buttons beside them or under them.
    static func plan(
        of note: Note, in language: String, _ catalog: [String: [String: Any]], step: @escaping (CGFloat?) -> CGSize,
        buttons: CGFloat
    ) throws -> NoticePlan {
        let title = try words(of: Note(key: note.title, fills: note.titleFills, buttons: []), in: language, catalog)
        let base = note.isAlbum
            ? NSFont.systemFont(ofSize: 12.5, weight: .bold).fontDescriptor.withDesign(.rounded)
                .flatMap { NSFont(descriptor: $0, size: 12.5) } ?? NSFont.systemFont(ofSize: 12.5, weight: .bold)
            : NSFont.systemFont(ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: .semibold)
        let font = StringCatalogTests.font(base, in: language)
        let info: CGFloat = note.hasACircledI ? 20 : 0
        let words = { (width: CGFloat?) -> CGSize in
            let lines = width.map { self.lines(of: title, font: font, width: $0 - info) } ?? [title]
            let widest = lines.map { self.width($0, font) }.max() ?? 0
            return CGSize(width: widest + info, height: lineHeight(font) * CGFloat(lines.count))
        }
        // A sticker is its words with 12.5 points and an edge of 3 around them each way; a bordered button is 22 high.
        let height = note.isAlbum ? lineHeight(buttonFont(note, in: language)) + 2 * (5.75 + 3) : 22
        // The notice keeps 12 points each way, and on Home the sticker it is drawn as keeps an edge of 4 more.
        let inside = try width(of: note, in: language, catalog) - 24 - (note.isAlbum ? 8 : 0)
        return NoticePlan(
            width: inside,
            mark: note.isAlbum ? CGSize(width: 26, height: 26) : CGSize(width: 18, height: 17),
            actions: note.buttons.isEmpty ? .zero : CGSize(width: buttons, height: height),
            actionsUnder: CGSize(width: inside, height: height),
            markGap: note.isAlbum ? 10 : 6, detailGap: 1, actionsGap: 10, actionsTop: 8, words: words, detail: step
        )
    }

    static func size(of lines: [String], _ font: NSFont) -> CGSize {
        CGSize(width: lines.map { width($0, font) }.max() ?? 0, height: lineHeight(font) * CGFloat(lines.count))
    }

    static func lineHeight(_ font: NSFont) -> CGFloat {
        ceil(NSLayoutManager().defaultLineHeight(for: font))
    }

    static func words(of note: Note, in language: String, _ catalog: [String: [String: Any]]) throws -> String {
        var text = StringCatalogTests.value(of: note.key, in: language, catalog) ?? note.key
        let fills = note.fills.map { fill in
            switch fill {
            case .name(let key): name(key, in: language, catalog)
            case .whole(let words): words.replacingOccurrences(of: " ", with: "\u{00A0}")
            }
        }
        for (index, fill) in fills.enumerated() {
            text = text.replacingOccurrences(of: "%\(index + 1)$@", with: fill)
        }
        for fill in fills {
            guard let range = text.range(of: "%@") else { break }
            text.replaceSubrange(range, with: fill)
        }
        return text.replacingOccurrences(of: "`", with: "")
    }

    /// The name in `key` as `MacOSName.kept` writes it, with spaces and hyphens that do not break and word joiners.
    static func name(_ key: String, in language: String, _ catalog: [String: [String: Any]]) -> String {
        (StringCatalogTests.value(of: key, in: language, catalog) ?? key)
            .replacingOccurrences(of: " ", with: "\u{00A0}").replacingOccurrences(of: "-", with: "\u{2011}")
            .map(String.init).joined(separator: "\u{2060}")
    }

    static func width(of note: Note, in language: String, _ catalog: [String: [String: Any]]) throws -> CGFloat {
        note.isAlbum ? 632 : 660 - (sidebar(in: language, catalog) - sidebar(in: "en", catalog))
    }

    /// The sidebar's width as `ToolSidebar` works it out, as `StringCatalogTests.tabBarsFitTheirWindows` does.
    static func sidebar(in language: String, _ catalog: [String: [String: Any]]) -> CGFloat {
        let widest = StringCatalogTests.sidebarNames.map {
            StringCatalogTests.width(StringCatalogTests.value(of: $0, in: language, catalog) ?? $0, in: language)
        }.max() ?? 0
        let scroller = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
        let content = ceil(widest + StringCatalogTests.sidebarSymbol) + StringCatalogTests.sidebarRowInsets
        return max(min(content, StringCatalogTests.sidebarMaximum) + scroller, 220)
    }

    /// The buttons side by side, 8 points apart: a bordered button as SwiftUI draws it, and a sticker of Home 31 wider
    /// than its rounded bold words, as `StickerButtonStyle` pads them.
    static func buttonsWidth(_ note: Note, in language: String, _ catalog: [String: [String: Any]]) -> CGFloat {
        let widths = note.buttons.map { action in
            let words = StringCatalogTests.value(of: action.key, in: language, catalog) ?? action.key
            guard !note.isAlbum else { return width(words, buttonFont(note, in: language)) + 31 }
            let copied = action.copies ? StringCatalogTests.value(of: "Copied", in: language, catalog) ?? "Copied" : nil
            return bordered(words, copied: copied, in: language)
        }
        return widths.reduce(0, +) + 8 * CGFloat(max(widths.count - 1, 0))
    }

    /// The width of a bordered button of `words`, or of a copy button that keeps room for `copied`, as SwiftUI lays it
    /// out in `language`.
    static func bordered(_ words: String, copied: String?, in language: String) -> CGFloat {
        let button = copied.map { copied in
            AnyView(SwiftUI.Button {} label: {
                Label {
                    ZStack(alignment: .leading) {
                        Text(verbatim: words)
                        Text(verbatim: copied)
                    }
                } icon: {
                    Image(systemName: "doc.on.doc")
                }
            })
        } ?? AnyView(SwiftUI.Button(words) {})
        let view = button.buttonStyle(.bordered).environment(\.locale, Locale(identifier: language))
        return NSHostingView(rootView: view).fittingSize.width
    }

    static func buttonFont(_ note: Note, in language: String) -> NSFont {
        let font = note.isAlbum
            ? NSFont.systemFont(ofSize: 11.5, weight: .bold).fontDescriptor.withDesign(.rounded)
                .flatMap { NSFont(descriptor: $0, size: 11.5) } ?? NSFont.systemFont(ofSize: 11.5, weight: .bold)
            : NSFont.systemFont(ofSize: NSFont.systemFontSize)
        return StringCatalogTests.font(font, in: language)
    }

    static func width(_ text: String, _ font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// The width Core Text gives `text` on one line, as `StepText` measures each of its pieces.
    static func typographic(_ text: String, _ font: NSFont) -> CGFloat {
        let line = NSAttributedString(string: text, attributes: [.font: font]) as CFAttributedString
        return CTLineGetTypographicBounds(CTLineCreateWithAttributedString(line), nil, nil, nil)
    }

    static func lines(of text: String, font: NSFont, width: CGFloat) -> [String] {
        let attributed = NSAttributedString(string: text, attributes: [.font: font])
        let typesetter = CTTypesetterCreateWithAttributedString(attributed)
        var lines: [String] = []
        var start = 0
        while start < (text as NSString).length {
            let count = CTTypesetterSuggestLineBreak(typesetter, start, Double(width))
            guard count > 0 else { break }
            lines.append((text as NSString).substring(with: NSRange(location: start, length: count))
                .trimmingCharacters(in: .whitespacesAndNewlines))
            start += count
        }
        return lines
    }

    static func wordCount(_ line: String) -> Int {
        var count = 0
        line.enumerateSubstrings(in: line.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in
            count += 1
        }
        return count
    }
}
