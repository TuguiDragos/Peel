/// A setting of macOS that the maker of an app asks the person to change for the app, and that stays as it is once the
/// app goes. Peel changes no setting: it names the one to choose again and where.
public enum ChangedSetting: Sendable, Hashable {
    /// Time Machine backing up only when asked, so that the app's own schedule takes the place of the one of macOS.
    case timeMachineBacksUpManually

    /// The setting the maker of `product` asks for, when it asks for one.
    static func of(_ product: MakersUninstaller.Product) -> ChangedSetting? {
        byProduct.first { entry in
            entry.team == product.team && product.identifiers.contains { name in
                if case .identifier(let known) = name { known == entry.identifier } else { false }
            }
        }?.setting
    }

    private static let byProduct: [(team: String, identifier: String, setting: ChangedSetting)] = [
        // TimeMachineEditor's FAQ: "Should I disable automatic backups …? Yes, …" and set the frequency to "Manually".
        ("68GTH78H6S", "com.tclementdev.timemachineeditor", .timeMachineBacksUpManually),
    ]
}
