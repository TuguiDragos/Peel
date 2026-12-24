import Foundation
@testable import PeelCore
import PeelPrivileged
import Testing

struct TweakTests {
    @Test func everyTweakSaysWhatItChanges() {
        let identifiers = TweakCatalog.all.map(\.id)
        #expect(Set(identifiers).count == identifiers.count)

        for tweak in TweakCatalog.all {
            #expect(!tweak.id.isEmpty)
            #expect(!tweak.domain.isEmpty)
            #expect(!tweak.key.isEmpty)
            #expect(!tweak.key.contains(" "), "\(tweak.id) has a key with a space in it")
        }
    }

    @Test func aGlobalKeyAProfileForcesReadsAsWhatTheProfileForces() throws {
        let directory = try TemporaryDirectory()
        let forced = directory.url.appending(path: "forced.plist")
        let list: [String: Any] = ["NSAutomaticSpellingCorrectionEnabled": false, "AppleShowScrollBars": "WhenScrolling"]
        try PropertyListSerialization.data(fromPropertyList: list, format: .xml, options: 0).write(to: forced)
        let paths = ["/org.example/none.plist", forced.path(percentEncoded: false)]

        let spelling = TweakStore.forcedGlobalValue("NSAutomaticSpellingCorrectionEnabled" as CFString, in: paths)
        let scrollBars = TweakStore.forcedGlobalValue("AppleShowScrollBars" as CFString, in: paths)
        let other = TweakStore.forcedGlobalValue("org.example.other" as CFString, in: paths)

        #expect(spelling.map { TweakStore.matches($0, .boolean(false)) } == true)
        #expect(scrollBars as? String == "WhenScrolling")
        #expect(other == nil)
    }

    /// Apple documents only a few of these keys; the rest are known from use alone, so a release can rename or ignore
    /// one without a word. Each tweak says which it is, and a documented one names Apple's page.
    @Test func everyTweakSaysWhereAppleDocumentsIt() {
        var documented: Set<String> = []
        for tweak in TweakCatalog.all {
            guard case .apple(let page) = tweak.documentation else { continue }
            documented.insert(tweak.id)
            #expect(page.scheme == "https" && (page.host() ?? "").hasSuffix("apple.com"), "\(tweak.id): \(page)")
        }
        let applesOwn: Set = [
            "dock-autohide", "dock-launchanim", "dock-static-only", "dock-show-recents", "dock-minimize-to-application",
            "finder-network-stores",
        ]
        #expect(documented == applesOwn)
    }

    /// The Dock tweaks that change how a hidden Dock appears follow the switch that hides it, which is macOS's own
    /// "Automatically hide and show the Dock", so neither needs a trip to System Settings.
    @Test func theDockCanBeHiddenBesideHowItAppears() throws {
        let hide = try #require(TweakCatalog.dock.first)
        #expect(hide.id == "dock-autohide")
        #expect(hide.domain == "com.apple.dock" && hide.key == "autohide")
        #expect(hide.kind == .aSwitch(.boolean(true)))
        #expect(hide.hasASystemControl && hide.restart == .dock)
        #expect(TweakCatalog.dock.dropFirst().prefix(2).map(\.key) == ["autohide-delay", "autohide-time-modifier"])
        #expect(TweakCatalog.dock.dropFirst().prefix(2).allSatisfy { $0.onlyWhile == hide.id })
    }

    /// Apple's page of the setting: it "ignores any items in the persistent-apps and persistent-others dictionaries".
    @Test func onlyAppsThatAreRunningEmptiesBothListsOfWhatIsKeptInTheDock() {
        let emptying = TweakCatalog.all.filter { !$0.empties.isEmpty }
        #expect(emptying.map(\.id) == ["dock-static-only"])
        #expect(emptying.first?.empties == [.persistent, .others])
        #expect(emptying.first?.restart == .dock)
    }

    /// A switch that works only under another names one that comes before it in its own group, so its row can sit
    /// right under it.
    @Test func aSwitchWorksOnlyUnderOneShownBeforeIt() throws {
        for (index, tweak) in TweakCatalog.all.enumerated() {
            guard let parent = tweak.onlyWhile else { continue }
            let found = try #require(TweakCatalog.all.firstIndex { $0.id == parent }, "\(tweak.id) works under \(parent)")
            #expect(found < index && TweakCatalog.all[found].group == tweak.group)
            #expect(TweakCatalog.all[found].onlyWhile == nil)
        }
    }

    @Test func dialogsOpenExpandedThroughTheKeysMacOSReads() {
        let keys = TweakCatalog.all.filter { $0.domain == TweakStore.globalDomain }.map(\.key)
        #expect(keys.contains("NSNavPanelExpandedStateForSaveMode"))
        #expect(keys.contains("PMPrintingExpandedStateForPrint"))
        #expect(!keys.contains("NSNavPanelExpandedStateForSaveMode2"))
        #expect(!keys.contains("PMPrintingExpandedStateForPrint2"))
    }

    /// AppKit and HIToolbox read their keys once, when an app starts, so apps already open keep the old value.
    /// The row says so rather than asking for a log out, which would work but is not needed.
    @Test func asksForALogOutOnlyWhereAppleSaysItIsNeeded() {
        let logOut = TweakCatalog.all.filter { $0.restart == .logOut }.map(\.id)
        #expect(logOut == ["finder-network-stores"], "a log out is asked for where reopening the app is enough")
        #expect(TweakCatalog.all.first { $0.key == "AppleShowScrollBars" }?.restart == .relaunchApps)
        // `launchanim` is "Animate opening applications" in System Settings (`DesktopSettings.appex`).
        #expect(TweakCatalog.all.first { $0.key == "launchanim" }?.hasASystemControl == true)
    }

    /// Writing to these either fails silently or needs a permission Peel shouldn't ask for.
    @Test func neverWritesToADomainThatWouldFailSilently() {
        let forbidden = [
            "com.apple.universalaccess",
            "com.apple.Accessibility",
            "com.apple.Safari",
            "com.apple.mail",
            "com.apple.Notes",
            "com.apple.MobileSMS",
        ]
        for tweak in TweakCatalog.all {
            #expect(!forbidden.contains(tweak.domain), "\(tweak.id) writes to \(tweak.domain)")
            #expect(!tweak.domain.hasPrefix("/"), "\(tweak.id) points at a file rather than a domain")
        }
    }

    /// A switch is on when the key reads as what the switch writes, so each has to read back as itself.
    @Test func everySwitchReadsBackAsWhatItWrites() {
        for tweak in TweakCatalog.all {
            switch tweak.kind {
            case .aSwitch(let value), .aSwitchForThisAppAlone(let value):
                #expect(TweakStore.matches(TweakStore.property(value), value), "\(tweak.id) does not read back as what it writes")
            case .folder, .name:
                #expect(tweak.group == .screenshots, "\(tweak.id) is a folder or a name somewhere unexpected")
            }
        }
    }

    @Test func readsAValueBackAsTheSwitchThatWroteIt() {
        #expect(TweakStore.matches(true as CFBoolean, .boolean(true)))
        #expect(!TweakStore.matches(true as CFBoolean, .boolean(false)))
        // cfprefsd hands back a number for a boolean written by the command line.
        #expect(TweakStore.matches(1 as CFNumber, .boolean(true)))
        #expect(TweakStore.matches(0 as CFNumber, .boolean(false)))
        #expect(TweakStore.matches(0.0 as CFNumber, .number(0)))
        #expect(!TweakStore.matches(0.5 as CFNumber, .number(0)))
        #expect(TweakStore.matches("Always" as CFString, .text("Always")))
        #expect(!TweakStore.matches("Never" as CFString, .text("Always")))
        #expect(!TweakStore.matches("Always" as CFString, .boolean(true)))
        // Written without `-bool`, these are strings, which macOS still reads as a boolean.
        #expect(TweakStore.matches("YES" as CFString, .boolean(true)))
        #expect(TweakStore.matches("1" as CFString, .boolean(true)))
        #expect(TweakStore.matches("NO" as CFString, .boolean(false)))
        // A number written without `-float` or `-int` is a string too, which macOS reads as the number it spells.
        #expect(TweakStore.matches("0" as CFString, .number(0)))
        #expect(TweakStore.matches("0.001" as CFString, .number(0.001)))
        #expect(!TweakStore.matches("0.5" as CFString, .number(0)))
        #expect(!TweakStore.matches("zero" as CFString, .number(0)))
    }

    @Test func tellsWhereAValueComesFromThatPeelCannotChange() {
        let aSwitch = Tweak.Kind.aSwitch(.boolean(true))
        let forThisApp = Tweak.Kind.aSwitchForThisAppAlone(.boolean(true))
        func layers(
            thisMac: Bool = false, own: Bool = false, account: Bool = false, app: Bool = false
        ) -> TweakStore.Layers {
            TweakStore.Layers(
                thisMac: thisMac ? true as CFBoolean : nil, own: own ? true as CFBoolean : nil,
                everyAccount: account ? true as CFBoolean : nil, everyApp: app ? true as CFBoolean : nil
            )
        }

        #expect(TweakStore.heldElsewhere(of: aSwitch, isOn: true, in: layers(thisMac: true)) == .thisMac)
        #expect(TweakStore.heldElsewhere(of: aSwitch, isOn: false, in: layers(thisMac: true, own: true)) == .thisMac)
        #expect(TweakStore.heldElsewhere(of: aSwitch, isOn: true, in: layers(own: true, account: true)) == nil)
        #expect(TweakStore.heldElsewhere(of: aSwitch, isOn: true, in: layers(account: true)) == .everyAccount)
        #expect(TweakStore.heldElsewhere(of: aSwitch, isOn: true, in: layers(app: true)) == .everyApp)
        #expect(TweakStore.heldElsewhere(of: aSwitch, isOn: false, in: layers(account: true)) == nil)
        #expect(TweakStore.heldElsewhere(of: aSwitch, isOn: false, in: layers()) == nil)
        #expect(TweakStore.heldElsewhere(of: .folder, isOn: true, in: layers(account: true)) == nil)
        #expect(TweakStore.heldElsewhere(of: .folder, isOn: true, in: layers(thisMac: true)) == .thisMac)
        #expect(TweakStore.heldElsewhere(of: forThisApp, isOn: true, in: layers(account: true)) == nil)
        #expect(TweakStore.heldElsewhere(of: forThisApp, isOn: true, in: layers(thisMac: true)) == .thisMac)
    }

    @Test func readsThePersonsGlobalValueBeforeEveryAccountsAsMacOSDoes() {
        let layers = TweakStore.Layers(
            thisMac: nil, own: nil, everyAccount: false as CFBoolean, everyApp: true as CFBoolean
        )

        #expect(layers.inEffect as? Bool == true)
        #expect(TweakStore.heldElsewhere(of: .aSwitch(.boolean(true)), isOn: true, in: layers) == .everyApp)
    }

    @Test func callsTheGlobalDomainWhatTheApiCallsIt() {
        #expect(TweakStore.domain("NSGlobalDomain") == kCFPreferencesAnyApplication)
        #expect(TweakStore.domain("com.apple.dock") == "com.apple.dock" as CFString)
    }

    @Test func macOS27ReadsTheMovedKeysOnlyOnceItHasMovedThem() {
        let moved = Tweak.Moved(old: "location", new: "location-screenshot", mark: "target-screenshot")
        #expect(moved.key(onMacOS27: true, markIsSet: true) == "location-screenshot")
        #expect(moved.key(onMacOS27: true, markIsSet: false) == "location")
        #expect(moved.key(onMacOS27: false, markIsSet: true) == "location")
        #expect(TweakCatalog.all.allSatisfy { $0.moved == nil || $0.moved?.old == $0.key })
    }

    @Test func aScreenshotGoesToAFolderUnlessSaveToSaysOtherwise() {
        #expect(ScreenshotDestination(nil) == nil)
        #expect(ScreenshotDestination("file") == nil)
        #expect(ScreenshotDestination("clipboard") == .clipboard)
        #expect(ScreenshotDestination("messages") == .messages)
        #expect(ScreenshotDestination("somewhere") == .unknown)
    }

    @Test func readsTheScreenshotFolderAndSaveToWhereThisMacOSKeepsThem() throws {
        let directory = try TemporaryDirectory()
        let domain = directory.url.appending(path: "org.example.screencapture").path(percentEncoded: false)
        let saved: NSDictionary = [
            "location": "/Users/someone/Old", "target": "preview",
            "location-screenshot": "/Users/someone/New", "target-screenshot": "clipboard",
        ]
        #expect(saved.write(toFile: domain + ".plist", atomically: true))
        let shipped = try #require(TweakCatalog.all.first { $0.id == "screenshot-location" })
        let folder = Tweak(
            id: shipped.id, domain: domain, key: shipped.key, kind: shipped.kind, restart: shipped.restart,
            group: shipped.group, hasASystemControl: shipped.hasASystemControl, documentation: shipped.documentation,
            moved: shipped.moved, saveTo: shipped.saveTo
        )

        let state = TweakStore().state(of: folder)

        if #available(macOS 27, *) {
            #expect(state.text == "/Users/someone/New")
            #expect(state.movedKey == "location-screenshot")
            #expect(state.savedElsewhere == .clipboard)
        } else {
            #expect(state.text == "/Users/someone/Old")
            #expect(state.movedKey == nil)
            #expect(state.savedElsewhere == .preview)
        }
    }

    /// Reading is safe on any Mac: a key nobody has set reads as unset rather than as off.
    @Test func readsThisMacWithoutChangingIt() {
        let store = TweakStore()
        let nonsense = Tweak(
            id: "test",
            domain: "com.tuguidragos.Peel.NoSuchDomain",
            key: "NoSuchKeyAtAll",
            kind: .aSwitch(.boolean(true)),
            restart: .none,
            group: .dock,
            hasASystemControl: false,
            documentation: .undocumented
        )

        let state = store.state(of: nonsense)
        #expect(!state.isOn)
        #expect(!state.isManaged)
        #expect(store.storedValue(of: nonsense) == nil)

        for tweak in TweakCatalog.all {
            let live = store.state(of: tweak)
            #expect(
                Self.readsOnlyWhatHoldsIt(live, stored: store.storedValue(of: tweak)),
                "\(tweak.id) reads as on with nothing stored"
            )
            // A value from an administrator's file or the global domain counts as held elsewhere only while Peel's
            // own layer holds nothing, since Peel's would win over it.
            if let elsewhere = live.heldElsewhere, elsewhere != .thisMac {
                #expect(store.storedValue(of: tweak) == nil, "\(tweak.id) is held \(elsewhere) over Peel's own value")
            }
        }
    }

    /// A tweak reads as on only when a value is stored for this user, a profile sets it, it has a path, or another
    /// layer holds it.
    private static func readsOnlyWhatHoldsIt(_ state: TweakState, stored: Any?) -> Bool {
        !state.isOn || state.isManaged || stored != nil || state.text != nil || state.heldElsewhere != nil
    }

    @Test func writesOnlyThisUsersLayerForAnyHost() {
        let global = TweakStore.ownLayer(of: TweakStore.globalDomain)

        #expect(global.application as String == kCFPreferencesAnyApplication as String)
        #expect(global.user as String == kCFPreferencesCurrentUser as String)
        #expect(global.host as String == kCFPreferencesAnyHost as String)
        #expect(TweakStore.ownLayer(of: "org.example.app").host as String == kCFPreferencesAnyHost as String)
    }

    @Test func turnsATweakOnAndPutsItBackInItsDomain() throws {
        let directory = try TemporaryDirectory()
        let domain = directory.url.appending(path: "org.example.dock").path(percentEncoded: false)
        let tweak = Tweak(
            id: "test", domain: domain, key: "org-example-hide", kind: .aSwitch(.boolean(true)), restart: .none,
            group: .dock, hasASystemControl: false, documentation: .undocumented
        )
        let store = TweakStore()

        #expect(store.turnOn(tweak))
        #expect(NSDictionary(contentsOfFile: domain + ".plist")?["org-example-hide"] as? Bool == true)
        #expect(store.storedValue(of: tweak) as? Bool == true)

        #expect(store.restore(nil, for: tweak))
        #expect(store.storedValue(of: tweak) == nil)
    }

    @Test func aTweakWhoseFileIsLockedIsRefused() throws {
        let directory = try TemporaryDirectory()
        let domain = directory.url.appending(path: "org.example.locked").path(percentEncoded: false)
        let file = domain + ".plist"
        try PropertyListSerialization.data(fromPropertyList: ["org-example-other": true], format: .binary, options: 0)
            .write(to: URL(filePath: file))
        #expect(chflags(file, UInt32(UF_IMMUTABLE)) == 0)
        let tweak = Tweak(
            id: "test", domain: domain, key: "org-example-hide", kind: .aSwitch(.boolean(true)), restart: .none,
            group: .dock, hasASystemControl: false, documentation: .undocumented
        )

        let wrote = TweakStore().turnOn(tweak)
        chflags(file, 0)

        #expect(!wrote)
    }

    @Test func aTweakOnThroughAnotherLayerIsOnWithNothingStoredForThisUser() {
        let layers = TweakStore.Layers(everyAccount: kCFBooleanTrue)
        let elsewhere = TweakStore.heldElsewhere(of: .aSwitch(.boolean(true)), isOn: true, in: layers)
        let state = TweakState(isOn: true, isManaged: false, text: nil, heldElsewhere: elsewhere)

        #expect(elsewhere == .everyAccount)
        #expect(Self.readsOnlyWhatHoldsIt(state, stored: nil))
    }

    @Test func tellsWhetherThisMacHasSleepTurnedOff() {
        // Read-only: it just has to answer without failing on any Mac.
        _ = SleepSetting.isSleepDisabled()
        #expect(SleepSetting.undoCommand.hasPrefix("sudo pmset"))
    }

    /// The global domain is read with the primitive CFPreferences functions, not the "App" ones. On the Mac
    /// running the tests, Peel must see exactly what `defaults read -g` sees for every global tweak.
    @Test func readsTheGlobalDomainTheSameWayDefaultsDoes() async throws {
        let store = TweakStore()
        let global = TweakCatalog.all.filter { $0.domain == TweakStore.globalDomain }
        try #require(!global.isEmpty)

        for tweak in global {
            let peel = store.storedValue(of: tweak)
            let defaults = await Self.defaultsValue(key: tweak.key)
            #expect(
                (peel == nil) == (defaults == nil),
                "\(tweak.key): Peel read \(String(describing: peel)), defaults read \(String(describing: defaults))"
            )
            // `defaults` prints a boolean as 1 or 0 and everything else as it is stored.
            if let peel = peel as? NSNumber, let defaults {
                #expect(Double(defaults) == peel.doubleValue, "\(tweak.key): \(peel) vs \(defaults)")
            } else if let peel = peel as? String, let defaults {
                #expect(peel == defaults, "\(tweak.key): \(peel) vs \(defaults)")
            }
        }
    }

    /// What `defaults read -g` prints for `key`, run the way Peel runs every tool: with a time limit, and read
    /// without the call that raises an exception Swift cannot catch.
    private static func defaultsValue(key: String) async -> String? {
        guard case .success(let output) = await Subprocess.run("/usr/bin/defaults", ["read", "-g", key], timeout: 10), output.status == 0 else {
            return nil
        }
        return output.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
