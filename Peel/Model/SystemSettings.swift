import AppKit
import FinderSync
import PeelCore

/// A place of System Settings Peel opens. All of them open here, so `FrontmostApp` hears what each is opened for.
enum SystemSettings: Equatable {
    case fullDiskAccess
    case loginItems
    case finderExtensions
    case page(URL)

    func open(telling frontmost: FrontmostApp = .shared) {
        frontmost.peelOpens(self)
        switch self {
        case .fullDiskAccess: NSWorkspace.shared.open(FullDiskAccess.settingsURL)
        case .loginItems: PrivilegedHelper.openLoginItemsSettings()
        case .finderExtensions: FIFinderSyncController.showExtensionManagementInterface()
        case .page(let address): NSWorkspace.shared.open(address)
        }
    }
}
