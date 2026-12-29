import PeelCore
import SwiftUI
import UniformTypeIdentifiers

extension MatchReason {
    var title: LocalizedStringResource {
        switch self {
        case .bundleIdentifier: "The app’s identifier"
        case .embeddedBundleIdentifier: "Helper or extension of the app"
        case .applicationGroup: "A group the app belongs to"
        case .bundleIdentifierPrefix: "Starts with the identifier of the app or of something inside it"
        case .name: "Same name as the app"
        case .teamIdentifier: "Starts with the same maker’s team ID"
        case .vendorPrefix: "Starts with the same maker’s identifier"
        case .namePrefix: "Starts with the app’s name"
        case .launchdJob: "Runs a program inside the app"
        case .jobNamingTheApp: "Names the app and runs a program its maker signed"
        case .programOfTheAppsJob: "Run by a background job of the app"
        case .linksToTheApp: "Leads to a tool inside the app"
        case .leadsToTheApp: "Leads to the app"
        case .nativeMessagingHost: "Lets a browser extension run a program inside the app"
        case .installerReceipt: "The app’s installer receipt"
        case .homebrewReceipt: "The app’s Homebrew receipt"
        case .leadsIntoItsHomebrewReceipt: "Leads into the app’s Homebrew receipt"
        case .homebrewCask: "Listed by the Homebrew cask"
        case .managedByTheApp: "Managed by the app"
        case .updaterDownloads: "Where the app’s updater keeps its downloads"
        case .namedByTheApp: "Named by the app’s own files"
        case .documentedByItsMaker: "Documented by the maker of the app"
        case .inItsMakersFolder: "In its maker’s folder, and no other app of that maker is installed"
        }
    }
}

extension Greeting {
    var title: LocalizedStringResource {
        switch self {
        case .morning: "Good morning"
        case .afternoon: "Good afternoon"
        case .evening: "Good evening"
        case .birthday: "Happy birthday, Peel!"
        }
    }
}

extension FileKind {
    var title: LocalizedStringResource {
        switch self {
        case .any: "Any kind"
        case .documents: "Documents"
        case .images: "Images"
        case .movies: "Movies"
        case .audio: "Audio"
        case .archives: "Archives"
        case .diskImages: "Disk images"
        }
    }
}

extension SearchLocation.Kind {
    /// The name of an item's kind, shown in the column beside its path. A path like
    /// `/var/folders/…/C/dev.warp.Warp-Stable` says little on its own, while "Caches" says what would be lost.
    /// ByHost preferences are shown as "Preferences": the path already shows the difference.
    var title: LocalizedStringResource {
        switch self {
        case .applicationSupport: "Application Support"
        case .applicationScripts: "Application Scripts"
        case .caches: LocalizedStringResource("Caches (Library folder)", defaultValue: "Caches")
        case .containers, .safariWebApps: "Container"
        case .groupContainers: "Group Container"
        case .preferences, .preferencesByHost: "Preferences"
        case .savedApplicationState: "Saved Windows"
        case .recentDocuments: "Recent Documents"
        case .logs: LocalizedStringResource("Logs (Library folder)", defaultValue: "Logs")
        case .httpStorages: "Web Storage"
        case .webKit: "WebKit Data"
        case .cookies: "Cookies"
        case .launchAgents: "Launch Agent"
        case .launchDaemons: "Launch Daemon"
        case .privilegedHelperTools: "Helper Tool"
        case .startupItems: "Startup Item"
        case .plugIns: "Plug-in"
        case .frameworks: "Framework"
        case .receipts: "Installer Receipt"
        case .homebrewReceipt: "Homebrew Receipt"
        case .library: "Library Folder"
        case .temporaryItems: "Temporary Files"
        case .codeSignClones: "Copy of the App"
        case .commandLineTools: "Command-Line Tool"
        case .shellCompletions: "Shell Completion"
        case .applicationLinks: "Alias"
        case .nativeMessagingHosts: "Browser Extension Helper"
        case .elsewhere: "Elsewhere"
        case .sharedFolder: "Shared Folder"
        case .hiddenHomeFiles: "Hidden Item"
        case .homeFolder: "Home Folder"
        }
    }

    var symbolName: String {
        switch self {
        case .applicationSupport: "folder"
        case .applicationScripts: "applescript"
        case .caches: "archivebox"
        case .temporaryItems: "hourglass"
        case .codeSignClones: "square.on.square"
        case .commandLineTools, .shellCompletions: "terminal"
        case .applicationLinks: "link"
        case .nativeMessagingHosts: "puzzlepiece.extension"
        case .elsewhere: "mappin.and.ellipse"
        case .containers, .groupContainers, .safariWebApps: "shippingbox"
        case .preferences, .preferencesByHost: "gearshape"
        case .savedApplicationState: "macwindow"
        case .recentDocuments: "clock.arrow.circlepath"
        case .logs: "doc.text"
        case .httpStorages, .webKit, .cookies: "globe"
        case .launchAgents, .launchDaemons: "gearshape.2"
        case .privilegedHelperTools: "lock.shield"
        case .startupItems: "power"
        case .plugIns: "powerplug"
        case .frameworks: "books.vertical"
        case .receipts: "doc.text.below.ecg"
        case .homebrewReceipt: "mug"
        case .library: "building.columns"
        case .sharedFolder: "person.2"
        case .hiddenHomeFiles: "eye.slash"
        case .homeFolder: "house"
        }
    }
}

extension HelperModel {
    /// The helper's state in the words Settings shows beside it.
    var stateWords: LocalizedStringResource {
        if let changing { return changing.progress }
        guard hasChecked, let standing else { return "Checking…" }
        return switch standing {
        case .notAnswering: "Not answering"
        case .ready: "Installed"
        case .waitingForApproval: "Waiting to be allowed"
        case .notInstalled where isRegisteredByAnotherCopy: "Installed by another copy of Peel"
        case .notInstalled: "Not installed"
        case .tooOld: "Needs a newer Peel"
        }
    }
}

extension HelperModel.Action {
    var progress: LocalizedStringResource {
        switch self {
        case .install: "Installing…"
        case .repair: "Repairing…"
        case .uninstall: "Uninstalling…"
        }
    }
}

extension UninstallsItself {
    var warning: Text { uninstaller.warning(of: app.name) }
}

extension UninstallsItself.Uninstaller {
    func warning(of app: String) -> Text {
        switch self {
        case .logsOut(let command?):
            Text("Once \(app) leaves the Applications folder, its own service uninstalls it: it logs this Mac out of your account and deletes its settings, which History can’t bring back. Write down your account number first, or run the app’s own uninstaller instead: `\(command)`.")
        case .logsOut(nil):
            Text("Once \(app) leaves the Applications folder, its own service uninstalls it: it logs this Mac out of your account and deletes its settings, which History cannot bring back. Before it goes, write down your account number.")
        case .deletesTheApp:
            Text("Once \(app) leaves the Applications folder, its own uninstaller opens and asks for an administrator’s password. If you continue there, it deletes the app, even from the Trash, and its system files, which History can’t bring back.")
        case .removesItsComponents:
            Text("Once \(app) leaves the Applications folder, its own uninstaller opens and asks to remove the components it keeps in the system. If you continue there, it deletes them, which History can’t bring back.")
        case .deletesItsSuite:
            Text("Once \(app) leaves the Applications folder, the cleanup BlueStacks installs runs as an administrator. It deletes the other BlueStacks app if it is still in the Applications folder and the data BlueStacks keeps for every account in /Users/Shared, which History cannot bring back, and signs you out of now.gg unless BlueAI is installed.")
        case .uninstallsWithoutAsking:
            Text("Once \(app) leaves the Applications folder, its own service uninstalls it as an administrator, without asking: it deletes its system files and can delete the app from the Trash too, which History cannot bring back. Then NoMachine Uninstall opens and asks for an administrator password to delete the accounts NoMachine made.")
        case .watchedByAJob:
            Text("Moving \(app) to the Trash starts a program that waits for it to leave. Peel leaves that program and the file that starts it in place so it can finish, and History cannot bring back anything it removes.")
        }
    }
}

extension CommandToRunFirst {
    /// What `app` may have changed in the Mac's own settings, and the command that undoes it, said before it goes.
    func note(for app: String) -> Text {
        switch undoes {
        case .chargingLimit:
            Text("\(app) may have paused charging on this Mac at a limit. Before it goes, run `\(command)`, which turns charging back on and removes its tools from /usr/local/bin.")
        case .packetCaptureAccess:
            Text("ChmodBPF from \(app) lets members of the access_bpf group capture the network traffic of this Mac. Before \(app) goes, run `\(command)`, which removes ChmodBPF and the access_bpf group.")
        }
    }

    /// The same, said above the command on its own line.
    func noteAboveItsCommand(for app: String) -> LocalizedStringResource {
        switch undoes {
        case .chargingLimit:
            "\(app) may have paused charging on this Mac at a limit. Before it goes, run this command, which turns charging back on and removes its tools from /usr/local/bin."
        case .packetCaptureAccess:
            "ChmodBPF from \(app) lets members of the access_bpf group capture the network traffic of this Mac. Before \(app) goes, run this command, which removes ChmodBPF and the access_bpf group."
        }
    }
}

extension AdministratorCommand {
    /// Said after a command that runs `sudo`, on an account that isn't an administrator's.
    static var note: Text {
        Text("This account is not an administrator, so an administrator runs this command, or you run it after `su` and the short name of an administrator.")
    }
}

extension PreferenceBackup.Restored {
    /// What a Put Back of saved settings that didn't put everything back says after its title.
    static func saidAfterIncomplete(clearedSome: Bool) -> String {
        clearedSome
            ? String(localized: "The settings that didn’t go back were cleared first, so the app starts them from scratch. The copy is still here to try again.")
            : String(localized: "Part of the copy was not put back, because it could not be read or holds settings Peel leaves alone, so those settings stay as they are now. The rest went back.")
    }
}

extension PermissionStep {
    /// The card's title: the deed, in a few words.
    var title: LocalizedStringResource {
        switch self {
        case .turnOnFullDiskAccess: "Turn on Full Disk Access"
        case .reopenForFullDiskAccess: "Reopen Peel to finish"
        case .fullDiskAccessStillOff: "Full Disk Access is still off"
        case .checkFullDiskAccess: "Check \(String(localized: HomeModel.Permission.fullDiskAccess.title)) in System Settings"
        case .installTheHelper: "Install the Peel helper"
        case .allowTheHelper: "Allow the Peel helper"
        case .helperStillWaiting: "The Peel helper is still waiting"
        case .helperWaitingAfterARestart: "Still waiting after a restart"
        case .repairTheHelper: "The Peel helper is not answering"
        case .helperOfAnotherCopy: "Another copy of Peel installed the helper"
        case .helperTooOld: "A newer Peel has run on this Mac"
        case .appManagementRefused(let app?): "macOS did not let Peel move \(app)"
        case .appManagementRefused(nil): "macOS did not let Peel move an app"
        case .homebrewRefused(let app?): "macOS did not let Homebrew change \(app)"
        case .homebrewRefused(nil): "macOS did not let Homebrew change an app"
        }
    }

    /// What to do once the button is clicked, starting from what macOS shows then, in its words on `release`.
    func line(on release: Release) -> LocalizedStringResource? {
        let fullDiskAccess = MacOSName.kept(HomeModel.Permission.fullDiskAccess.title)
        let bypass = MacOSName.kept(MacOSName.bypassSystemProtections)
        let quitAndReopen = MacOSName.kept(MacOSName.quitAndReopen)
        return switch self {
        case .turnOnFullDiskAccess where release == .macOS27Point3:
            "Click \(fullDiskAccess) and turn on Peel, or add it with +.\nWhen macOS offers folders, click \(bypass), then \(MacOSName.kept(MacOSName.turnOnFullDiskAccess))."
        case .turnOnFullDiskAccess: "In the list that opens, turn on Peel. If macOS asks, click \(quitAndReopen)."
        case .reopenForFullDiskAccess: "If you turned on \(fullDiskAccess), macOS gives it to Peel only after Peel reopens."
        case .fullDiskAccessStillOff: "If you chose folders, Peel still cannot look in the Trash. Try again and click \(bypass)."
        case .checkFullDiskAccess: nil
        case .installTheHelper(.administrator): "It moves what needs an administrator. macOS asks you to allow it once."
        case .installTheHelper(.peelAsks): "It moves what needs an administrator. Peel first asks for an administrator name and password."
        case .installTheHelper(.macOSAsks): "It moves what needs an administrator. macOS asks for an administrator name and password."
        case .allowTheHelper where release == .macOS27Point3:
            "In the list that opens, under \(MacOSName.kept(MacOSName.backgroundAppActivity)), turn on the switch beside Peel."
        case .allowTheHelper: "In the list that opens, turn on the switch beside Peel."
        case .helperStillWaiting: "If the switch beside Peel is already on, restart your Mac."
        case .helperWaitingAfterARestart(isAdministrator: true):
            "If the switch beside Peel is on, run the command below in Terminal, then restart.\nIt also turns on every background item you turned off."
        case .helperWaitingAfterARestart(isAdministrator: false):
            "If the switch beside Peel is on, run the command below in Terminal, enter an administrator name and password, then restart.\nIt also turns on every background item you turned off."
        case .repairTheHelper: "Repair installs the helper that matches this version of Peel."
        case .helperOfAnotherCopy: "This copy cannot use it. Open the copy that installed it."
        case .helperTooOld: "The helper of this older version no longer does anything. Update Peel to use it."
        case .appManagementRefused, .homebrewRefused:
            "Turn on Peel under \(MacOSName.kept(HomeModel.Permission.appManagement.title)), or add it with +. Then click \(quitAndReopen) and try again."
        }
    }

    /// The card's button, or nil where the card has none: the row then keeps its own.
    var button: LocalizedStringResource? {
        switch self {
        case .turnOnFullDiskAccess, .fullDiskAccessStillOff, .appManagementRefused, .homebrewRefused:
            "Open System Settings"
        case .reopenForFullDiskAccess: "Reopen Peel"
        case .installTheHelper: "Install"
        case .allowTheHelper, .helperStillWaiting, .helperWaitingAfterARestart: "Open Login Items & Extensions"
        case .repairTheHelper: "Repair"
        case .checkFullDiskAccess, .helperOfAnotherCopy, .helperTooOld: nil
        }
    }

    /// A button that offers again what the person may have done already, so it does not stand out.
    var isButtonQuiet: Bool {
        switch self {
        case .helperStillWaiting, .helperWaitingAfterARestart: true
        default: false
        }
    }

    /// The command to copy into Terminal, under the line, which turns on the background items of every app.
    var command: String? {
        switch self {
        case .helperWaitingAfterARestart(let isAdministrator): isAdministrator ? "sudo sfltool resetbtm" : "sfltool resetbtm"
        default: nil
        }
    }
}

/// Names of buttons and places of macOS that a step names, each a key of its own, in the words macOS shows.
enum MacOSName {
    static let quitAndReopen = LocalizedStringResource(
        "Quit & Reopen (macOS button)", defaultValue: "Quit & Reopen",
        comment: "A button of macOS, in the words macOS shows in this language."
    )
    static let bypassSystemProtections = LocalizedStringResource(
        "Bypass System Protections (macOS button)", defaultValue: "Bypass System Protections",
        comment: "A button of macOS, in the words macOS shows in this language."
    )
    static let turnOnFullDiskAccess = LocalizedStringResource(
        "Turn On Full Disk Access (macOS button)", defaultValue: "Turn On Full Disk Access",
        comment: "A button of macOS, in the words macOS shows in this language."
    )
    static let backgroundAppActivity = LocalizedStringResource(
        "Background App Activity (macOS section)", defaultValue: "Background App Activity",
        comment: "A section of Login Items & Extensions in System Settings, in the words macOS shows in this language."
    )

    static let fileProviders = LocalizedStringResource(
        "File Providers (macOS category)", defaultValue: "File Providers",
        comment: "A category of extensions in Login Items & Extensions in System Settings, in the words macOS shows in this language."
    )

    /// `name` with spaces and hyphens that do not break and a word joiner between its letters, which no hyphenation
    /// splits, so a line never splits the name of something macOS shows.
    static func kept(_ name: LocalizedStringResource) -> String {
        String(localized: name).replacingOccurrences(of: " ", with: "\u{00A0}").replacingOccurrences(of: "-", with: "\u{2011}")
            .map(String.init).joined(separator: "\u{2060}")
    }

    /// `text` with the names in it written as macOS writes them, without what `kept(_:)` adds, for what is read aloud.
    static func spoken(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{2060}", with: "").replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{2011}", with: "-")
    }
}

extension String {
    /// This path or command with spaces that do not break, so a line never splits it.
    var keptWhole: String {
        replacingOccurrences(of: " ", with: "\u{00A0}")
    }
}

extension HomeModel.AppManagementRefusal {
    func sentence(on release: PermissionStep.Release) -> String {
        let day = day.formatted(date: .long, time: .omitted)
        return release == .macOS26
            ? String(localized: "macOS did not let Peel move \(app) to the Trash on \(day).")
            : String(localized: "macOS did not let Homebrew change \(app) on \(day).")
    }
}

extension TeamRegistry.Change {
    /// What the change can mean and what to do about it, with the developer `named` when Peel knows who signs the app
    /// now.
    func explanation(named name: String?) -> String {
        if current.isEmpty {
            return String(localized: "It was first seen signed by team \(previous). A copy someone has changed looks like this, and so does one built from source. If you did not expect this, get the app again from its maker.")
        }
        guard let name else {
            return String(localized: "It was first seen signed by team \(previous), and is signed by team \(current) now. A maker can change teams, as after a sale, but a copy someone rebuilt looks the same. If you did not expect this, get the app again from its maker.")
        }
        return String(localized: "It was first seen signed by team \(previous), and is signed by \(name), team \(current), now. A maker can change teams, as after a sale, but a copy someone rebuilt looks the same. If you did not expect this, get the app again from its maker.")
    }
}

extension LeftInTheSystem {
    /// What `app` leaves in macOS's own settings folders once it goes, with what a rule for `sudo` among it allows.
    func whatStays(after app: String) -> Text {
        let places = paths.formatted(.list(type: .and))
        let leaves = if let rule = ruleForSudo {
            Text("\(app) leaves \(places) on this Mac after it goes, which only an administrator can remove. \(rule) is a rule that lets anyone run the programs it names as an administrator, without a password.")
        } else {
            Text("\(app) leaves \(places) on this Mac after it goes, which only an administrator can remove.")
        }
        return holdingTheIDOfThisMac.reduce(leaves) { said, place in
            Text("\(said)\n\n\(Text("\(place) holds the ID and alias \(app) gave this Mac, and removing it deletes them for good. To keep them for when you install \(app) again, back them up first."))")
        }
    }

    var step: Text {
        paths.count == 1 ? Text("To remove it, run `\(command)`.") : Text("To remove them, run `\(command)`.")
    }
}

extension TrustedRoot {
    /// What stops the Mac trusting the certificate, as its maker or Apple says; `app` names the app whose menu it is.
    func step(in app: String) -> LocalizedStringResource {
        switch step {
        case .command(let command): "To stop trusting it, run `\(command)` first."
        case .menu(let menu): "To stop trusting it, choose \(menu) in \(app) first."
        case .keychainAccess:
            "To stop trusting it, open the certificate whose name begins with \(certificate) in Keychain Access and change its trust settings."
        }
    }

    /// The step that is a command, said above the command on its own line.
    static let stepAboveItsCommand: LocalizedStringResource = "To stop trusting it, run this command first."
}

extension DataInsideTheApp {
    var goesToTheTrash: LocalizedStringResource {
        "\(appName) keeps your data inside the app itself, so it goes to the Trash too."
    }

    var isDeletedByHomebrew: LocalizedStringResource {
        "\(appName) keeps your data inside the app itself, so Homebrew deletes that too."
    }

    var stepToKeepIt: LocalizedStringResource {
        "To keep it, Control-click the app in Finder, choose Show Package Contents, and copy the folder \(folder) somewhere else first."
    }

    var whatTheMoveDoes: [LocalizedStringResource] { [goesToTheTrash, stepToKeepIt] }

    var whatHomebrewDoes: [LocalizedStringResource] { [isDeletedByHomebrew, stepToKeepIt] }
}

extension FolderHomebrewDeletes {
    var whatHomebrewDoes: [LocalizedStringResource] {
        let place = folder.abbreviatedPath
        let deletes: LocalizedStringResource = if let added {
            "Homebrew deletes the whole folder \(place), with what was added to it or changed in it since it was installed: \(RemovalFailureAlert.listedItems(added))."
        } else {
            "Homebrew deletes the whole folder \(place), with anything you added to it or changed in it."
        }
        return [deletes, "Copy what you want to keep somewhere else first."]
    }
}

extension LeftByHomebrew {
    var whatHomebrewDeletesToo: [LocalizedStringResource] {
        dataInsideItsApps.flatMap(\.whatHomebrewDoes) + folders.flatMap(\.whatHomebrewDoes)
    }
}

extension Uninstallation {
    var whatHomebrewDeletesToo: [LocalizedStringResource] {
        (dataInsideTheApp(moving: [app.url])?.whatHomebrewDoes ?? [])
            + foldersHomebrewDeletes.flatMap(\.whatHomebrewDoes)
    }
}

/// What Peel says beside a kernel extension it lists.
enum KernelExtensionNotes {
    static func lines(onAppleSilicon: Bool = HostArchitecture.isAppleSilicon) -> [String] {
        let restart = String(localized: "Once you have removed this, run `kmutil rebuild` in Terminal, confirm the changes it lists, and allow the rebuild when macOS asks. macOS stops loading it after the Mac restarts.")
        guard onAppleSilicon else { return [restart] }
        // On Apple silicon a kernel extension is installed only once the startup disk's security is Reduced Security.
        return [restart, String(localized: "If you set the startup disk’s security to Reduced Security to install it, it stays that way until you choose Full Security again: in the Recovery app, choose Utilities > Startup Security Utility.")]
    }
}

extension GuardRefusal {
    /// Why Peel never moves the item, in words for the person who asked to move it.
    var explanation: LocalizedStringResource {
        switch self {
        case .exclusionsNotKnown: "Peel won’t move this until it can read your exclusions."
        case .excluded: "Peel won’t move this: your exclusions in Settings keep it where it is."
        case .staysItself: "Peel won’t move this folder itself, since macOS expects to find it. What is inside it can go."
        case .protectedLocation: "Peel won’t move this: it is part of macOS, or inside something Peel protects."
        case .inUsrLocal: "Peel will not move this: /usr/local holds files of other programs, and from there Peel moves only the links an app made and the records Homebrew keeps."
        case .holdsProtectedData: "Peel won’t move this: something Peel protects is inside, such as a keychain or a wallet."
        case .inTheCloud(.cloud): "Peel won’t move this: it syncs to your other devices through iCloud or another app, and moving it to the Trash would also remove it from them."
        case .inTheCloud(.app(let app, let marker)):
            "Peel won’t move this: it is in a folder \(app.name) syncs to your other devices (its marker is \(marker.abbreviatedPath)), and moving it to the Trash would also remove it from them."
        case .holdsDocuments: "Peel won’t move this: an app’s documents are inside."
        case .holdsALibrary: "Peel won’t move this: a photo, music, or video library is inside."
        case .holdsWorkKeptInACache: "Peel won’t move this: an app keeps work inside that exists nowhere else, such as an editor’s local history."
        case .couldNotLookInside: "Peel won’t move this: macOS wouldn’t let Peel look inside to make sure nothing Peel protects, such as a library or a wallet, is there."
        case .tooManyToLookThrough: "Peel did not move this: a folder inside holds too many items for a quick look, and Peel did not look through all of it, so it cannot tell whether something it protects, such as a library or a wallet, is there."
        case .diskDidNotAnswer: "Peel did not move this: the disk it is on did not answer."
        }
    }

    /// The same above several items that share the reason.
    var explanationForSeveral: LocalizedStringResource {
        switch self {
        case .exclusionsNotKnown: "Peel will not move these until it can read your exclusions."
        case .excluded: "Peel will not move these: your exclusions in Settings keep them where they are."
        case .staysItself: "Peel will not move these folders themselves, since macOS expects to find them. What is inside them can go."
        case .protectedLocation: "Peel will not move these: they are part of macOS, or inside something Peel protects."
        case .inUsrLocal: "Peel will not move these: /usr/local holds files of other programs, and from there Peel moves only the links an app made and the records Homebrew keeps."
        case .holdsProtectedData: "Peel will not move these: something Peel protects is inside each, such as a keychain or a wallet."
        case .inTheCloud(.cloud): "Peel will not move these: they sync to your other devices through iCloud or another app, and moving them to the Trash would also remove them from those devices."
        case .inTheCloud(.app(let app, let marker)):
            "Peel will not move these: they are in a folder \(app.name) syncs to your other devices (its marker is \(marker.abbreviatedPath)), and moving them to the Trash would also remove them from those devices."
        case .holdsDocuments: "Peel will not move these: the documents of an app are inside each."
        case .holdsALibrary: "Peel will not move these: a photo, music, or video library is inside each."
        case .holdsWorkKeptInACache: "Peel will not move these: an app keeps work inside each that exists nowhere else, such as the local history of an editor."
        case .couldNotLookInside: "Peel will not move these: macOS would not let Peel look inside them to make sure nothing Peel protects, such as a library or a wallet, is there."
        case .tooManyToLookThrough: "Peel did not move these: a folder inside each holds too many items for a quick look, and Peel did not look through all of it, so it cannot tell whether something it protects, such as a library or a wallet, is there."
        case .diskDidNotAnswer: "Peel did not move these: the disk they are on did not answer."
        }
    }
}

extension TrashFailure.Reason {
    /// What went wrong with one item of a removal, in words for the user who asked to move it.
    var explanation: String {
        explanation(in: nil)
    }

    /// The explanation read from `bundle`, or from the main bundle when it is nil.
    func explanation(in bundle: Bundle?) -> String {
        switch self {
        case .guarded(let refusal?): refusal.explanation.resolved(in: bundle)
        case .guarded(nil): String(localized: "Peel won’t move this: it is protected, or your exclusions in Settings keep it where it is.", bundle: bundle)
        case .changedSinceScan: String(localized: "It changed after Peel looked at it. Scan again to review it.", bundle: bundle)
        case .changeNotKnown: String(localized: "Peel couldn’t read it in time to see whether it changed after Peel looked at it. Scan again to review it.", bundle: bundle)
        case .claimedSinceScan: String(localized: "Peel couldn’t confirm it is still nobody’s: an installed app may claim it now. Scan again to review it.", bundle: bundle)
        case .lastCopy: String(localized: "The copy Peel was keeping has changed or moved since the scan, so this one may be the last, and Peel left it. Scan again to review it.", bundle: bundle)
        case .notTheSameBytes: String(localized: "Read again, it does not hold the same bytes as the copy Peel was keeping, so Peel left it.", bundle: bundle)
        case .keptCopyNotRead: String(localized: "Peel could not read the copy it was keeping, so this one may be the last, and Peel left it. Scan again to review it.", bundle: bundle)
        case .notPermitted: String(localized: "macOS did not allow it and did not say why. Drag it to the Trash in Finder.", bundle: bundle)
        case .needsAnAdministrator:
            String(localized: "It needs administrator access. Drag it to the Trash in Finder, which asks for an administrator name and password, and can delete it for good.", bundle: bundle)
        case .needsAPermission: String(localized: "macOS did not allow it and did not say why. Home shows which permissions Peel is missing.", bundle: bundle)
        case .locked: String(localized: "It is locked. In Finder, choose File > Get Info and deselect Locked, then try again.", bundle: bundle)
        case .folderLocked: String(localized: "The folder it is in is locked. In Finder, choose File > Get Info for that folder and deselect Locked, then try again.", bundle: bundle)
        case .needsHelper: String(localized: "It needs administrator access, which the Peel helper provides. Settings > Helper says what the helper needs.", bundle: bundle)
        case .movedWithoutATrace: String(localized: "It is in the Trash, but macOS didn’t say where, so it can only be put back from Finder.", bundle: bundle)
        case .somethingElseMoved(let name): String(localized: "Something else was at that path by the time it moved. It is in the Trash as \(name), and Finder can put it back.", bundle: bundle)
        case .historyUnreadable: String(localized: "Peel couldn’t read History, and it moves nothing it can’t put back.", bundle: bundle)
        case .historyCannotBeWritten(let problem?): problem.explanation(in: bundle)
        case .historyCannotBeWritten(nil): String(localized: "Peel couldn’t write to History then, and it moves nothing it can’t put back.", bundle: bundle)
        case .peelRemovesItself: String(localized: "Peel is removing itself, so it moves nothing else meanwhile.", bundle: bundle)
        case .heldOpen(let processes):
            String(localized: "It is in use by \(processes.formatted(.list(type: .and))). Quit \(processes.formatted(.list(type: .and))), then try again.", bundle: bundle)
        case .heldOpenByAJob(let processes) where processes.count > 1:
            String(localized: "It is in use by \(processes.formatted(.list(type: .and))). Quit \(processes.formatted(.list(type: .and))), or stop them in Background Items (View > Background Items) if they have no window, then try again.", bundle: bundle)
        case .heldOpenByAJob(let processes):
            String(localized: "It is in use by \(processes.formatted(.list(type: .and))). Quit \(processes.formatted(.list(type: .and))), or stop it in Background Items (View > Background Items) if it has no window, then try again.", bundle: bundle)
        case .heldOpenWithoutADockIcon(let processes) where processes.count > 1:
            String(localized: "It is in use by \(processes.formatted(.list(type: .and))), which have no icon in the Dock. Quit them in Activity Monitor, then try again.", bundle: bundle)
        case .heldOpenWithoutADockIcon(let processes):
            String(localized: "It is in use by \(processes.formatted(.list(type: .and))), which has no icon in the Dock. Quit it in Activity Monitor, then try again.", bundle: bundle)
        case .peelRunsFromIt: String(localized: "Peel itself runs from here, and only Remove Peel, in Settings > General, removes Peel.", bundle: bundle)
        case .heldByAnotherAccount(let processes) where processes.count > 1:
            String(localized: "It is in use by \(processes.formatted(.list(type: .and))), which run as another account or as the system, so neither you nor Peel can quit them. Stop them in Background Items, or with the uninstaller of their app, then try again.", bundle: bundle)
        case .heldByAnotherAccount(let processes):
            String(localized: "It is in use by \(processes.formatted(.list(type: .and))), which runs as another account or as the system, so neither you nor Peel can quit it. Stop it in Background Items, or with the uninstaller of its app, then try again.", bundle: bundle)
        case .openForAnotherUser(let processes) where processes.count > 1:
            String(localized: "It is in use by \(processes.formatted(.list(type: .and))) in another user’s account on this Mac. Quit them in that account, then try again.", bundle: bundle)
        case .openForAnotherUser(let processes):
            String(localized: "It is in use by \(processes.formatted(.list(type: .and))) in another user’s account on this Mac. Quit it in that account, then try again.", bundle: bundle)
        case .heldByABuildTool(let tools):
            String(localized: "It is in use by \(tools.formatted(.list(type: .and))). Run \(BuildDaemon.stopCommands(for: tools).map { "`\($0)`" }.formatted(.list(type: .and))), then try again.", bundle: bundle)
        case .inUseAsAnInputSource:
            String(localized: "It is in use as an input source. In System Settings > Keyboard > Text Input, click Edit beside Input Sources, select it and click Remove, then try again.", bundle: bundle)
        case .inUseByMacOS(let processes):
            String(localized: "macOS is using it right now, through \(processes.formatted(.list(type: .and))), so it stays where it is.", bundle: bundle)
        case .attachedDiskImage:
            String(localized: "It is a disk image that is open right now. Eject it, then try again.", bundle: bundle)
        case .attachedImagesNotKnown:
            String(localized: "It is a disk image, and Peel could not tell whether it is open right now, so it stays where it is. Try again.", bundle: bundle)
        case .stillLeadsTo(let target):
            String(localized: "It is a link that still leads to \(URL(filePath: target).abbreviatedPath), and from this folder the Peel helper removes only links that lead nowhere.", bundle: bundle)
        case .noTrashOnThisDisk:
            String(localized: "Your home folder is on another disk, and macOS keeps no Trash for you on this one until the Peel helper makes it. Set up the helper in Settings, then try again.", bundle: bundle)
        case .noRoomOnItsDisk:
            String(localized: "Its disk is full, with no room left even to move it to the Trash. Make some room on that disk, then try again.", bundle: bundle)
        case .diskNotConnected:
            String(localized: "The disk it is on is no longer connected. Connect it, then scan again.", bundle: bundle)
        case .linkOnTheWay:
            String(localized: "A folder on its way is now a link to another place, so Peel left it. Scan again to review it.", bundle: bundle)
        case .failed(let message): FixedSentence.translated(message, in: bundle)
        }
    }

    /// The explanation above `count` items that share the reason: the one for one item, or the one for several.
    func explanation(for count: Int) -> String {
        explanation(for: count, in: nil)
    }

    func explanation(for count: Int, in bundle: Bundle?) -> String {
        count > 1 ? explanationForSeveral(in: bundle) ?? explanation(in: bundle) : explanation(in: bundle)
    }

    /// The explanation in the alert Remove Peel shows once Peel is in the Trash and quitting: a step that leads into
    /// Peel, or to trying again, becomes the step in Finder.
    func explanationOncePeelIsGone(for count: Int, in bundle: Bundle?) -> String {
        let several = count > 1
        switch self {
        case .needsAPermission:
            return Self.notPermitted.explanation(for: count, in: bundle)
        case .needsHelper:
            return several
                ? String(localized: "They need administrator access. Drag them to the Trash in Finder, which asks for an administrator name and password.", bundle: bundle)
                : String(localized: "It needs administrator access. Drag it to the Trash in Finder, which asks for an administrator name and password.", bundle: bundle)
        case .locked:
            return several
                ? String(localized: "They are locked. In Finder, choose File > Get Info for each and deselect Locked, then drag them to the Trash.", bundle: bundle)
                : String(localized: "It is locked. In Finder, choose File > Get Info and deselect Locked, then drag it to the Trash.", bundle: bundle)
        case .folderLocked:
            return several
                ? String(localized: "The folder each is in is locked. In Finder, choose File > Get Info for that folder and deselect Locked, then drag them to the Trash.", bundle: bundle)
                : String(localized: "The folder it is in is locked. In Finder, choose File > Get Info for that folder and deselect Locked, then drag it to the Trash.", bundle: bundle)
        case .heldOpen(let processes), .heldOpenByAJob(let processes), .heldOpenWithoutADockIcon(let processes):
            let names = processes.formatted(.list(type: .and))
            return several
                ? String(localized: "They are in use by \(names). Quit \(names), then drag them to the Trash in Finder.", bundle: bundle)
                : String(localized: "It is in use by \(names). Quit \(names), then drag it to the Trash in Finder.", bundle: bundle)
        default:
            return explanation(for: count, in: bundle)
        }
    }

    /// The explanation written for several items, or nil when the one for one item reads the same above any number.
    private func explanationForSeveral(in bundle: Bundle?) -> String? {
        switch self {
        case .guarded(let refusal?): refusal.explanationForSeveral.resolved(in: bundle)
        case .guarded(nil): String(localized: "Peel will not move these: they are protected, or your exclusions in Settings keep them where they are.", bundle: bundle)
        case .changedSinceScan: String(localized: "They changed after Peel looked at them. Scan again to review them.", bundle: bundle)
        case .changeNotKnown: String(localized: "Peel could not read them in time to see whether they changed after Peel looked at them. Scan again to review them.", bundle: bundle)
        case .claimedSinceScan: String(localized: "Peel could not confirm they still belong to nobody: an installed app may claim them now. Scan again to review them.", bundle: bundle)
        case .lastCopy: String(localized: "The copies Peel was keeping have changed or moved since the scan, so these may be the last ones, and Peel left them. Scan again to review them.", bundle: bundle)
        case .notTheSameBytes: String(localized: "Read again, they do not hold the same bytes as the copies Peel was keeping, so Peel left them.", bundle: bundle)
        case .keptCopyNotRead: String(localized: "Peel could not read the copies it was keeping, so these may be the last ones, and Peel left them. Scan again to review them.", bundle: bundle)
        case .notPermitted: String(localized: "macOS did not allow them and did not say why. Drag them to the Trash in Finder.", bundle: bundle)
        case .needsAnAdministrator:
            String(localized: "They need administrator access. Drag them to the Trash in Finder, which asks for an administrator name and password, and can delete them for good.", bundle: bundle)
        case .locked: String(localized: "They are locked. In Finder, choose File > Get Info for each and deselect Locked, then try again.", bundle: bundle)
        case .folderLocked: String(localized: "The folder each is in is locked. In Finder, choose File > Get Info for that folder and deselect Locked, then try again.", bundle: bundle)
        case .needsHelper: String(localized: "They need administrator access, which the Peel helper provides. Settings > Helper says what the helper needs.", bundle: bundle)
        case .movedWithoutATrace: String(localized: "They are in the Trash, but macOS did not say where, so they can only be put back from Finder.", bundle: bundle)
        case .somethingElseMoved(let name): String(localized: "Something else was at those paths by the time they moved. Each is in the Trash as \(name), and Finder can put it back.", bundle: bundle)
        case .heldOpen(let processes):
            String(localized: "They are in use by \(processes.formatted(.list(type: .and))). Quit \(processes.formatted(.list(type: .and))), then try again.", bundle: bundle)
        case .heldOpenByAJob(let processes) where processes.count > 1:
            String(localized: "They are in use by \(processes.formatted(.list(type: .and))). Quit \(processes.formatted(.list(type: .and))), or stop them in Background Items (View > Background Items) if they have no window, then try again.", bundle: bundle)
        case .heldOpenByAJob(let processes):
            String(localized: "They are in use by \(processes.formatted(.list(type: .and))). Quit \(processes.formatted(.list(type: .and))), or stop it in Background Items (View > Background Items) if it has no window, then try again.", bundle: bundle)
        case .heldOpenWithoutADockIcon(let processes) where processes.count > 1:
            String(localized: "They are in use by \(processes.formatted(.list(type: .and))), which have no icon in the Dock. Quit them in Activity Monitor, then try again.", bundle: bundle)
        case .heldOpenWithoutADockIcon(let processes):
            String(localized: "They are in use by \(processes.formatted(.list(type: .and))), which has no icon in the Dock. Quit it in Activity Monitor, then try again.", bundle: bundle)
        case .heldByAnotherAccount(let processes) where processes.count > 1:
            String(localized: "They are in use by \(processes.formatted(.list(type: .and))), which run as another account or as the system, so neither you nor Peel can quit them. Stop them in Background Items, or with the uninstaller of their app, then try again.", bundle: bundle)
        case .heldByAnotherAccount(let processes):
            String(localized: "They are in use by \(processes.formatted(.list(type: .and))), which runs as another account or as the system, so neither you nor Peel can quit it. Stop it in Background Items, or with the uninstaller of its app, then try again.", bundle: bundle)
        case .openForAnotherUser(let processes) where processes.count > 1:
            String(localized: "They are in use by \(processes.formatted(.list(type: .and))) in the account of another user on this Mac. Quit those programs in that account, then try again.", bundle: bundle)
        case .openForAnotherUser(let processes):
            String(localized: "They are in use by \(processes.formatted(.list(type: .and))) in the account of another user on this Mac. Quit that program in that account, then try again.", bundle: bundle)
        case .heldByABuildTool(let tools):
            String(localized: "They are in use by \(tools.formatted(.list(type: .and))). Run \(BuildDaemon.stopCommands(for: tools).map { "`\($0)`" }.formatted(.list(type: .and))), then try again.", bundle: bundle)
        case .inUseAsAnInputSource:
            String(localized: "They are in use as input sources. In System Settings > Keyboard > Text Input, click Edit beside Input Sources, select each and click Remove, then try again.", bundle: bundle)
        case .inUseByMacOS(let processes):
            String(localized: "macOS is using them right now, through \(processes.formatted(.list(type: .and))), so they stay where they are.", bundle: bundle)
        case .attachedDiskImage: String(localized: "They are disk images that are open right now. Eject them, then try again.", bundle: bundle)
        case .attachedImagesNotKnown:
            String(localized: "They are disk images, and Peel could not tell whether they are open right now, so they stay where they are. Try again.", bundle: bundle)
        case .stillLeadsTo(let target):
            String(localized: "They are links that still lead to \(URL(filePath: target).abbreviatedPath), and from this folder the Peel helper removes only links that lead nowhere.", bundle: bundle)
        case .noRoomOnItsDisk:
            String(localized: "They are on a disk that is full, with no room left even to move them to the Trash. Make some room on that disk, then try again.", bundle: bundle)
        case .diskNotConnected: String(localized: "They are on a disk that is no longer connected. Connect it, then scan again.", bundle: bundle)
        case .linkOnTheWay:
            String(localized: "A folder on their way is now a link to another place, so Peel left them. Scan again to review them.", bundle: bundle)
        case .failed(let message): FixedSentence(message)?.wordsForSeveral?.resolved(in: bundle)
        case .needsAPermission, .historyUnreadable, .historyCannotBeWritten, .peelRemovesItself, .peelRunsFromIt,
             .noTrashOnThisDisk: nil
        }
    }
}

extension CouldNotShow {
    /// Why the window couldn't show this app, with its path.
    var explanation: String {
        reason.explanation(at: url)
    }
}

extension AppInspector.Unreadable {
    /// Why the bundle at `url` couldn't be read as an app, with its path.
    func explanation(at url: URL) -> String {
        let path = url.abbreviatedPath
        return switch self {
        case .gone: String(localized: "\(path) isn’t there anymore.")
        case .notAnApp: String(localized: "\(path) isn’t an app.")
        case .noInfo: String(localized: "\(path) has no Info.plist, the file that says what an app is, so Peel can’t read it as one.")
        case .infoClosed: String(localized: "Permissions keep your account from reading the Info.plist in \(path), so Peel can’t read it as an app.")
        case .infoKeptByPrivacy: String(localized: "macOS keeps Peel from reading the Info.plist in \(path). Allow Peel in System Settings > Privacy & Security > Files and Folders, or give it Full Disk Access.")
        case .infoKeptEvenWithFullDiskAccess: String(localized: "macOS keeps Peel from reading the Info.plist in \(path) even with Full Disk Access, so Peel cannot read it as an app.")
        case .infoDamaged: String(localized: "The Info.plist in \(path) isn’t a property list Peel can read, so Peel can’t read it as an app.")
        case .builtForAnotherPlatform: String(localized: "\(path) is built for another Apple platform, not for the Mac, so Peel has nothing to uninstall.")
        case .didNotAnswer: String(localized: "The disk that holds \(path) did not answer in time, so Peel cannot read it as an app.")
        }
    }
}

extension FileProblem {
    /// `sentence`, then why the file at `url` couldn't be read or saved.
    func said(after sentence: String, about url: URL) -> String {
        [sentence, why(about: url)].joinedAsSentences()
    }

    /// `sentence`, its Markdown read, then why the file at `url` couldn't be read or saved.
    func said(after sentence: AttributedString, about url: URL) -> AttributedString {
        [sentence, AttributedString(why(about: url))].joinedAsSentences()
    }

    private func why(about url: URL) -> String {
        switch self {
        case .notAFile: String(localized: "Something other than a file, such as a folder, is where the file should be.")
        case .tooLarge: String(localized: "The file is larger than Peel ever writes it, so Peel doesn’t read it.")
        case .damaged: String(localized: "The file’s contents aren’t in a form Peel can read.")
        case .aLink: String(localized: "It is a link, so Peel reads the file it leads to but does not write over it.")
        case .failed(let error): String(localized: "macOS answered: \(error.description(of: url))")
        }
    }
}

extension FileProblem? {
    /// `sentence`, then why the file at `url` couldn't be read or saved, when that is known.
    func said(after sentence: String, about url: URL) -> String {
        self?.said(after: sentence, about: url) ?? sentence
    }

    /// What the Shell and SSH tabs say when Peel's own settings file at `url` can't be read.
    func peelsSettingsUnreadable(at url: URL) -> String {
        said(after: String(localized: "Peel’s settings file couldn’t be read."), about: url)
    }
}

extension FileProblem {
    /// What the Shell and SSH tabs say when Peel's own settings file at `url` couldn't be saved.
    func peelsSettingsNotSaved(at url: URL) -> String {
        said(after: String(localized: "Peel couldn’t save its settings file."), about: url)
    }
}

extension AppLibrary {
    /// `sentence`, then why Peel can't read its list of app folders, when Peel knows.
    func unreadableListOfFolders(saying sentence: String) -> String {
        whyListOfFoldersUnreadable.said(after: sentence, about: foldersFile)
    }

    /// That the folders couldn't be saved, then why, when Peel knows.
    var foldersNotSaved: String {
        whyFoldersNotSaved.said(after: String(localized: "Peel couldn’t save the app folders."), about: foldersFile)
    }
}

extension OrphanLibrary {
    /// What an alert says when the list of orphaned files that belong to an app or a tool couldn't be changed, and
    /// why.
    func ownersNotSaved(_ why: FileProblem?) -> String {
        let said = owners == nil
            ? String(localized: "Peel cannot read its list of the orphaned files you said belong to an app or a tool, so it lists them all until it can or you start the list over in Settings > Exclusions.")
            : String(localized: "Nothing changed.")
        return why.said(after: said, about: OrphanOwners.defaultURL)
    }
}

extension ExclusionsStore {
    /// That nothing moves while the list can't be read, then why it can't, when Peel knows.
    var nothingMovesUntilRead: String {
        exclusions.whyUnreadable.said(after: String(localized: "Peel removes nothing and puts nothing back until it can read your exclusions or you start the list over in Settings."), about: file)
    }
}

extension RemovalHistoryStore {
    func nothingMovesUntilRead(_ why: FileProblem) -> String {
        why.said(after: String(localized: "Peel removes nothing until it can read History or you start it over, so that everything it moves can be put back."), about: historyFile)
    }
}

extension PreferenceBackup.NotSaved {
    /// Why a copy of an app's settings couldn't be made, as a sentence of its own.
    var sentence: String {
        switch self {
        case .noUsableIdentifier: String(localized: "The app has no identifier Peel can name a copy after.")
        case .noAnswer(let domain): String(localized: "macOS did not answer when Peel asked for the settings of \(domain).")
        case .notExported(let domain): String(localized: "macOS could not copy the settings of \(domain).")
        case .noFolder(let why):
            why.said(after: String(localized: "Peel couldn’t make a folder for the copy."), about: PreferenceBackup.defaultDirectory)
        }
    }
}

extension PreferenceBackup.CopyUnreadable {
    /// Why the copy in `folder` couldn't be read, as a sentence of its own.
    func sentence(about folder: URL) -> String {
        switch self {
        case .folderUnreadable(let why): why.said(after: String(localized: "Peel couldn’t open the copy’s folder."), about: folder)
        case .noSettings: String(localized: "The copy holds no settings file.")
        case .notAPropertyList: String(localized: "The copy’s settings files aren’t in a form Peel can read.")
        }
    }
}

extension GitConfig.Refusal? {
    /// What the Git tab says when Git didn't make a change.
    var sentence: String {
        switch self {
        case .said(let words)? where !words.isEmpty:
            [String(localized: "Git refused the change."), String(localized: "Git said: \(words)")].joinedAsSentences()
        case .noAnswer?: String(localized: "Git didn’t answer, so nothing changed.")
        default: String(localized: "Git refused the change.")
        }
    }
}

extension HistoryWriteProblem {
    /// What keeps History from being written, and that nothing moves meanwhile, read from `bundle`, or from the main
    /// bundle when it is nil.
    func explanation(in bundle: Bundle? = nil) -> String {
        switch self {
        case .folderNotWritable(let folder):
            String(localized: "This account cannot write to \(folder.abbreviatedPath), where Peel keeps History. Peel removes nothing until it can.", bundle: bundle)
        case .diskFull(let free, let needed):
            String(localized: "The disk with the Peel folder has \(free.formatted(.byteCount(style: .file))) free, and History needs \(needed.formatted(.byteCount(style: .file))). Peel removes nothing until there is room.", bundle: bundle)
        case .noRoomLeft(let folder):
            String(localized: "The disk that holds \(folder.abbreviatedPath) has no room left for Peel to write down each move. Peel removes nothing until there is room.", bundle: bundle)
        case .freeSpaceNotKnown(let folder):
            String(localized: "macOS did not say how much room is free on the disk that holds \(folder.abbreviatedPath). Peel removes nothing until it knows.", bundle: bundle)
        case .journalUnreadable(let journal):
            String(localized: "Something Peel cannot use stands at \(journal.abbreviatedPath), where it writes down each move. Peel removes nothing until it is gone.", bundle: bundle)
        case .journalNotWritable(let journal):
            String(localized: "This account cannot write \(journal.abbreviatedPath), where Peel writes down each move. Peel removes nothing until it can.", bundle: bundle)
        case .lockClosed(let lock):
            String(localized: "This account cannot open \(lock.abbreviatedPath), which keeps two programs from writing History at once. Peel removes nothing until it can.", bundle: bundle)
        case .aLink(let link):
            String(localized: "\(link.abbreviatedPath) is a link, and Peel keeps History only in files of its own. Peel removes nothing until the link is gone.", bundle: bundle)
        }
    }
}

extension Leftover {
    /// What a row says of a leftover that is a symbolic link, whose move leaves the place it leads to.
    static func linkNote(leadingTo place: URL) -> String {
        String(localized: "A link to \(place.abbreviatedPath). Moving it moves the link, not what it leads to.")
    }

    /// What a row says of a file whose app stays: why Peel left it unselected, or, once it is selected, whose it is.
    static func staysNote(with apps: String, isSelected: Bool) -> String {
        // Two literals, so the string catalog finds both.
        isSelected
            ? String(localized: "Selected, though it belongs to \(apps), which Peel leaves in place.")
            : String(localized: "Not selected: it stays with \(apps).")
    }

    /// What a row says of a job's file whose job launchd has loaded from it.
    static var loadedJobNote: String {
        String(localized: "Loaded in the background, so it can run until it moves or you stop it in Background Items.")
    }
}

extension PrivacyReset.Result {
    /// What became of a reset asked for from an app's page, in the words the page shows under its buttons.
    func outcome(for app: String) -> LocalizedStringResource {
        guard let explanation else {
            return "Privacy permissions were reset. \(app) asks you again the next time it needs them."
        }
        return "Privacy permissions weren’t reset. \(explanation)"
    }

    /// Why the app's privacy permissions were not reset, or nil when they were.
    var explanation: String? {
        switch self {
        case .reset: nil
        case .notKnownToTheSystem: String(localized: "macOS did not recognize the app. If it has access to anything, such as the camera, you can turn it off in System Settings > Privacy & Security.")
        case .refused: String(localized: "Peel never resets them for this app.")
        case .failed(let message): message.isEmpty ? String(localized: "macOS didn’t say why.") : String(localized: "macOS reported: \(message)")
        case .couldNotAsk(let message): FixedSentence.translated(message)
        }
    }
}

extension ProjectArtifacts.Refusal {
    /// Why a chosen folder can't be searched for projects. It is shown where the folder was chosen, rather
    /// than as an empty list.
    var explanation: String {
        switch self {
        case .tooBroad: String(localized: "A whole home folder or disk is too much to search. Choose the folder your projects are in.")
        case .systemFolder: String(localized: "It is a folder that macOS or every account uses, not a folder of projects. Choose the folder your projects are in.")
        case .inTheCloud(.cloud): String(localized: "It is in a folder that syncs to your other devices through iCloud or another app, which Peel leaves to that app.")
        case .inTheCloud(.app(let app, let marker)):
            String(localized: "It is in a folder \(app.name) syncs to your other devices (its marker is \(marker.abbreviatedPath)), which Peel leaves to that app.")
        case .unreachable(let problem): problem.explanation
        case .inAPackage: String(localized: "It is an app or another package, or inside one, and what is inside belongs to it.")
        case .neverSearched(.hidden(let name)):
            String(localized: "Peel doesn’t look for projects in \(name) or anything inside it, since apps and tools keep their own files in hidden folders.")
        case .neverSearched(.library):
            String(localized: "Peel doesn’t look for projects in a Library folder or anything inside it, since apps keep their data there.")
        case .neverSearched(.filledBy(let folder, let tool)):
            String(localized: "Peel doesn’t look for projects in \(folder) or anything inside it, since \(tool) fills it with what it installs.")
        case .insideAnotherFolder(let folder): String(localized: "It is inside \(folder.abbreviatedPath), which is already on the list.")
        case .holdsAnotherFolder(let folder): String(localized: "It holds \(folder.abbreviatedPath), which is already on the list. Remove that one first.")
        }
    }

    /// Why `count` chosen folders that share the reason can't be searched: the words for one, or those for several.
    func explanation(for count: Int) -> String {
        count > 1 ? explanationForSeveral ?? explanation : explanation
    }

    /// The explanation written for several folders, or nil when the one for one reads the same above any number.
    private var explanationForSeveral: String? {
        switch self {
        case .systemFolder: String(localized: "They are folders that macOS or every account uses, not folders of projects. Choose the folder your projects are in.")
        case .inTheCloud(.cloud): String(localized: "They are in folders that sync to your other devices through iCloud or another app, which Peel leaves to that app.")
        case .inTheCloud(.app(let app, let marker)):
            String(localized: "They are in a folder \(app.name) syncs to your other devices (its marker is \(marker.abbreviatedPath)), which Peel leaves to that app.")
        case .unreachable(let problem): problem.explanationForSeveral
        case .inAPackage: String(localized: "They are apps or other packages, or inside one, and what is inside a package belongs to it.")
        case .insideAnotherFolder(let folder): String(localized: "They are inside \(folder.abbreviatedPath), which is already on the list.")
        case .holdsAnotherFolder(let folder): String(localized: "They hold \(folder.abbreviatedPath), which is already on the list. Remove that one first.")
        case .tooBroad, .neverSearched: nil
        }
    }
}

extension DuplicateFinder.Refusal {
    /// Why a chosen folder isn't scanned for duplicates, shown where the folder was chosen and with the result.
    var explanation: String {
        switch self {
        case .protected: String(localized: "Peel protects what is there, and never moves it.")
        case .library: String(localized: "It is your Library, or a folder in it, where apps keep their data.")
        case .mediaFolder(.music): String(localized: "It is the folder where the Music app keeps its media, or a folder in it.")
        case .mediaFolder(.tv): String(localized: "It is the folder where the TV app keeps its media, or a folder in it.")
        case .readOnlyDisk: String(localized: "It is on a disk that can only be read, so nothing there could move to the Trash.")
        case .inAPackage: String(localized: "It is an app or another package, or inside one, and what is inside belongs to it.")
        case .outsideTheHome: String(localized: "It is outside your home folder, /Users/Shared, and the disks in /Volumes.")
        case .insideARepository: String(localized: "It is a repository, or sits inside one, and Peel leaves repositories alone.")
        case .unreachable(let problem): problem.explanation
        }
    }

    /// Why `count` chosen folders that share the reason aren't scanned: the words for one, or those for several.
    func explanation(for count: Int) -> String {
        count > 1 ? explanationForSeveral ?? explanation : explanation
    }

    /// The explanation written for several folders, or nil when the one for one reads the same above any number.
    private var explanationForSeveral: String? {
        switch self {
        case .library: String(localized: "They are your Library, or folders in it, where apps keep their data.")
        case .mediaFolder(.music): String(localized: "They are the folder where the Music app keeps its media, or folders in it.")
        case .mediaFolder(.tv): String(localized: "They are the folder where the TV app keeps its media, or folders in it.")
        case .readOnlyDisk: String(localized: "They are on a disk that can only be read, so nothing there could move to the Trash.")
        case .inAPackage: String(localized: "They are apps or other packages, or inside one, and what is inside a package belongs to it.")
        case .outsideTheHome: String(localized: "They are outside your home folder, /Users/Shared, and the disks in /Volumes.")
        case .insideARepository: String(localized: "They are repositories, or sit inside one, and Peel leaves repositories alone.")
        case .unreachable(let problem): problem.explanationForSeveral
        case .protected: nil
        }
    }
}

extension UpdateFailure {
    /// Who Peel asked whether `app` has an update, and what came back instead of an answer.
    func explanation(about app: String) -> String {
        let asked = switch asked {
        case .appStore: String(localized: "Peel asked the App Store whether \(app) has an update.")
        case .server(let host): String(localized: "Peel asked \(host) whether \(app) has an update.")
        }
        let came = switch cause {
        case .noAnswer(let words): String(localized: "No answer came: \(words)")
        case .answered(let status):
            switch StatusMeaning(status: status) {
            case .nothingThere: String(localized: "It answered \(String(status)): nothing is at that address.")
            case .refused: String(localized: "It answered \(String(status)): access is refused.")
            case .tooManyRequests:
                String(localized: "It answered \(String(status)): it limits how often it answers, and asks Peel to wait.")
            case .serverError: String(localized: "It answered \(String(status)), an error on the server’s side.")
            case .other:
                String(localized: "It answered with HTTP status \(String(status)) instead of what Peel asked for.")
            }
        case .sentOnTo(let address):
            String(localized: "It sent Peel on to \(address), which isn’t https, so Peel didn’t follow.")
        case .tooLarge: String(localized: "It sent more than any update feed holds, so Peel stopped reading.")
        case .unreadable(let type?):
            String(localized: "What it sent, marked as \(Self.described(type)), isn’t an answer Peel can read.")
        case .unreadable(nil): String(localized: "What it sent isn’t an answer Peel can read.")
        case .olderThanFound(let version, let found):
            String(localized: "It answered \(version), older than the update to \(found) it offered before, so its catalog isn’t up to date yet.")
        case .unlistedAfterAnUpdate:
            String(localized: "It answered that it doesn’t list \(app), right after it offered an update, so Peel waits for a second answer.")
        }
        return [asked, came].joinedAsSentences()
    }

    /// A content type as macOS names it in the reader's language, or as the server wrote it when macOS doesn't know it.
    private static func described(_ type: String) -> String {
        UTType(mimeType: type).flatMap { $0.isDynamic ? nil : $0.localizedDescription } ?? type
    }
}

extension FolderReach {
    /// Why a chosen folder can't be reached.
    var explanation: String {
        switch self {
        case .diskNotConnected(let disk): String(localized: "It is on \(disk), a disk that isn’t connected now.")
        case .gone: String(localized: "It isn’t there anymore.")
        case .notAFolder: String(localized: "It isn’t a folder.")
        case .closed: String(localized: "Its permissions, or those of a folder on its way, keep your account out.")
        case .didNotAnswer: String(localized: "Its disk didn’t answer in time.")
        case .failed(let error): String(localized: "macOS couldn’t reach it: \(error.localizedDescription)")
        }
    }

    /// The same above several chosen folders that share the reason.
    var explanationForSeveral: String {
        switch self {
        case .diskNotConnected(let disk): String(localized: "They are on \(disk), a disk that is not connected now.")
        case .gone: String(localized: "They are not there anymore.")
        case .notAFolder: String(localized: "They are not folders.")
        case .closed: String(localized: "Their permissions, or those of a folder on their way, keep your account out.")
        case .didNotAnswer: String(localized: "They are on a disk that did not answer in time.")
        case .failed(let error): String(localized: "macOS could not reach them: \(error.localizedDescription)")
        }
    }
}

extension RestoreFailure {
    /// Why one item stayed in the Trash. Shown beside the item, since a batch can fail for several reasons.
    var explanation: String {
        switch self {
        case .missingFromTrash: String(localized: "It is no longer in the Trash, so there is nothing to put back.")
        case .alreadyThere: String(localized: "Something is already there, and Peel never replaces it.")
        case .emptyFolderInItsPlace:
            String(localized: "An empty folder was made here after this moved, often by the app that uses it. Quit that app, move the empty folder to the Trash, then put this back.")
        case .needsHelper: String(localized: "It needs administrator access, which the Peel helper provides. Settings > Helper says what the helper needs.")
        case .notAllowed(.excluded):
            String(localized: "Your exclusions in Settings keep Peel from putting anything back there. Take it off the list to put this back, or drag it out of the Trash in Finder.")
        case .notAllowed: String(localized: "Peel protects that place now, so it puts nothing back there. You can drag it out of the Trash in Finder.")
        case .diskDidNotAnswer: String(localized: "The disk it goes back to did not answer. Put it back once that disk is connected again.")
        case .notInATrash: String(localized: "It isn’t in the Trash where Peel put it, so Peel leaves it where it is.")
        case .notAllowedByTheHelper(let message): FixedSentence.translated(message)
        case .locked: String(localized: "It is locked. In Finder, choose File > Get Info and deselect Locked, then try again.")
        case .folderLocked:
            String(localized: "The folder it goes back to is locked. In Finder, choose File > Get Info for that folder and deselect Locked, then try again.")
        case .folderGone:
            String(localized: "The folder it goes back to isn’t there anymore. Put that folder back first, or drag this out of the Trash in Finder.")
        case .needsAppManagement:
            String(localized: "macOS lets Peel put back another developer’s app only with App Management. Allow Peel in System Settings > Privacy & Security > App Management, then try again.")
        case .notPermitted: String(localized: "macOS did not allow it and did not say why. You can drag it out of the Trash in Finder.")
        case .needsAPermission: String(localized: "macOS did not allow it and did not say why. Home shows which permissions Peel is missing.")
        case .needsFullDiskAccess:
            String(localized: "Without Full Disk Access, macOS lets the Peel app take out of the Trash only what it moved there itself. Allow Peel in System Settings > Privacy & Security > Full Disk Access, then try again.")
        case .failed(let message): FixedSentence.translated(message)
        case .replacementStays(let reason):
            [
                String(localized: "The version now in its place couldn’t move to the Trash first, so nothing changed."),
                reason.explanation,
            ].joinedAsSentences()
        case .changedOutsidePeel:
            String(localized: "The record of this item in History is not the one Peel wrote, so Peel leaves it in the Trash.")
        case .guardedPlace(let place):
            String(localized: "Peel cannot tell whether this item was in \(place.name) before it moved to the Trash, so it puts it back there only once you say so.")
        }
    }

    /// Why `count` items that share the reason stayed in the Trash: the words for one item, or those for several.
    func explanation(for count: Int) -> String {
        count > 1 ? explanationForSeveral ?? explanation : explanation
    }

    /// The explanation written for several items, or nil when the one for one item reads the same above any number.
    private var explanationForSeveral: String? {
        switch self {
        case .missingFromTrash: String(localized: "They are no longer in the Trash, so there is nothing to put back.")
        case .alreadyThere: String(localized: "Something is already in the place of each, and Peel never replaces what is there.")
        case .emptyFolderInItsPlace:
            String(localized: "An empty folder was made in the place of each after they moved, often by the app that uses it. Quit that app, move the empty folders to the Trash, then put these back.")
        case .needsHelper: String(localized: "They need administrator access, which the Peel helper provides. Settings > Helper says what the helper needs.")
        case .notAllowed(.excluded):
            String(localized: "Your exclusions in Settings keep Peel from putting anything back there. Take that exclusion off the list to put these back, or drag them out of the Trash in Finder.")
        case .notAllowed: String(localized: "Peel protects those places now, so it puts nothing back there. You can drag them out of the Trash in Finder.")
        case .diskDidNotAnswer: String(localized: "The disk they go back to did not answer. Put them back once that disk is connected again.")
        case .notInATrash: String(localized: "They are not in the Trash where Peel put them, so Peel leaves them where they are.")
        case .notAllowedByTheHelper(let message), .failed(let message):
            FixedSentence(message).flatMap(\.wordsForSeveral).map { String(localized: $0) }
        case .locked: String(localized: "They are locked. In Finder, choose File > Get Info for each and deselect Locked, then try again.")
        case .folderLocked:
            String(localized: "The folder each goes back to is locked. In Finder, choose File > Get Info for that folder and deselect Locked, then try again.")
        case .folderGone:
            String(localized: "The folder each goes back to is not there anymore. Put that folder back first, or drag these out of the Trash in Finder.")
        case .replacementStays(let reason):
            [
                String(localized: "The versions now in their places could not move to the Trash first, so nothing changed."),
                reason.explanation(for: 2),
            ].joinedAsSentences()
        case .changedOutsidePeel:
            String(localized: "The records of these items in History are not the ones Peel wrote, so Peel leaves them in the Trash.")
        case .guardedPlace(let place):
            String(localized: "Peel cannot tell whether these items were in \(place.name) before they moved to the Trash, so it puts them back there only once you say so.")
        case .notPermitted: String(localized: "macOS did not allow them and did not say why. You can drag them out of the Trash in Finder.")
        case .needsAppManagement, .needsAPermission, .needsFullDiskAccess: nil
        }
    }
}

extension RestoreFailure {
    /// The title of the alert after a Put Back of `asked` items that left `stayed` of them in the Trash.
    static func title(stayed: Int, of asked: Int) -> String {
        asked > 1 && stayed >= asked
            ? String(localized: "None of these could be put back.")
            : String(inflecting: "^[\(stayed) item](inflect: true) couldn’t be put back.")
    }
}

extension CloudRefusal {
    /// Why a file's local copy was not freed. Freeing deletes nothing, since the file stays in iCloud, so no
    /// way back is offered.
    var explanation: String {
        switch reason {
        case .gone: String(localized: "It isn’t there anymore.")
        case .editedSinceScan: String(localized: "It was edited after Peel looked at it, so Peel left it alone. Scan again to review it.")
        case .notDownloaded: String(localized: "Its download isn’t on this Mac anymore, so there is nothing to remove.")
        case .olderVersion: String(localized: "A newer version of it waits in iCloud, so Peel left the one on this Mac alone.")
        case .notUploaded: String(localized: "iCloud doesn’t have all of it yet, so removing its download could lose what isn’t uploaded.")
        case .inConflict: String(localized: "It has versions in conflict that iCloud hasn’t settled, so Peel left it alone.")
        case .syncPaused: String(localized: "Its syncing is paused, so iCloud may not have its newest version.")
        case .uploadFailed(let message): String(localized: "iCloud couldn’t upload it: \(message)")
        case .excluded: String(localized: "Excluded in Settings")
        case .inUse(let programs) where !programs.isEmpty:
            String(localized: "It is in use by \(programs.formatted(.list(type: .and))), so macOS couldn’t remove its download. Try again once nothing uses it.")
        case .inUse:
            String(localized: "macOS says it is in use, though no program of your account has it open, so its download couldn’t be removed. Try again later.")
        case .keptDownloaded: String(localized: "Keep Downloaded is on for it in Finder, so iCloud would download it again.")
        case .notRemovable: String(localized: "iCloud keeps this download on this Mac, so it can’t be removed.")
        case .hasSeveralNames:
            String(localized: "It, or a file inside it, has another name on this Mac, so iCloud keeps its download.")
        case .couldNotBeRead:
            String(localized: "Peel could not read all of it, so it cannot tell whether it changed and left it alone. Scan again to review it.")
        case .failed(let message): message
        }
    }

    /// Why `count` files that share the reason were not freed: the words for one file, or those for several.
    func explanation(for count: Int) -> String {
        count > 1 ? explanationForSeveral ?? explanation : explanation
    }

    /// The explanation written for several files, or nil when the one for one file reads the same above any number.
    private var explanationForSeveral: String? {
        switch reason {
        case .gone: String(localized: "They are not there anymore.")
        case .editedSinceScan: String(localized: "They were edited after Peel looked at them, so Peel left them alone. Scan again to review them.")
        case .notDownloaded: String(localized: "Their downloads are not on this Mac anymore, so there is nothing to remove.")
        case .olderVersion: String(localized: "A newer version of each waits in iCloud, so Peel left the ones on this Mac alone.")
        case .notUploaded: String(localized: "iCloud does not have all of each yet, so removing their downloads could lose what is not uploaded.")
        case .inConflict: String(localized: "They have versions in conflict that iCloud has not settled, so Peel left them alone.")
        case .syncPaused: String(localized: "Their syncing is paused, so iCloud may not have their newest versions.")
        case .uploadFailed(let message): String(localized: "iCloud could not upload them: \(message)")
        case .inUse(let programs) where !programs.isEmpty:
            String(localized: "They are in use by \(programs.formatted(.list(type: .and))), so macOS could not remove their downloads. Try again once nothing uses them.")
        case .inUse:
            String(localized: "macOS says they are in use, though no program of your account has them open, so their downloads could not be removed. Try again later.")
        case .keptDownloaded: String(localized: "Keep Downloaded is on for them in Finder, so iCloud would download them again.")
        case .notRemovable: String(localized: "iCloud keeps these downloads on this Mac, so they cannot be removed.")
        case .hasSeveralNames:
            String(localized: "They, or files inside them, have another name on this Mac, so iCloud keeps their downloads.")
        case .couldNotBeRead:
            String(localized: "Peel could not read all of each, so it cannot tell whether they changed and left them alone. Scan again to review them.")
        case .excluded, .failed: nil
        }
    }
}

extension RemovedElsewhere {
    /// Why a row of an app Peel never removes from its page stays where it is.
    var explanation: LocalizedStringResource {
        switch self {
        case .byRemovePeel: "Left alone: Peel removes itself only from Settings."
        case .byItsMaker(let uninstaller):
            if uninstaller.removedByHomebrew {
                "Left alone: uninstall it with Homebrew."
            } else {
                uninstaller.removes == nil ? "Left alone: use its own uninstaller." : "Left alone: this app is an uninstaller."
            }
        case .byYourOrganization(let agent):
            agent.dependsOnDeviceManagement
                ? "Left alone: \(agent.name) is removed by whoever installed it."
                : "Left alone: your organization manages this Mac with \(agent.name)."
        case .byFinder(let carried): Self.leftToFinder(carried)
        case .onceItsSystemExtensionsAreOff(let carried):
            carried.inAnAppInside.count == 1
                ? "Left alone: macOS runs \(carried.inAnAppInside.formatted(.list(type: .and))) for an app bundled inside this app. Turn it off first in System Settings > General > Login Items & Extensions."
                : "Left alone: macOS runs \(carried.inAnAppInside.formatted(.list(type: .and))) for an app bundled inside this app. Turn them off first in System Settings > General > Login Items & Extensions."
        }
    }

    private static func leftToFinder(_ carried: CarriedSystemExtensions) -> LocalizedStringResource {
        guard carried.isKnown else {
            return "Left alone: Peel cannot see which system extensions the app carries, and macOS removes those only when the app goes to the Trash in Finder."
        }
        let names = carried.names.formatted(.list(type: .and))
        let isOne = carried.names.count == 1
        // Only macOS 27 deletes a network extension in System Settings, as `systemSettingsDeletesThem` knows.
        guard carried.systemSettingsDeletesThem else {
            return isOne
                ? "Left alone: only macOS removes the system extension \(names), when the app goes to the Trash in Finder."
                : "Left alone: only macOS removes the system extensions \(names), when the app goes to the Trash in Finder."
        }
        return isOne
            ? "Left alone: only macOS removes the system extension \(names), when the app goes to the Trash in Finder. If it stays, delete it in System Settings > General > Login Items & Extensions > By Category > Network Extensions."
            : "Left alone: only macOS removes the system extensions \(names), when the app goes to the Trash in Finder. If they stay, delete them in System Settings > General > Login Items & Extensions > By Category > Network Extensions."
    }
}

extension HoldBack {
    /// Why Peel did not select an item, or leaves it where it is. It is shown in the note beside the row, with
    /// the reason for the match.
    var explanation: LocalizedStringResource {
        switch self {
        case .holdsRepository:
            "Not selected: there is a repository inside, so this folder may hold work that was committed and never pushed anywhere."
        case .trackedByGit:
            "Not selected: Git tracks files in this folder, so it is part of the project. Moving it would show them as deleted in Git."
        case .gitTrackingNotKnown:
            "Not selected: this folder is in a Git repository whose list of tracked files Peel couldn’t read, so it may be part of the project."
        case .gitTrackingNotReadInTime:
            "Not selected: reading which files Git tracks here took too long, so this folder may be part of the project. Rescan to try again."
        case .keepsItsSetup:
            "Not selected: it also keeps the options this build was set up with, which nothing else in the project holds."
        case .keepsWhatItDeployed:
            "Not selected: it also keeps the state of what this project deployed, which the next deployment reads to find the resources it made."
        case .markedOnlyByACacheTag:
            "Not selected: only a cache tag marks this folder, and Peel cannot tell what wrote it or whether it can be made again."
        case .usedByALaunchJob:
            "Not selected: a launch agent or daemon on this Mac runs something in this project, so it may need this folder even when it is not running."
        case .usedByARunningProgram:
            "Not selected: a program running now runs something in this project, so it may need this folder while it runs."
        case .installedWithoutALockfile:
            "Not selected: this project has no lockfile, so installing its packages again may bring other versions of them."
        case .launchJobsNotReadInTime:
            "Not selected: reading the launch agents and daemons on this Mac took too long, so one of them may need this folder. Rescan to try again."
        case .sharedWithEveryone:
            "Not selected: /Users/Shared belongs to every account on this Mac, so this may be another account’s."
        case .listedByAnotherPackage:
            "Not selected: another package installed on this Mac lists it too, so what that package installed may use it."
        case .holdsWhatOthersPut:
            "Not selected: the package made this folder, but something else put files in it, which may be another program’s or yours."
        case .namedLikeTheApp:
            "Not selected: only the name matches, and a folder here may be another program’s, holding work you rely on."
        case .makersAppsNotKnown:
            "Not selected: Spotlight could not say which other apps of this maker are on this Mac outside your Applications folders, which may use this too."
        case .holdsAnExclusion:
            "Left alone: something you excluded in Settings is inside, and moving this would take it along."
        case .notMeasured:
            "Not selected: this took too long to measure, so Peel doesn’t know how big it is or what is inside."
        case .diskDidNotAnswer:
            "Left alone: its disk did not answer, so Peel does not know what is there."
        case .couldNotBeRead:
            "Not selected: macOS kept Peel from reading inside."
        case .closedByPermissions:
            "Not selected: its own permissions keep your account out, which Full Disk Access does not change."
        case .couldNotLookInside:
            "Left alone: macOS kept Peel from looking inside, so Peel cannot tell whether it holds something it protects, such as a wallet or your documents."
        case .tooManyToLookThrough:
            "Not selected: a folder inside holds too many items to look through quickly. If you move it, Peel looks through it once first, and leaves it where it is if anything there is something Peel protects."
        case .tooManyToList:
            "Left alone: this folder holds too many items to read quickly, so nothing inside it is listed."
        case .goneAtNextStartup:
            "Left alone: macOS removes this at the next startup, and nothing else may move it."
        case .keptWhileTheAppRuns:
            "Not selected: the app is running and keeps this copy of itself while it runs."
        case .holdsDocuments:
            "Left alone: the app’s own Documents folder is inside and may hold what you made with it. Peel never removes that."
        case .holdsALibrary:
            "Left alone: a photo, music, or video library is inside, so Peel leaves this folder where it is."
        case .holdsAWallet:
            "Not selected: a wallet or a signing key is inside. Once the Trash is emptied, what it opens is gone for good unless you have a backup."
        case .holdsAPasswordDatabase:
            "Not selected: a password database or its key file is inside. Once the Trash is emptied, the passwords are gone for good unless you have a backup."
        case .isAWallet:
            "Not selected: this is a wallet or a signing key. Once the Trash is emptied, what it opens is gone for good unless you have a backup."
        case .isAPasswordDatabase:
            "Not selected: this is a password database or its key file. Once the Trash is emptied, the passwords are gone for good unless you have a backup."
        case .holdsLocalMail:
            "Not selected: it may hold mail kept only on this Mac, such as a local or POP account."
        case .holdsMessageHistory:
            "Not selected: it holds message history that may exist only on this Mac."
        case .holdsPasswordsOrCodes:
            "Not selected: it holds passwords or sign-in codes that may exist only on this Mac."
        case .holdsVPNConnections:
            "Not selected: it holds VPN connections, with their keys and certificates, that may exist only on this Mac."
        case .holdsSignIns:
            "Not selected: this holds a sign-in to a service, such as a token a tool saved when you logged in. Once the Trash is emptied, you’d sign in again."
        case .holdsTheIDOfThisMac:
            "Not selected: it holds the ID and alias the app gave this Mac, which cannot come back once deleted unless you backed them up."
        case .holdsTorrents:
            "Not selected: it holds your list of torrents and how far each one got."
        case .packageLeftMore:
            "Not selected: the package also left items outside the app. Package Receipts lists them only while this receipt is here."
        case .homebrewLeftMore:
            "Not selected: the folder Homebrew installed holds more than this app. Homebrew removes the rest only while this receipt is here."
        case .holdsWorkMadeWithTheApp:
            "Not selected: it holds what you made with the app, such as saved games, databases, or unsaved documents, which may exist only on this Mac."
        case .holdsSimulators:
            "Not selected: it holds the simulators of the app, with their apps and data."
        case .holdsVirtualMachines:
            "Not selected: it holds virtual machines or Windows bottles, with everything in them."
        case .holdsKeys:
            "Left alone: a wallet or a key Peel protects is inside, so Peel leaves this folder where it is."
        case .holdsWorkKeptInACache:
            "Left alone: an app keeps work inside that exists nowhere else, such as the local history of an editor."
        case .insideAnotherAppsFolder:
            "Not selected: only the name matches, and it sits inside a folder that belongs to macOS or to another installed app, which may be keeping it for itself."
        case .holdsAnotherAppsData:
            "Left alone: another app on this Mac keeps its own data inside, and moving this would take that data too."
        case .holdsTerraformState:
            "Not selected: it holds the state Terraform or OpenTofu keeps, the only copy with a local backend."
        case .holdsChangesSetAside:
            "Not selected: it holds copies of changes you had not staged, which a tool set aside while its hooks ran. One may be the only copy left."
        case .holdsScripts:
            "Not selected: it holds scripts you put there for the app to run, which may exist only on this Mac."
        case .holdsWhatAToolKeeps:
            "Not selected: a developer tool may still use what it keeps here, such as packages or model weights."
        case .holdsModels:
            "Not selected: this holds model weights or datasets, a long download to get back, and any you made or imported may exist only on this Mac."
        case .soundLibrary:
            "Not selected: GarageBand, Logic Pro, and MainStage use these sounds, and download them again only when you ask, which can take a long time."
        case .beyondTheHelper:
            "Left alone: only an administrator can move this, and the Peel helper cannot move it from here."
        case .onAReadOnlyDisk:
            "Left alone: this is on a disk that can only be read, so nothing can move it to the Trash."
        case .onADiskWithoutATrash:
            "Left alone: this is on a network disk, where macOS keeps no Trash. Finder can delete it there, at once and for good."
        case .locked:
            "Left alone: this is locked. In Finder, choose File > Get Info and deselect Locked, then rescan."
        case .inALockedFolder:
            "Left alone: the folder it is in is locked. In Finder, choose File > Get Info for that folder and deselect Locked, then rescan."
        case .leftToItsUninstaller:
            "Left alone: the app’s own uninstaller removes this once the app is in the Trash, and History can’t bring it back."
        case .neededWhenTheAppLeaves:
            "Left alone: a program that runs once the app is in the Trash needs this, so Peel leaves it where it is."
        case .sharedUpdater:
            "Not selected: one updater keeps all the apps of its maker up to date, and it removes itself once the last of them has gone."
        case .systemExtension:
            "Left alone: macOS removes this system extension only when its app goes to the Trash in Finder. If the app is gone, install it again, use the feature that needs the extension and allow it when macOS asks, then move the app to the Trash in Finder and restart."
        case .systemExtensionGoingAtRestart:
            "Left alone: macOS removes this system extension when your Mac restarts."
        case .deletableSystemExtension:
            "Left alone: only macOS removes this system extension. Delete it in System Settings > General > Login Items & Extensions > By Category > Network Extensions."
        case .systemExtensionOfAnAppInside:
            "Left alone: macOS installed this for an app inside another app, and moving that app does not remove it. While it is turned off, macOS does not run it."
        case .jobOfAnAppThatLeft:
            "Not selected: its app has left this Mac, but this job is still installed."
        case .programOfAJobOfAnAppThatLeft:
            "Not selected: its app has left this Mac, but the job that runs this program is still installed."
        case .jobOfTheMakerOfAnAppThatLeft:
            "Not selected: an app of its maker has left this Mac, but this job is still installed."
        case .programOfAJobOfTheMakerOfAnAppThatLeft:
            "Not selected: an app of its maker has left this Mac, but the job that runs this program is still installed."
        case .signInPlugIn:
            "Left alone: macOS may load this plug-in when someone logs in, and taking it away could keep anyone from logging in, so only its maker’s uninstaller removes it."
        case .loadedByOtherApps:
            "Not selected: other apps can load it on their own, such as music apps."
        case .keptByMacOS:
            "Not selected: macOS keeps this for its own services, which may be using it right now."
        case .usedByAnExtension:
            "Not selected: an extension or service that macOS runs for an app may be using this right now."
        case .openedFromMail:
            "Not selected: Mail keeps a copy here of each attachment you open, and one you edited may exist nowhere else."
        case .crashReport:
            "Not selected: a report macOS wrote when the app crashed, which its developer may still ask you for."
        case .inTheCloud:
            "Left alone: this syncs to your other devices through iCloud or another app, and moving it to the Trash would also remove it from them."
        case .keepsWhatTheOthersLack:
            "Left alone: this copy has Finder tags, a Finder comment, or a resource fork the others don’t, which moving it would lose."
        case .inAFolderYouKeep:
            "Left alone: you keep the copies here, as you chose in Scan Settings."
        case .keptDownloaded:
            "Not selected: Keep Downloaded is on for it in Finder, so iCloud downloads it again."
        case .inAnAppsICloudFolder:
            "Not selected: it is in an app’s own iCloud folder, which Finder may not show, and the app may expect to find it on this Mac."
        case .opensOnlyOnline:
            "Not selected: it holds passwords or a wallet’s keys, which open again only with an internet connection once the download is removed."
        case .inARepository:
            "Not selected: it is in a repository, so it may be part of a project’s work."
        case .openInAProgram:
            "Not selected: a program has this open right now, and may still be using it."
        case .attachedDiskImage:
            "Not selected: this disk image is open right now. Eject it first."
        case .attachedImagesNotKnown:
            "Not selected: Peel could not tell whether this disk image is open right now."
        case .changedRecently:
            "Not selected: this changed in the last day, so it may still be downloading."
        case .arrivedRecently:
            "Not selected: this arrived or changed in the last hour, so you may be installing from it now."
        case .mayStillBeResumed:
            "Not selected: a program that resumes downloads, such as a torrent client, may still finish this."
        case .writtenRecently:
            "Not selected: something wrote to this in the last 15 minutes, so a program may still be using it."
        case .serverStillListens:
            "Not selected: a server on this Mac still listens on the port this folder is named for, and keeps its uploads here."
        case .loadedByAnOpenShell:
            "Not selected: an open zsh loads completions from here as it needs them, and would lose them until it starts again."
        case .keptByAnApp:
            "Not selected: this is in a folder an app keeps, and the app may still need it."
        case .appIsRunning:
            "Not selected: the app is running and may install this update when it quits."
        case .notInstalledYet:
            "Not selected: the app has not installed this update yet, and would download it again."
        case .mayBeTheOnlyCopy:
            "Not selected: this isn’t an installed app’s installer and nothing shows where it was downloaded from, so it may be your only copy."
        case .encryptedImage:
            "Not selected: an encrypted disk image holds what you put in it."
        }
    }

    /// The explanation, with what the reason alone cannot say, such as the programs that hold the item open.
    func explanation(
        mayNeedFullDiskAccess: Bool = false,
        keptInStepBy keeper: SyncKeeper? = nil, openBy programs: [String] = [], keptBy tool: String? = nil
    ) -> LocalizedStringResource {
        if self == .couldNotBeRead, mayNeedFullDiskAccess {
            return "Not selected: macOS kept Peel from reading inside. Full Disk Access may let Peel see."
        }
        if self == .couldNotLookInside, mayNeedFullDiskAccess {
            return "Left alone: macOS kept Peel from looking inside, so Peel cannot tell whether it holds something it protects, such as a wallet or your documents. Full Disk Access may let Peel see."
        }
        if self == .openInAProgram, !programs.isEmpty {
            return "Not selected: it is open in \(programs.formatted(.list(type: .and))) right now, which may still be using it."
        }
        if self == .holdsWhatAToolKeeps, let tool {
            return "Left alone: \(tool) keeps this file in its own folder and looks for it there by name."
        }
        guard self == .inTheCloud, case .app(let app, let marker)? = keeper else { return explanation }
        return "Left alone: this is in a folder \(app.name) syncs to your other devices (its marker is \(marker.abbreviatedPath)), and moving it to the Trash would also remove it from them."
    }
}

extension OrphanConfidence {
    /// The strongest thing Peel can say about these files, in one line.
    var summary: Text {
        text(for: reasons.first)
    }

    /// The badge on a group's page, or nil when it would add nothing: the summary when Peel is unsure, or
    /// else how long nothing has changed there. That Peel saw the app leave is said in a line of its own, so a
    /// change after it left is told without it.
    var badge: Text? {
        if case .writtenAfterItLeft(_, let written) = reasons.first { return modified(written) }
        if level == .unsure { return summary }
        return reasons.first { if case .untouched = $0 { true } else { false } }.map(text(for:))
    }

    private func modified(_ date: Date) -> Text {
        Text("Modified \(date, format: .sinceNow), so something may still use these files")
    }

    private func text(for reason: Reason?) -> Text {
        guard let reason else { return Text("No installed app claims these") }
        return switch reason {
        case .running(let name):
            Text("\(name) is running now, so these may still be in use")
        case .leadsIntoAnAppThatIsGone:
            Text("These links lead into an app that is no longer there")
        case .onlyTheName(let name):
            Text("Only the name ties these to \(name), which Peel saw installed")
        case .namedLikeAnInstalledApp(let name):
            Text("Named like \(name), which is installed and may still use these files")
        case .writtenRecently(let date):
            modified(date)
        case .writtenAfterItLeft(let name, let written):
            Text("Modified \(written, format: .sinceNow), after Peel last saw \(name) installed, so something may still use these files")
        case .sameMakerStillInstalled:
            Text("An app from the same maker is still installed")
        case .appLeft(let name, let lastSeen):
            Text("Peel last saw \(name) installed \(lastSeen, format: .sinceNow)")
        case .untouched(let months):
            Text("Not modified in ^[\(months) month](inflect: true)")
        case .nothingClaimsIt:
            Text("No installed app claims these")
        case .installedForAnAppThatIsGone(let name):
            Text("macOS installed these for \(name), which is gone")
        case .startsAProgramThatIsGone:
            Text("These start a program that is no longer there")
        case .loadedByOtherApps:
            Text("Other apps can load these on their own, such as music apps")
        }
    }

    /// Orange only when Peel is unsure. Being sure is the usual case here and needs no color.
    var tint: Color? {
        level == .unsure ? .orange : nil
    }

    var systemImage: String {
        switch level {
        case .unsure: "exclamationmark.triangle"
        case .likely: "questionmark.circle"
        case .certain: "checkmark.seal"
        }
    }

}

extension URL {
    nonisolated var abbreviatedPath: String {
        (path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath
    }

    /// The whole path as Finder copies it: a folder's `path(percentEncoded:)` keeps the URL's slash at the end.
    var fullPath: String {
        let path = path(percentEncoded: false)
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}

extension Int64 {
    var byteCount: String {
        ByteCounts.string(for: self)
    }
}

/// Remembers formatted byte counts. Formatting one is the most expensive step in drawing a row, and a long
/// list redraws many rows at a time.
///
/// `ByteCountFormatter` is faster but writes different strings ("Zero KB" and "999 bytes" where the format
/// style writes "Zero kB" and "1 kB"), so the format style is kept and its answers are cached.
@MainActor
private enum ByteCounts {
    private static var known: [Int64: String] = [:]
    /// The most answers kept, enough for a long list. When full, the cache is emptied rather than left to
    /// grow without bound.
    private static let limit = 8192
    private static var watchesLocale = false

    static func string(for value: Int64) -> String {
        watchLocale()
        if let text = known[value] { return text }
        if known.count >= limit { known.removeAll(keepingCapacity: true) }
        let text = value.formatted(.byteCount(style: .file))
        known[value] = text
        return text
    }

    /// Empties the cache when the locale changes. Reading the locale on every call would cost more than the
    /// lookup it guards.
    private static func watchLocale() {
        guard !watchesLocale else { return }
        watchesLocale = true
        NotificationCenter.default.addObserver(
            forName: NSLocale.currentLocaleDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in known.removeAll(keepingCapacity: true) }
        }
    }
}

extension Int64? {
    /// The size, or "Unknown" when it is not known, such as for a folder that did not answer in time. An
    /// unknown size never reads as zero.
    var byteCount: String {
        self?.byteCount ?? String(localized: "Unknown")
    }
}

extension SizeTotal {
    /// What VoiceOver hears of a page's total once its scan ends, as the page's header says it, or nil when nothing
    /// is to move.
    var spoken: AttributedString? {
        !isNothing ? AttributedString(localized: "\(text) can be moved to the Trash") : nil
    }

    var text: String {
        switch reading {
        case .exactly(let size): size.byteCount
        case .atLeast(let size): String(localized: "Over \(size.byteCount)")
        case .unknown: String(localized: "Unknown")
        }
    }

    /// The form `text` is in, used as the view's identity: within one form the digits roll, while a change to
    /// or from a word, or "Over" coming or going, fades instead.
    var textKind: String {
        guard known > 0 else { return text }
        return isComplete ? "exact" : "over"
    }
}

extension Int {
    /// A count in compact form, such as "12K", for a lifetime total where six digits would not fit.
    var shortCount: String {
        formatted(.number.notation(.compactName))
    }
}

extension LocalizedStringResource {
    /// "Excluded in Settings", said of an app. It has its own key because in Spanish, French, Romanian,
    /// Polish, and Czech the words agree with the feminine word for an app. The plain key is said of a file,
    /// a folder, or a package.
    static let excludedApp = LocalizedStringResource(
        "Excluded in Settings (app)", defaultValue: "Excluded in Settings",
        comment: "Shown for an app the user excluded in Settings. Use the form that agrees with the word for an app."
    )
}

extension GuardedPlace {
    /// The place as a sentence names it.
    var name: String {
        switch self {
        case .desktop: String(localized: "Desktop")
        case .documents:
            String(localized: LocalizedStringResource(
                "Documents (folder)", defaultValue: "Documents",
                comment: "The Documents folder, named inside a sentence. Not the kind of file in File Search."
            ))
        case .downloads: String(localized: "Downloads")
        case .iCloudDrive: String(localized: "iCloud Drive")
        case .container(let identifier): String(localized: "the container of \(identifier)")
        case .groupContainer(let group): String(localized: "the group container \(group)")
        }
    }
}
