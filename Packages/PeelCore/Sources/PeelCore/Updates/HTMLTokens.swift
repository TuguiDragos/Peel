import Foundation

/// The text and the tags of an HTML document, one after another, as the HTML standard splits it
/// (html.spec.whatwg.org/multipage/parsing.html, 13.2.5). It goes through the document once.
struct HTMLTokens {
    enum Token {
        case text(String)
        /// A start tag, its name in lowercase, with the address its `href` holds.
        case start(String, href: String?)
        case end(String)
    }

    private let document: String
    private var rest: Substring.UTF8View

    init(_ document: String) {
        self.document = document
        rest = document.utf8[...]
    }

    mutating func next() -> Token? {
        while let first = rest.first {
            guard first == UInt8(ascii: "<") else { return .text(text()) }
            let after = rest.dropFirst()
            switch after.first {
            case nil:
                return nil
            case let letter? where letter.isLetter:
                rest = after
                return .start(name(), href: address())
            case UInt8(ascii: "/") where after.dropFirst().first?.isLetter == true:
                rest = after.dropFirst()
                let name = name()
                _ = address()
                return .end(name)
            case UInt8(ascii: "!") where after.dropFirst().starts(with: "--".utf8):
                skipComment()
            case UInt8(ascii: "!"), UInt8(ascii: "?"), UInt8(ascii: "/"):
                take { $0 != UInt8(ascii: ">") }
                rest = rest.dropFirst()
            default:
                return .text(text())
            }
        }
        return nil
    }

    /// Goes on from the end tag of `name`, whatever comes before it, or from the end when there is none.
    mutating func skip(toTheEndOf name: String) {
        while !rest.isEmpty {
            take { $0 != UInt8(ascii: "<") }
            let tag = rest.dropFirst()
            if tag.first == UInt8(ascii: "/"), tag.dropFirst().prefix(name.utf8.count).spells(name),
               tag.dropFirst(1 + name.utf8.count).first?.endsAName != false {
                return
            }
            rest = tag
        }
    }

    /// The text up to the next bracket. A bracket it starts with opens no tag, so it is text too.
    private mutating func text() -> String {
        let start = rest.startIndex
        rest = rest.dropFirst()
        take { $0 != UInt8(ascii: "<") }
        return Self.read(document.utf8[start..<rest.startIndex])
    }

    private mutating func name() -> String {
        String(Substring(take { !$0.endsAName })).lowercased()
    }

    /// Goes past the attributes of a tag and the bracket that ends it, and answers what `href` is set to.
    private mutating func address() -> String? {
        var address: String?
        while true {
            take { $0.isSpace || $0 == UInt8(ascii: "/") }
            guard let first = rest.first else { return address }
            let start = rest.startIndex
            rest = rest.dropFirst()
            if first == UInt8(ascii: ">") { return address }
            take { !$0.endsAName && $0 != UInt8(ascii: "=") }
            let name = document.utf8[start..<rest.startIndex]
            take(while: \.isSpace)
            guard rest.first == UInt8(ascii: "=") else { continue }
            rest = rest.dropFirst()
            let value = value()
            if address == nil, name.spells("href") {
                address = Self.read(value)
            }
        }
    }

    private mutating func value() -> Substring.UTF8View {
        take(while: \.isSpace)
        guard let quote = rest.first, quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'") else {
            return take { !$0.isSpace && $0 != UInt8(ascii: ">") }
        }
        rest = rest.dropFirst()
        let value = take { $0 != quote }
        rest = rest.dropFirst()
        return value
    }

    /// Goes past a comment, or to the end when nothing closes it. The dashes that open one can close it too.
    private mutating func skipComment() {
        let dashes = rest.dropFirst(2)
        rest = dashes
        var isOver = false
        while !isOver, !rest.isEmpty {
            take { $0 != UInt8(ascii: ">") }
            isOver = dashes[..<rest.startIndex].suffix(2).elementsEqual("--".utf8)
            rest = rest.dropFirst()
        }
    }

    @discardableResult
    private mutating func take(while belongs: (UInt8) -> Bool) -> Substring.UTF8View {
        let taken = rest.prefix(while: belongs)
        rest = rest[taken.endIndex...]
        return taken
    }
}

/// The characters written as `&rsquo;` or `&#8217;` (13.2.5.77 to 13.2.5.84). What names none is text as it is.
extension HTMLTokens {
    private static func read(_ written: Substring.UTF8View) -> String {
        var text = ""
        var rest = written
        while let mark = rest.firstIndex(of: UInt8(ascii: "&")) {
            text += Substring(rest[..<mark])
            rest = rest[mark...].dropFirst()
            if let character = numbered(&rest) ?? named(&rest) {
                text.unicodeScalars.append(character)
            } else {
                text += "&"
            }
        }
        return text + Substring(rest)
    }

    private static func named(_ rest: inout Substring.UTF8View) -> Unicode.Scalar? {
        let name = rest.prefix { $0.isLetter || $0.isDigit }
        guard let character = HTMLNames.characters[Substring(name)] else { return nil }
        let after = rest[name.endIndex...]
        let isEnded = after.first == UInt8(ascii: ";")
        // The oldest names do without the semicolon, as numbers do, but `&copy=` in an address is a parameter.
        guard isEnded || character.value <= 0xFF && after.first != UInt8(ascii: "=") else { return nil }
        rest = isEnded ? after.dropFirst() : after
        return character
    }

    private static func numbered(_ rest: inout Substring.UTF8View) -> Unicode.Scalar? {
        guard rest.first == UInt8(ascii: "#") else { return nil }
        var after = rest.dropFirst()
        let isHexadecimal = after.first?.lowercased == UInt8(ascii: "x")
        if isHexadecimal { after = after.dropFirst() }
        let digits = after.prefix { $0.isDigit || isHexadecimal && $0.isHexadecimalLetter }
        guard !digits.isEmpty else { return nil }
        rest = after[digits.endIndex...]
        if rest.first == UInt8(ascii: ";") { rest = rest.dropFirst() }
        guard let number = UInt32(Substring(digits), radix: isHexadecimal ? 16 : 10), number != 0,
              let character = Unicode.Scalar(number)
        else { return "\u{FFFD}" }
        guard (0x80...0x9F).contains(number) else { return character }
        // The standard reads these as Windows writes them, so 146 is an apostrophe.
        return String(bytes: [UInt8(number)], encoding: .windowsCP1252)?.unicodeScalars.first ?? character
    }
}

extension Substring.UTF8View {
    fileprivate func spells(_ name: String) -> Bool {
        elementsEqual(name.utf8) { $0.lowercased == $1 }
    }
}

extension UInt8 {
    fileprivate var lowercased: UInt8 {
        UInt8(ascii: "A") <= self && self <= UInt8(ascii: "Z") ? self | 0x20 : self
    }

    fileprivate var isLetter: Bool {
        UInt8(ascii: "a") <= lowercased && lowercased <= UInt8(ascii: "z")
    }

    fileprivate var isDigit: Bool {
        UInt8(ascii: "0") <= self && self <= UInt8(ascii: "9")
    }

    fileprivate var isHexadecimalLetter: Bool {
        isLetter && lowercased <= UInt8(ascii: "f")
    }

    fileprivate var isSpace: Bool {
        switch self {
        case 0x09, 0x0A, 0x0C, 0x0D, 0x20: true
        default: false
        }
    }

    fileprivate var endsAName: Bool {
        isSpace || self == UInt8(ascii: "/") || self == UInt8(ascii: ">")
    }
}
