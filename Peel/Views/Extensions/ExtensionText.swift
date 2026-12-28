import PeelCore
import SwiftUI

extension AppExtension {
    /// The name of what the extension plugs into, in the user's language, or the point's identifier when Peel
    /// has no word for it. It lives in the app because PeelCore has no string catalog. The words follow macOS's
    /// own names in each language (Simplified Chinese calls Finder 访达 and Spotlight 聚焦).
    var pointName: String? {
        guard let point else { return nil }
        return extensionPoint.map { String(localized: $0.kind.word) } ?? point
    }

    /// The categories macOS keeps a system extension under, as System Settings names them, or nil when Peel has no
    /// word for any.
    var categoryName: String? {
        let names = categories.compactMap { SystemExtensionCategory($0).map { String(localized: $0.word) } }
        return names.isEmpty ? nil : names.formatted(.list(type: .and))
    }

    /// What a row says under the name: the app it came with, or what it plugs into when it carries the app's own
    /// name, so that the parts of one app named after it read apart.
    var rowDetail: String? {
        guard let owner else { return pointName }
        if goneApp != nil { return String(localized: "\(owner), no longer installed") }
        guard let pointName, name.localizedCaseInsensitiveCompare(owner) == .orderedSame else { return owner }
        return pointName
    }

    var comesWith: String? {
        owner ?? (kind == .systemExtension ? String(localized: "Unknown") : nil)
    }

    /// `rowDetail`, with the version beside it when another row has this identifier, as during an update.
    func rowDetail(showingVersion: Bool) -> String? {
        let version = showingVersion ? shownVersion.map { String(localized: "Version \($0)") } : nil
        let parts = [rowDetail, version].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var stateExplanation: LocalizedStringResource {
        if election == .waitingForApproval, goneApp != nil {
            return "Its app is gone, so there is nothing to allow. Turning It On and Off, below, says what is left to do."
        }
        return (shownElection ?? election).explanation
    }

    var appExtensionNote: LocalizedStringResource {
        switch turnedOnAndOffIn {
        case .systemSettings:
            shownElection == nil
                ? "Peel does not turn this on or off: macOS does, in System Settings, which also shows whether it is on. Removing it means removing the app it came with."
                : "Peel doesn’t turn extensions on or off: macOS does. Removing one means removing the app it came with."
        case .autoFillSettings:
            "Peel does not turn this on or off: macOS does, in System Settings > General > AutoFill & Passwords. Removing it means removing the app it came with."
        case .mail:
            "Peel does not turn this on or off: Mail does, in Mail > Settings > Extensions, which also shows whether it is on. Removing it means removing the app it came with."
        case .safari:
            "Peel doesn’t turn this on or off: Safari does, in Safari > Settings > Extensions, which also shows whether it is on. Removing it means removing the app it came with."
        case .widgetGallery:
            "Widgets are added and removed with Edit Widgets, in Notification Center or when you Control-click the wallpaper, and controls with Edit Controls, in Control Center. Removing either for good means removing its app."
        case .nowhere:
            "Nothing turns this on or off: Shortcuts and Siri use it whenever someone asks for the app’s actions. Removing it means removing the app it came with."
        case .unlisted:
            "Peel does not turn this on or off. Removing it means removing the app it came with."
        }
    }

    /// `apps` is nil until the installed apps are read, and `whoRemoves` has no answer for one not asked about yet.
    /// How its app goes isn't known before, so no step is given.
    func systemExtensionNote(
        among apps: [InstalledApp]?, whoRemoves: [InstalledApp.ID: WhoRemoves]
    ) -> LocalizedStringResource {
        guard let apps else { return kind.note }
        let app = containingApp(among: apps)
        if let app, whoRemoves[app.id] == nil { return kind.note }
        return systemExtensionNote(
            systemSettingsDeletesIt: systemSettingsDeletesIt,
            removedElsewhere: app.flatMap { whoRemoves[$0.id]?.removedElsewhere }
        )
    }

    func askFirstNote(
        among apps: [InstalledApp]?, whoRemoves: [InstalledApp.ID: WhoRemoves]
    ) -> LocalizedStringResource? {
        guard !isAskedFor, let apps, let owner, goneApp == nil, leftAlone == .systemExtension else { return nil }
        if let app = containingApp(among: apps) {
            switch whoRemoves[app.id] {
            case nil, .elsewhere(.byItsMaker), .elsewhere(.byYourOrganization), .elsewhere(.byRemovePeel): return nil
            case .itsPage, .elsewhere(.byFinder), .elsewhere(.onceItsSystemExtensionsAreOff): break
            }
        }
        return SystemExtensionNotice.askFirst(owner, isOne: true)
    }

    /// What the page says of a system extension: what its app being gone leaves to do, what macOS is doing with it, or
    /// what moving its app asks of macOS.
    func systemExtensionNote(
        systemSettingsDeletesIt: Bool, removedElsewhere: RemovedElsewhere? = nil
    ) -> LocalizedStringResource {
        // With its app gone, the advice for an installed app leads nowhere: Orphaned Files' words say what does.
        if goneApp != nil, let reason = leftAlone { return reason.explanation }
        // An app its maker's own uninstaller removes takes this with it, as the app's own page says.
        if let removedElsewhere, case .byItsMaker = removedElsewhere { return removedElsewhere.explanation }
        if let removedElsewhere, case .byYourOrganization = removedElsewhere { return removedElsewhere.explanation }
        // A version macOS is removing goes on its own, whatever happens to the app.
        if election == .beingRemoved {
            guard let newer = replacedBy else { return election.explanation }
            return "Version \(newer) replaced this one, which macOS is removing. Some removals finish only when the Mac restarts."
        }
        // The uninstall waits for it only while it may run, so the note says so only then.
        if isForAnAppInsideAnother {
            return mayRun
                ? "macOS runs this for an app inside another, and moving that app does not remove it. Turn it off in System Settings > General > Login Items & Extensions, and Peel then moves the app."
                : "macOS keeps this for an app inside another, and it is not running, so Peel can move that app now. Moving that app does not remove it."
        }
        // Only macOS 27 deletes a network extension in System Settings, which `systemSettingsDeletesIt` already knows.
        if systemSettingsDeletesIt {
            return "macOS keeps its own copy of this, so Peel leaves the app to Finder, which asks macOS to remove it. If it stays, delete it in System Settings > General > Login Items & Extensions > By Category > Network Extensions."
        }
        return "macOS keeps its own copy of this and removes it when the app goes to the Trash in Finder, sometimes at the next restart, so Peel leaves the app to Finder."
    }

    /// Whether a search for `text` finds it, by what its row and page say as well as by its identifiers.
    func matches(_ text: String) -> Bool {
        [name, owner, pointName, categoryName, point, identifier].contains {
            $0.map { SearchText.matches($0, text) } == true
        }
    }
}

private enum SystemExtensionCategory {
    case network, camera, driver, endpointSecurity

    init?(_ identifier: String?) {
        switch identifier {
        case "com.apple.system_extension.network_extension": self = .network
        case "com.apple.system_extension.cmio": self = .camera
        case "com.apple.system_extension.driver_extension": self = .driver
        case "com.apple.system_extension.endpoint_security": self = .endpointSecurity
        default: return nil
        }
    }

    var word: LocalizedStringResource {
        switch self {
        case .network: "Network Extensions"
        case .camera: "Camera Extensions"
        case .driver: "Driver Extensions"
        case .endpointSecurity: "Endpoint Security Extensions"
        }
    }
}

extension ExtensionPoint.Kind {
    /// A switch that forms the whole body on purpose: Xcode's string extraction can miss the words of a switch
    /// expression assigned to a local `let`, and those words would then stay English in every language.
    var word: LocalizedStringResource {
        switch self {
        // What each point plugs into, as macOS names it. System Settings may list it under another category: it
        // lists Finder Sync under File Providers.
        case .finder: "Finder"
        case .fileProviders: "File Providers"
        case .sharing: "Sharing"
        case .widgets: "Widgets"
        // The feature's name, under a key of its own: the Duplicates page uses "Quick Look" as a command, and
        // some languages write the two differently (Swedish: Överblick for the feature, Överblicka for the command).
        case .quickLook: LocalizedStringResource("Quick Look (extension point)", defaultValue: "Quick Look")
        case .safari: "Safari"
        case .shortcuts: "Shortcuts and Siri"
        case .notifications: "Notifications"
        case .spotlight: "Spotlight"
        case .photos: "Photos Editing"
        case .messages: "Messages"
        case .network: "Network"
        case .audio: "Audio apps"
        case .quickActions: "Actions"
        // Services has a key of its own, since some languages name the category apart from the Services folder the
        // Plug-ins page lists (Ukrainian: Сервіси).
        case .passwords: "Password AutoFill"
        case .xcode: "Xcode Source Editor"
        case .photoProjects: "Photos Projects"
        case .smartCards: "Smart Card Readers"
        case .services: LocalizedStringResource("Services (extension point)", defaultValue: "Services")
        case .mail: "Mail"
        case .media: "Media Extensions"
        case .fileSystems: "File System Extensions"
        case .callDirectory: "Call Directory"
        case .contacts: "Contacts"
        case .singleSignOn: "Single Sign-On"
        }
    }
}
