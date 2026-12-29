import Foundation
@testable import PeelCore
import PeelPrivileged
import Testing

@Suite(.withoutHomebrew) struct MakersUninstallerTests {
    private func agent(_ identifier: String, team: String?, at path: String = "/Applications/Agent.app") -> InstalledApp {
        InstalledApp(
            url: URL(filePath: path, directoryHint: .isDirectory), bundleIdentifier: identifier, name: "Agent",
            teamIdentifier: team, isSealIntact: true
        )
    }

    /// The step for `app`, as if every script and uninstaller its maker names were on the Mac, where a system wide
    /// installer puts them.
    private func step(_ app: InstalledApp) -> MakersUninstaller.Step? {
        MakersUninstaller.of(
            app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
            isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }
        )?.step
    }

    @Test func knowsAnAgentByTheTeamAndTheIdentifierItsMakerDocuments() {
        let globalProtect = agent(
            "com.paloaltonetworks.GlobalProtect.client", team: "PXPZ95SK77", at: "/Applications/GlobalProtect.app"
        )
        #expect(step(globalProtect) == .command("sudo /Applications/GlobalProtect.app/Contents/Resources/uninstall_gp.sh"))
        #expect(MakersUninstaller.of(agent("com.paloaltonetworks.cortex.agent", team: "PXPZ95SK77")) != nil)
        #expect(MakersUninstaller.of(agent("com.cisco.secureclient.gui", team: "DE8Y96K9QP"))?.maker == "Cisco")
        #expect(MakersUninstaller.of(agent("com.microsoft.wdav", team: "UBF8T346G9"))?.maker == "Microsoft")
        #expect(MakersUninstaller.of(agent("com.netskope.client.Netskope-Client", team: "24W52P9M7W")) != nil)
        #expect(MakersUninstaller.of(agent("com.fortinet.FortiClient", team: "AH4XFXJ7DK")) != nil)
        #expect(
            step(agent("com.bitdefender.EndpointSecurityforMac", team: "GUNFMW623Y"))
                == .uninstaller(URL(filePath: "/Applications/Bitdefender/EndpointSecurityforMacUninstaller.app", directoryHint: .isDirectory))
        )
        #expect(
            step(agent("com.sophos.endpoint.uiserver", team: "2H5GFH3774"))
                == .uninstaller(URL(filePath: "/Applications/Sophos/Remove Sophos Endpoint.app", directoryHint: .isDirectory))
        )
        let eset = agent("com.eset.ees.g2", team: "P8DQRXPVLP", at: "/Applications/ESET Endpoint Security.app")
        #expect(
            step(eset) == .uninstaller(
                URL(
                    filePath: "/Applications/ESET Endpoint Security.app/Contents/Helpers/Uninstaller.app",
                    directoryHint: .isDirectory
                )
            )
        )
    }

    @Test func knowsAVPNWhoseMakerDocumentsItsOwnUninstall() {
        let express = agent("com.express.vpn", team: "TC292Y5427", at: "/Applications/ExpressVPN.app")
        let tunnelblick = agent("net.tunnelblick.tunnelblick", team: "Z2SG5H3HC8", at: "/Applications/Tunnelblick.app")

        #expect(MakersUninstaller.of(express)?.step == .inTheApp(express.url))
        #expect(MakersUninstaller.of(agent("com.privateinternetaccess.vpn", team: "5357M5NW9W"))?.step == .inTheApp(
            URL(filePath: "/Applications/Agent.app", directoryHint: .isDirectory)
        ))
        #expect(MakersUninstaller.of(tunnelblick)?.maker == "Tunnelblick")
        let warp = agent("com.cloudflare.1dot1dot1dot1.macos", team: "68WVV388M8", at: "/Applications/Cloudflare WARP.app")
        #expect(step(warp) == .command("'/Applications/Cloudflare WARP.app/Contents/Resources/uninstall.sh'"))
        #expect(
            step(agent("com.zerotier.ZeroTier-UI", team: "8ZD9JUCZ4V"))
                == .command("sudo '/Library/Application Support/ZeroTier/One/uninstall.sh'")
        )
        #expect(MakersUninstaller.of(agent("com.zerotier.ZeroTier-One", team: "8ZD9JUCZ4V"))?.maker == "ZeroTier")
        #expect(MakersUninstaller.of(agent("com.electron.ivpn-ui", team: "WQXXM75BYN"))?.step == .onItsDiskImage)
        #expect(MakersUninstaller.of(agent("net.ivpn.client.IVPN", team: "WQXXM75BYN"))?.maker == "IVPN")
        #expect(MakersUninstaller.of(agent("com.electron.ivpn-ui", team: "ABCDE12345")) == nil)
    }

    @Test func knowsAnAgentAndABackupAppWhoseMakersDocumentTheirOwnUninstall() {
        let arq = agent("com.haystacksoftware.Arq", team: "48ZCSDVL96", at: "/Applications/Arq.app")

        #expect(
            step(agent("com.zscaler.zscaler", team: "PCBCQZJ7S7"))
                == .uninstaller(URL(filePath: "/Applications/Zscaler/UninstallApplication.app", directoryHint: .isDirectory))
        )
        #expect(MakersUninstaller.of(agent("com.zscaler.tray", team: "PCBCQZJ7S7"))?.maker == "Zscaler")
        #expect(MakersUninstaller.of(arq)?.step == .inTheApp(arq.url))
        #expect(MakersUninstaller.of(agent("com.zscaler.zscaler", team: "ABCDE12345")) == nil)
    }

    @Test func knowsALocalServerStackWhoseMakerSaysToUseItsOwnUninstall() {
        let herd = agent("de.beyondco.herd", team: "8Z259RPWAC", at: "/Applications/Herd.app")
        let herdInTheHome = agent("de.beyondco.herd", team: "8Z259RPWAC", at: "/Users/me/Applications/Herd.app")

        #expect(step(herd) == .command("bash /Applications/Herd.app/Contents/Resources/uninstall"))
        #expect(step(herdInTheHome) == .command("bash ~/Applications/Herd.app/Contents/Resources/uninstall"))
        #expect(MakersUninstaller.of(herd, isOnTheMac: { _ in true })?.maker == "Beyond Code")
        #expect(MakersUninstaller.of(agent("de.beyondco.herd", team: "ABCDE12345"), isOnTheMac: { _ in true }) == nil)
    }

    @Test func knowsADataRecoveryAppAndAMalwareScannerWhoseMakersDocumentTheirOwnUninstall() {
        let diskDrill = agent("com.cleverfiles.DiskDrill", team: "Z6C22PNU8R", at: "/Applications/Disk Drill.app")
        let malwarebytes = agent(
            "com.malwarebytes.mbam.frontend.application", team: "GVZRY6KDKR", at: "/Applications/Malwarebytes.app"
        )

        #expect(MakersUninstaller.of(diskDrill)?.step == .inTheApp(diskDrill.url))
        #expect(MakersUninstaller.of(diskDrill)?.maker == "CleverFiles")
        #expect(MakersUninstaller.of(malwarebytes)?.step == .inTheApp(malwarebytes.url))
        #expect(MakersUninstaller.of(malwarebytes)?.maker == "Malwarebytes")
        #expect(MakersUninstaller.of(agent("com.cleverfiles.DiskDrill", team: "ABCDE12345")) == nil)
    }

    @Test func knowsKasperskyByTheTeamAndIdentifierItsSignatureNames() {
        let kaspersky = agent(
            "com.kaspersky.kav", team: "2Y8XE5CQ94", at: "/Applications/Kaspersky Anti-Virus For Mac.app"
        )

        #expect(MakersUninstaller.of(kaspersky)?.step == .inTheApp(kaspersky.url))
        #expect(MakersUninstaller.of(kaspersky)?.maker == "Kaspersky")
        #expect(MakersUninstaller.of(agent("com.kaspersky.kav", team: "ABCDE12345")) == nil)
    }

    @Test func knowsTheAppsWhoseMakersPagesAndSignedInstallersWereReadOnTheMac() {
        let karabiner = agent(
            "org.pqrs.Karabiner-Elements.Settings", team: "G43BCU2T37", at: "/Applications/Karabiner-Elements.app"
        )
        let eset = agent("com.eset.ecs.g2", team: "P8DQRXPVLP", at: "/Applications/ESET Cyber Security.app")
        let ccc = agent("com.bombich.ccc", team: "L4F2DED5Q7", at: "/Applications/Carbon Copy Cloner.app")
        let utility = agent(
            "com.wacom.RemoveWacomTablet", team: "EG27766DY7",
            at: "/Applications/Wacom Tablet.localized/Wacom Tablet Utility.app"
        )

        #expect(MakersUninstaller.of(karabiner)?.step == .inTheApp(karabiner.url))
        #expect(MakersUninstaller.of(agent("org.pqrs.Karabiner-EventViewer", team: "G43BCU2T37")) == nil)
        #expect(
            step(agent("com.canonical.multipassGui", team: "X4QN7LTP59"))
                == .command("sudo sh '/Library/Application Support/com.canonical.multipass/uninstall.sh'")
        )
        #expect(step(eset) == .uninstaller(
            URL(filePath: "/Applications/ESET Cyber Security.app/Contents/Helpers/Uninstaller.app", directoryHint: .isDirectory)
        ))
        #expect(
            step(agent("com.crashplan.desktop", team: "UGHXR79U6M"))
                == .uninstaller(URL(filePath: "/Library/Application Support/CrashPlan/Uninstall.app", directoryHint: .isDirectory))
        )
        #expect(MakersUninstaller.of(ccc)?.step == .inTheApp(ccc.url))
        #expect(MakersUninstaller.of(ccc)?.maker == "Bombich Software")
        #expect(step(utility) == .uninstaller(utility.url))
        #expect(MakersUninstaller.of(utility)?.removes == "Wacom Tablet")
        #expect(
            step(agent("com.wacom.WacomCenter", team: "EG27766DY7"))
                == .uninstaller(URL(filePath: "/Applications/Wacom Tablet.localized/Wacom Tablet Utility.app", directoryHint: .isDirectory))
        )
        #expect(MakersUninstaller.of(agent("com.wacom.Wacom-Display-Settings", team: "EG27766DY7"))?.maker == "Wacom")
        for helper in ["com.wacom.TabletDriver", "com.wacom.DataStoreMgr", "com.wacom.UpdateHelper"] {
            #expect(MakersUninstaller.of(agent(helper, team: "EG27766DY7"))?.maker == "Wacom", "\(helper)")
        }
        #expect(MakersUninstaller.of(agent("com.canonical.multipassGui", team: "ABCDE12345")) == nil)
        #expect(
            step(agent("com.backblaze.Backblaze", team: "G4K4BQ7S8J"))
                == .uninstaller(URL(filePath: "/Library/Backblaze.bzpkg/UninstallBackblaze.app", directoryHint: .isDirectory))
        )
        let iStat = agent("com.bjango.istatmenus", team: "Y93TK974AT", at: "/Applications/iStat Menus.app")
        #expect(MakersUninstaller.of(iStat)?.step == .inTheApp(iStat.url))
        #expect(MakersUninstaller.of(agent("com.bjango.istatmenus-mas", team: "Y93TK974AT")) == nil)
        #expect(
            MakersUninstaller.of(agent("com.splashtop.Splashtop-Streamer", team: "CPQQ3AW49Y"))?.step == .onItsDiskImage
        )
        #expect(
            step(agent("org.opensc-project.mac.opensctoken.OpenSCTokenApp", team: "L7897KTAHV"))
                == .command("sudo /usr/local/bin/opensc-uninstall")
        )
    }

    @Test func findsTheMakersStepForWhatAnAppThatLeftLeftBehind() {
        func gone(_ identifier: String, team: String) -> RememberedApp {
            RememberedApp(
                bundleIdentifier: identifier, name: "Gone", teamIdentifier: team, lastSeen: .now,
                lastPath: "/Applications/Gone.app"
            )
        }
        func step(_ app: RememberedApp, isThere: Bool = true) -> MakersUninstaller.Step? {
            MakersUninstaller.ofWhatIsLeft(
                by: app, installed: [], home: URL(filePath: "/Users/me", directoryHint: .isDirectory),
                isOnTheMac: { _ in isThere }, isOnlyRoots: { _ in true },
                isTheMakers: { _, team in team == app.teamIdentifier }
            )?.step
        }

        #expect(step(gone("com.box.desktop", team: "M683GB7CPW")) == .fromTheMakersPage)
        #expect(step(gone("com.crashplan.desktop", team: "UGHXR79U6M")) == .uninstaller(
            URL(filePath: "/Library/Application Support/CrashPlan/Uninstall.app", directoryHint: .isDirectory)
        ))
        #expect(step(gone("com.crashplan.desktop", team: "UGHXR79U6M"), isThere: false) == .fromTheMakersPage)
        #expect(step(gone("com.zerotier.zerotier-one", team: "8ZD9JUCZ4V")) == .command(
            "sudo '/Library/Application Support/ZeroTier/One/uninstall.sh'"
        ))
        #expect(step(gone("com.paloaltonetworks.GlobalProtect.client", team: "PXPZ95SK77")) == .notOnTheMac)
        #expect(step(gone("com.express.vpn", team: "TC292Y5427")) == .notOnTheMac)
        #expect(step(gone("net.tunnelblick.tunnelblick", team: "Z2SG5H3HC8")) == .fromTheMakersPage)
        #expect(step(gone("com.bjango.istatmenus", team: "Y93TK974AT")) == .fromTheMakersPage)
        #expect(step(gone("com.avast.av.uninstaller", team: "6H4HRTU5E3")) == nil)
        #expect(step(gone("com.box.desktop", team: "ABCDE12345")) == nil)
        #expect(MakersUninstaller.ofWhatIsLeft(by: gone("com.box.desktop", team: "M683GB7CPW"), installed: [])?.removes == nil)
    }

    @Test func knowsAPartOfAProductItsMakerShipsOutsideTheApp() {
        func step(team: String, part: String) -> MakersUninstaller.Step? {
            MakersUninstaller.ofWhatIsLeft(
                team: team, part: part, installed: [], home: URL(filePath: "/Users/me", directoryHint: .isDirectory),
                isOnTheMac: { _ in true }, isOnlyRoots: { _ in true }, isTheMakers: { _, signer in signer == team }
            )?.step
        }
        let bitdefender = MakersUninstaller.Step.uninstaller(
            URL(filePath: "/Library/Bitdefender/Central/Agent/BitdefenderUninstaller.app", directoryHint: .isDirectory)
        )

        #expect(step(team: "UGHXR79U6M", part: "com.crashplan.service") != nil)
        #expect(step(team: "UGHXR79U6M", part: "com.crashplan.engine") != nil)
        #expect(step(team: "GUNFMW623Y", part: "com.bitdefender.agent") == bitdefender)
        #expect(step(team: "GUNFMW623Y", part: "com.bitdefender.upgrade") == bitdefender)
        #expect(step(team: "PXPZ95SK77", part: "com.paloaltonetworks.cortex.agent") != nil)
        #expect(step(team: "PXPZ95SK77", part: "com.paloaltonetworks.gp.pangpd") == nil)
        #expect(step(team: "ABCDE12345", part: "com.crashplan.service") == nil)
        #expect(MakersUninstaller.of(agent("com.crashplan.service", team: "UGHXR79U6M")) == nil)
    }

    @Test func whatIsLeftHasNoStepWhileAnAppOfThatProductIsInstalled() {
        func gone(_ identifier: String, team: String) -> RememberedApp {
            RememberedApp(
                bundleIdentifier: identifier, name: "Gone", teamIdentifier: team, lastSeen: .now,
                lastPath: "/Applications/Gone.app"
            )
        }
        func left(by app: RememberedApp, installed: [InstalledApp]) -> MakersUninstaller? {
            MakersUninstaller.ofWhatIsLeft(
                by: app, installed: installed, isOnTheMac: { _ in true }, isOnlyRoots: { _ in true },
                isTheMakers: { _, _ in true }
            )
        }
        func left(part: String, installed: [InstalledApp]) -> MakersUninstaller? {
            MakersUninstaller.ofWhatIsLeft(
                team: "GUNFMW623Y", part: part, installed: installed, isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }
            )
        }
        let vpn = gone("com.bitdefender.vpn", team: "GUNFMW623Y")
        let antivirus = agent("com.bitdefender.antivirusformac", team: "GUNFMW623Y")
        let anotherProduct = agent("com.bitdefender.EndpointSecurityforMac", team: "GUNFMW623Y")
        let anotherTeams = agent("com.bitdefender.antivirusformac", team: "ABCDE12345")
        let avastsUninstaller = agent("com.avast.av.uninstaller", team: "6H4HRTU5E3")

        #expect(left(by: vpn, installed: []) != nil)
        #expect(left(by: vpn, installed: [antivirus]) == nil)
        #expect(left(by: vpn, installed: [anotherProduct, anotherTeams]) != nil)
        #expect(left(part: "com.bitdefender.agent", installed: [antivirus]) == nil)
        #expect(left(part: "com.bitdefender.agent", installed: [anotherProduct]) != nil)
        #expect(left(by: gone("com.avast.aafm", team: "6H4HRTU5E3"), installed: [avastsUninstaller]) != nil)
    }

    @Test func findsCrashPlansUninstallerForOneAccountOrItsDownload() throws {
        let home = try TemporaryDirectory()
        let empty = try TemporaryDirectory()
        let forOneAccount = try home.directory("Library/Application Support/CrashPlan/Uninstall.app")
        let forEveryone = "/Library/Application Support/CrashPlan/Uninstall.app"
        let crashPlan = agent("com.crashplan.desktop", team: "UGHXR79U6M", at: "/Applications/CrashPlan.app")
        func step(in home: URL, forEveryoneIsThere: Bool, signedByTheMaker: Bool = true) -> MakersUninstaller.Step? {
            MakersUninstaller.of(
                crashPlan, home: home,
                isOnTheMac: { path in
                    PathPattern.comparablePath(of: URL(filePath: path)) == forEveryone
                        ? forEveryoneIsThere : !URL(filePath: path).isMissing
                },
                isTheMakers: { _, _ in signedByTheMaker }
            )?.step
        }

        #expect(step(in: home.url, forEveryoneIsThere: false) == .uninstaller(forOneAccount))
        #expect(step(in: empty.url, forEveryoneIsThere: false) == .fromTheMakersPage)
        #expect(
            step(in: home.url, forEveryoneIsThere: true)
                == .uninstaller(URL(filePath: forEveryone, directoryHint: .isDirectory))
        )
        #expect(step(in: home.url, forEveryoneIsThere: false, signedByTheMaker: false) == .notTrusted)
    }

    @Test func knowsAnAppItsMakerShipsWithoutAnIdentifierByWhereItPutsItAndByItsTeam() {
        func notify(at path: String, team: String?) -> InstalledApp {
            InstalledApp(
                url: URL(filePath: path, directoryHint: .isDirectory), bundleIdentifier: nil, name: "OpenSC Notify",
                teamIdentifier: team, isSealIntact: true
            )
        }
        let script = MakersUninstaller.Step.command("sudo /usr/local/bin/opensc-uninstall")

        #expect(step(notify(at: "/Applications/Utilities/OpenSC Notify.app", team: "L7897KTAHV")) == script)
        #expect(step(notify(at: "/Applications/OpenSC Notify.app", team: "L7897KTAHV")) == script)
        #expect(step(notify(at: "/Applications/Notify.app", team: "L7897KTAHV")) == nil)
        #expect(step(notify(at: "/Applications/Utilities/OpenSC Notify.app", team: "ABCDE12345")) == nil)
        #expect(step(notify(at: "/Applications/Utilities/OpenSC Notify.app", team: nil)) == nil)
        #expect(step(agent("org.example.notify", team: "L7897KTAHV", at: "/Applications/OpenSC Notify.app")) == nil)
    }

    @Test func saysWhatTheMakersStepLeavesAsFarAsItIsOnTheMac() {
        let token = agent("org.opensc-project.mac.opensctoken.OpenSCTokenApp", team: "L7897KTAHV")
        let module = "/opt/homebrew/etc/pkcs11/modules/opensc.module"
        func leftBehind(moduleIsThere: Bool) -> LeftInTheSystem? {
            MakersUninstaller.of(
                token, isOnTheMac: { $0 != module || moduleIsThere }, isOnlyRoots: { _ in true },
                isTheMakers: { _, _ in true }
            )?.leftBehind
        }

        #expect(leftBehind(moduleIsThere: true)?.paths == [module])
        #expect(leftBehind(moduleIsThere: true)?.command == "sudo rm \(module)")
        #expect(leftBehind(moduleIsThere: false) == nil)
    }

    @Test func knowsBitdefenderForHomeByItsAppsAndOpensItsUninstaller() {
        let uninstaller = MakersUninstaller.Step.uninstaller(
            URL(filePath: "/Library/Bitdefender/Central/Agent/BitdefenderUninstaller.app", directoryHint: .isDirectory)
        )
        let identifiers = [
            "com.bitdefender.antivirusformac", "com.bitdefender.coresecurity", "com.bitdefender.agentui",
            "com.bitdefender.vpn",
        ]

        for identifier in identifiers {
            #expect(step(agent(identifier, team: "GUNFMW623Y")) == uninstaller, "\(identifier)")
            #expect(MakersUninstaller.of(agent(identifier, team: "ABCDE12345")) == nil, "\(identifier)")
        }
        #expect(
            step(agent("com.bitdefender.endpointsecurityformac", team: "GUNFMW623Y"))
                == .uninstaller(URL(filePath: "/Applications/Bitdefender/EndpointSecurityforMacUninstaller.app/"))
        )
    }

    @Test func knowsTheAppsWhoseUninstallerTheirMakersPageOffersToDownload() {
        #expect(MakersUninstaller.of(agent("com.box.desktop", team: "M683GB7CPW"))?.step == .fromTheMakersPage)
        #expect(MakersUninstaller.of(agent("com.box.desktop.helper", team: "M683GB7CPW"))?.maker == "Box")
        let webex = MakersUninstaller.of(agent("Cisco-Systems.Spark", team: "DE8Y96K9QP"))
        #expect(webex?.step == .fromTheMakersPage)
        #expect(webex?.maker == "Cisco")
        #expect(MakersUninstaller.of(agent("Cisco-Systems.Spark", team: "ABCDE12345")) == nil)
        #expect(MakersUninstaller.of(agent("org.gpgtools.gpgkeychain", team: "PKV8ZPD836"))?.step == .fromTheMakersPage)
        #expect(MakersUninstaller.of(agent("com.datadoghq.agent", team: "JKFCB4CN7C"))?.step == .fromTheMakersPage)
    }

    @Test func knowsTheAppsWhoseMakersUninstallersWereRunOnTheMac() {
        let avast = agent("com.avast.AAFM", team: "6H4HRTU5E3", at: "/Applications/Avast.app")
        let avastUninstaller = agent(
            "com.avast.av.uninstaller", team: "6H4HRTU5E3", at: "/Applications/com.avast.av.uninstaller.app"
        )
        let avg = agent("com.avg.Antivirus", team: "XSJ59WMJBM", at: "/Applications/AVGAntivirus.app")
        let avgUninstaller = agent(
            "com.avg.av.uninstaller", team: "XSJ59WMJBM", at: "/Applications/com.avg.av.uninstaller.app"
        )
        let trendMicro = agent(
            "com.trendmicro.AFMAgent", team: "E8P47U2H32", at: "/Applications/TrendMicro.localized/AFMAgent.app"
        )
        let trendMicroUninstaller = agent(
            "com.trendmicro.iTIS.UninstallerLauncher", team: "E8P47U2H32",
            at: "/Applications/TrendMicro.localized/UninstallerLauncher.app"
        )

        #expect(step(avast) == .uninstaller(avastUninstaller.url))
        #expect(MakersUninstaller.of(avastUninstaller)?.step == .uninstaller(avastUninstaller.url))
        #expect(MakersUninstaller.of(avastUninstaller)?.removes == "Avast Security")
        #expect(step(avg) == .uninstaller(avgUninstaller.url))
        #expect(MakersUninstaller.of(avgUninstaller)?.removes == "AVG AntiVirus")
        #expect(step(trendMicro) == .uninstaller(trendMicroUninstaller.url))
        #expect(MakersUninstaller.of(trendMicroUninstaller)?.removes == "Trend Micro Antivirus")
        #expect(MakersUninstaller.of(agent("com.trendmicro.iTIS.SupportTool", team: "E8P47U2H32"))?.maker == "Trend Micro")
        #expect(
            step(agent("com.tuxera.TuxeraDiskManager", team: "PPNVCC9Z68"))
                == .command("sudo /Library/Filesystems/tuxera_ntfs.fs/Contents/Resources/Support/uninstall-package.sh")
        )
        let music = agent("com.bearisdriving.BGM.App", team: "PR7PXC66S5", at: "/Applications/Background Music.app")
        #expect(step(music) == .command("bash '/Applications/Background Music.app/Contents/Resources/uninstall.sh'"))
        #expect(MakersUninstaller.of(agent("com.avast.AAFM", team: "XSJ59WMJBM")) == nil)
        #expect(MakersUninstaller.of(agent("com.trendmicro.antivirusone", team: "E8P47U2H32")) == nil)
    }

    @Test func givesTheUninstallScriptOfTheCiscoClientThatIsOnTheMac() {
        let anyConnect = agent("com.cisco.anyconnect.gui", team: "DE8Y96K9QP")
        let secureClient = "/opt/cisco/secureclient/bin/cisco_secure_client_uninstall.sh"

        let found = MakersUninstaller.of(anyConnect, isOnTheMac: { $0 == secureClient }, isOnlyRoots: { _ in true })
        #expect(found?.step == .command("sudo \(secureClient)"))
        #expect(found?.instructions.absoluteString.contains("224782") == true)
        let older = MakersUninstaller.of(anyConnect, isOnTheMac: { $0 != secureClient }, isOnlyRoots: { _ in true })
        #expect(older?.step == .command("sudo /opt/cisco/anyconnect/bin/vpn_uninstall.sh"))
        #expect(older?.instructions.absoluteString.contains("anyconnect410") == true)
        #expect(MakersUninstaller.of(anyConnect) { _ in false }?.step == .notOnTheMac)
    }

    /// A script inside the app runs where the app is, which need not be /Applications, and a step whose script or
    /// uninstaller isn't on the Mac is never offered: its command could only fail.
    @Test func offersOnlyAStepWhoseScriptOrUninstallerIsOnTheMac() throws {
        let directory = try TemporaryDirectory()
        let script = try directory.file("My Apps/Background Music.app/Contents/Resources/uninstall.sh", bytes: 0)
        let music = InstalledApp(
            url: try directory.directory("My Apps/Background Music.app"), bundleIdentifier: "com.bearisdriving.BGM.App",
            name: "Background Music", teamIdentifier: "PR7PXC66S5", isSealIntact: true
        )
        let globalProtect = InstalledApp(
            url: try directory.directory("My Apps/GlobalProtect.app"),
            bundleIdentifier: "com.paloaltonetworks.GlobalProtect.client", name: "GlobalProtect",
            teamIdentifier: "PXPZ95SK77"
        )

        #expect(MakersUninstaller.of(music)?.step == .command("bash '\(script.path(percentEncoded: false))'"))
        #expect(MakersUninstaller.of(music)?.appOfItsScript == music.url)
        #expect(MakersUninstaller.of(globalProtect)?.step == .notOnTheMac)
        #expect(MakersUninstaller.of(globalProtect)?.maker == "Palo Alto Networks")
        #expect(MakersUninstaller.of(agent("com.zerotier.ZeroTier-UI", team: "8ZD9JUCZ4V")) { _ in false }?.step == .notOnTheMac)
        #expect(MakersUninstaller.of(agent("com.netskope.client", team: "24W52P9M7W")) { _ in false }?.step == .notOnTheMac)
        #expect(MakersUninstaller.of(agent("com.box.desktop", team: "M683GB7CPW")) { _ in false }?.step == .fromTheMakersPage)
    }

    @Test func anUninstallerAtItsPlaceSignedByAnotherTeamIsNotTheMakers() {
        let netskope = agent("com.netskope.client", team: "24W52P9M7W")
        func step(signedByTheMaker: Bool) -> MakersUninstaller.Step? {
            MakersUninstaller.of(
                netskope, isOnTheMac: { _ in true }, isOnlyRoots: { _ in true },
                isTheMakers: { _, _ in signedByTheMaker }
            )?.step
        }

        #expect(step(signedByTheMaker: true) == .uninstaller(URL(filePath: "/Applications/Remove Netskope Client.app/")))
        #expect(step(signedByTheMaker: false) == .notTrusted)
    }

    @Test func aScriptNothingVouchesForGetsNoCommand() throws {
        let directory = try TemporaryDirectory()
        try directory.file("Downloads/GlobalProtect.app/Contents/Resources/uninstall_gp.sh")
        let unsealed = InstalledApp(
            url: try directory.directory("Downloads/GlobalProtect.app"),
            bundleIdentifier: "com.paloaltonetworks.GlobalProtect.client", name: "GlobalProtect",
            teamIdentifier: "PXPZ95SK77", isSealIntact: false
        )
        let accounts = try directory.file("bin/opensc-uninstall")
        let openSC = agent("org.opensc-project.mac.opensctoken", team: "L7897KTAHV")

        #expect(MakersUninstaller.of(unsealed)?.step == .notTrusted)
        #expect(MakersUninstaller.onlyRootCanChange(accounts) == false)
        #expect(MakersUninstaller.onlyRootCanChange(URL(filePath: "/bin/sh")))
        let openSCsStep = MakersUninstaller.of(openSC, isOnTheMac: { _ in true }, isOnlyRoots: { _ in false })?.step
        #expect(openSCsStep == .notTrusted)
    }

    /// The app is unsigned here, so its seal no longer holds, though it was listed while it did.
    @Test func aScriptInAnAppThatChangedSinceItWasListedGetsNoCommand() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("root/Applications/Background Music.app/Contents/Resources/uninstall.sh")
        let listed = InstalledApp(
            url: try directory.directory("root/Applications/Background Music.app"),
            bundleIdentifier: "com.bearisdriving.BGM.App", name: "Background Music", teamIdentifier: "PR7PXC66S5",
            isSealIntact: true
        )
        try #require(MakersUninstaller.of(listed)?.step != .notTrusted)

        let plan = await Uninstallation.prepare(
            listed, installedApps: [listed],
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
                rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
            )
        )

        let removed = try #require(plan.removedElsewhere)
        guard case .byItsMaker(let uninstaller) = removed else {
            Issue.record("\(removed)")
            return
        }
        #expect(uninstaller.step == .notTrusted)
    }

    @Test func readsASealAgainOnlyWhereAListingReadOne() async {
        func app(isSealIntact: Bool?) -> InstalledApp {
            InstalledApp(
                url: URL(filePath: "/Applications/Tide.app"), bundleIdentifier: "org.example.tide", name: "Tide",
                isSealIntact: isSealIntact
            )
        }

        #expect(await app(isSealIntact: true).withItsSealReadAgain { _ in false }.isSealIntact == false)
        #expect(await app(isSealIntact: false).withItsSealReadAgain { _ in true }.isSealIntact == true)
        #expect(await app(isSealIntact: nil).withItsSealReadAgain { _ in true }.isSealIntact == nil)
    }

    @Test func aLinkCountsOnlyWhenWhatItLeadsToIsClosedToo() throws {
        let directory = try TemporaryDirectory()
        let open = try directory.file("open/uninstall")
        let closed = try directory.file("closed/uninstall")
        try directory.setPermissions(0o777, of: "open")
        defer { try? directory.setPermissions(0o755, of: "open") }
        let bin = try directory.directory("bin")
        try FileManager.default.createSymbolicLink(at: bin.appending(path: "open-uninstall"), withDestinationURL: open)
        try FileManager.default.createSymbolicLink(at: bin.appending(path: "closed-uninstall"), withDestinationURL: closed)
        let rootOrThisAccount: Set<uid_t> = [0, getuid()]

        #expect(!ClosedChain.isClosed(bin.appending(path: "open-uninstall"), toAllBut: rootOrThisAccount))
        #expect(ClosedChain.isClosed(bin.appending(path: "closed-uninstall"), toAllBut: rootOrThisAccount))
        #expect(MakersUninstaller.onlyRootCanChange(URL(filePath: "/etc/hosts")))
    }

    @Test func aSealHoldsOnlyWhileNothingInTheBundleChanged() throws {
        let directory = try TemporaryDirectory()
        let (bundle, script) = try Self.signedMaker(in: directory)
        #expect(CodeSignature.sealHolds(at: bundle))

        try Data("exit 1\n".utf8).write(to: script)

        #expect(!CodeSignature.sealHolds(at: bundle))
    }

    @Test func asManySealChecksAsTheProcessorsAllFinish() async throws {
        let directory = try TemporaryDirectory()
        let bundle = try Self.signedMaker(in: directory).bundle
        let checks = ProcessInfo.processInfo.activeProcessorCount

        let held = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<checks {
                group.addTask { CodeSignature.sealHolds(at: bundle) }
            }
            return await group.reduce(0) { $0 + ($1 ? 1 : 0) }
        }

        #expect(held == checks)
    }

    private static func signedMaker(in directory: borrowing TemporaryDirectory) throws -> (bundle: URL, script: URL) {
        let bundle = try directory.directory("Maker.app")
        let info: [String: Any] = ["CFBundleIdentifier": "org.example.maker", "CFBundleExecutable": "Maker"]
        try directory.file(
            "Maker.app/Contents/Info.plist",
            contents: try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        )
        try directory.directory("Maker.app/Contents/MacOS")
        try FileManager.default.copyItem(
            at: URL(filePath: "/bin/cat"), to: bundle.appending(path: "Contents/MacOS/Maker")
        )
        let script = try directory.file("Maker.app/Contents/Resources/uninstall.sh", contents: Data("exit 0\n".utf8))
        let signing = try Process.run(
            URL(filePath: "/usr/bin/codesign"),
            arguments: ["--force", "--sign", "-", bundle.path(percentEncoded: false)]
        )
        signing.waitUntilExit()
        try #require(signing.terminationStatus == 0)
        return (bundle, script)
    }

    @Test func aSealBreaksWhenAProgramInsideOrAnotherSliceChanges() throws {
        let directory = try TemporaryDirectory()
        let bundle = try directory.directory("Maker.app")
        let helper = try directory.directory("Maker.app/Contents/Helpers/Tool.app")
        for (app, name) in [(helper, "Tool"), (bundle, "Maker")] {
            let programs = app.appending(path: "Contents/MacOS", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: programs, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: URL(filePath: "/bin/cat"), to: programs.appending(path: name))
            let info: [String: Any] = ["CFBundleIdentifier": "org.example.\(name.lowercased())", "CFBundleExecutable": name]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: app.appending(path: "Contents/Info.plist"))
            let signing = try Process.run(
                URL(filePath: "/usr/bin/codesign"), arguments: ["--force", "--sign", "-", app.path(percentEncoded: false)]
            )
            signing.waitUntilExit()
            try #require(signing.terminationStatus == 0)
        }
        try #require(CodeSignature.sealHolds(at: bundle))
        let tool = helper.appending(path: "Contents/MacOS/Tool")

        try #require(try changeTheHeader(of: tool) { _ in true } > 0)
        #expect(!CodeSignature.sealHolds(at: bundle), "a program changed inside the app passes for the one its maker signed")
        _ = try changeTheHeader(of: tool) { _ in true }
        try #require(CodeSignature.sealHolds(at: bundle))

        let others = try changeTheHeader(of: bundle.appending(path: "Contents/MacOS/Maker")) { $0 != Self.thisMacsCPU }
        try #require(others > 0, "/bin/cat has no slice for another processor")
        #expect(!CodeSignature.sealHolds(at: bundle), "a slice this Mac doesn't run passes changed")
    }

    #if arch(arm64)
    private static let thisMacsCPU: UInt32 = 0x0100_000C
    #else
    private static let thisMacsCPU: UInt32 = 0x0100_0007
    #endif

    /// Flips a byte of the unused `reserved` field in the header of each slice of the program at `file` whose CPU type
    /// `isChanged` takes, so the slice's first page no longer matches its hash, and returns how many it changed.
    private func changeTheHeader(of file: URL, slices isChanged: (UInt32) -> Bool) throws -> Int {
        var data = try Data(contentsOf: file)
        func number(at offset: Int, bigEndian: Bool) -> UInt32 {
            let bytes = Array(data[offset..<offset + 4])
            return (bigEndian ? bytes : bytes.reversed()).reduce(0) { $0 << 8 | UInt32($1) }
        }
        let slices: [(cpu: UInt32, offset: Int)] = number(at: 0, bigEndian: true) == 0xCAFE_BABE
            ? (0..<Int(number(at: 4, bigEndian: true))).map {
                (number(at: 8 + 20 * $0, bigEndian: true), Int(number(at: 16 + 20 * $0, bigEndian: true)))
            }
            : [(number(at: 4, bigEndian: false), 0)]
        let changed = slices.filter { isChanged($0.cpu) }
        for slice in changed { data[slice.offset + 28] ^= 0xFF }
        try data.write(to: file)
        return changed.count
    }

    @Test func knowsSymantecEndpointProtectionByTheTeamItsSignatureNames() {
        let symantec = agent("com.symantec.sep.mainapp", team: "9PTGMPNXZ2", at: "/Applications/Symantec Solutions/Symantec Endpoint Protection.app")

        #expect(MakersUninstaller.of(symantec)?.step == .inTheApp(symantec.url))
        #expect(MakersUninstaller.of(agent("com.symantec.sep.mainapp", team: "ABCDE12345")) == nil)
    }

    @Test func leadsESETAvastAndSophosToTheAddressesOfTheirPagesToday() {
        let eset = MakersUninstaller.of(agent("com.eset.ees", team: "P8DQRXPVLP"))
        let avast = ["com.avast.aafm", "com.avast.av.uninstaller"].map {
            MakersUninstaller.of(agent($0, team: "6H4HRTU5E3"))
        }
        let sophos = MakersUninstaller.of(agent("com.sophos.endpoint.uiserver", team: "2H5GFH3774"))

        #expect(
            eset?.instructions.lastPathComponent
                == "kb6420-uninstall-eset-endpoint-security-or-eset-endpoint-antivirus-for-macos"
        )
        for page in avast {
            #expect(page?.instructions.path() == "/avast/en/us/home/current/solutions/uninstall-mac-security")
        }
        #expect(sophos?.instructions.lastPathComponent == "index.html")
    }

    @Test func leadsSymantecAndFortiClientToThePagesThatShowTheirStepToday() {
        let symantec = MakersUninstaller.of(agent("com.symantec.sep.mainapp", team: "9PTGMPNXZ2"))
        let fortiClient = MakersUninstaller.of(agent("com.fortinet.FortiClient", team: "AH4XFXJ7DK"))

        #expect(symantec?.instructions.host == "techdocs.broadcom.com")
        #expect(fortiClient?.instructions.path() == "/fortigate-3/technical-tip-how-to-uninstall-forticlient-on-macos-117962")
    }

    @Test func leavesTheAppgateClientToTheUninstallerOnItsDiskImage() {
        let client = agent("com.appgate.sdp", team: "HYXN7HQ378", at: "/Applications/AppGate SDP.app")
        let service = agent("com.appgate.sdp.service", team: "HYXN7HQ378")

        #expect(MakersUninstaller.of(client)?.maker == "Appgate")
        #expect(MakersUninstaller.of(client)?.step == .onItsDiskImage)
        #expect(MakersUninstaller.of(service)?.maker == "Appgate")
        #expect(MakersUninstaller.of(agent("com.appgate.sdp", team: "ABCDE12345")) == nil)
    }

    @Test func leavesRealVNCConnectToItsScriptOnlyWhileItsServerIsInstalled() {
        let installed: Set = ["/Library/RealVNC/uninstall", "/etc/vnc"]
        func found(_ app: InstalledApp, with paths: Set<String>) -> MakersUninstaller? {
            MakersUninstaller.of(
                app, isOnTheMac: { paths.contains(PathPattern.comparablePath(of: URL(filePath: $0))) },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }
            )
        }
        func left(by part: String, with paths: Set<String>) -> MakersUninstaller? {
            MakersUninstaller.ofWhatIsLeft(
                team: "ZNCQ8JEH7X", part: part, installed: [], isOnTheMac: { paths.contains($0) },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }
            )
        }
        let connect = agent("com.realvnc.rvncconnect", team: "ZNCQ8JEH7X", at: "/Applications/RealVNC Connect.app")
        let viewer = agent("com.realvnc.rvncconnect", team: "ZNCQ8JEH7X", at: "/Applications/RealVNC Connect Viewer.app")

        #expect(found(connect, with: installed)?.step == .command("sudo /Library/RealVNC/uninstall"))
        #expect(found(connect, with: installed)?.leftBehind?.paths == ["/etc/vnc"])
        #expect(found(agent("com.realvnc.rvncagent", team: "ZNCQ8JEH7X"), with: installed)?.maker == "RealVNC")
        #expect(found(viewer, with: []) == nil)
        #expect(found(agent("com.realvnc.rvncconnect", team: "ABCDE12345"), with: installed) == nil)
        #expect(left(by: "com.realvnc.rvncserver", with: installed)?.step == .command("sudo /Library/RealVNC/uninstall"))
        #expect(left(by: "com.realvnc.rvncserver.peruser", with: []) == nil)
    }

    @Test func leavesRealVNCServerToTheUninstallerBesideIt() {
        let uninstaller = agent(
            "com.realvnc.vncserver_uninstaller", team: "ZNCQ8JEH7X",
            at: "/Applications/RealVNC/Uninstall RealVNC Server.app"
        )
        let server = agent(
            "com.realvnc.vncserver_service", team: "ZNCQ8JEH7X", at: "/Applications/RealVNC/RealVNC Server.app"
        )
        let older = "/Applications/RealVNC/Uninstall VNC Server.app"
        func found(_ app: InstalledApp, with paths: Set<String>) -> MakersUninstaller? {
            MakersUninstaller.of(
                app, isOnTheMac: { paths.contains(PathPattern.comparablePath(of: URL(filePath: $0))) },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }
            )
        }

        #expect(step(server) == .uninstaller(uninstaller.url))
        #expect(found(server, with: [older])?.step == .uninstaller(URL(filePath: older, directoryHint: .isDirectory)))
        #expect(found(server, with: [older, "/etc/vnc"])?.leftBehind?.paths == ["/etc/vnc"])
        #expect(step(uninstaller) == .uninstaller(uninstaller.url))
        #expect(found(uninstaller, with: [])?.removes == "RealVNC Server")
        #expect(
            MakersUninstaller.ofWhatIsLeft(
                team: "ZNCQ8JEH7X", part: "com.realvnc.vncagent.peruser", installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }
            )?.maker == "RealVNC"
        )
    }

    @Test func leavesMurusToItsOwnStepOnlyWhileItsBootScriptsAreInstalled() {
        let murus = agent("it.murus.Murus-Menulet", team: "RNLG254GCK", at: "/Applications/Murus.app")
        func found(_ app: InstalledApp, with paths: Set<String>) -> MakersUninstaller? {
            MakersUninstaller.of(
                app, isOnTheMac: { paths.contains($0) }, isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }
            )
        }
        let bootScripts: Set = ["/Library/LaunchDaemons/it.murus.pfstartup.plist"]

        #expect(found(murus, with: bootScripts)?.step == .bootScriptsInTheApp(murus.url, section: "Status"))
        #expect(found(murus, with: bootScripts)?.maker == "The Murus Team")
        #expect(found(murus, with: []) == nil)
        #expect(found(agent("it.murus.Murus-Menulet", team: "ABCDE12345"), with: bootScripts) == nil)
    }

    @Test func readsTheStepUnderItsConditionInOnePlace() {
        let conditional = MakersUninstaller.Documented.onlyWhile(
            ["/Library/Example/uninstall"], .script("Contents/Resources/uninstall", runner: "sudo")
        )

        guard case .script(let path, let runner, _, _) = conditional.withoutConditions else {
            Issue.record("no script under the condition")
            return
        }
        #expect(path == "Contents/Resources/uninstall" && runner == "sudo")
        guard case .inTheApp = MakersUninstaller.Documented.inTheApp.withoutConditions else {
            Issue.record("a step with no condition is not itself")
            return
        }
    }

    @Test func leavesTimeMachineEditorToItsOwnUninstallCommand() {
        let editor = agent(
            "com.tclementdev.timemachineeditor.application", team: "68GTH78H6S",
            at: "/Applications/TimeMachineEditor.app"
        )

        #expect(step(editor) == .inTheApp(editor.url))
        #expect(MakersUninstaller.of(editor)?.maker == "Thomas Clement")
        #expect(MakersUninstaller.of(agent("com.tclementdev.timemachineeditor.application", team: "ABCDE12345")) == nil)
        let leftBehind = { (isOnTheMac: Bool, isOnlyRoots: Bool) in
            MakersUninstaller.ofWhatIsLeft(
                team: "68GTH78H6S", part: "com.tclementdev.timemachineeditor.scheduler", installed: [],
                isOnTheMac: { _ in isOnTheMac }, isOnlyRoots: { _ in isOnlyRoots }, isTheMakers: { _, _ in true }
            )?.step
        }
        #expect(leftBehind(true, true) == .command("sudo /Library/TimeMachineEditor/tmectl uninstall"))
        #expect(leftBehind(true, false) == .notTrusted)
        #expect(leftBehind(false, true) == .notOnTheMac)
    }

    @Test func leavesMacFUSEToTheUninstallerItsMakerOffers() {
        let left = { (team: String, part: String) in
            MakersUninstaller.ofWhatIsLeft(
                team: team, part: part, installed: [], isOnTheMac: { _ in true }, isOnlyRoots: { _ in true },
                isTheMakers: { _, _ in true }
            )
        }

        #expect(left("3T5GSNBU6W", "io.macfuse.installer.components.core")?.step == .fromTheMakersPage)
        #expect(left("3T5GSNBU6W", "io.macfuse.installer.components.preferencepane")?.step == .fromTheMakersPage)
        #expect(left("3T5GSNBU6W", "io.macfuse.app.launchservice.daemon")?.maker == "Benjamin Fleischer")
        #expect(left("ABCDE12345", "io.macfuse.installer.components.core") == nil)
    }

    @Test func takesMacFUSEOffTheListOfHomebrewAfterItsUninstallerWhenHomebrewMayHaveInstalledIt() {
        let left = { (byHomebrew: Bool) in
            MakersUninstaller.ofWhatIsLeft(
                team: "3T5GSNBU6W", part: "io.macfuse.installer.components.core", installed: [],
                isOnTheMac: { _ in true }, isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "macfuse" && byHomebrew ? "/opt/brew/bin/brew" : nil }
            )
        }

        #expect(left(true)?.step == .fromTheMakersPage)
        #expect(left(true)?.thenTakingOffHomebrew == "/opt/brew/bin/brew uninstall --cask macfuse")
        #expect(left(false)?.thenTakingOffHomebrew == nil)
    }

    private func found(_ identifier: String, team: String, installedBy cask: String?) -> MakersUninstaller? {
        MakersUninstaller.of(
            agent(identifier, team: team), home: URL(filePath: "/Users/me", directoryHint: .isDirectory),
            isOnTheMac: { _ in true }, isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
            brewThatMayHaveInstalled: { $0 == cask ? "brew" : nil }
        )
    }

    @Test(arguments: [
        ("com.express.vpn", "TC292Y5427", ["expressvpn"]),
        ("com.privateinternetaccess.vpn", "5357M5NW9W", ["private-internet-access"]),
        ("com.cloudflare.1dot1dot1dot1.macos", "68WVV388M8", ["cloudflare-warp", "cloudflare-warp@beta"]),
        ("com.zerotier.ZeroTier-UI", "8ZD9JUCZ4V", ["zerotier-one"]),
        ("net.tunnelblick.tunnelblick", "Z2SG5H3HC8", ["tunnelblick", "tunnelblick@beta"]),
        ("com.splashtop.Splashtop-Streamer", "CPQQ3AW49Y", ["splashtop-streamer"]),
        ("com.realvnc.rvncconnect", "ZNCQ8JEH7X", ["realvnc-connect"]),
        ("com.realvnc.vncserver_service", "ZNCQ8JEH7X", ["vnc-server"]),
        ("com.electron.ivpn-ui", "WQXXM75BYN", ["ivpn"]),
        ("de.beyondco.herd", "8Z259RPWAC", ["herd"]),
        ("com.malwarebytes.mbam.frontend.application", "GVZRY6KDKR", ["malwarebytes"]),
        ("com.appgate.sdp", "HYXN7HQ378", ["appgate-sdp-client"]),
        ("com.objective-see.lulu", "VBG97UB4TA", ["lulu"]),
        ("com.paragon-software.ntfs.fsapp", "LSJ6YVK468", ["paragon-ntfs"]),
        ("com.paragon-software.extfs.fsapp", "LSJ6YVK468", ["paragon-extfs", "paragon-extfs@11"]),
        ("com.haystacksoftware.Arq", "48ZCSDVL96", ["arq"]),
        ("com.backblaze.Backblaze", "G4K4BQ7S8J", ["backblaze"]),
        ("com.bombich.ccc", "L4F2DED5Q7", ["carbon-copy-cloner", "carbon-copy-cloner@6"]),
        ("com.tclementdev.timemachineeditor", "68GTH78H6S", ["timemachineeditor"]),
        ("com.canonical.multipassGui", "X4QN7LTP59", ["multipass"]),
        ("com.bjango.istatmenus", "Y93TK974AT", ["istat-menus", "istat-menus@6", "istat-menus@5"]),
        ("com.wacom.RemoveWacomTablet", "EG27766DY7", ["wacom-tablet"]),
        ("com.wacom.wacomcenter", "EG27766DY7", ["wacom-tablet"]),
        ("Cisco-Systems.Spark", "DE8Y96K9QP", ["webex"]),
        ("com.datadoghq.agent", "JKFCB4CN7C", ["datadog-agent"]),
        ("com.tuxera.TuxeraDiskManager", "PPNVCC9Z68", ["tuxera-ntfs"]),
        ("com.bearisdriving.BGM.App", "PR7PXC66S5", ["background-music"]),
    ])
    func takesAProductOffTheListOfHomebrewOnceItsMakersStepIsDone(identifier: String, team: String, casks: [String]) {
        let withoutHomebrew = found(identifier, team: team, installedBy: nil)
        #expect(withoutHomebrew != nil)
        #expect(withoutHomebrew?.thenTakingOffHomebrew == nil)
        for cask in casks {
            let installed = found(identifier, team: team, installedBy: cask)
            #expect(installed?.thenTakingOffHomebrew == "brew uninstall --cask \(cask)")
            #expect(installed?.step == withoutHomebrew?.step)
        }
    }

    @Test(arguments: [
        ("org.pqrs.Karabiner-Elements.Settings", "G43BCU2T37", "karabiner-elements"),
        ("com.cleverfiles.DiskDrill", "Z6C22PNU8R", "disk-drill"),
        ("com.eset.ecs", "P8DQRXPVLP", "eset-cyber-security"),
        ("com.box.desktop", "M683GB7CPW", "box-drive"),
        ("com.avast.AAFM", "6H4HRTU5E3", "avast-security"),
        ("com.avast.av.uninstaller", "6H4HRTU5E3", "avast-security"),
        ("com.avg.Antivirus", "XSJ59WMJBM", "avg-antivirus"),
        ("com.avg.av.uninstaller", "XSJ59WMJBM", "avg-antivirus"),
    ])
    func tellsHomebrewToGoOnWithoutTheScriptTheMakersStepRemoves(identifier: String, team: String, cask: String) {
        let installed = found(identifier, team: team, installedBy: cask)
        #expect(installed?.thenTakingOffHomebrew == "brew uninstall --cask --force \(cask)")
        #expect(installed?.step == found(identifier, team: team, installedBy: nil)?.step)
    }

    @Test(arguments: [
        ("org.opensc-project.mac.opensctoken.OpenSCTokenApp", "L7897KTAHV", ["opensc-app"]),
        ("com.objective-see.blockblock.helper", "VBG97UB4TA", ["blockblock"]),
        ("com.objective-see.ransomwhere.helper", "VBG97UB4TA", ["ransomwhere"]),
        ("com.crashplan.desktop", "UGHXR79U6M", ["crashplan"]),
        ("com.google.chromeremotedesktop.me2me-host-uninstaller", "EQHXZ8M8AV", ["chrome-remote-desktop-host"]),
        (
            "org.gpgtools.gpgkeychain", "PKV8ZPD836",
            ["gpg-suite", "gpg-suite-no-mail", "gpg-suite-pinentry", "gpg-suite@nightly"]
        ),
    ])
    func leavesToHomebrewWhatRunsTheUninstallerOfTheMakerItself(identifier: String, team: String, casks: [String]) {
        for cask in casks {
            let installed = found(identifier, team: team, installedBy: cask)
            #expect(installed?.step == .command("brew uninstall --cask \(cask)"))
            #expect(installed?.removedByHomebrew == true)
        }
        let withoutHomebrew = found(identifier, team: team, installedBy: nil)
        #expect(withoutHomebrew != nil)
        #expect(withoutHomebrew?.removedByHomebrew == false)
    }

    @Test func saysWhatOpenSCsScriptLeavesAlsoWhenHomebrewRunsIt() {
        let module = ["/opt/homebrew/etc/pkcs11/modules/opensc.module"]
        for cask in [nil, "opensc-app"] {
            let openSC = found("org.opensc-project.mac.opensctoken", team: "L7897KTAHV", installedBy: cask)
            #expect(openSC?.leftBehind?.paths == module)
        }
    }

    @Test func saysNothingOfHomebrewForAProductThatIsOnlyAPartOfItsCask() {
        #expect(found("com.microsoft.wdav", team: "UBF8T346G9", installedBy: "microsoft-office")?.thenTakingOffHomebrew == nil)
    }

    @Test func saysHomebrewInstalledAProductOnlyWhenItsCaskroomHoldsTheCask() throws {
        let directory = try TemporaryDirectory()
        try directory.file("Caskroom/vagrant/.metadata/2.4.9/20261128090000.000/Casks/vagrant.json")
        try directory.directory("Caskroom/a-folder-left-behind")
        let brew = try directory.file("bin/brew")
        chmod(brew.path(percentEncoded: false), 0o755)

        let found = Homebrew.$standIn.withValue(brew) {
            ["vagrant", "a-folder-left-behind", "flox"].map(MakersUninstaller.brewThatMayHaveInstalled)
        }

        #expect(found == ["brew", nil, nil])
    }

    @Test func leavesAWSVPNClientToHomebrewOrToItsUninstaller() {
        let uninstaller = "/Applications/AWS VPN Client/Uninstall AWS VPN Client.app"
        let client = agent("com.amazonaws.acvc.osx", team: "94KV3E626L", at: "/Applications/AWS VPN Client/AWS VPN Client.app")
        let itsUninstaller = agent("com.amazonaws.Uninstall-AWS-VPN-Client", team: "94KV3E626L", at: uninstaller)
        let byHomebrew = { (may: Bool) in { (cask: String) in cask == "aws-vpn-client" && may ? "brew" : nil } }
        let left = { (app: InstalledApp, may: Bool) in
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: byHomebrew(may)
            )
        }
        let receipt = MakersUninstaller.ofWhatIsLeft(
            team: "94KV3E626L", part: "com.amazon.awsvpnclient", installed: [], isOnTheMac: { _ in true },
            isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: byHomebrew(false)
        )
        let opensIt = MakersUninstaller.Step.uninstaller(URL(filePath: uninstaller, directoryHint: .isDirectory))

        #expect(left(client, false)?.step == opensIt)
        #expect(left(client, true)?.step == .command("brew uninstall --cask aws-vpn-client"))
        #expect(left(itsUninstaller, false)?.removes == "AWS VPN Client")
        #expect(left(itsUninstaller, false)?.step == opensIt)
        #expect(left(itsUninstaller, true)?.step == .command("brew uninstall --cask aws-vpn-client"))
        #expect(receipt?.step == opensIt)
    }

    @Test func everyIdentifierAndPartIsWrittenInLowercaseAsItIsMatched() {
        let written = MakersUninstaller.known.flatMap(\.identifiers).compactMap { name -> String? in
            switch name {
            case .identifier(let text), .part(let text): text
            case .place: nil
            }
        }

        #expect(written.filter { $0 != $0.lowercased() } == [])
    }

    @Test func leavesGoogleJapaneseInputToHomebrewOrToItsUninstaller() {
        let uninstaller = agent(
            "com.google.inputmethod.Japanese.UninstallGoogleJapaneseInput", team: "EQHXZ8M8AV",
            at: "/Applications/GoogleJapaneseInput.localized/UninstallGoogleJapaneseInput.app"
        )
        let left = { (may: Bool) in
            MakersUninstaller.of(
                uninstaller, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "google-japanese-ime" && may ? "brew" : nil }
            )
        }

        #expect(left(false)?.removes == "Google Japanese Input")
        #expect(left(false)?.step == .uninstaller(uninstaller.url))
        #expect(left(true)?.step == .command("brew uninstall --cask google-japanese-ime"))
        #expect(MakersUninstaller.of(agent("com.google.inputmethod.Japanese.UninstallGoogleJapaneseInput", team: "ABCDE12345")) == nil)
        for part in ["inputmethod.Japanese", "inputmethod.Japanese.Converter", "pkg.GoogleJapaneseInput"] {
            let found = { MakersUninstaller.ofAPart("com.google.\(part)", signedBy: $0, installed: $1)?.uninstaller.maker }
            #expect(found("EQHXZ8M8AV", [uninstaller]) == "Google", "\(part)")
            #expect(found("ABCDE12345", [uninstaller]) == nil, "\(part)")
            #expect(found("EQHXZ8M8AV", []) == nil, "\(part)")
        }
    }

    @Test func leavesOsqueryToTheCommandsOfItsPageThenToHomebrew() {
        let left = { (team: String, may: Bool) in
            MakersUninstaller.ofWhatIsLeft(
                team: team, part: "io.osquery.agent", installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "osquery" && may ? "brew" : nil }
            )
        }
        let commands = [
            "sudo launchctl unload /Library/LaunchDaemons/io.osquery.agent.plist",
            "sudo rm /Library/LaunchDaemons/io.osquery.agent.plist", "sudo rm -rf /private/var/log/osquery",
            "sudo rm -rf /private/var/osquery", "sudo rm /usr/local/bin/osquery*", "sudo rm -rf /opt/osquery",
            "sudo pkgutil --forget io.osquery.agent",
        ]

        #expect(left("3522FA9PXF", false)?.step == .command(commands.joined(separator: "; ")))
        #expect(left("3522FA9PXF", false)?.productHasNoApp == true)
        #expect(left("3522FA9PXF", true)?.thenTakingOffHomebrew == "brew uninstall --cask osquery")
        #expect(left("ABCDE12345", true) == nil)
    }

    @Test func leavesSynologyDriveToItsUninstallerThenToHomebrew() {
        let drive = agent("com.synology.CloudStation", team: "X85BAK35Y4", at: "/Applications/Synology Drive Client.app")
        let left = { (may: Bool) in
            MakersUninstaller.of(
                drive, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "synology-drive" && may ? "brew" : nil }
            )
        }
        let opensIt = MakersUninstaller.Step.uninstaller(
            drive.url.appending(path: "Contents/SharedSupport/Remove Synology Drive Client.app", directoryHint: .isDirectory)
        )

        #expect(left(false)?.step == opensIt)
        #expect(left(false)?.thenTakingOffHomebrew == nil)
        #expect(left(true)?.step == opensIt)
        #expect(left(true)?.thenTakingOffHomebrew == "brew uninstall --cask synology-drive")
    }

    @Test func leavesOktaVerifyToTheStepsOfOktaOnlyWhileDesktopMFAIsSetUp() {
        let verify = agent("com.okta.mobile", team: "B7F62B65BN", at: "/Applications/Okta Verify.app")
        let plugIn = "/Library/Security/SecurityAgentPlugins/OktaDAAuthPlugin.bundle"
        let daemonFolder = "/Library/Application Support/com.okta.deviceaccess.servicedaemon"
        func found(_ app: InstalledApp, with paths: Set<String>, byHomebrew: Bool = false) -> MakersUninstaller? {
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { paths.contains($0) },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "okta-verify" && byHomebrew ? "brew" : nil }
            )
        }
        let commands = [
            "sudo rm -rf /Library/Security/SecurityAgentPlugins/OktaDAAuthPlugin.bundle",
            "sudo launchctl unload /Library/LaunchDaemons/com.okta.deviceaccess.servicedaemon.plist",
            "sudo rm -f /Library/LaunchDaemons/com.okta.deviceaccess.servicedaemon.plist",
            "sudo rm -f /usr/local/bin/OktaDAServiceDaemon",
            "sudo rm -rf /Library/Application\\ Support/com.okta.deviceaccess.servicedaemon/",
            "sudo rm -rf \"/Applications/Okta Verify.app\"",
        ]

        #expect(found(verify, with: [plugIn])?.step == .command(commands.joined(separator: "; ")))
        #expect(found(verify, with: [daemonFolder])?.step == .command(commands.joined(separator: "; ")))
        #expect(found(verify, with: [plugIn], byHomebrew: true)?.step == .command("brew uninstall --cask okta-verify"))
        #expect(found(verify, with: []) == nil)
        #expect(found(agent("com.okta.mobile", team: "ABCDE12345"), with: [plugIn]) == nil)
    }

    @Test func leavesFinchToHomebrewOrToItsScriptWhileOnlyRootCanChangeIt() {
        let step = { (team: String, onlyRoot: Bool, cask: Bool) in
            MakersUninstaller.ofWhatIsLeft(
                team: team, part: "org.Finch.v1.19.0", installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in onlyRoot }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "finch" && cask ? "brew" : nil }
            )?.step
        }

        #expect(step("94KV3E626L", true, false) == .command("sudo bash /Applications/Finch/uninstall.sh"))
        #expect(step("94KV3E626L", false, false) == .notTrusted)
        #expect(step("94KV3E626L", true, true) == .command("brew uninstall --cask finch"))
        #expect(step("94KV3E626L", false, true) == .notTrusted)
        #expect(step("ABCDE12345", true, false) == nil)
    }

    @Test func saysWhenItsStepIsTheUninstallCommandOfHomebrew() {
        let finch = { (onlyRoot: Bool, cask: Bool) in
            MakersUninstaller.ofWhatIsLeft(
                team: "94KV3E626L", part: "org.Finch.v1.19.0", installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in onlyRoot }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "finch" && cask ? "brew" : nil }
            )?.removedByHomebrew
        }
        let macFUSE = MakersUninstaller.ofWhatIsLeft(
            team: "3T5GSNBU6W", part: "io.macfuse.installer.components.core", installed: [],
            isOnTheMac: { _ in true }, isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
            brewThatMayHaveInstalled: { $0 == "macfuse" ? "brew" : nil }
        )

        #expect(finch(true, true) == true)
        #expect(finch(true, false) == false)
        #expect(finch(false, true) == false)
        #expect(macFUSE?.thenTakingOffHomebrew != nil)
        #expect(macFUSE?.removedByHomebrew == false)
    }

    @Test func leavesOpenZFSToTheScriptItsPackagePutsWhileOnlyRootCanChangeIt() {
        let left = { (team: String, part: String, onlyRoot: Bool, cask: Bool) in
            MakersUninstaller.ofWhatIsLeft(
                team: team, part: part, installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in onlyRoot }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "openzfs" && cask ? "brew" : nil }
            )
        }
        let script = MakersUninstaller.Step.command("/usr/local/zfs/bin/uninstall-openzfsonosx.sh")

        #expect(left("735AM5QEU3", "org.openzfsonosx.zfs", true, false)?.step == script)
        #expect(left("735AM5QEU3", "org.openzfsonosx.zed", true, false)?.step == script)
        #expect(left("735AM5QEU3", "net.lundman.openzfs", true, false)?.step == script)
        #expect(left("735AM5QEU3", "org.openzfsonosx.zfs", true, false)?.productHasNoApp == true)
        #expect(left("735AM5QEU3", "org.openzfsonosx.zfs", true, true)?.step == .command("brew uninstall --cask openzfs"))
        #expect(left("735AM5QEU3", "org.openzfsonosx.zfs", false, true)?.step == .notTrusted)
        #expect(left("735AM5QEU3", "org.openzfsonosx.zfs", false, false)?.step == .notTrusted)
        #expect(left("ABCDE12345", "org.openzfsonosx.zfs", true, false) == nil)
    }

    @Test func leavesFloxToItsScriptAndSaysItDeletesEverythingInNix() {
        let left = { (team: String, onlyRoot: Bool, cask: Bool) in
            MakersUninstaller.ofWhatIsLeft(
                team: team, part: "com.floxdev.flox", installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in onlyRoot }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "flox" && cask ? "brew" : nil }
            )
        }

        #expect(left("79DC3TR3CH", true, false)?.step == .command("sudo /usr/local/share/flox/scripts/uninstall"))
        #expect(left("79DC3TR3CH", true, true)?.step == .command("brew uninstall --cask flox"))
        #expect(left("79DC3TR3CH", false, true)?.step == .notTrusted)
        #expect(left("79DC3TR3CH", true, false)?.productHasNoApp == true)
        #expect(left("79DC3TR3CH", true, false)?.deletesForGood == ["/nix"])
        #expect(left("79DC3TR3CH", true, true)?.deletesForGood == ["/nix"])
        #expect(left("ABCDE12345", true, false) == nil)
        #expect(MakersUninstaller.deletesForGood(ofCask: "flox", isOnTheMac: { _ in true }) == ["/nix"])
        #expect(MakersUninstaller.deletesForGood(ofCask: "flox", isOnTheMac: { _ in false }).isEmpty)
        #expect(MakersUninstaller.deletesForGood(ofCask: "osquery", isOnTheMac: { _ in true }).isEmpty)
    }

    @Test(arguments: [
        ("de.beyondco.herd", "8Z259RPWAC", ["/Users/me/Library/Application Support/Herd"]),
        (
            "net.tunnelblick.tunnelblick", "Z2SG5H3HC8",
            ["/Library/Application Support/Tunnelblick", "/Users/me/Library/Application Support/Tunnelblick"]
        ),
        ("uk.co.canimaansoftware.ClamXAV", "75FD6A6E5A", ["/Library/Application Support/ClamXAV"]),
    ])
    func saysWhatAStepDeletesForGoodAsFarAsItIsOnTheMac(identifier: String, team: String, places: [String]) {
        func deleted(without missing: [String] = []) -> [String]? {
            MakersUninstaller.of(
                agent(identifier, team: team), home: URL(filePath: "/Users/me", directoryHint: .isDirectory),
                isOnTheMac: { !missing.contains($0) }, brewThatMayHaveInstalled: { _ in nil }
            )?.deletesForGood
        }

        #expect(deleted() == places)
        #expect(deleted(without: [places[0]]) == Array(places.dropFirst()))
        #expect(deleted(without: places) == [])
    }

    @Test func leavesAnkaToItsScriptAndItsAgentToPeel() {
        let anka = agent("com.veertu.anka", team: "TT9FAWP6V4", at: "/Applications/Anka.app")
        let script = MakersUninstaller.Step.command(
            "sudo '/Library/Application Support/Veertu/Anka/tools/uninstall.sh'"
        )
        func found(_ app: InstalledApp, onlyRoot: Bool = true, byHomebrew: Bool = false) -> MakersUninstaller.Step? {
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in onlyRoot }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "anka-virtualization" && byHomebrew ? "brew" : nil }
            )?.step
        }
        let left = { (part: String) in
            MakersUninstaller.ofWhatIsLeft(
                team: "TT9FAWP6V4", part: part, installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: { _ in nil }
            )?.step
        }

        #expect(found(anka) == script)
        #expect(found(anka, byHomebrew: true) == .command("brew uninstall --cask anka-virtualization"))
        #expect(found(anka, onlyRoot: false) == .notTrusted)
        #expect(left("com.veertu.anka.license.pkg") == script)
        #expect(left("com.veertu.anka.agent.pkg") == nil)
        #expect(MakersUninstaller.teams(naming: "com.veertu.anka.agent.pkg").isEmpty)
        #expect(found(agent("com.veertu.anka", team: "ABCDE12345")) == nil)
    }

    @Test func leavesEnclaveToHomebrewOrToItsScriptAndSaysOnlyTheScriptDeletes() {
        let left = { (team: String, onlyRoot: Bool, cask: Bool) in
            MakersUninstaller.ofWhatIsLeft(
                team: team, part: "com.enclave.2026.6.3", installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in onlyRoot }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "enclave" && cask ? "brew" : nil }
            )
        }

        #expect(left("RKJ69PR2S5", true, false)?.step == .command("sudo /Applications/enclave/uninstall.sh"))
        #expect(left("RKJ69PR2S5", true, false)?.deletesForGood == ["/etc/enclave"])
        #expect(left("RKJ69PR2S5", true, false)?.productHasNoApp == true)
        #expect(left("RKJ69PR2S5", true, true)?.step == .command("brew uninstall --cask enclave"))
        #expect(left("RKJ69PR2S5", true, true)?.deletesForGood == [])
        #expect(left("RKJ69PR2S5", false, false)?.step == .notTrusted)
        #expect(left("ABCDE12345", true, false) == nil)
        #expect(MakersUninstaller.deletesForGood(ofCask: "enclave", isOnTheMac: { _ in true }).isEmpty)
    }

    @Test func leavesNTFSToolToItsOwnCommandWhileItsHelpersAreOnTheMac() {
        let classic = agent("com.ntfstool.aile", team: "JHJET42HR6", at: "/Applications/Ntfstool.app")
        let pro = agent("com.ntfstool.pro", team: "JHJET42HR6", at: "/Applications/NTFSTool Pro.app")
        let classicHelper = "/Library/PrivilegedHelperTools/com.apple.ntfs.system-helper"
        let proHelper = "/Library/PrivilegedHelperTools/NTFSTool Pro Helper"
        let newerProHelpers = [
            "/Library/LaunchDaemons/com.ntfstool.pro.helper.plist", "/Library/PrivilegedHelperTools/NTFSTool Pro",
            "/Library/PrivilegedHelperTools/com.ntfstool.pro.helper",
            "/Library/PrivilegedHelperTools/com.ntfstool.pro.tools",
        ]
        func found(_ app: InstalledApp, with paths: Set<String>, fromCask cask: String? = nil) -> MakersUninstaller? {
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { paths.contains($0) },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == cask ? "brew" : nil }
            )
        }
        let left = MakersUninstaller.ofWhatIsLeft(
            team: "JHJET42HR6", part: "com.apple.ntfs.system", installed: [], isOnTheMac: { $0 == classicHelper },
            isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: { _ in nil }
        )

        #expect(found(classic, with: [classicHelper])?.step == .inTheApp(classic.url))
        for helper in [proHelper] + newerProHelpers { #expect(found(pro, with: [helper])?.step == .inTheApp(pro.url)) }
        #expect(found(pro, with: [classicHelper])?.step == .inTheApp(pro.url))
        #expect(found(classic, with: [proHelper]) == nil)
        let classicCask = found(classic, with: [classicHelper], fromCask: "ntfstool")
        #expect(classicCask?.thenTakingOffHomebrew == "brew uninstall --cask ntfstool")
        let proCask = found(pro, with: [proHelper], fromCask: "ntfstool-pro")
        #expect(proCask?.thenTakingOffHomebrew == "brew uninstall --cask ntfstool-pro")
        #expect(found(classic, with: []) == nil)
        #expect(found(agent("com.ntfstool.aile", team: "ABCDE12345"), with: [classicHelper]) == nil)
        #expect(left?.step == .notOnTheMac)
    }

    @Test func leavesChefWorkstationToItsScriptOrToHomebrewWhileOnlyRootCanChangeIt() {
        let app = agent("sh.chef.chef-workstation", team: "EU3VF8YLX2", at: "/Applications/Chef Workstation App.app")
        func found(_ app: InstalledApp, onlyRoot: Bool = true, byHomebrew: Bool = false) -> MakersUninstaller? {
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in onlyRoot }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "chef-workstation" && byHomebrew ? "brew" : nil }
            )
        }
        let left = MakersUninstaller.ofWhatIsLeft(
            team: "EU3VF8YLX2", part: "io.chef.chef-workstation.app", installed: [], isOnTheMac: { _ in true },
            isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: { _ in nil }
        )
        let script = MakersUninstaller.Step.command("/opt/chef-workstation/bin/uninstall_chef_workstation")

        #expect(found(app)?.step == script)
        #expect(found(app, byHomebrew: true)?.step == .command("brew uninstall --cask chef-workstation"))
        #expect(found(app, onlyRoot: false)?.step == .notTrusted)
        #expect(found(agent("sh.chef.chef-workstation", team: "ABCDE12345")) == nil)
        #expect(left?.step == script)
    }

    @Test func leavesLittleSnitchToTheCommandInItsMenuFromVersion66() {
        let left = { (version: String?, cask: String?) in
            MakersUninstaller.of(
                InstalledApp(
                    url: URL(filePath: "/Applications/Little Snitch.app", directoryHint: .isDirectory),
                    bundleIdentifier: "at.obdev.littlesnitch", name: "Little Snitch", version: version,
                    teamIdentifier: "MLZF7K7B5R", isSealIntact: true
                ),
                home: URL(filePath: "/Users/me", directoryHint: .isDirectory),
                isOnTheMac: { _ in true }, isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == cask ? "brew" : nil }
            )
        }
        let app = URL(filePath: "/Applications/Little Snitch.app", directoryHint: .isDirectory)

        #expect(left("7.0", nil)?.step == .inTheApp(app))
        #expect(left("7.0", nil)?.thenTakingOffHomebrew == nil)
        #expect(left("6.6", nil)?.step == .inTheApp(app))
        #expect(left("6.5", nil) == nil)
        #expect(left(nil, nil) == nil)
        #expect(left("7.0", "little-snitch")?.thenTakingOffHomebrew == "brew uninstall --cask little-snitch")
        #expect(left("6.6", "little-snitch@6")?.thenTakingOffHomebrew == "brew uninstall --cask little-snitch@6")
    }

    @Test func leavesCreativeCloudToTheUninstallerOfAdobeThenToHomebrew() {
        let uninstaller = "/Applications/Utilities/Adobe Creative Cloud/ACC/Creative Cloud Uninstaller.app"
        let creativeCloud = agent(
            "com.adobe.acc.AdobeCreativeCloud", team: "JQ525L2MZD",
            at: "/Applications/Utilities/Adobe Creative Cloud/ACC/Creative Cloud.app"
        )
        let desktopService = agent(
            "com.adobe.acc.AdobeDesktopService", team: "JQ525L2MZD",
            at: "/Library/Application Support/Adobe/Adobe Desktop Common/ADS/Adobe Desktop Service.app"
        )
        let left = { (app: InstalledApp, isThere: Bool, may: Bool) in
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory),
                isOnTheMac: { !$0.hasPrefix(uninstaller) || isThere }, isOnlyRoots: { _ in true },
                isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { cask in cask == "adobe-creative-cloud" && may ? "brew" : nil }
            )
        }
        let opensTheUninstaller = MakersUninstaller.Step.uninstaller(
            URL(filePath: uninstaller, directoryHint: .isDirectory)
        )

        #expect(left(creativeCloud, true, false)?.step == opensTheUninstaller)
        #expect(left(creativeCloud, true, false)?.thenTakingOffHomebrew == nil)
        #expect(left(desktopService, true, false)?.step == opensTheUninstaller)
        #expect(left(creativeCloud, false, false)?.step == .fromTheMakersPage)
        #expect(left(creativeCloud, true, true)?.thenTakingOffHomebrew == "brew uninstall --cask adobe-creative-cloud")

        let itself = left(agent("com.adobe.ACCC.Uninstaller", team: "JQ525L2MZD", at: uninstaller), true, true)
        #expect(itself?.removes == "Creative Cloud")
        #expect(itself?.step == opensTheUninstaller)
        #expect(itself?.thenTakingOffHomebrew == "brew uninstall --cask adobe-creative-cloud")
    }

    @Test func leavesVagrantToHomebrewOrToTheCommandItsMakersPageGives() {
        let left = { (may: Bool) in
            MakersUninstaller.ofWhatIsLeft(
                team: "D38WU7D763", part: "com.vagrant.vagrant", installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { cask in cask == "vagrant" && may ? "brew" : nil }
            )?.step
        }

        #expect(left(false) == .command(
            "sudo rm -rf /opt/vagrant /usr/local/bin/vagrant && sudo pkgutil --forget com.vagrant.vagrant"
        ))
        #expect(left(true) == .command("brew uninstall --cask vagrant"))
    }

    @Test func leavesVirtualBoxToHomebrewOrToTheUninstallerOnItsDiskImage() {
        let virtualBox = agent("org.virtualbox.app.VirtualBox", team: "VB5E2TV963", at: "/Applications/VirtualBox.app")
        let byHomebrew = { (may: Bool) in { (cask: String) in cask == "virtualbox" && may ? "brew" : nil } }
        let ofTheApp = { (may: Bool) in
            MakersUninstaller.of(
                virtualBox, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: byHomebrew(may)
            )?.step
        }
        let ofAReceipt = { (may: Bool) in
            MakersUninstaller.ofWhatIsLeft(
                team: "VB5E2TV963", part: "org.virtualbox.pkg.virtualboxcli", installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: byHomebrew(may)
            )?.step
        }

        #expect(ofTheApp(false) == .onItsDiskImage)
        #expect(ofTheApp(true) == .command("brew uninstall --cask virtualbox"))
        #expect(ofAReceipt(false) == .onItsDiskImage)
        #expect(ofAReceipt(true) == .command("brew uninstall --cask virtualbox"))
    }

    @Test func leavesILokLicenseManagerToTheUninstallerOnItsDiskImageThenToHomebrew() {
        let byHomebrew = { (may: Bool) in { (cask: String) in cask == "ilok-license-manager" && may ? "brew" : nil } }
        let found = { (app: InstalledApp, may: Bool) in
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: byHomebrew(may)
            )
        }
        let ofAPart = { (part: String) in
            MakersUninstaller.ofWhatIsLeft(
                team: "TFZ8226T6X", part: part, installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: byHomebrew(false)
            )?.step
        }
        let manager = agent(
            "com.paceap.eden.iLokLicenseManager", team: "TFZ8226T6X", at: "/Applications/iLok License Manager.app"
        )
        let licenseDaemon = agent(
            "com.paceap.eden.licenseDaemon", team: "TFZ8226T6X", at: "/Library/PrivilegedHelperTools/licenseDaemon.app"
        )

        #expect(found(manager, false)?.step == .onItsDiskImage)
        #expect(found(manager, false)?.thenTakingOffHomebrew == nil)
        #expect(found(manager, true)?.step == .onItsDiskImage)
        #expect(found(manager, true)?.thenTakingOffHomebrew == "brew uninstall --cask ilok-license-manager")
        #expect(found(licenseDaemon, false)?.step == .onItsDiskImage)
        #expect(ofAPart("com.paceap.eden.licensed.agent") == .onItsDiskImage)
        #expect(ofAPart("com.paceap.pkg.eden.iLokLicenseManager") == .onItsDiskImage)
        #expect(found(agent("com.paceap.eden.iLokLicenseManager", team: "ABCDE12345"), false) == nil)
    }

    @Test func leavesAppVolumeToTheCommandInItsSettingsOrToHomebrew() {
        let appVolume = agent("io.appvolume", team: "K9H62367J4", at: "/Applications/AppVolume.app")
        let found = { (app: InstalledApp, may: Bool) in
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "appvolume" && may ? "brew" : nil }
            )?.step
        }
        let left = MakersUninstaller.ofWhatIsLeft(
            team: "K9H62367J4", part: "io.appvolume.daemon", installed: [], isOnTheMac: { _ in true },
            isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: { _ in nil }
        )

        #expect(found(appVolume, false) == .inTheApp(appVolume.url))
        #expect(found(appVolume, true) == .command("brew uninstall --cask appvolume"))
        #expect(found(agent("io.appvolume", team: "ABCDE12345"), false) == nil)
        #expect(left?.step == .notOnTheMac)
    }

    @Test func leavesDuoDesktopToTheCommandInItsPreferencesThenToHomebrew() {
        let duo = agent("com.duosecurity.duo-device-health", team: "FNN8Z5JMFP", at: "/Applications/Duo Desktop.app")
        func found(_ app: InstalledApp, byHomebrew: Bool = false) -> MakersUninstaller? {
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "duo-desktop" && byHomebrew ? "brew" : nil }
            )
        }
        let left = MakersUninstaller.ofWhatIsLeft(
            team: "FNN8Z5JMFP", part: "com.duosecurity.DuoDesktopService", installed: [], isOnTheMac: { _ in true },
            isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: { _ in nil }
        )

        #expect(found(duo)?.step == .inTheApp(duo.url))
        #expect(found(duo)?.thenTakingOffHomebrew == nil)
        #expect(found(duo, byHomebrew: true)?.thenTakingOffHomebrew == "brew uninstall --cask duo-desktop")
        #expect(found(agent("com.duosecurity.duo-device-health", team: "ABCDE12345")) == nil)
        #expect(left?.step == .notOnTheMac)
        #expect(MakersUninstaller.teams(naming: "com.duosecurity.MacLogon").isEmpty)
    }

    @Test func leavesTripModeToTheScriptInsideItThenToHomebrew() {
        let tripMode = agent("ch.tripmode.TripMode", team: "78UFGP42EU", at: "/Applications/TripMode.app")
        func found(_ app: InstalledApp, byHomebrew: Bool = false) -> MakersUninstaller? {
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "tripmode" && byHomebrew ? "brew" : nil }
            )
        }
        let left = MakersUninstaller.ofWhatIsLeft(
            team: "78UFGP42EU", part: "ch.tripmode.nke.TripMode", installed: [], isOnTheMac: { _ in true },
            isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: { _ in nil }
        )

        #expect(found(tripMode)?.step == .command("/Applications/TripMode.app/Contents/Resources/Uninstall.command"))
        #expect(found(tripMode, byHomebrew: true)?.thenTakingOffHomebrew == "brew uninstall --cask tripmode")
        #expect(found(agent("ch.tripmode.TripMode-setapp", team: "78UFGP42EU")) == nil)
        #expect(found(agent("ch.tripmode.TripMode", team: "ABCDE12345")) == nil)
        #expect(left?.step == .notOnTheMac)
        #expect(MakersUninstaller.keepsItsScriptInside(team: "78UFGP42EU", identifier: "ch.tripmode.TripMode"))
    }

    @Test func leavesNordLayerToTheUninstallerFromItsPageThenToHomebrew() {
        let nordLayer = agent("com.nordvpn.macos.teams", team: "W5W395V82Y", at: "/Applications/NordLayer.app")
        func found(_ app: InstalledApp, byHomebrew: Bool = false) -> MakersUninstaller? {
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "nordlayer" && byHomebrew ? "brew" : nil }
            )
        }
        let ofAPart = { (part: String) in
            MakersUninstaller.ofWhatIsLeft(
                team: "W5W395V82Y", part: part, installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: { _ in nil }
            )?.step
        }

        #expect(found(nordLayer)?.step == .fromTheMakersPage)
        #expect(found(nordLayer)?.thenTakingOffHomebrew == nil)
        #expect(found(nordLayer, byHomebrew: true)?.thenTakingOffHomebrew == "brew uninstall --cask nordlayer")
        #expect(ofAPart("com.nordvpn.macos.teams.helper") == .fromTheMakersPage)
        #expect(ofAPart("nordlayer.pf.monitor") == .fromTheMakersPage)
        #expect(found(agent("com.nordvpn.macos", team: "W5W395V82Y")) == nil)
        #expect(found(agent("com.nordvpn.macos.teams", team: "ABCDE12345")) == nil)
    }

    @Test func leavesVyprVPNToTheUninstallerOnItsDiskImageThenToHomebrew() {
        let vyprVPN = agent("com.goldenfrog.vyprvpn.mac", team: "6F2BA92582", at: "/Applications/VyprVPN.app")
        func found(_ app: InstalledApp, byHomebrew: Bool = false) -> MakersUninstaller? {
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "vyprvpn" && byHomebrew ? "brew" : nil }
            )
        }
        let ofAPart = { (part: String) in
            MakersUninstaller.ofWhatIsLeft(
                team: "6F2BA92582", part: part, installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: { _ in nil }
            )?.step
        }

        #expect(found(vyprVPN)?.step == .onItsDiskImage)
        #expect(found(vyprVPN, byHomebrew: true)?.thenTakingOffHomebrew == "brew uninstall --cask vyprvpn")
        #expect(ofAPart("vyprvpnservice") == .onItsDiskImage)
        #expect(ofAPart("com.goldenfrog.VyprVPNUserAgent") == .onItsDiskImage)
        #expect(found(agent("com.goldenfrog.vyprvpn.mac", team: "ABCDE12345")) == nil)
    }

    @Test func leavesClamXAVToTheUninstallerFromItsPageThenToHomebrew() {
        let clamXAV = agent("uk.co.canimaansoftware.ClamXAV", team: "75FD6A6E5A", at: "/Applications/ClamXAV.app")
        func found(_ app: InstalledApp, byHomebrew: Bool = false) -> MakersUninstaller? {
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "clamxav" && byHomebrew ? "brew" : nil }
            )
        }
        let ofAPart = { (part: String) in
            MakersUninstaller.ofWhatIsLeft(
                team: "75FD6A6E5A", part: part, installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: { _ in nil }
            )?.step
        }

        #expect(found(clamXAV)?.step == .fromTheMakersPage)
        #expect(found(clamXAV)?.deletesForGood == ["/Library/Application Support/ClamXAV"])
        #expect(found(clamXAV, byHomebrew: true)?.thenTakingOffHomebrew == "brew uninstall --cask clamxav")
        #expect(ofAPart("uk.co.canimaansoftware.ClamXAV.UI-Helper") == .fromTheMakersPage)
        #expect(ofAPart("uk.co.canimaansoftware.ClamXavHelperUpdater") == .fromTheMakersPage)
        #expect(ofAPart("uk.co.canimaansoftware.ClamXAV-installer") == nil)
        #expect(MakersUninstaller.deletesForGood(ofCask: "clamxav", isOnTheMac: { _ in true }).isEmpty)
        #expect(found(agent("uk.co.canimaansoftware.ClamXAV", team: "ABCDE12345")) == nil)
    }

    @Test func leavesKDriveToItsUninstallerThenToHomebrew() {
        let uninstaller = "/Applications/kDrive/kDrive Uninstaller.app"
        let kDrive = agent(
            "com.infomaniak.drive.desktopclient", team: "864VDCS2QY", at: "/Applications/kDrive/kDrive.app"
        )
        let itsUninstaller = agent("com.infomaniak.drive.uninstdesktopclient", team: "864VDCS2QY", at: uninstaller)
        let left = { (app: InstalledApp, byHomebrew: Bool) in
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "kdrive" && byHomebrew ? "brew" : nil }
            )
        }
        let itsAgent = MakersUninstaller.ofWhatIsLeft(
            team: "864VDCS2QY", part: "864VDCS2QY.com.infomaniak.drive.desktopclient.LoginItemAgent", installed: [],
            isOnTheMac: { _ in true }, isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
            brewThatMayHaveInstalled: { _ in nil }
        )
        let opensIt = MakersUninstaller.Step.uninstaller(URL(filePath: uninstaller, directoryHint: .isDirectory))

        #expect(left(kDrive, false)?.step == opensIt)
        #expect(left(kDrive, true)?.thenTakingOffHomebrew == "brew uninstall --cask kdrive")
        #expect(left(itsUninstaller, false)?.removes == "kDrive")
        #expect(left(itsUninstaller, true)?.step == opensIt)
        #expect(itsAgent?.step == opensIt)
        #expect(left(agent("com.infomaniak.drive.desktopclient", team: "ABCDE12345"), false) == nil)
    }

    @Test func leavesBoom3DToTheCommandInItsAboutScreenThenToHomebrew() {
        let boom = agent("com.globaldelight.Boom3D", team: "U4MRT5KL8R", at: "/Applications/Boom 3D.app")
        func found(_ app: InstalledApp, byHomebrew: Bool = false) -> MakersUninstaller? {
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "boom-3d" && byHomebrew ? "brew" : nil }
            )
        }
        let ofAPart = { (part: String) in
            MakersUninstaller.ofWhatIsLeft(
                team: "U4MRT5KL8R", part: part, installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: { _ in nil }
            )?.step
        }

        #expect(found(boom)?.step == .inTheApp(boom.url))
        #expect(found(boom, byHomebrew: true)?.thenTakingOffHomebrew == "brew uninstall --cask boom-3d")
        #expect(ofAPart("com.globaldelight.BoomAudio") == .notOnTheMac)
        #expect(ofAPart("com.globaldelight.Boom3DHelper") == .notOnTheMac)
        #expect(found(agent("com.globaldelight.Boom3D", team: "ABCDE12345")) == nil)
    }

    @Test func leavesSyncToTheFullUninstallerFromItsPageThenToHomebrew() {
        let sync = agent("com.sync.desktop", team: "7QR39CMJ3W", at: "/Applications/Sync.app")
        let itsUninstaller = agent("com.sync.desktop.uninstall", team: "7QR39CMJ3W", at: "/Applications/Uninstall.app")
        func found(_ app: InstalledApp, byHomebrew: Bool = false) -> MakersUninstaller? {
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "sync" && byHomebrew ? "brew" : nil }
            )
        }
        let ofAPart = { (part: String) in
            MakersUninstaller.ofWhatIsLeft(
                team: "7QR39CMJ3W", part: part, installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: { _ in nil }
            )?.step
        }

        #expect(found(sync)?.step == .fromTheMakersPage)
        #expect(found(sync, byHomebrew: true)?.thenTakingOffHomebrew == "brew uninstall --cask sync")
        #expect(found(itsUninstaller)?.removes == "Sync")
        #expect(found(itsUninstaller)?.step == .uninstaller(itsUninstaller.url))
        #expect(ofAPart("com.sync.desktop.findersync") == .fromTheMakersPage)
        #expect(ofAPart("com.sync.agent.findersync") == .fromTheMakersPage)
        #expect(found(agent("com.sync.desktop", team: "ABCDE12345")) == nil)
    }

    @Test func leavesNessusToTheCommandsOfItsPageThenToHomebrew() {
        let left = { (team: String, part: String, byHomebrew: Bool) in
            MakersUninstaller.ofWhatIsLeft(
                team: team, part: part, installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "nessus" && byHomebrew ? "brew" : nil }
            )
        }
        let receipt = left("4B8J598M7U", "com.tenablesecurity.Nessus.Preferences", false)

        #expect(receipt?.step == .command(
            "sudo launchctl unload -w /Library/LaunchDaemons/com.tenablesecurity.nessusd.plist; sudo rm -rf /Library/Nessus && sudo rm -f /Library/LaunchDaemons/com.tenablesecurity.nessusd.plist && sudo rm -rf \"/Library/PreferencePanes/Nessus Preferences.prefPane\" && sudo rm -rf /Applications/Nessus && sudo pkgutil --forget com.tenablesecurity.Nessus.Preferences"
        ))
        #expect(receipt?.productHasNoApp == true)
        #expect(receipt?.deletesForGood == ["/Library/Nessus"])
        #expect(left("4B8J598M7U", "com.tenablesecurity.nessusd", false)?.step == receipt?.step)
        let byHomebrew = left("4B8J598M7U", "com.tenablesecurity.Nessus.Preferences", true)
        #expect(byHomebrew?.thenTakingOffHomebrew == "brew uninstall --cask nessus")
        #expect(MakersUninstaller.deletesForGood(ofCask: "nessus", isOnTheMac: { _ in true }).isEmpty)
        #expect(left("ABCDE12345", "com.tenablesecurity.nessusd", false) == nil)
    }

    @Test func leavesAirParrotToItsPreferencesWhileItsDriversAreInstalled() {
        let airParrot = agent("com.squirrels.AirParrot-3", team: "67X2M9MT5G", at: "/Applications/AirParrot 3.app")
        let driver = "/Library/Audio/Plug-Ins/HAL/SquirrelsLoopbackAudioDriver.driver"
        let found = { (app: InstalledApp, driverIsThere: Bool) in
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory),
                isOnTheMac: { $0 == driver && driverIsThere }, isOnlyRoots: { _ in true },
                isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: { _ in nil }
            )?.step
        }
        let left = MakersUninstaller.ofWhatIsLeft(
            team: "67X2M9MT5G", part: "com.squirrels.SquirrelsLoopbackAudioDriver", installed: [],
            isOnTheMac: { _ in true }, isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
            brewThatMayHaveInstalled: { _ in nil }
        )

        #expect(found(airParrot, true) == .inTheApp(airParrot.url))
        #expect(found(airParrot, false) == nil)
        #expect(left?.step == .notOnTheMac)
        #expect(found(agent("com.squirrels.AirParrot-3", team: "ABCDE12345"), true) == nil)
    }

    @Test func leavesWebrootSecureAnywhereToItsAboutWindow() {
        let webroot = agent(
            "com.webroot.Webroot-SecureAnywhere", team: "6Q6RVXVYC2", at: "/Applications/Webroot SecureAnywhere.app"
        )

        #expect(MakersUninstaller.of(webroot)?.step == .inTheApp(webroot.url))
        #expect(MakersUninstaller.of(agent("com.webroot.Webroot-SecureAnywhere", team: "ABCDE12345")) == nil)
    }

    @Test func leavesLunaDisplayToItsHelpMenuWhileItsRetinaDriverIsInstalled() {
        let luna = agent("com.astro-hq.LunaDisplayMac", team: "8356ZZ8Y5K", at: "/Applications/Luna Display.app")
        let driver = "/Library/Extensions/LunaDisplay.kext"
        let found = { (app: InstalledApp, driverIsThere: Bool) in
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory),
                isOnTheMac: { $0 == driver && driverIsThere }, isOnlyRoots: { _ in true },
                isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: { _ in nil }
            )?.step
        }
        let left = MakersUninstaller.ofWhatIsLeft(
            team: "8356ZZ8Y5K", part: "com.astro-hq.driver.LunaDisplay", installed: [],
            isOnTheMac: { _ in true }, isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
            brewThatMayHaveInstalled: { _ in nil }
        )

        #expect(found(luna, true) == .inTheApp(luna.url))
        #expect(found(luna, false) == nil)
        #expect(left?.step == .notOnTheMac)
        #expect(found(agent("com.astro-hq.LunaDisplayMac", team: "ABCDE12345"), true) == nil)
    }

    @Test func leavesDanteControllerToTheUninstallerOnItsDiskImageAndNotItsSharedService() {
        let controller = agent(
            "com.audinate.dante.DanteController", team: "P4WCR6Y822", at: "/Applications/Dante Controller.app"
        )
        let found = { (app: InstalledApp) in
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { _ in "brew" }
            )
        }
        let ofAPart = { (part: String) in
            MakersUninstaller.ofWhatIsLeft(
                team: "P4WCR6Y822", part: part, installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: { _ in nil }
            )
        }

        #expect(found(controller)?.step == .onItsDiskImage)
        #expect(found(controller)?.thenTakingOffHomebrew == nil)
        #expect(ofAPart("com.audinate.dante.ConMon") == nil)
        #expect(found(agent("com.audinate.dante.DanteUpdater", team: "P4WCR6Y822")) == nil)
        #expect(found(agent("com.audinate.dante.DanteController", team: "ABCDE12345")) == nil)
    }

    @Test func leavesApogeeControlToTheUninstallerOnItsDiskImageAndNotILok() {
        let control = agent("com.apogeedigital.Control", team: "9HL766DC9Q", at: "/Applications/Apogee Control 2.app")
        let ofAPart = { (part: String) in
            MakersUninstaller.ofWhatIsLeft(
                team: "9HL766DC9Q", part: part, installed: [], isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: { _ in nil }
            )?.step
        }

        #expect(MakersUninstaller.of(control, isTheMakers: { _, _ in true })?.step == .onItsDiskImage)
        #expect(ofAPart("com.apogeedigital.pkg.ApogeeGlue") == .onItsDiskImage)
        #expect(ofAPart("com.apogeedigital.apogeemessenger") == .onItsDiskImage)
        #expect(ofAPart("com.apogee.driver.ApogeeUSBDuetAudio") == .onItsDiskImage)
        #expect(ofAPart("com.apogeedigital.SDOverride") == .onItsDiskImage)
        #expect(ofAPart("com.paceap.pkg.eden.iLokLicenseManager") == nil)
        #expect(MakersUninstaller.of(agent("com.apogeedigital.Control", team: "ABCDE12345")) == nil)
    }

    @Test func leavesEgnyteToTheUninstallerInsideItThenToHomebrew() {
        let egnyte = agent("com.egnyte.DesktopApp", team: "FELUD555VC", at: "/Applications/Egnyte.app")
        func found(_ app: InstalledApp, byHomebrew: Bool = false) -> MakersUninstaller? {
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "egnyte" && byHomebrew ? "brew" : nil }
            )
        }
        let inside = egnyte.url.appending(path: "Contents/Egnyte Uninstaller.app", directoryHint: .isDirectory)

        #expect(found(egnyte)?.step == .uninstaller(inside))
        #expect(found(egnyte, byHomebrew: true)?.thenTakingOffHomebrew == "brew uninstall --cask egnyte")
        #expect(found(agent("com.egnyte.DesktopApp", team: "ABCDE12345")) == nil)
    }

    @Test func leavesAcronisTrueImageToTheUninstallerOnItsDiskImageThenToHomebrew() {
        let acronis = agent(
            "com.acronis.CyberProtectHomeOffice", team: "ZU2TV78AA6", at: "/Applications/Acronis True Image.app"
        )
        func found(_ app: InstalledApp, byHomebrew: Bool = false) -> MakersUninstaller? {
            MakersUninstaller.of(
                app, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "acronis-true-image" && byHomebrew ? "brew" : nil }
            )
        }

        #expect(found(acronis)?.step == .onItsDiskImage)
        #expect(found(acronis)?.thenTakingOffHomebrew == nil)
        #expect(found(acronis, byHomebrew: true)?.thenTakingOffHomebrew == "brew uninstall --cask acronis-true-image")
        #expect(found(agent("com.acronis.aakore", team: "ZU2TV78AA6")) == nil)
        #expect(found(agent("com.acronis.CyberProtectHomeOffice", team: "ABCDE12345")) == nil)
    }

    @Test func leavesFUSETToHomebrewOrToItsScript() {
        let fuseT = agent("org.fuset.fskit-srv", team: "6DY7Z4SVDZ", at: "/Applications/fuse-t.app")
        let byHomebrew = { (may: Bool) in { (cask: String) in cask == "fuse-t" && may ? "brew" : nil } }
        let ofTheApp = { (may: Bool) in
            MakersUninstaller.of(
                fuseT, home: URL(filePath: "/Users/me", directoryHint: .isDirectory), isOnTheMac: { _ in true },
                isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: byHomebrew(may)
            )?.step
        }
        let ofAReceipt = { (part: String, may: Bool) in
            MakersUninstaller.ofWhatIsLeft(
                team: "6DY7Z4SVDZ", part: part, installed: [], isOnTheMac: { _ in true }, isOnlyRoots: { _ in true },
                isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: byHomebrew(may)
            )?.step
        }
        let script = MakersUninstaller.Step.command("sudo '/Library/Application Support/fuse-t/uninstall.sh'")

        #expect(ofTheApp(false) == script)
        #expect(ofTheApp(true) == .command("brew uninstall --cask fuse-t"))
        #expect(ofAReceipt("org.fuse-t.core.1.2.9", false) == script)
        #expect(ofAReceipt("org.fuse-t.fskit.1.2.9", true) == .command("brew uninstall --cask fuse-t"))
    }

    @Test func leavesGitCredentialManagerToHomebrewOrToTheScriptOfItsPackage() {
        let left = { (team: String, byHomebrew: Bool, isOnlyRoots: Bool) in
            MakersUninstaller.ofWhatIsLeft(
                team: team, part: "com.microsoft.gitcredentialmanager", installed: [],
                isOnTheMac: { _ in true }, isOnlyRoots: { _ in isOnlyRoots }, isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "git-credential-manager" && byHomebrew ? "/opt/brew/bin/brew" : nil }
            )?.step
        }

        #expect(left("UBF8T346G9", false, true) == .command("sudo /usr/local/share/gcm-core/uninstall.sh"))
        #expect(left("UBF8T346G9", false, false) == .notTrusted)
        #expect(left("UBF8T346G9", true, true) == .command("/opt/brew/bin/brew uninstall --cask git-credential-manager"))
        #expect(left("ABCDE12345", true, true) == nil)
    }

    @Test func homebrewIsNamedOnlyWhileRootAloneCanChangeTheScriptItRuns() {
        let script = "/usr/local/share/gcm-core/uninstall.sh"
        let left = { (isThere: Bool, isOnlyRoots: Bool) in
            MakersUninstaller.ofWhatIsLeft(
                team: "UBF8T346G9", part: "com.microsoft.gitcredentialmanager", installed: [],
                isOnTheMac: { $0 != script || isThere }, isOnlyRoots: { _ in isOnlyRoots },
                isTheMakers: { _, _ in true },
                brewThatMayHaveInstalled: { $0 == "git-credential-manager" ? "brew" : nil }
            )?.step
        }

        #expect(left(true, true) == .command("brew uninstall --cask git-credential-manager"))
        #expect(left(true, false) == .notTrusted)
        #expect(left(false, false) == .command("brew uninstall --cask git-credential-manager"))
    }

    @Test func namesTheSettingOfTimeMachineTimeMachineEditorAsksToChange() {
        let editor = agent(
            "com.tclementdev.timemachineeditor.application", team: "68GTH78H6S",
            at: "/Applications/TimeMachineEditor.app"
        )
        let left = MakersUninstaller.ofWhatIsLeft(
            team: "68GTH78H6S", part: "com.tclementdev.timemachineeditor.scheduler", installed: [],
            isOnTheMac: { _ in false }, isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }
        )
        let cloner = agent("com.bombich.ccc", team: "L4F2DED5Q7", at: "/Applications/Carbon Copy Cloner.app")

        #expect(MakersUninstaller.of(editor)?.changedSetting == .timeMachineBacksUpManually)
        #expect(left?.changedSetting == .timeMachineBacksUpManually)
        #expect(MakersUninstaller.of(cloner)?.changedSetting == nil)
    }

    @Test func leavesIntegoX9ToTheUninstallerOnItsDiskImage() {
        let netBarrier = agent("com.intego.app.netbarrier", team: "TCG22P5KE4", at: "/Applications/Intego/NetBarrier.app")
        let netUpdate = agent("com.intego.NetUpdate", team: "TCG22P5KE4", at: "/Applications/Intego/NetUpdate.app")
        let launcher = agent("com.intego.virusbarrier-app-launcher", team: "TCG22P5KE4")

        for app in [netBarrier, netUpdate, launcher] {
            #expect(MakersUninstaller.of(app)?.maker == "Intego")
            #expect(MakersUninstaller.of(app)?.step == .onItsDiskImage)
        }
        #expect(MakersUninstaller.of(agent("com.intego.app.netbarrier", team: "ABCDE12345")) == nil)
        #expect(MakersUninstaller.of(agent("com.intego.Uninstaller", team: "TCG22P5KE4")) == nil)
    }

    @Test func leavesObjectiveSeesToolsToTheUninstallInTheirStatusBarMenus() {
        let luLu = agent("com.objective-see.lulu.app", team: "VBG97UB4TA", at: "/Applications/LuLu.app")
        let blockBlock = agent(
            "com.objective-see.blockblock.helper", team: "VBG97UB4TA", at: "/Applications/BlockBlock Helper.app"
        )
        let ransomWhere = agent(
            "com.objective-see.ransomwhere.helper", team: "VBG97UB4TA", at: "/Applications/RansomWhere Helper.app"
        )

        for app in [luLu, blockBlock, ransomWhere] {
            #expect(MakersUninstaller.of(app)?.maker == "Objective-See")
            #expect(MakersUninstaller.of(app)?.step == .inTheApp(app.url))
        }
        #expect(MakersUninstaller.of(agent("com.objective-see.lulu.app", team: "ABCDE12345")) == nil)
        #expect(MakersUninstaller.of(agent("com.objective-see.dnsmonitor.app", team: "VBG97UB4TA")) == nil)
        #expect(MakersUninstaller.of(agent("com.objective-see.blockblock.installer", team: "VBG97UB4TA")) == nil)
    }

    @Test func leavesSoundSourceAndLoopbackToTheirOwnUninstallWhileTheAudioKitTheyShareIsInstalled() {
        let soundSource = agent("com.rogueamoeba.soundsource", team: "7266XEXAPM", at: "/Applications/SoundSource.app")
        let loopback = agent("com.rogueamoeba.Loopback", team: "7266XEXAPM", at: "/Applications/Loopback.app")
        let kit = "/Library/Audio/Plug-Ins/HAL/ARK.driver"
        func found(_ app: InstalledApp, with paths: Set<String>) -> MakersUninstaller? {
            MakersUninstaller.of(app, isOnTheMac: { paths.contains($0) })
        }

        for app in [soundSource, loopback] {
            #expect(found(app, with: [kit])?.maker == "Rogue Amoeba")
            #expect(found(app, with: [kit])?.step == .inTheApp(app.url))
            #expect(found(app, with: ["/Library/LaunchAgents/com.rogueamoeba.arkaudiod.plist"]) != nil)
            #expect(found(app, with: []) == nil)
        }
        #expect(found(soundSource, with: [kit, "/Applications/Loopback.app"]) == nil, "the kit stays for Loopback")
        #expect(found(loopback, with: [kit, "/Applications/SoundSource.app"]) != nil)
        #expect(found(agent("com.rogueamoeba.soundsource", team: "ABCDE12345"), with: [kit]) == nil)
        #expect(found(agent("com.rogueamoeba.audiohijack", team: "7266XEXAPM"), with: [kit]) == nil)
    }

    @Test(arguments: [
        ("de.beyondco.herd", "8Z259RPWAC", "/etc/sudoers.d/herd"),
        ("de.beyondco.herd", "8Z259RPWAC", "/Library/LaunchDaemons/de.beyondco.herd.helper.plist"),
        ("de.beyondco.herd", "8Z259RPWAC", "/Library/PrivilegedHelperTools/de.beyondco.herd.helper"),
        ("com.globaldelight.Boom3D", "U4MRT5KL8R", "/Library/Audio/Plug-Ins/HAL/BoomAudio.driver"),
    ])
    func movesAnAppItsMakersStepLeavesOnceItsPartsAreGone(identifier: String, team: String, part: String) {
        let app = agent(identifier, team: team)
        #expect(MakersUninstaller.of(app, isOnTheMac: { $0 == part }) != nil)
        #expect(MakersUninstaller.of(app, isOnTheMac: { _ in false }) == nil)
    }

    @Test func givesTheUninstallScriptsOfParagonsFileSystemDrivers() {
        let ntfs = agent("com.paragon-software.ntfs.fsapp", team: "LSJ6YVK468", at: "/Applications/NTFS for Mac.app")
        let extFS = agent("com.paragon-software.extfs.fsapp", team: "LSJ6YVK468", at: "/Applications/extFS for Mac.app")
        let folder = "/Library/Application Support/Paragon Software"

        #expect(MakersUninstaller.of(ntfs)?.maker == "Paragon Software")
        #expect(step(ntfs) == .command("sudo '\(folder)/com.paragon-software.ntfs.uninstall'"))
        #expect(step(extFS) == .command("sudo '\(folder)/com.paragon-software.extfs.uninstall'"))
        #expect(MakersUninstaller.of(agent("com.paragon-software.ntfs.fsapp", team: "ABCDE12345")) == nil)
        #expect(MakersUninstaller.of(agent("com.paragon-software.ntfs.installer", team: "LSJ6YVK468")) == nil)
    }

    @Test func knowsAnUninstallerItsMakerDocumentsOpeningToRemoveAProduct() {
        let path = "/Applications/Chrome Remote Desktop Host Uninstaller.app"
        let uninstaller = agent("com.google.chromeremotedesktop.me2me-host-uninstaller", team: "EQHXZ8M8AV", at: path)

        let found = MakersUninstaller.of(uninstaller)
        #expect(found?.maker == "Google")
        #expect(found?.removes == "Chrome Remote Desktop Host")
        #expect(found?.step == .uninstaller(URL(filePath: path, directoryHint: .isDirectory)))
        #expect(MakersUninstaller.of(agent("com.google.chromeremotedesktop.me2me-host-uninstaller", team: "ABCDE12345")) == nil)
        #expect(MakersUninstaller.of(agent("com.google.chromeremotedesktop.me2me-host", team: "EQHXZ8M8AV")) == nil)
        #expect(MakersUninstaller.of(agent("com.google.Chrome", team: "EQHXZ8M8AV")) == nil)
    }

    /// An identifier is what a bundle says of itself: alone, it would let any app keep Peel away. The team comes
    /// from the checked signature, and a maker's other apps share it.
    @Test func neitherTheIdentifierNorTheTeamIsEnoughAlone() {
        #expect(MakersUninstaller.of(agent("com.paloaltonetworks.GlobalProtect.client", team: nil)) == nil)
        #expect(MakersUninstaller.of(agent("com.paloaltonetworks.GlobalProtect.client", team: "ABCDE12345")) == nil)
        #expect(MakersUninstaller.of(agent("com.microsoft.Word", team: "UBF8T346G9")) == nil)
        #expect(MakersUninstaller.of(agent("com.microsoft.wdavx", team: "UBF8T346G9")) == nil)
        #expect(MakersUninstaller.of(agent("com.cisco.webexmeetingsapp", team: "DE8Y96K9QP")) == nil)
    }

    @Test func everyCommandToCopyIsOneLineWithNothingAroundIt() {
        let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)
        var commands = 0
        for product in MakersUninstaller.known {
            var step = product.step.withoutConditions
            if case .homebrewOtherwise(_, let makers, _) = step { step = makers }
            if case .thenHomebrew(_, let makers, _) = step { step = makers }
            let isForWhatIsLeft: Bool
            switch step {
            case .script, .scriptOnTheMac:
                isForWhatIsLeft = product.identifiers.allSatisfy { if case .part = $0 { true } else { false } }
            case .inTheAppOtherwise(.script), .inTheAppOtherwise(.scriptOnTheMac): isForWhatIsLeft = true
            default: continue
            }
            let identifier = product.identifiers.lazy.compactMap { name -> String? in
                switch name {
                case .identifier(let known), .part(let known): known
                case .place: nil
                }
            }.first
            let place = product.identifiers.lazy.compactMap { name -> String? in
                if case .place(let known) = name { known } else { nil }
            }.first
            let app = InstalledApp(
                url: URL(filePath: place ?? "/Applications/Example App.app", directoryHint: .isDirectory),
                bundleIdentifier: identifier, name: product.maker, teamIdentifier: product.team, isSealIntact: true
            )
            let found = isForWhatIsLeft
                ? MakersUninstaller.ofWhatIsLeft(
                    team: product.team, part: identifier ?? "", installed: [], home: home, isOnTheMac: { _ in true },
                    isOnlyRoots: { _ in true }, isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: { _ in nil }
                )
                : MakersUninstaller.of(
                    app, home: home, isOnTheMac: { _ in true }, isOnlyRoots: { _ in true },
                    isTheMakers: { _, _ in true }, brewThatMayHaveInstalled: { _ in nil }
                )
            guard case .command(let command)? = found?.step else {
                Issue.record("\(product.maker): no command for \(product.identifiers.count) names")
                continue
            }
            commands += 1
            #expect(!command.contains("\n") && !command.contains("\r"), "\(command)")
            #expect(command == command.trimmingCharacters(in: .whitespaces), "\(command)")
        }
        #expect(commands > 10)
    }
}
