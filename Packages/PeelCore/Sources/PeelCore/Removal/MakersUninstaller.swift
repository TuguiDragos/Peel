public import Foundation
internal import PeelPrivileged

/// A security or management agent, a VPN, a backup app, or another app whose maker documents removing it with an
/// uninstaller of its own, or such an uninstaller itself. Moved from its place, what the product keeps in the system
/// and the settings that manage it would stay behind.
public struct MakersUninstaller: Sendable, Hashable {
    /// What the maker's page says to do.
    public enum Step: Sendable, Hashable {
        /// A command to run in Terminal.
        case command(String)
        /// An uninstaller to open.
        case uninstaller(URL)
        /// A command in the app's own windows or menus, so the app is what to open.
        case inTheApp(URL)
        /// The scripts the app runs when the Mac starts up, removed in `section` of its window, after which Peel moves
        /// the app like any other.
        case bootScriptsInTheApp(URL, section: String)
        /// An uninstaller that comes on the disk image the app came on rather than on the Mac.
        case onItsDiskImage
        /// An uninstaller the maker's page offers to download, which is not on the Mac.
        case fromTheMakersPage
        /// The script or uninstaller the maker's page names isn't where the maker puts it on this Mac.
        case notOnTheMac
        /// It is where the maker puts it, but nothing vouches for it: the app's seal broke, an account other than root
        /// can change it, or the app's team didn't sign it.
        case notTrusted
    }

    enum Documented: Sendable {
        /// A script to run in Terminal, after `runner` when the maker's page names one and before the words in
        /// `arguments`: where the maker puts it, or inside the app when the path is relative, so the command follows
        /// the app wherever it is. `leaves` is what it leaves in `/etc` or `/opt`, whoever runs it.
        case script(String, runner: String?, arguments: [String] = [], leaves: [String] = [])
        /// `step`, only while one of `paths`, which the product puts on the Mac besides the app, is there and no app in
        /// `alsoUsedBy` needs them. Otherwise the app is all there is to remove, and Peel moves it like any app.
        indirect case onlyWhile([String], Documented, alsoUsedBy: [String] = [])
        /// `step` from version `first` of the app on, the first its maker documents it for: an earlier version, or an
        /// app whose version is not known, follows the rules for any app.
        indirect case fromVersion(String, Documented)
        /// An uninstaller at the first of its places on the Mac, `~/` standing for the home, or else `otherwise`, and
        /// what it leaves in `/etc` or `/opt`.
        case uninstaller(String, or: String? = nil, otherwise: Step = .notOnTheMac, leaves: [String] = [])
        case uninstallerInsideTheApp(String)
        /// The app is the uninstaller, which removes the product named here and then itself.
        case itself(removing: String)
        case inTheApp
        /// The app removes, in `section` of its window, the scripts it runs when the Mac starts up, and then goes to
        /// the Trash like any other app.
        case bootScriptsInTheApp(section: String)
        /// The command in the app's own windows or menus while the app is there, and `step` once it is gone.
        indirect case inTheAppOtherwise(Documented)
        /// `brew uninstall --cask` while Homebrew may have installed the product as one of `casks`, and `step`
        /// otherwise; `keepingWhatItDeletes` when Homebrew keeps what `step` deletes.
        indirect case homebrewOtherwise(casks: [String], Documented, keepingWhatItDeletes: Bool = false)
        /// `step`, then `brew uninstall --cask` while Homebrew may have installed the product as one of `casks`;
        /// `byForce` when the cask runs a script that `step` removes, without which Homebrew stops.
        indirect case thenHomebrew(casks: [String], Documented, byForce: Bool = false)
        case onItsDiskImage
        case fromTheMakersPage
        /// The commands the maker's page gives, as it writes them, joined into one line by `&&`, or by `;` where one
        /// may find nothing to act on and the rest must still run.
        case command(String)
        /// The first script, run with `sudo`, with its own page while it is on the Mac, and the other one, with the
        /// product's page, when it is not.
        case scriptOnTheMac(String, page: String, otherwise: String)

        /// The step itself, past every condition it waits on.
        var withoutConditions: Documented {
            switch self {
            case .onlyWhile(_, let step, _), .fromVersion(_, let step): step.withoutConditions
            default: self
            }
        }

        /// The casks whose `brew uninstall --cask` the step names, under any condition.
        var casks: [String] {
            switch self {
            case .homebrewOtherwise(let casks, _, _), .thenHomebrew(let casks, _, _): casks
            case .onlyWhile(_, let step, _), .fromVersion(_, let step), .inTheAppOtherwise(let step): step.casks
            default: []
            }
        }

        static func homebrewOtherwise(
            cask: String, _ step: Documented, keepingWhatItDeletes: Bool = false
        ) -> Documented {
            .homebrewOtherwise(casks: [cask], step, keepingWhatItDeletes: keepingWhatItDeletes)
        }

        static func thenHomebrew(cask: String, _ step: Documented, byForce: Bool = false) -> Documented {
            .thenHomebrew(casks: [cask], step, byForce: byForce)
        }

        /// Whether `brew uninstall --cask` keeps what the maker's step deletes for good, under any condition: it does
        /// when it comes only after that step, and when the product says so.
        var homebrewKeepsWhatItDeletes: Bool {
            switch self {
            case .thenHomebrew: true
            case .homebrewOtherwise(_, _, let keeping): keeping
            case .onlyWhile(_, let step, _), .fromVersion(_, let step), .inTheAppOtherwise(let step):
                step.homebrewKeepsWhatItDeletes
            default: false
            }
        }

        /// What the step leaves in `/etc` or `/opt`, also when Homebrew runs the script in its place.
        var leaves: [String] {
            switch self {
            case .script(_, _, _, let leaves), .uninstaller(_, _, _, let leaves): leaves
            case .homebrewOtherwise(_, let step, _): step.leaves
            default: []
            }
        }

        /// The path inside the app of the script the step runs, under any condition or form around it.
        var scriptInsideTheApp: String? {
            switch withoutConditions {
            case .script(let path, _, _, _): path.hasPrefix("/") ? nil : path
            case .inTheAppOtherwise(let step), .homebrewOtherwise(_, let step, _), .thenHomebrew(_, let step, _):
                step.scriptInsideTheApp
            default: nil
            }
        }
    }

    public let maker: String
    public let step: Step
    /// The maker's page that says how to remove it.
    public let instructions: URL
    /// The product this app removes, when the app is the uninstaller itself rather than the product.
    public let removes: String?
    /// What the maker's step leaves in `/etc` or `/opt`, as far as any of it is on this Mac.
    public var leftBehind: LeftInTheSystem? = nil
    /// The setting of macOS its maker asks the person to change for the app, which stays changed once the app goes.
    public var changedSetting: ChangedSetting? = nil
    /// What removing the product deletes for good, as its maker warns or its uninstaller does, with whatever the person
    /// keeps there.
    public var deletesForGood: [String] = []
    /// The command that takes the product off Homebrew's list once the maker's step is done, while Homebrew may have
    /// installed it, since Homebrew's own steps leave what the maker's step removes.
    public var thenTakingOffHomebrew: String? = nil
    /// The team that signs the product and its uninstaller.
    public var team: String? = nil
    /// The app whose seal vouches for the script the step runs, when that script is inside it.
    public var appOfItsScript: URL? = nil
    /// The product has no app, so what its package put on the Mac goes only through this step.
    public var productHasNoApp = false
    /// The step is the uninstall command of Homebrew, which may have installed the product, in place of the step of its
    /// maker.
    public var removedByHomebrew = false

    /// How a maker names its apps: by identifier, or, for an app it ships without one, by where it puts it.
    enum Name: Sendable, ExpressibleByStringLiteral {
        case identifier(String)
        case place(String)
        /// A part outside the app, such as a job's label, never an app.
        case part(String)

        init(stringLiteral identifier: String) {
            self = .identifier(identifier)
        }
    }

    /// A product with the signing team and the identifiers its maker's own pages or its signed bundle give, the step
    /// and page of its maker's uninstall instructions, and the setting of macOS the maker asks to change for the app.
    /// An identifier names itself and any longer one after a dot.
    struct Product: Sendable {
        let team: String
        let identifiers: [Name]
        let maker: String
        var step: Documented
        let page: String
        let changedSetting: ChangedSetting?
        let deleting: [String]
        /// Parts under its identifiers that its maker's step leaves on purpose, which it does not name.
        let leaving: [String]

        init(
            _ team: String, _ identifiers: [Name], _ maker: String, _ step: Documented, _ page: String,
            asking changedSetting: ChangedSetting? = nil, deleting: [String] = [], leaving: [String] = []
        ) {
            self.team = team
            self.identifiers = identifiers
            self.maker = maker
            self.step = step
            self.page = page
            self.changedSetting = changedSetting
            self.deleting = deleting
            self.leaving = leaving
        }
    }

    /// What NTFSTool puts in place when it runs, under the names its own uninstall script removes.
    private static let helpersOfNTFSTool = [
        "/Library/LaunchDaemons/com.ntfstool.ntfsservice.plist",
        "/Library/LaunchDaemons/com.ntfsservice.helper.plist",
        "/Library/LaunchDaemons/com.apple.ntfs.system.plist",
        "/Library/PrivilegedHelperTools/com.apple.ntfs.system-helper",
    ]

    /// What NTFSTool Pro puts in place, under every name the scripts inside it remove.
    private static let helpersOfNTFSToolPro = [
        "/Library/LaunchDaemons/com.ntfstool.pro.helper.plist", "/Library/PrivilegedHelperTools/NTFSTool Pro Helper",
        "/Library/PrivilegedHelperTools/NTFSTool Pro", "/Library/PrivilegedHelperTools/com.ntfstool.pro.helper",
        "/Library/PrivilegedHelperTools/com.ntfstool.pro.tools",
    ]

    /// The Audio Routing Kit, which SoundSource and Loopback share: either installs it.
    private static let audioRoutingKit = [
        "/Library/Audio/Plug-Ins/HAL/ARK.driver", "/Library/LaunchAgents/com.rogueamoeba.arkaudiod.plist",
    ]

    static let known: [Product] = [
        .init(
            "PXPZ95SK77", ["com.paloaltonetworks.globalprotect"], "Palo Alto Networks",
            .script("Contents/Resources/uninstall_gp.sh", runner: "sudo"),
            "https://docs.paloaltonetworks.com/globalprotect/user-guide/6-3/globalprotect-app-for-mac/uninstall-the-globalprotect-app-for-mac"
        ),
        .init(
            "PXPZ95SK77", ["com.paloaltonetworks.cortex", "com.paloaltonetworks.traps"], "Palo Alto Networks",
            .uninstaller("/Library/Application Support/PaloAltoNetworks/Traps/bin/Cortex XDR Uninstaller.app"),
            "https://cortex-docs.paloaltonetworks.com/cortex-xdr-agent/9.2/cortex-xdr-agent-for-macos/uninstall-the-cortex-xdr-agent-for-mac"
        ),
        .init(
            "DE8Y96K9QP", ["com.cisco.secureclient"], "Cisco",
            .script("/opt/cisco/secureclient/bin/cisco_secure_client_uninstall.sh", runner: "sudo"),
            "https://www.cisco.com/c/en/us/support/docs/security/umbrella/224782-uninstall-secure-client-from-macos.html"
        ),
        .init(
            "P8DQRXPVLP", ["com.eset.ees"], "ESET", .uninstallerInsideTheApp("Contents/Helpers/Uninstaller.app"),
            "https://support.eset.com/en/kb6420-uninstall-eset-endpoint-security-or-eset-endpoint-antivirus-for-macos"
        ),
        .init(
            "UBF8T346G9", ["com.microsoft.wdav"], "Microsoft",
            .script("/Library/Application Support/Microsoft/Defender/uninstall/uninstall", runner: "sudo"),
            "https://learn.microsoft.com/en-us/defender-endpoint/mac-resources"
        ),
        .init(
            "24W52P9M7W", ["com.netskope.client"], "Netskope", .uninstaller("/Applications/Remove Netskope Client.app"),
            "https://docs.netskope.com/en/uninstalling-the-netskope-client"
        ),
        .init(
            "AH4XFXJ7DK", ["com.fortinet.forticlient"], "Fortinet",
            .uninstaller("/Applications/FortiClientUninstaller.app"),
            "https://community.fortinet.com/fortigate-3/technical-tip-how-to-uninstall-forticlient-on-macos-117962"
        ),
        .init(
            "GUNFMW623Y", ["com.bitdefender.endpointsecurityformac"], "Bitdefender",
            .uninstaller("/Applications/Bitdefender/EndpointSecurityforMacUninstaller.app"),
            "https://www.bitdefender.com/business/support/en/77209-87953-uninstalling-security-agents.html"
        ),
        // The page names Bitdefender Uninstaller in /Applications/Bitdefender, an alias of this app.
        .init(
            "GUNFMW623Y",
            [
                "com.bitdefender.antivirusformac", "com.bitdefender.coresecurity", "com.bitdefender.agentui",
                "com.bitdefender.vpn", .part("com.bitdefender.agent"), .part("com.bitdefender.upgrade"),
            ],
            "Bitdefender", .uninstaller("/Library/Bitdefender/Central/Agent/BitdefenderUninstaller.app"),
            "https://www.bitdefender.com/consumer/support/answer/1784/"
        ),
        .init(
            "2H5GFH3774", ["com.sophos.endpoint.uiserver"], "Sophos",
            .uninstaller("/Applications/Sophos/Remove Sophos Endpoint.app"),
            "https://docs.sophos.com/esg/endpoint/help/en-us/help/Uninstall/index.html"
        ),
        .init(
            "TC292Y5427", ["com.express.vpn"], "ExpressVPN", .thenHomebrew(cask: "expressvpn", .inTheApp),
            "https://www.expressvpn.com/support/troubleshooting/uninstall-expressvpn-app/"
        ),
        .init(
            "5357M5NW9W", ["com.privateinternetaccess.vpn"], "Private Internet Access",
            .thenHomebrew(cask: "private-internet-access", .inTheApp),
            "https://helpdesk.privateinternetaccess.com/hc/en-us/articles/46565840048027-macOS-Uninstalling-the-PIA-App-Using-the-In-App-Uninstaller"
        ),
        .init(
            "68WVV388M8", ["com.cloudflare.1dot1dot1dot1.macos"], "Cloudflare",
            .thenHomebrew(
                casks: ["cloudflare-warp", "cloudflare-warp@beta"], .script("Contents/Resources/uninstall.sh", runner: nil)
            ),
            "https://developers.cloudflare.com/cloudflare-one/team-and-resources/devices/cloudflare-one-client/uninstall/"
        ),
        .init(
            "8ZD9JUCZ4V", ["com.zerotier.zerotier-ui", "com.zerotier.zerotier-one"], "ZeroTier",
            .thenHomebrew(
                cask: "zerotier-one", .script("/Library/Application Support/ZeroTier/One/uninstall.sh", runner: "sudo")
            ),
            "https://docs.zerotier.com/faq/macos-uninstall/"
        ),
        .init(
            "Z2SG5H3HC8", ["net.tunnelblick.tunnelblick"], "Tunnelblick",
            .thenHomebrew(casks: ["tunnelblick", "tunnelblick@beta"], .inTheAppOtherwise(.fromTheMakersPage)),
            "https://tunnelblick.net/cUninstall.html",
            deleting: ["/Library/Application Support/Tunnelblick", "~/Library/Application Support/Tunnelblick"]
        ),
        // OpenSC's package puts `opensc-uninstall` in /usr/local/bin, where its own uninstaller looks for it. OpenSC
        // Notify comes with no identifier, and the script removes it from both places it names. The script leaves the
        // p11-kit module file the package puts where the p11-kit of the Mac that built it keeps them
        // (`src/pkcs11/Makefile.am`). Homebrew runs the script itself, and stops once it is gone.
        .init(
            "L7897KTAHV",
            [
                "org.opensc-project.mac.opensctoken", .place("/Applications/Utilities/OpenSC Notify.app"),
                .place("/Applications/OpenSC Notify.app"),
            ],
            "OpenSC",
            .homebrewOtherwise(
                cask: "opensc-app",
                .script(
                    "/usr/local/bin/opensc-uninstall", runner: "sudo",
                    leaves: ["/opt/homebrew/etc/pkcs11/modules/opensc.module"]
                )
            ),
            "https://github.com/OpenSC/OpenSC/wiki/macOS-Quick-Start"
        ),
        .init(
            "CPQQ3AW49Y", ["com.splashtop.splashtop-streamer"], "Splashtop",
            .thenHomebrew(cask: "splashtop-streamer", .onItsDiskImage),
            "https://support-splashtopbusiness.splashtop.com/hc/en-us/articles/216378343-How-to-Uninstall-Splashtop"
        ),
        // The script RealVNC Connect's whole package puts there; its viewer alone has none and goes to the Trash.
        .init(
            "ZNCQ8JEH7X", ["com.realvnc.rvncconnect", "com.realvnc.rvncagent", .part("com.realvnc.rvncserver")],
            "RealVNC",
            .onlyWhile(
                ["/Library/RealVNC/uninstall"],
                .thenHomebrew(
                    cask: "realvnc-connect", .script("/Library/RealVNC/uninstall", runner: "sudo", leaves: ["/etc/vnc"])
                )
            ),
            "https://help.realvnc.com/hc/en-us/articles/360002250957-Completely-Removing-RealVNC-Connect"
        ),
        .init(
            "ZNCQ8JEH7X", ["com.realvnc.vncserver_service", "com.realvnc.vncagent", .part("com.realvnc.vncserver")],
            "RealVNC",
            .thenHomebrew(
                cask: "vnc-server",
                .uninstaller(
                    "/Applications/RealVNC/Uninstall RealVNC Server.app",
                    or: "/Applications/RealVNC/Uninstall VNC Server.app", leaves: ["/etc/vnc"]
                )
            ),
            "https://help.realvnc.com/hc/en-us/articles/360002250957-Completely-Removing-RealVNC-Connect"
        ),
        .init(
            "ZNCQ8JEH7X", ["com.realvnc.vncserver_uninstaller"], "RealVNC",
            .thenHomebrew(cask: "vnc-server", .itself(removing: "RealVNC Server")),
            "https://help.realvnc.com/hc/en-us/articles/360002250957-Completely-Removing-RealVNC-Connect"
        ),
        .init(
            "WQXXM75BYN", ["com.electron.ivpn-ui", "net.ivpn.client"], "IVPN",
            .thenHomebrew(cask: "ivpn", .onItsDiskImage),
            "https://www.ivpn.net/knowledgebase/macos/macos-how-do-i-completely-uninstall-or-remove-the-ivpn-application/"
        ),
        // AnyConnect 4 and Secure Client up to 5.1.2 share this identifier; the script on the Mac says which it is.
        .init(
            "DE8Y96K9QP", ["com.cisco.anyconnect.gui"], "Cisco",
            .scriptOnTheMac(
                "/opt/cisco/secureclient/bin/cisco_secure_client_uninstall.sh",
                page: "https://www.cisco.com/c/en/us/support/docs/security/umbrella/224782-uninstall-secure-client-from-macos.html",
                otherwise: "/opt/cisco/anyconnect/bin/vpn_uninstall.sh"
            ),
            "https://www.cisco.com/c/en/us/td/docs/security/vpn_client/anyconnect/anyconnect410/administration/guide/b-anyconnect-admin-guide-4-10/deploy-anyconnect.html"
        ),
        .init(
            "9PTGMPNXZ2", ["com.symantec.sep.mainapp"], "Symantec", .inTheApp,
            "https://techdocs.broadcom.com/us/en/symantec-security-software/endpoint-security-and-management/endpoint-protection/all/Managing-a-custom-installation/preparing-for-client-installation-v16742985-d21e7/uninstalling-the-client-for-mac-v74245184-d21e2194.html"
        ),
        // Zscaler's guide for deploying with Jamf names the team and `com.zscaler` as the prefix of its apps.
        .init(
            "PCBCQZJ7S7", ["com.zscaler"], "Zscaler",
            .uninstaller("/Applications/Zscaler/UninstallApplication.app"),
            "https://help.zscaler.com/zscaler-client-connector/uninstalling-zscaler-client-connector"
        ),
        // The script of Herd removes these and leaves the app, for people to delete.
        .init(
            "8Z259RPWAC", ["de.beyondco.herd"], "Beyond Code",
            .onlyWhile(
                [
                    "/etc/sudoers.d/herd", "/Library/LaunchDaemons/de.beyondco.herd.helper.plist",
                    "/Library/PrivilegedHelperTools/de.beyondco.herd.helper",
                ],
                .thenHomebrew(cask: "herd", .script("Contents/Resources/uninstall", runner: "bash"))
            ),
            "https://herd.laravel.com/docs/macos/troubleshooting/uninstalling",
            deleting: ["~/Library/Application Support/Herd"]
        ),
        .init(
            "Z6C22PNU8R", ["com.cleverfiles.diskdrill"], "CleverFiles",
            .thenHomebrew(cask: "disk-drill", .inTheApp, byForce: true),
            "https://www.cleverfiles.com/help/how-to-uninstall-disk-drill/"
        ),
        .init(
            "GVZRY6KDKR", ["com.malwarebytes.mbam.frontend.application"], "Malwarebytes",
            .thenHomebrew(cask: "malwarebytes", .inTheApp),
            "https://help.malwarebytes.com/hc/en-us/articles/31589300070683-Uninstall-Malwarebytes-for-Windows-and-Mac"
        ),
        .init(
            "2Y8XE5CQ94", ["com.kaspersky.kav"], "Kaspersky", .inTheApp,
            "https://support.kaspersky.com/kaspersky-for-mac/27/118671"
        ),
        .init(
            "HYXN7HQ378", ["com.appgate.sdp"], "Appgate", .thenHomebrew(cask: "appgate-sdp-client", .onItsDiskImage),
            "https://support.appgate.com/v1/docs/uninstallation"
        ),
        // Intego X9's apps, as the agent its signed installer adds names them; Intego ONE is removed from its own menu.
        .init(
            "TCG22P5KE4",
            [
                "com.intego.app.netbarrier", "com.intego.netupdate", "com.intego.virusbarrier-app-launcher",
                "com.intego.contentbarrier", "com.intego.washingmachine.application", "com.intego.personal-backup",
            ],
            "Intego", .onItsDiskImage,
            "https://integosupport.zendesk.com/hc/en-us/articles/54071692838171-How-to-Uninstall-Intego-X9-Software-for-Mac"
        ),
        .init(
            "VBG97UB4TA", ["com.objective-see.lulu"], "Objective-See", .thenHomebrew(cask: "lulu", .inTheApp),
            "https://objective-see.org/products/lulu.html"
        ),
        // BlockBlock and RansomWhere? run from /Library/Objective-See; the helper in Applications holds their menu.
        // Homebrew runs the uninstaller that menu opens.
        .init(
            "VBG97UB4TA", ["com.objective-see.blockblock.helper"], "Objective-See",
            .homebrewOtherwise(cask: "blockblock", .inTheApp),
            "https://objective-see.org/products/blockblock.html"
        ),
        .init(
            "VBG97UB4TA", ["com.objective-see.ransomwhere.helper"], "Objective-See",
            .homebrewOtherwise(cask: "ransomwhere", .inTheApp),
            "https://objective-see.org/products/ransomwhere.html"
        ),
        // Its manual removes the boot scripts in the app first, then moves the app to the Trash.
        .init(
            "RNLG254GCK", ["it.murus.murus-menulet"], "The Murus Team",
            .onlyWhile(["/Library/LaunchDaemons/it.murus.pfstartup.plist"], .bootScriptsInTheApp(section: "Status")),
            "https://murusfirewall.com/docs/index.html"
        ),
        // The uninstall inside either app leaves the app for the Trash, and that of SoundSource leaves the kit while
        // Loopback uses it.
        .init(
            "7266XEXAPM", ["com.rogueamoeba.soundsource"], "Rogue Amoeba",
            .onlyWhile(audioRoutingKit, .inTheApp, alsoUsedBy: ["/Applications/Loopback.app"]),
            "https://rogueamoeba.com/support/manuals/soundsource/?print=true"
        ),
        .init(
            "7266XEXAPM", ["com.rogueamoeba.loopback"], "Rogue Amoeba", .onlyWhile(audioRoutingKit, .inTheApp),
            "https://rogueamoeba.com/support/manuals/loopback/?print=true"
        ),
        .init(
            "LSJ6YVK468", ["com.paragon-software.ntfs.fsapp"], "Paragon Software",
            .thenHomebrew(
                cask: "paragon-ntfs",
                .script("/Library/Application Support/Paragon Software/com.paragon-software.ntfs.uninstall", runner: "sudo")
            ),
            "https://kb.paragon-software.com/article/4500"
        ),
        .init(
            "LSJ6YVK468", ["com.paragon-software.extfs.fsapp"], "Paragon Software",
            .thenHomebrew(
                casks: ["paragon-extfs", "paragon-extfs@11"],
                .script("/Library/Application Support/Paragon Software/com.paragon-software.extfs.uninstall", runner: "sudo")
            ),
            "https://kb.paragon-software.com/article/4500"
        ),
        .init(
            "48ZCSDVL96", ["com.haystacksoftware.arq"], "Arq", .thenHomebrew(cask: "arq", .inTheApp),
            "https://www.arqbackup.com/documentation/arq7/English.lproj/troubleshooting.html"
        ),
        .init(
            "P8DQRXPVLP", ["com.eset.ecs"], "ESET",
            .thenHomebrew(
                cask: "eset-cyber-security", .uninstallerInsideTheApp("Contents/Helpers/Uninstaller.app"), byForce: true
            ),
            "https://support.eset.com/en/kb3239-how-do-i-uninstall-eset-cyber-security"
        ),
        // Homebrew runs the uninstaller of CrashPlan from its own copy, which fails once CrashPlan is gone.
        .init(
            "UGHXR79U6M", ["com.crashplan.desktop", .part("com.crashplan.service"), .part("com.crashplan.engine")],
            "CrashPlan",
            .homebrewOtherwise(
                cask: "crashplan",
                .uninstaller(
                    "/Library/Application Support/CrashPlan/Uninstall.app",
                    or: "~/Library/Application Support/CrashPlan/Uninstall.app", otherwise: .fromTheMakersPage
                )
            ),
            "https://support.crashplan.com/hc/en-us/articles/9025086987661-Uninstall-the-CrashPlan-app"
        ),
        // Backblaze's page opens Backblaze Uninstaller from the installer; its package puts the same app here.
        .init(
            "G4K4BQ7S8J", ["com.backblaze.backblaze"], "Backblaze",
            .thenHomebrew(cask: "backblaze", .uninstaller("/Library/Backblaze.bzpkg/UninstallBackblaze.app")),
            "https://www.backblaze.com/computer-backup/docs/uninstall-backblaze-mac"
        ),
        .init(
            "L4F2DED5Q7", ["com.bombich.ccc"], "Bombich Software",
            .thenHomebrew(casks: ["carbon-copy-cloner", "carbon-copy-cloner@6"], .inTheApp),
            "https://support.bombich.com/hc/en-us/articles/20686440822551-Uninstalling-CCC"
        ),
        // TimeMachineEditor's FAQ: "Should I disable automatic backups …? Yes, …" and set the frequency to "Manually".
        .init(
            "68GTH78H6S", ["com.tclementdev.timemachineeditor"], "Thomas Clement",
            .thenHomebrew(
                cask: "timemachineeditor",
                .inTheAppOtherwise(.script("/Library/TimeMachineEditor/tmectl", runner: "sudo", arguments: ["uninstall"]))
            ),
            "https://tclementdev.com/timemachineeditor/", asking: .timeMachineBacksUpManually
        ),
        .init(
            "X4QN7LTP59", ["com.canonical.multipassgui"], "Canonical",
            .thenHomebrew(
                cask: "multipass",
                .script("/Library/Application Support/com.canonical.multipass/uninstall.sh", runner: "sudo sh")
            ),
            "https://canonical.com/multipass/docs/latest/how-to-guides/install-multipass/"
        ),
        // The copy from Bjango's site; the App Store's copy, `com.bjango.istatmenus-mas`, has an article of its own.
        .init(
            "Y93TK974AT", ["com.bjango.istatmenus"], "Bjango",
            .thenHomebrew(
                casks: ["istat-menus", "istat-menus@6", "istat-menus@5"], .inTheAppOtherwise(.fromTheMakersPage)
            ),
            "https://bjango.com/help/istatmenus7/install/"
        ),
        // Homebrew alone would leave the driver of Karabiner-Elements installed.
        .init(
            "G43BCU2T37", ["org.pqrs.karabiner-elements.settings"], "pqrs.org",
            .thenHomebrew(cask: "karabiner-elements", .inTheApp, byForce: true),
            "https://karabiner-elements.pqrs.org/docs/manual/operation/uninstall/"
        ),
        // Wacom's driver installs Wacom Tablet Utility beside its other apps, and the utility is what removes it.
        .init(
            "EG27766DY7", ["com.wacom.removewacomtablet"], "Wacom",
            .thenHomebrew(cask: "wacom-tablet", .itself(removing: "Wacom Tablet")),
            "https://support.wacom.com/hc/en-us/articles/1500006264541-How-do-I-uninstall-manually-and-re-install-the-Wacom-driver-on-macOS-for-a-Pen-Tablet-Pen-Display-or-Pen-Computer"
        ),
        .init(
            // With the apps the driver's own package installs to run its jobs (`Install Wacom Tablet.pkg`).
            "EG27766DY7", [
                "com.wacom.wacomcenter", "com.wacom.wacom-display-settings", "com.wacom.tabletdriver",
                "com.wacom.wacomtablet", "com.wacom.upgradehelper", "com.wacom.wacomexperienceprogram",
                "com.wacom.wacomtouchdriver", "com.wacom.updatehelper", "com.wacom.datastoremgr", "com.wacom.iomanager",
            ], "Wacom",
            .thenHomebrew(
                cask: "wacom-tablet", .uninstaller("/Applications/Wacom Tablet.localized/Wacom Tablet Utility.app")
            ),
            "https://support.wacom.com/hc/en-us/articles/1500006264541-How-do-I-uninstall-manually-and-re-install-the-Wacom-driver-on-macOS-for-a-Pen-Tablet-Pen-Display-or-Pen-Computer"
        ),
        .init(
            "M683GB7CPW", ["com.box.desktop"], "Box",
            .thenHomebrew(cask: "box-drive", .fromTheMakersPage, byForce: true),
            "https://support.box.com/hc/en-us/articles/360044196293-Uninstalling-Box-Drive"
        ),
        .init(
            "DE8Y96K9QP", ["cisco-systems.spark"], "Cisco", .thenHomebrew(cask: "webex", .fromTheMakersPage),
            "https://help.webex.com/en-us/article/136hu4/Uninstall-Webex-App-on-macOS"
        ),
        .init(
            "PKV8ZPD836", ["org.gpgtools.gpgkeychain"], "GPGTools",
            .homebrewOtherwise(
                casks: ["gpg-suite", "gpg-suite-no-mail", "gpg-suite-pinentry", "gpg-suite@nightly"], .fromTheMakersPage
            ),
            "https://gpgtools.tenderapp.com/kb/faq/uninstall-gpg-suite"
        ),
        // Datadog's page pipes a script it serves into the shell; Peel gives the page, never a command that runs
        // whatever a server sends.
        .init(
            "JKFCB4CN7C", ["com.datadoghq.agent"], "Datadog", .thenHomebrew(cask: "datadog-agent", .fromTheMakersPage),
            "https://docs.datadoghq.com/agent/supported_platforms/osx/#uninstall-the-agent"
        ),
        // The uninstaller's identifier, from Chromium's `remoting/branding_Chrome`; the host's own is not listed here.
        .init(
            "EQHXZ8M8AV", ["com.google.chromeremotedesktop.me2me-host-uninstaller"], "Google",
            .homebrewOtherwise(cask: "chrome-remote-desktop-host", .itself(removing: "Chrome Remote Desktop Host")),
            "https://support.google.com/chrome/answer/1649523"
        ),
        .init(
            "6H4HRTU5E3", ["com.avast.aafm"], "Avast",
            .thenHomebrew(
                cask: "avast-security", .uninstaller("/Applications/com.avast.av.uninstaller.app"), byForce: true
            ),
            "https://support.avast.com/avast/en/us/home/current/solutions/uninstall-mac-security"
        ),
        .init(
            "6H4HRTU5E3", ["com.avast.av.uninstaller"], "Avast",
            .thenHomebrew(cask: "avast-security", .itself(removing: "Avast Security"), byForce: true),
            "https://support.avast.com/avast/en/us/home/current/solutions/uninstall-mac-security"
        ),
        .init(
            "XSJ59WMJBM", ["com.avg.antivirus"], "AVG",
            .thenHomebrew(
                cask: "avg-antivirus", .uninstaller("/Applications/com.avg.av.uninstaller.app"), byForce: true
            ),
            "https://support.avg.com/SupportArticleView?l=en&urlName=uninstall-avg-antivirus"
        ),
        .init(
            "XSJ59WMJBM", ["com.avg.av.uninstaller"], "AVG",
            .thenHomebrew(cask: "avg-antivirus", .itself(removing: "AVG AntiVirus"), byForce: true),
            "https://support.avg.com/SupportArticleView?l=en&urlName=uninstall-avg-antivirus"
        ),
        .init(
            "E8P47U2H32",
            ["com.trendmicro.afmagent", "com.trendmicro.itis.supporttool", "com.trendmicro.icoreservicelauncherapp"],
            "Trend Micro", .uninstaller("/Applications/TrendMicro.localized/UninstallerLauncher.app"),
            "https://helpcenter.trendlife.com/en-us/article/tmka-14475/"
        ),
        .init(
            "E8P47U2H32", ["com.trendmicro.itis.uninstallerlauncher"], "Trend Micro",
            .itself(removing: "Trend Micro Antivirus"),
            "https://helpcenter.trendlife.com/en-us/article/tmka-14475/"
        ),
        // Tuxera's page prefers its button in System Settings, which on macOS 27 deleted Tuxera Disk Manager alone and
        // left the file system in place, so the step is the script the same pages give.
        .init(
            "PPNVCC9Z68", ["com.tuxera.tuxeradiskmanager"], "Tuxera",
            .thenHomebrew(
                cask: "tuxera-ntfs",
                .script(
                    "/Library/Filesystems/tuxera_ntfs.fs/Contents/Resources/Support/uninstall-package.sh", runner: "sudo"
                )
            ),
            "https://macsupport.tuxera.com/hc/en-gb/articles/360021236379-How-to-uninstall-NTFS-for-Mac-using-the-provided-command-line-script"
        ),
        // macFUSE has no app, and its package's install script adds a job and a program its receipts and its cask's
        // uninstall leave out; its maker offers the uninstaller on the disk image it ships.
        .init(
            "3T5GSNBU6W", [.part("io.macfuse.installer.components"), .part("io.macfuse.app")], "Benjamin Fleischer",
            .thenHomebrew(casks: ["macfuse", "macfuse@dev"], .fromTheMakersPage),
            "https://github.com/macfuse/macfuse/wiki/Frequently-Asked-Questions"
        ),
        // Adobe's "Uninstall Creative Cloud desktop app": the uninstaller the app keeps beside it, or downloaded from
        // that page. Homebrew's own steps leave Adobe Desktop Common, so its cask comes after.
        .init(
            "JQ525L2MZD", ["com.adobe.acc.adobecreativecloud", "com.adobe.acc.adobedesktopservice"], "Adobe",
            .thenHomebrew(
                cask: "adobe-creative-cloud",
                .uninstaller(
                    "/Applications/Utilities/Adobe Creative Cloud/ACC/Creative Cloud Uninstaller.app",
                    otherwise: .fromTheMakersPage
                )
            ),
            "https://helpx.adobe.com/creative-cloud/apps/manage-apps/creative-cloud-desktop-app/uninstall-creative-cloud-desktop-app.html"
        ),
        .init(
            "JQ525L2MZD", ["com.adobe.accc.uninstaller"], "Adobe",
            .thenHomebrew(cask: "adobe-creative-cloud", .itself(removing: "Creative Cloud")),
            "https://helpx.adobe.com/creative-cloud/apps/manage-apps/creative-cloud-desktop-app/uninstall-creative-cloud-desktop-app.html"
        ),
        // Objective Development's "Uninstalling Little Snitch": Uninstall Little Snitch in the Help menu, which removes
        // everything since 6.6; before it, Finder's move, as for any app with system extensions.
        .init(
            "MLZF7K7B5R", ["at.obdev.littlesnitch"], "Objective Development",
            .fromVersion(
                "6.6", .thenHomebrew(casks: ["little-snitch", "little-snitch@6", "little-snitch@nightly"], .inTheApp)
            ),
            "https://help.obdev.at/littlesnitch7/install-uninstall"
        ),
        // AWS's "Troubleshooting AWS Client VPN connections with macOS clients": the uninstaller beside the app, which
        // leaves its folder in Application Support, while Homebrew's own steps take everything.
        .init(
            "94KV3E626L", ["com.amazonaws.acvc.osx", .part("com.amazon.awsvpnclient")], "AWS",
            .homebrewOtherwise(
                cask: "aws-vpn-client", .uninstaller("/Applications/AWS VPN Client/Uninstall AWS VPN Client.app")
            ),
            "https://docs.aws.amazon.com/vpn/latest/clientvpn-user/macos-troubleshooting.html"
        ),
        .init(
            "94KV3E626L", ["com.amazonaws.uninstall-aws-vpn-client"], "AWS",
            .homebrewOtherwise(cask: "aws-vpn-client", .itself(removing: "AWS VPN Client")),
            "https://docs.aws.amazon.com/vpn/latest/clientvpn-user/macos-troubleshooting.html"
        ),
        // Mozc, `src/mac/Uninstaller/Uninstaller.mm` at `84999435`: the uninstaller removes the input method, which
        // sits in /Library/Input Methods, and the folder in Applications that holds the uninstaller itself.
        .init(
            "EQHXZ8M8AV",
            [
                "com.google.inputmethod.japanese.uninstallgooglejapaneseinput", .part("com.google.inputmethod.japanese"),
                .part("com.google.pkg.googlejapaneseinput"),
            ],
            "Google",
            .homebrewOtherwise(
                casks: ["google-japanese-ime", "google-japanese-ime@dev"], .itself(removing: "Google Japanese Input")
            ),
            "https://support.google.com/ime/japanese/answer/166771"
        ),
        // Finch has no app, so its step stands on its receipt. Its script, and the cask that runs it with `sudo`, are
        // named only while root alone can change that script: programs of any administrator can change /Applications.
        .init(
            "94KV3E626L", [.part("org.finch")], "Amazon",
            .homebrewOtherwise(cask: "finch", .script("/Applications/Finch/uninstall.sh", runner: "sudo bash")),
            "https://runfinch.com/docs/managing-finch/macos/uninstalling-finch/"
        ),
        // Synology's "How can I uninstall Synology Drive Client from my computer?": the uninstaller in the app also
        // removes its settings and its File Provider domain, which Homebrew's own steps leave.
        .init(
            "X85BAK35Y4", ["com.synology.cloudstation"], "Synology",
            .thenHomebrew(
                cask: "synology-drive",
                .uninstallerInsideTheApp("Contents/SharedSupport/Remove Synology Drive Client.app")
            ),
            "https://kb.synology.com/en-us/DSM/tutorial/How_to_delete_Drive_Client"
        ),
        // osquery has no app in an Applications folder, so its step stands on its receipt. Its page starts with the
        // daemon a person adds by hand, often not there, which Homebrew leaves, since its cask stops an older label.
        .init(
            "3522FA9PXF", [.part("io.osquery.agent")], "osquery",
            .thenHomebrew(
                cask: "osquery",
                .command(
                    "sudo launchctl unload /Library/LaunchDaemons/io.osquery.agent.plist; sudo rm /Library/LaunchDaemons/io.osquery.agent.plist; sudo rm -rf /private/var/log/osquery; sudo rm -rf /private/var/osquery; sudo rm /usr/local/bin/osquery*; sudo rm -rf /opt/osquery; sudo pkgutil --forget io.osquery.agent"
                )
            ),
            "https://osquery.readthedocs.io/en/latest/installation/install-macos/"
        ),
        // The page of Okta, "Remove Desktop MFA from a device": the plug-in of the login window and its daemon are
        // links into the app, made only where a profile sets Desktop MFA up: moving the app takes the plug-in away.
        .init(
            "B7F62B65BN", ["com.okta.mobile"], "Okta",
            .onlyWhile(
                [
                    "/Library/Security/SecurityAgentPlugins/OktaDAAuthPlugin.bundle",
                    "/Library/LaunchDaemons/com.okta.deviceaccess.servicedaemon.plist",
                    "/Library/Application Support/com.okta.deviceaccess.servicedaemon",
                ],
                .homebrewOtherwise(
                    cask: "okta-verify",
                    .command(
                        "sudo rm -rf /Library/Security/SecurityAgentPlugins/OktaDAAuthPlugin.bundle; sudo launchctl unload /Library/LaunchDaemons/com.okta.deviceaccess.servicedaemon.plist; sudo rm -f /Library/LaunchDaemons/com.okta.deviceaccess.servicedaemon.plist; sudo rm -f /usr/local/bin/OktaDAServiceDaemon; sudo rm -rf /Library/Application\\ Support/com.okta.deviceaccess.servicedaemon/; sudo rm -rf \"/Applications/Okta Verify.app\""
                    )
                )
            ),
            "https://help.okta.com/oie/en-us/content/topics/oda/macos-mfa/troubleshoot-macos-mfa.htm"
        ),
        // No app; the package puts the uninstall script the wiki gives. The cask gives its folder to the account and
        // runs `zpool` from it as root, so Homebrew is named only while that script would be.
        .init(
            "735AM5QEU3", [.part("org.openzfsonosx"), .part("net.lundman.openzfs")], "OpenZFS on OS X",
            .homebrewOtherwise(cask: "openzfs", .script("/usr/local/zfs/bin/uninstall-openzfsonosx.sh", runner: nil)),
            "https://github.com/openzfsonosx/openzfs-fork/wiki/Uninstall"
        ),
        // No app, so the receipt bears the step; its page warns first that it removes Nix with everything in /nix.
        .init(
            "79DC3TR3CH", [.part("com.floxdev.flox")], "Flox",
            .homebrewOtherwise(cask: "flox", .script("/usr/local/share/flox/scripts/uninstall", runner: "sudo")),
            "https://flox.dev/docs/install-flox/uninstall/", deleting: ["/nix"]
        ),
        // No app, so the receipt bears the step. The script of its package deletes the settings and private keys in
        // /etc/enclave, which Homebrew keeps.
        .init(
            "RKJ69PR2S5", [.part("com.enclave")], "Enclave",
            .homebrewOtherwise(
                cask: "enclave", .script("/Applications/enclave/uninstall.sh", runner: "sudo"),
                keepingWhatItDeletes: true
            ),
            "https://docs.enclave.io/setup/macos/", deleting: ["/etc/enclave"]
        ),
        // NTFSTool puts background helpers in place when it runs, one under the name com.apple.ntfs.system, and takes
        // them out with a command inside the app; without them, the app is all there is.
        .init(
            "JHJET42HR6",
            [
                "com.ntfstool.aile", .part("com.ntfstool.ntfsservice"), .part("com.ntfsservice"),
                .part("com.apple.ntfs.system"),
            ],
            "NTFSTool", .onlyWhile(helpersOfNTFSTool, .thenHomebrew(cask: "ntfstool", .inTheApp)),
            "https://ntfstool.com/uninstall"
        ),
        // NTFSTool Pro takes out its own helper, and those of NTFSTool, with the command in its settings.
        .init(
            "JHJET42HR6", ["com.ntfstool.pro"], "NTFSTool",
            .onlyWhile(
                helpersOfNTFSToolPro + helpersOfNTFSTool, .thenHomebrew(cask: "ntfstool-pro", .inTheApp)
            ),
            "https://ntfstool.com/uninstall"
        ),
        // The app is the menu of Chef Workstation, whose package puts its tools in /opt/chef-workstation and links them
        // in /usr/local/bin; the script there removes them all with the app, asking for an administrator itself.
        .init(
            "EU3VF8YLX2",
            ["sh.chef.chef-workstation", .part("com.getchef.pkg.chef-workstation"), .part("io.chef.chef-workstation")],
            "Chef",
            .homebrewOtherwise(
                cask: "chef-workstation", .script("/opt/chef-workstation/bin/uninstall_chef_workstation", runner: nil)
            ),
            "https://docs.chef.io/workstation/25/install/"
        ),
        // The app comes with License Support, whose license service the software of other makers needs: the uninstaller
        // on its disk image removes it all, while the steps of the cask leave a link and the sockets of the service.
        .init(
            "TFZ8226T6X",
            [
                "com.paceap.eden.iloklicensemanager", "com.paceap.eden.licensedaemon",
                .part("com.paceap.eden.licensed"), .part("com.paceap.pkg.eden"),
            ],
            "PACE Anti-Piracy", .thenHomebrew(cask: "ilok-license-manager", .onItsDiskImage),
            "https://help.ilok.com/ilm_setup.html#uninstall"
        ),
        // AppVolume copies its audio driver to the HAL folder and its daemon to the home, outside its receipt: the
        // command in its settings removes them with the app; the cask stops the daemon and deletes the driver.
        .init(
            "K9H62367J4", ["io.appvolume"], "Jeroen Brouwer", .homebrewOtherwise(cask: "appvolume", .inTheApp),
            "https://appvolume.app/docs/troubleshooting.html"
        ),
        // Duo Desktop may keep a certificate for 127.0.0.1 in the keychain of the system, which only the uninstaller
        // its preferences run removes; the steps of its cask leave it, so Homebrew comes after.
        .init(
            "FNN8Z5JMFP",
            [
                "com.duosecurity.duo-device-health", .part("com.duosecurity.duoappupdater"),
                .part("com.duosecurity.duodesktopservice"), .part("com.duosecurity.forcelaunchduodesktop"),
                .part("com.duosecurity.launchduodesktop"), .part("com.duosecurity.trustedpeermessagebroker"),
                .part("com.duosecurity.uninstallduodevicehealth"),
            ],
            "Duo Security", .thenHomebrew(cask: "duo-desktop", .inTheApp),
            "https://duo.com/docs/duo-desktop#uninstall-duo-desktop"
        ),
        // TripMode leaves its network extension behind unless Finder moves the app: the script inside it does that,
        // then removes its helper and settings. Homebrew deletes the app without Finder, so it comes after the script.
        .init(
            "78UFGP42EU", ["ch.tripmode.tripmode", .part("ch.tripmode.nke")], "TripMode",
            .thenHomebrew(cask: "tripmode", .script("Contents/Resources/Uninstall.command", runner: nil)),
            "https://tripmode.ch/support/"
        ),
        // The uninstaller NordLayer offers also removes its system extensions and the sign-ins it keeps in the
        // keychain, which no step of its cask touches, so Homebrew comes after it.
        .init(
            "W5W395V82Y",
            ["com.nordvpn.macos.teams", .part("com.nordlayer"), .part("nordlayer.pf.monitor")],
            "NordLayer", .thenHomebrew(cask: "nordlayer", .fromTheMakersPage),
            "https://help.nordlayer.com/docs/how-to-remove-nordlayer-from-macos"
        ),
        // The uninstaller on the disk image of VyprVPN also removes its kernel extensions, its helpers and the lines it
        // keeps in the hosts file, which no step of its cask touches, so Homebrew comes after it.
        .init(
            "6F2BA92582", ["com.goldenfrog.vyprvpn.mac", .part("com.goldenfrog"), .part("vyprvpnservice")],
            "Golden Frog", .thenHomebrew(cask: "vyprvpn", .onItsDiskImage),
            "https://support.vyprvpn.com/hc/en-us/articles/360039607451-How-do-I-uninstall-the-VyprVPN-macOS-app"
        ),
        // The uninstaller on the page of ClamXAV also deletes its support folder, with what it holds in quarantine,
        // which `brew uninstall` leaves, so Homebrew comes after it.
        .init(
            "75FD6A6E5A",
            [
                "uk.co.canimaansoftware.clamxav", .part("uk.co.canimaansoftware.clamxavhelper"),
                .part("uk.co.canimaansoftware.clamxavhelperupdater"),
            ],
            "Canimaan Software", .thenHomebrew(cask: "clamxav", .fromTheMakersPage),
            "https://www.clamxav.com/documentation/faq/uninstall-deactivate/",
            deleting: ["/Library/Application Support/ClamXAV"]
        ),
        // The uninstaller in the kDrive folder also clears the keys kDrive keeps in the keychain and its sync nodes,
        // which no step of its cask touches, so Homebrew comes after it.
        .init(
            "864VDCS2QY",
            ["com.infomaniak.drive.desktopclient", .part("864vdcs2qy.com.infomaniak.drive.desktopclient")],
            "Infomaniak", .thenHomebrew(cask: "kdrive", .uninstaller("/Applications/kDrive/kDrive Uninstaller.app")),
            "https://www.infomaniak.com/en/support/faq/2935/kdrive-desktop-app-install-the-application-on-macos-and-configure-system-permissions"
        ),
        .init(
            "864VDCS2QY", ["com.infomaniak.drive.uninstdesktopclient"], "Infomaniak",
            .thenHomebrew(cask: "kdrive", .itself(removing: "kDrive")),
            "https://www.infomaniak.com/en/support/faq/2935/kdrive-desktop-app-install-the-application-on-macos-and-configure-system-permissions"
        ),
        // Boom 3D removes from its About screen the audio driver it puts in the HAL folder, which no step of its cask
        // touches, so Homebrew comes after it.
        .init(
            "U4MRT5KL8R",
            [
                "com.globaldelight.boom3d", .part("com.globaldelight.boom3dhelper"),
                .part("com.globaldelight.boomaudio"), .part("com.globaldelight.boomplayer"),
            ],
            "Global Delight",
            .onlyWhile(
                ["/Library/Audio/Plug-Ins/HAL/BoomAudio.driver"], .thenHomebrew(cask: "boom-3d", .inTheApp)
            ),
            "https://boom3dhelp.globaldelight.net/support/solutions/articles/11000042148-how-do-i-uninstall-boom-3d-"
        ),
        // The full uninstaller of Sync warns first that this Mac can then no longer reset the password of the account.
        // It stands before the app, whose identifier would name it too.
        .init(
            "7QR39CMJ3W", ["com.sync.desktop.uninstall"], "Sync.com",
            .thenHomebrew(cask: "sync", .itself(removing: "Sync")),
            "https://help.sync.com/hc/en-us/articles/38540007557139-How-to-uninstall-the-Sync-desktop-application"
        ),
        .init(
            "7QR39CMJ3W", ["com.sync.desktop", .part("com.sync.agent")], "Sync.com",
            .thenHomebrew(cask: "sync", .fromTheMakersPage),
            "https://help.sync.com/hc/en-us/articles/38540007557139-How-to-uninstall-the-Sync-desktop-application"
        ),
        // Nessus has no app, so its receipt and its daemon bear the step. The commands of its page delete what Nessus
        // keeps in /Library/Nessus, its scans and policies included, which the cask leaves, so Homebrew comes after.
        .init(
            "4B8J598M7U", [.part("com.tenablesecurity.nessus.preferences"), .part("com.tenablesecurity.nessusd")],
            "Tenable",
            .thenHomebrew(
                cask: "nessus",
                .command(
                    "sudo launchctl unload -w /Library/LaunchDaemons/com.tenablesecurity.nessusd.plist; sudo rm -rf /Library/Nessus && sudo rm -f /Library/LaunchDaemons/com.tenablesecurity.nessusd.plist && sudo rm -rf \"/Library/PreferencePanes/Nessus Preferences.prefPane\" && sudo rm -rf /Applications/Nessus && sudo pkgutil --forget com.tenablesecurity.Nessus.Preferences"
                )
            ),
            "https://docs.tenable.com/nessus/Content/RemoveNessus.htm", deleting: ["/Library/Nessus"]
        ),
        // AirParrot 3 removes its audio and video drivers from its Preferences, and the cask leaves the audio one. Once
        // they are gone, Peel moves the app like any other.
        .init(
            "67X2M9MT5G",
            [
                "com.squirrels.airparrot-3", .part("com.squirrels.squirrelsloopbackaudiodriver"),
                .part("com.squirrels.airparrot.framebuffer"), .part("com.squirrels.driver.airparrotspeakers"),
            ],
            "Squirrels",
            .onlyWhile(
                [
                    "/Library/Audio/Plug-Ins/HAL/SquirrelsLoopbackAudioDriver.driver",
                    "/Library/Extensions/APExtFramebuffer.kext", "/Library/Extensions/AirParrotDriver.kext",
                ],
                .inTheApp
            ),
            "https://help.airsquirrels.com/airparrot/310-manually-uninstall-airparrot-3-from-mac"
        ),
        // Luna Display removes its Retina driver from its Help menu, and the cask leaves it. Once it is gone, Peel
        // moves the app like any other.
        .init(
            "8356ZZ8Y5K", ["com.astro-hq.lunadisplaymac", .part("com.astro-hq.driver.lunadisplay")], "Astro HQ",
            .onlyWhile(["/Library/Extensions/LunaDisplay.kext"], .inTheApp),
            "https://support.astropad.com/en/articles/11835435-how-do-i-uninstall-the-luna-display-applications-from-mac-windows-or-ipad"
        ),
        // Webroot removes SecureAnywhere from the About window of the app, and says it is not removed by moving the app
        // to the Trash.
        .init(
            "6Q6RVXVYC2", ["com.webroot.webroot-secureanywhere"], "Webroot", .inTheApp,
            "https://answers.webroot.com/Webroot/ukp.aspx?pid=17&app=vw&vw=1&solutionid=3885&t=Uninstall-Webroot-SecureAnywhere-for-Mac"
        ),
        // Homebrew runs the script of Anka itself and also takes out the package of its agent, which the script leaves
        // on purpose and Package Receipts then weighs like any other.
        .init(
            "TT9FAWP6V4", ["com.veertu.anka"], "Veertu",
            .homebrewOtherwise(
                cask: "anka-virtualization",
                .script("/Library/Application Support/Veertu/Anka/tools/uninstall.sh", runner: "sudo")
            ),
            "https://docs.veertu.com/anka/anka-virtualization-cli/uninstalling/", leaving: ["com.veertu.anka.agent.pkg"]
        ),
        // The uninstaller of Dante Controller removes ConMon only once no other Dante product uses it, while the cask
        // removes it always, so neither ConMon nor Homebrew is named here.
        .init(
            "P4WCR6Y822", ["com.audinate.dante.dantecontroller"], "Audinate", .onItsDiskImage,
            "https://dev.audinate.com/GA/dante-controller/userguide/webhelp/content/uninstalling_dante_controller.htm"
        ),
        // The uninstaller on the disk image of Apogee Control 2 removes the apps, helpers, and drivers of Apogee, but
        // nothing of the iLok License Manager its package also installs.
        .init(
            "9HL766DC9Q",
            [
                "com.apogeedigital.control", .part("com.apogeedigital.pkg"), .part("com.apogee.pkg"),
                .part("com.apogeedigital.apogeeglue"), .part("com.apogeedigital.apogeemessenger"),
                .part("com.apogeedigital.sddetect"), .part("com.apogeedigital.boomoverride"),
                .part("com.apogeedigital.duet3override"), .part("com.apogeedigital.sdoverride"),
                .part("com.apogee.driver"),
            ],
            "Apogee", .onItsDiskImage,
            "https://knowledge.apogeedigital.com/how-to-uninstall-everything-apogee-from-your-computer"
        ),
        // The uninstaller inside Egnyte removes its File Provider domain and minds the files not yet synced, which no
        // step of its cask touches, so Homebrew comes after it.
        .init(
            "FELUD555VC", ["com.egnyte.desktopapp"], "Egnyte",
            .thenHomebrew(cask: "egnyte", .uninstallerInsideTheApp("Contents/Egnyte Uninstaller.app")),
            "https://helpdesk.egnyte.com/hc/en-us/articles/19087302207117-Desktop-App-Core-Uninstallation"
        ),
        // Uninstalling the cask leaves the jobs its stanza does not name and the support folders only its zap names,
        // which the uninstaller of Acronis removes, so Homebrew comes after it.
        .init(
            "ZU2TV78AA6", ["com.acronis.cyberprotecthomeoffice"], "Acronis",
            .thenHomebrew(cask: "acronis-true-image", .onItsDiskImage),
            "https://www.acronis.com/en/support/documentation/ATIMAC2026/28955.html"
        ),
        // The manual of Oracle VirtualBox, "Uninstallation": the uninstaller on the disk image removes the app, its
        // command-line tools and its receipts. Homebrew runs the same uninstaller from its cask.
        .init(
            "VB5E2TV963", ["org.virtualbox.app.virtualbox", .part("org.virtualbox.pkg")], "Oracle",
            .homebrewOtherwise(casks: ["virtualbox", "virtualbox@beta"], .onItsDiskImage),
            "https://www.virtualbox.org/manual/topics/installation.html"
        ),
        // FUSE-T's wiki, "How to uninstall FUSE-T": its script removes the app that carries the FSKit module, the
        // libraries and its support folder. Run by hand on what Homebrew installed, it stops `brew uninstall`.
        .init(
            "6DY7Z4SVDZ", [.identifier("org.fuset.fskit-srv"), .part("org.fuse-t")], "alex fishman",
            .homebrewOtherwise(
                cask: "fuse-t", .script("/Library/Application Support/fuse-t/uninstall.sh", runner: "sudo")
            ),
            "https://github.com/macos-fuse-t/fuse-t/wiki"
        ),
        // Vagrant has no app: HashiCorp's "Uninstall Vagrant" gives the command for a Mac, and Homebrew runs the
        // uninstaller from the disk image of its cask, which does the same.
        .init(
            "D38WU7D763", [.part("com.vagrant.vagrant")], "HashiCorp",
            .homebrewOtherwise(
                cask: "vagrant",
                .command("sudo rm -rf /opt/vagrant /usr/local/bin/vagrant && sudo pkgutil --forget com.vagrant.vagrant")
            ),
            "https://developer.hashicorp.com/vagrant/docs/installation/uninstallation"
        ),
        // Git Credential Manager has no app: its package's script also takes it out of Git's settings.
        .init(
            "UBF8T346G9", [.part("com.microsoft.gitcredentialmanager")], "Microsoft",
            .homebrewOtherwise(
                cask: "git-credential-manager", .script("/usr/local/share/gcm-core/uninstall.sh", runner: "sudo")
            ),
            "https://github.com/git-ecosystem/git-credential-manager/blob/main/docs/install.md"
        ),
        .init(
            "PR7PXC66S5", ["com.bearisdriving.bgm.app"], "Kyle Neideck",
            .thenHomebrew(cask: "background-music", .script("Contents/Resources/uninstall.sh", runner: "bash")),
            "https://github.com/kyleneideck/BackgroundMusic#uninstall"
        ),
    ]

    /// The maker's uninstaller for `app`, known by the team of its checked signature and by its identifier, both as
    /// the maker documents them. An identifier alone is what a bundle says of itself, and would let any app keep Peel
    /// away from it. A script or an uninstaller that isn't on the Mac is never offered, since its step could only fail,
    /// a script, often run with `sudo`, only while the app's seal or root alone vouches for it, and an uninstaller only
    /// when the app's team signed it.
    static func of(
        _ app: InstalledApp,
        home: URL = .homeDirectory,
        isOnTheMac: (String) -> Bool = { !URL(filePath: $0).isMissing },
        isOnlyRoots: (URL) -> Bool = MakersUninstaller.onlyRootCanChange,
        isTheMakers: (URL, InstalledApp) -> Bool = VendorRemoval.isSignedByTheSameTeam,
        brewThatMayHaveInstalled: (String) -> String? = MakersUninstaller.brewThatMayHaveInstalled
    ) -> MakersUninstaller? {
        guard let team = app.teamIdentifier,
              let product = product(
                  team: team, identifier: app.bundleIdentifier?.lowercased(),
                  place: PathPattern.comparablePath(of: app.url)
              )
        else { return nil }
        return made(
            product, team: team, app: app, home: home, isOnTheMac: isOnTheMac, isOnlyRoots: isOnlyRoots,
            isTheMakers: { isTheMakers($0, app) }, brewThatMayHaveInstalled: brewThatMayHaveInstalled
        )
    }

    /// The maker's step for what `app` left, found as it is for an app. None while an app of the same product is among
    /// `installed`: its page gives the step, and the uninstaller would take that app too.
    static func ofWhatIsLeft(
        by app: RememberedApp,
        installed: [InstalledApp],
        home: URL = .homeDirectory,
        isOnTheMac: (String) -> Bool = { !URL(filePath: $0).isMissing },
        isOnlyRoots: (URL) -> Bool = MakersUninstaller.onlyRootCanChange,
        isTheMakers: (URL, String) -> Bool = VendorRemoval.isSigned(_:by:),
        brewThatMayHaveInstalled: (String) -> String? = MakersUninstaller.brewThatMayHaveInstalled
    ) -> MakersUninstaller? {
        guard let team = app.teamIdentifier,
              let product = product(team: team, identifier: app.bundleIdentifier.lowercased()),
              self.app(of: product, among: installed) == nil
        else { return nil }
        return made(
            product, team: team, app: nil, home: home, isOnTheMac: isOnTheMac, isOnlyRoots: isOnlyRoots,
            isTheMakers: { isTheMakers($0, team) }, brewThatMayHaveInstalled: brewThatMayHaveInstalled
        )
    }

    /// The maker's step for a part `team` signed, when exactly one of its products names it and no app of that product
    /// is among `installed`.
    static func ofWhatIsLeft(
        team: String,
        part: String,
        installed: [InstalledApp],
        home: URL = .homeDirectory,
        isOnTheMac: (String) -> Bool = { !URL(filePath: $0).isMissing },
        isOnlyRoots: (URL) -> Bool = MakersUninstaller.onlyRootCanChange,
        isTheMakers: (URL, String) -> Bool = VendorRemoval.isSigned(_:by:),
        brewThatMayHaveInstalled: (String) -> String? = MakersUninstaller.brewThatMayHaveInstalled
    ) -> MakersUninstaller? {
        guard let product = product(naming: part, team: team), app(of: product, among: installed) == nil else {
            return nil
        }
        return made(
            product, team: team, app: nil, home: home, isOnTheMac: isOnTheMac, isOnlyRoots: isOnlyRoots,
            isTheMakers: { isTheMakers($0, team) }, brewThatMayHaveInstalled: brewThatMayHaveInstalled
        )
    }

    /// No team signs Homebrew's files, so it is known by the prefix, the one `uninstall.sh` takes when given none.
    static func ofHomebrew(
        installedBy identifier: String, in place: URL, environment: SearchEnvironment,
        onAppleSilicon: Bool = HostArchitecture.isAppleSilicon
    ) -> MakersUninstaller? {
        let prefix = PathPattern.comparablePath(of: place)
        let taken = environment.rootDirectory.appending(path: onAppleSilicon ? "opt/homebrew" : "usr/local")
        guard identifier == "sh.brew.homebrew", PathPattern.comparablePath(of: taken) == prefix,
              place.appending(path: "bin/brew").isThere,
              let page = URL(string: "https://github.com/Homebrew/install#uninstall-homebrew")
        else { return nil }
        var uninstaller = MakersUninstaller(
            maker: "Homebrew", step: .command(Homebrew.uninstallCommand), instructions: page, removes: nil
        )
        uninstaller.deletesForGood = ["Cellar", "Caskroom"].map { "\(prefix)/\($0)" }
            .filter { !URL(filePath: $0).isMissing }
        uninstaller.productHasNoApp = true
        return uninstaller
    }

    /// The step `product` documents for `app`, or, with no app, for what it left.
    private static func made(
        _ product: Product, team: String, app: InstalledApp?, home: URL, isOnTheMac: (String) -> Bool,
        isOnlyRoots: (URL) -> Bool, isTheMakers: (URL) -> Bool, brewThatMayHaveInstalled: (String) -> String?
    ) -> MakersUninstaller? {
        var appOfItsScript: URL?
        func run(_ path: String, with runner: String?, arguments: [String] = []) -> Step {
            let isInsideTheApp = !path.hasPrefix("/")
            appOfItsScript = isInsideTheApp ? app?.url : nil
            guard let script = isInsideTheApp ? app?.url.appending(path: path) : URL(filePath: path),
                  isOnTheMac(script.path(percentEncoded: false))
            else { return .notOnTheMac }
            guard isInsideTheApp ? app?.isSealIntact == true : isOnlyRoots(script) else { return .notTrusted }
            let words = [runner].compactMap(\.self) + [script.wordForTheShell(home: home)] + arguments
            return .command(words.joined(separator: " "))
        }
        // A cask runs with `sudo` the script its maker names, so the command of Homebrew is named only while the
        // script itself would be.
        func isAScriptNothingVouchesFor(_ step: Documented) -> Bool {
            guard case .script(let path, _, _, _) = step, path.hasPrefix("/"), isOnTheMac(path) else { return false }
            return !isOnlyRoots(URL(filePath: path))
        }
        // Anything an administrator's program writes could take the uninstaller's name, so only one its checked
        // signature says the app's team made is opened.
        func open(first places: [URL], otherwise: Step = .notOnTheMac) -> Step {
            guard let uninstaller = places.first(where: { isOnTheMac($0.path(percentEncoded: false)) }) else {
                return otherwise
            }
            return isTheMakers(uninstaller) ? .uninstaller(uninstaller) : .notTrusted
        }
        func homebrew(among casks: [String]) -> (brew: String, cask: String)? {
            for cask in casks {
                if let brew = brewThatMayHaveInstalled(cask) { return (brew, cask) }
            }
            return nil
        }
        let chosen: (step: Step, page: String)
        var deletesForGood = deleted(by: product, home: home, isOnTheMac: isOnTheMac)
        var removedByHomebrew = false
        switch product.step {
        case .onlyWhile(let paths, let step, let others):
            guard paths.contains(where: isOnTheMac), !others.contains(where: isOnTheMac) else { return nil }
            var product = product
            product.step = step
            return made(
                product, team: team, app: app, home: home, isOnTheMac: isOnTheMac, isOnlyRoots: isOnlyRoots,
                isTheMakers: isTheMakers, brewThatMayHaveInstalled: brewThatMayHaveInstalled
            )
        case .fromVersion(let first, let step):
            guard let version = app?.version, VersionComparison.isAVersion(version),
                  VersionComparison.compare(version, first) != .orderedAscending
            else { return nil }
            var product = product
            product.step = step
            return made(
                product, team: team, app: app, home: home, isOnTheMac: isOnTheMac, isOnlyRoots: isOnlyRoots,
                isTheMakers: isTheMakers, brewThatMayHaveInstalled: brewThatMayHaveInstalled
            )
        case .script(let path, let runner, let arguments, _):
            chosen = (run(path, with: runner, arguments: arguments), product.page)
        case .uninstaller(let path, let other, let otherwise, _):
            let places = [path, other].compactMap(\.self).map { place($0, home: home) }
            chosen = (open(first: places, otherwise: otherwise), product.page)
        case .uninstallerInsideTheApp(let path):
            let inside = app.map { [$0.url.appending(path: path, directoryHint: .isDirectory)] } ?? []
            chosen = (open(first: inside), product.page)
        case .itself:
            guard let app else { return nil }
            chosen = (.uninstaller(app.url), product.page)
        case .inTheApp: chosen = (app.map { .inTheApp($0.url) } ?? .notOnTheMac, product.page)
        case .bootScriptsInTheApp(let section):
            chosen = (app.map { .bootScriptsInTheApp($0.url, section: section) } ?? .notOnTheMac, product.page)
        case .inTheAppOtherwise(let otherwise):
            if let app {
                chosen = (.inTheApp(app.url), product.page)
            } else {
                var product = product
                product.step = otherwise
                return made(
                    product, team: team, app: nil, home: home, isOnTheMac: isOnTheMac, isOnlyRoots: isOnlyRoots,
                    isTheMakers: isTheMakers, brewThatMayHaveInstalled: brewThatMayHaveInstalled
                )
            }
        case .thenHomebrew(let casks, let first, let byForce):
            var product = product
            product.step = first
            var uninstaller = made(
                product, team: team, app: app, home: home, isOnTheMac: isOnTheMac, isOnlyRoots: isOnlyRoots,
                isTheMakers: isTheMakers, brewThatMayHaveInstalled: brewThatMayHaveInstalled
            )
            if let (brew, cask) = homebrew(among: casks) {
                uninstaller?.thenTakingOffHomebrew = "\(brew) uninstall --cask \(byForce ? "--force " : "")\(cask)"
            }
            return uninstaller
        case .homebrewOtherwise(let casks, let otherwise, let keeping):
            if let (brew, cask) = homebrew(among: casks) {
                removedByHomebrew = !isAScriptNothingVouchesFor(otherwise)
                chosen = (removedByHomebrew ? .command("\(brew) uninstall --cask \(cask)") : .notTrusted, product.page)
                if keeping { deletesForGood = [] }
            } else {
                var product = product
                product.step = otherwise
                return made(
                    product, team: team, app: app, home: home, isOnTheMac: isOnTheMac, isOnlyRoots: isOnlyRoots,
                    isTheMakers: isTheMakers, brewThatMayHaveInstalled: brewThatMayHaveInstalled
                )
            }
        case .onItsDiskImage: chosen = (.onItsDiskImage, product.page)
        case .fromTheMakersPage: chosen = (.fromTheMakersPage, product.page)
        case .command(let command): chosen = (.command(command), product.page)
        case .scriptOnTheMac(let script, let page, let otherwise):
            chosen = isOnTheMac(script) ? (run(script, with: "sudo"), page) : (run(otherwise, with: "sudo"), product.page)
        }
        guard let instructions = URL(string: chosen.page) else { return nil }
        let removes: String? = if case .itself(let removing) = product.step { removing } else { nil }
        var uninstaller = MakersUninstaller(
            maker: product.maker, step: chosen.step, instructions: instructions, removes: removes
        )
        uninstaller.team = team
        uninstaller.appOfItsScript = appOfItsScript
        uninstaller.changedSetting = product.changedSetting
        uninstaller.deletesForGood = deletesForGood
        uninstaller.productHasNoApp = product.identifiers.allSatisfy { if case .part = $0 { true } else { false } }
        uninstaller.removedByHomebrew = removedByHomebrew
        uninstaller.leftBehind = LeftInTheSystem.found(product.step.leaves, isThere: isOnTheMac)
        return uninstaller
    }

    /// What removing the product of the Homebrew cask `token` with Homebrew deletes for good, as far as it is on this
    /// Mac: none of it when Homebrew keeps what the maker's step deletes.
    public static func deletesForGood(
        ofCask token: String, home: URL = .homeDirectory,
        isOnTheMac: (String) -> Bool = { !URL(filePath: $0).isMissing }
    ) -> [String] {
        known.filter { $0.step.casks.contains(token) && !$0.step.homebrewKeepsWhatItDeletes }
            .flatMap { deleted(by: $0, home: home, isOnTheMac: isOnTheMac) }
    }

    private static func deleted(by product: Product, home: URL, isOnTheMac: (String) -> Bool) -> [String] {
        product.deleting.map { PathPattern.comparablePath(of: place($0, home: home)) }.filter(isOnTheMac)
    }

    private static func place(_ path: String, home: URL) -> URL {
        guard path.hasPrefix("~/") else { return URL(filePath: path, directoryHint: .isDirectory) }
        return home.appending(path: String(path.dropFirst(2)), directoryHint: .isDirectory)
    }

    /// The word that runs in Terminal the Homebrew whose Caskroom holds `cask` (`Homebrew.wordForTerminal`). One that
    /// Peel can't look into doesn't count, since the note then says that Homebrew installed the product.
    static func brewThatMayHaveInstalled(_ cask: String) -> String? {
        Homebrew.brew(holding: cask).map(Homebrew.wordForTerminal(running:))
    }

    static func teams(naming part: String) -> Set<String> {
        Set(naming(part).map(\.team))
    }

    private static func naming(_ part: String) -> [Product] {
        let part = part.lowercased()
        return known.filter { product in
            guard !product.leaving.contains(where: { part == $0 || part.hasPrefix($0 + ".") }) else { return false }
            return product.identifiers.contains { name in
                switch name {
                case .identifier(let known), .part(let known): part == known || part.hasPrefix(known + ".")
                case .place: false
                }
            }
        }
    }

    /// The product `team` signed whose identifiers name `identifier`, or, for an app with none, whose places name
    /// `place`.
    private static func product(team: String, identifier: String?, place: String? = nil) -> Product? {
        known.first { names($0, team: team, identifier: identifier, place: place) }
    }

    private static func names(_ product: Product, team: String, identifier: String?, place: String?) -> Bool {
        product.team == team && product.identifiers.contains { name in
            switch name {
            case .identifier(let known): identifier.map { $0 == known || $0.hasPrefix(known + ".") } == true
            case .place(let known): identifier == nil && place == known
            case .part: false
            }
        }
    }

    private static func product(naming part: String, team: String) -> Product? {
        let products = naming(part).filter { $0.team == team }
        return products.count == 1 ? products[0] : nil
    }

    static func app(ofTheProductNaming part: String, team: String, among installed: [InstalledApp]) -> InstalledApp? {
        product(naming: part, team: team).flatMap { app(of: $0, among: installed) }
    }

    static func ofAPart(
        _ part: String, signedBy team: String, installed: [InstalledApp]
    ) -> (uninstaller: MakersUninstaller, app: InstalledApp)? {
        guard let app = app(ofTheProductNaming: part, team: team, among: installed),
              case .byItsMaker(let uninstaller)? = app.removedElsewhere
        else { return nil }
        return (uninstaller, app)
    }

    private static func app(of product: Product, among apps: [InstalledApp]) -> InstalledApp? {
        apps.first { app in
            app.teamIdentifier == product.team && names(
                product, team: product.team, identifier: app.bundleIdentifier?.lowercased(),
                place: PathPattern.comparablePath(of: app.url)
            )
        }
    }

    static func keepsItsScriptInside(team: String?, identifier: String?) -> Bool {
        guard let team, let identifier = identifier?.lowercased() else { return false }
        return product(team: team, identifier: identifier)?.step.scriptInsideTheApp != nil
    }

    /// Whether only root can change `url`: it and every folder above it, and what it leads to through links and every
    /// folder above that, are root's and closed to everyone else.
    static func onlyRootCanChange(_ url: URL) -> Bool {
        ClosedChain.isClosed(url, toAllBut: [0])
    }
}
