import Foundation
@testable import Peel
@testable import PeelCore
import Testing

struct PluginTextTests {
    private func plugin(
        _ path: String, name: String, forAllUsers: Bool = false, category: Plugin.Category = .audioUnits
    ) -> Plugin {
        Plugin(
            url: URL(filePath: path, directoryHint: .isDirectory), name: name, bundleIdentifier: nil, version: nil,
            category: category, isInstalledForAllUsers: forAllUsers, size: 1, requiresPrivileges: forAllUsers,
            refusal: nil
        )
    }

    @Test func findsAPlugInByTheNameFinderShows() {
        let product = plugin("/Library/Audio/Plug-Ins/Components/Vendor Product.component", name: "Product")

        #expect(product.matches("Vendor"))
        #expect(product.matches("Product"))
    }

    @Test func tellsTheCopyForAllUsersOfAPlugInInBothLibraries() {
        let mine = plugin("/Users/org.example/Library/Audio/Plug-Ins/Components/Echo.component", name: "Echo")
        let everyones = plugin("/Library/Audio/Plug-Ins/Components/Echo.component", name: "Echo", forAllUsers: true)
        let alone = plugin("/Library/Audio/Plug-Ins/Components/Reverb.component", name: "Reverb", forAllUsers: true)

        #expect(Plugin.sayingForAllUsers([mine, everyones, alone]) == [everyones.id])
    }

    @Test func tellsTheCopyMailKeepsOfAPlugIn() {
        let path = "/Users/org.example/Library/Application Support/Mail/Plug-ins/Bundles/Library/Mail/Bundles/"
        var copy = plugin(path + "Sorter.mailbundle", name: "Sorter", category: .mailBundles)
        copy.isMailsCopy = true
        let everyones = plugin(
            "/Library/Mail/Bundles/Sorter.mailbundle", name: "Sorter", forAllUsers: true, category: .mailBundles
        )
        let forAllUsers = Plugin.sayingForAllUsers([copy, everyones])

        #expect(copy.details(forAllUsers: forAllUsers) == [String(localized: "Copy kept by Mail")])
        #expect(everyones.details(forAllUsers: forAllUsers) == [String(localized: "All users")])
    }

    @Test func saysNothingLoadsADriverInTheHomesLibrary() {
        let inTheHome = "macOS loads plug-ins like this one only from /Library, so nothing loads this one and moving it changes nothing."
        let audio = plugin(
            "/Users/org.example/Library/Audio/Plug-Ins/HAL/Sound.driver", name: "Sound", category: .audioDrivers
        )
        let camera = plugin(
            "/Users/org.example/Library/CoreMediaIO/Plug-Ins/DAL/Camera.plugin", name: "Camera", category: .cameraPlugIns
        )
        let everyones = plugin(
            "/Library/Audio/Plug-Ins/HAL/Sound.driver", name: "Sound", forAllUsers: true, category: .audioDrivers
        )
        let midi = plugin(
            "/Users/org.example/Library/Audio/MIDI Drivers/Keys.plugin", name: "Keys", category: .midiDrivers
        )

        #expect(audio.whenMoved.map(\.key).contains(inTheHome))
        #expect(camera.whenMoved.map(\.key).contains(inTheHome))
        #expect(!everyones.whenMoved.map(\.key).contains(inTheHome))
        #expect(!midi.whenMoved.map(\.key).contains(inTheHome))
    }

    @Test func saysAMoveTakesAPlugInInLibraryFromEveryAccount() {
        let mine = plugin("/Users/org.example/Library/Audio/Plug-Ins/Components/Echo.component", name: "Echo")
        let everyones = plugin("/Library/Audio/Plug-Ins/Components/Echo.component", name: "Echo", forAllUsers: true)
        let everyAccount = String(localized: "Every account on this Mac has it, so moving it takes it from all of them.")

        #expect(mine.whenMoved.map { String(localized: $0) }.last != everyAccount)
        #expect(everyones.whenMoved.map { String(localized: $0) }.last == everyAccount)
    }

    @Test func saysMovingAPlugInNothingLoadsChangesNothing() {
        var generator = plugin(
            "/Users/org.example/Library/QuickLook/Markdown.qlgenerator", name: "Markdown", category: .quickLook
        )
        generator.noLongerLoaded = .quickLookGenerator
        var flash = plugin(
            "/Library/Internet Plug-Ins/Flash Player.plugin", name: "Flash Player", forAllUsers: true,
            category: .internetPlugIns
        )
        flash.noLongerLoaded = .internetPlugIn
        flash.staysInTheTrash = true
        let echo = plugin("/Users/org.example/Library/Audio/Plug-Ins/Components/Echo.component", name: "Echo")

        #expect(generator.whenMoved.map { String(localized: $0) } == [
            String(localized: "macOS no longer loads Quick Look generators like this one, so moving it changes nothing."),
        ])
        #expect(flash.whenMoved.map { String(localized: $0) } == [
            String(localized: "macOS and today’s browsers no longer load plug-ins like this one, so moving it changes nothing."),
            String(localized: "History cannot put it back, but you can drag it out of the Trash in Finder."),
            String(localized: "Every account on this Mac has it, so moving it takes it from all of them."),
        ])
        #expect(echo.whenMoved.map { String(localized: $0) } == [String(localized: "Apps that use it may stop working.")])
    }

    @Test func saysNothingLoadsAContextualMenuItem() {
        var menu = plugin(
            "/Library/Contextual Menu Items/Old Menu.plugin", name: "Old Menu", forAllUsers: true,
            category: .contextualMenuItems
        )
        menu.noLongerLoaded = .contextualMenuItem
        menu.staysInTheTrash = true

        #expect(menu.whenMoved.map { String(localized: $0) } == [
            String(localized: "macOS no longer loads contextual menu items like this one, so moving it changes nothing."),
            String(localized: "History cannot put it back, but you can drag it out of the Trash in Finder."),
            String(localized: "Every account on this Mac has it, so moving it takes it from all of them."),
        ])
    }

    @Test func saysPeelQuitsAnInputMethodThatRuns() {
        var kana = plugin("/Library/Input Methods/Kana.app", name: "Kana", forAllUsers: true, category: .inputMethods)
        kana.origin = .installedApp(name: "Example")
        kana.staysInTheTrash = true

        #expect(kana.whenMoved.map { String(localized: $0) } == [
            String(localized: "You will no longer be able to type with it. If it is running, Peel quits it first."),
            String(localized: "History cannot put it back, but you can drag it out of the Trash in Finder."),
            String(localized: "Every account on this Mac has it, so moving it takes it from all of them."),
        ])
    }

    @Test func saysTheMakersStepForAPartOfAProductItsMakerRemoves() throws {
        let page = try #require(URL(string: "https://www.example.org/uninstall"))
        var driver = plugin("/Library/Audio/Plug-Ins/HAL/Echo.driver", name: "Echo", category: .audioDrivers)
        driver.makersUninstaller = MakersUninstaller(
            maker: "Example", step: .notOnTheMac, instructions: page, removes: nil
        )
        let line = "The step from Example also removes what the product put in the system, which may not all be listed here."

        #expect(driver.whenMoved.map { String(localized: $0) }.last == line)
        driver.makersUninstaller?.removedByHomebrew = true
        #expect(driver.whenMoved.map { String(localized: $0) }.last?.hasPrefix("Homebrew installed the product") == true)
    }

    @Test func aPlugInThatStaysInTheTrashSaysHowToGetItBack() {
        var named = plugin("/Library/Audio/Plug-Ins/Components/Echo.component", name: "Echo", forAllUsers: true)
        named.origin = .installedApp(name: "Example")
        named.staysInTheTrash = true
        var unnamed = plugin("/Library/Audio/Plug-Ins/Components/Echo.component", name: "Echo", forAllUsers: true)
        unnamed.staysInTheTrash = true
        var action = plugin("/Library/Services/Resize.workflow", name: "Resize", forAllUsers: true, category: .services)
        action.staysInTheTrash = true

        #expect(named.whenMoved.first?.key == "%@ and other apps that use it may stop working. History cannot put it back, but you can drag it out of the Trash in Finder.")
        #expect(unnamed.whenMoved.first?.key == "Apps that use it may stop working. History cannot put it back, but you can drag it out of the Trash in Finder.")
        #expect(action.whenMoved.first?.key == "It leaves the Services menu and Quick Actions, and it may be one someone made in Automator. History cannot put it back, but you can drag it out of the Trash in Finder.")
    }

    @Test func saysWhenMacOSLoadsACameraPlugIn() {
        let camera = plugin(
            "/Library/CoreMediaIO/Plug-Ins/DAL/Lens.plugin", name: "Lens", forAllUsers: true, category: .cameraPlugIns
        )
        var stays = camera
        stays.staysInTheTrash = true
        let legacy = String(localized: "macOS loads plug-ins like this one only when legacy video device support has been restored in macOS Recovery. If it has, apps that use it may stop working.")
        let warning = String(localized: "System Settings > Privacy & Security > Camera shows a warning when that support has been restored.")
        let everyAccount = String(localized: "Every account on this Mac has it, so moving it takes it from all of them.")

        #expect(camera.whenMoved.map { String(localized: $0) } == [legacy, warning, everyAccount])
        #expect(stays.whenMoved.map { String(localized: $0) } == [
            legacy,
            warning,
            String(localized: "History cannot put it back, but you can drag it out of the Trash in Finder."),
            everyAccount,
        ])
    }
}
