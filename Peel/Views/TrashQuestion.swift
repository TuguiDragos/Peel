import PeelCore
import SwiftUI

extension Text {
    /// The title of a Move to Trash confirmation: how many items, or which one, and how much space.
    static func movingToTrash(_ count: Int, _ total: SizeTotal) -> Text {
        Text(verbatim: String.movingToTrash(count, total))
    }

    static func movingToTrash(_ name: String, _ total: SizeTotal) -> Text {
        Text(verbatim: String.movingToTrash(name, total))
    }
}

extension String {
    /// The title of a Move to Trash question, one sentence a translation can reorder, its inflection markup resolved
    /// here, since AppKit shows it as written.
    static func movingToTrash(_ count: Int, _ total: SizeTotal) -> String {
        let size = total.known.byteCount
        return switch total.reading {
        case .exactly(0): String(inflecting: "Move ^[\(count) item](inflect: true) to the Trash?")
        case .exactly: String(inflecting: "Move ^[\(count) item](inflect: true) (\(size)) to the Trash?")
        case .atLeast: String(inflecting: "Move ^[\(count) item](inflect: true) (over \(size)) to the Trash?")
        case .unknown: String(inflecting: "Move ^[\(count) item](inflect: true) (size unknown) to the Trash?")
        }
    }

    static func movingToTrash(_ name: String, _ total: SizeTotal) -> String {
        switch total.reading {
        case .exactly(0): String(localized: "Move \(name) to the Trash?")
        case .exactly(let size): String(localized: "Move \(name) (\(size.byteCount)) to the Trash?")
        case .atLeast(let size): String(localized: "Move \(name) (over \(size.byteCount)) to the Trash?")
        case .unknown: String(localized: "Move \(name) (size unknown) to the Trash?")
        }
    }

    /// The same for several apps.
    static func movingToTrash(apps count: Int, _ total: SizeTotal) -> String {
        let size = total.known.byteCount
        return switch total.reading {
        case .exactly(0): String(inflecting: "Move ^[\(count) app](inflect: true) to the Trash?")
        case .exactly: String(inflecting: "Move ^[\(count) app](inflect: true) (\(size)) to the Trash?")
        case .atLeast: String(inflecting: "Move ^[\(count) app](inflect: true) (over \(size)) to the Trash?")
        case .unknown: String(inflecting: "Move ^[\(count) app](inflect: true) (size unknown) to the Trash?")
        }
    }
}
