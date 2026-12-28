import Foundation
@testable import PeelCore
import Testing

/// The cases are those Discord 0.0.427, Discord PTB 0.0.280, and Discord Canary 0.0.1681 were seen to follow.
struct DiscordLauncherTests {
    /// An app that only opens the one it keeps in the data folder, as Discord's disk image holds it.
    private func app(
        _ name: String = "Discord", channel: String = "stable", version: String = "0.0.427",
        in directory: borrowing TemporaryDirectory
    ) throws -> URL {
        let info = ["CFBundleIdentifier": "org.example.chat", "CFBundleShortVersionString": version]
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try plist.write(to: directory.file("Applications/Chat.app/Contents/Info.plist"))
        let settings = "channel = \"\(channel)\"\nexecutable = \"\(name)\"\nversion = \"0.1.3\"\n"
        try Data(settings.utf8).write(to: directory.file("Applications/Chat.app/Contents/Resources/launcher.conf"))
        return directory.url.appending(path: "Applications/Chat.app", directoryHint: .isDirectory)
    }

    private func home(_ directory: borrowing TemporaryDirectory) -> URL {
        directory.url.appending(path: "home", directoryHint: .isDirectory)
    }

    private func keep(
        _ folder: String, of name: String = "Discord", in data: String = "discord",
        _ directory: borrowing TemporaryDirectory
    ) throws {
        let support = "home/Library/Application Support"
        let program = try directory.file("\(support)/\(data)/\(folder)/\(name).app/Contents/MacOS/\(name)")
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: program.path(percentEncoded: false)
        )
    }

    private func write(
        _ text: String, to file: String, in data: String = "discord", _ directory: borrowing TemporaryDirectory
    ) throws {
        try Data(text.utf8).write(to: directory.file("home/Library/Application Support/\(data)/\(file)"))
    }

    private func running(_ bundle: URL, _ directory: borrowing TemporaryDirectory) -> String? {
        AppInspector.inspect(bundle, home: home(directory))?.runningVersion
    }

    @Test func readsTheVersionDiscordOpens() throws {
        let directory = try TemporaryDirectory()
        let bundle = try app(in: directory)
        try keep("app-0.0.429", directory)
        try write("next = \"0.0.429\"\n", to: "install-state/app.toml", directory)

        let read = try #require(AppInspector.inspect(bundle, home: home(directory)))

        #expect(read.version == "0.0.427")
        #expect(read.runningVersion == "0.0.429")
        #expect(read.versionItRuns == "0.0.429")
    }

    @Test func opensTheOneItWroteDownAndNotTheNewest() throws {
        let directory = try TemporaryDirectory()
        let bundle = try app(in: directory)
        for version in ["0.0.428", "0.0.429", "0.0.999"] { try keep("app-\(version)", directory) }
        try write("next = \"0.0.429\"\n", to: "install-state/app.toml", directory)

        #expect(running(bundle, directory) == "0.0.429")
    }

    @Test(arguments: [nil, "{{", "next = 429", "next = \"0.0.777\"", "next = \"0.0.999\"", "next = \"../app-0.0.429\""])
    func opensTheNewestItCanWhenItWroteDownNone(state: String?) throws {
        let directory = try TemporaryDirectory()
        let bundle = try app(in: directory)
        for version in ["0.0.99", "0.0.430", "0.0.429", "0.0.beta", "9.9"] { try keep("app-\(version)", directory) }
        try directory.directory("home/Library/Application Support/discord/app-0.0.999")
        if let state { try write(state, to: "install-state/app.toml", directory) }

        #expect(running(bundle, directory) == "0.0.430")
    }

    @Test func opensTheOtherDiscordOnlyWhenItsSettingsSayAndItIsThere() throws {
        let directory = try TemporaryDirectory()
        let bundle = try app(in: directory)
        try keep("app-0.0.429", directory)
        try write("next = \"0.0.429\"\n", to: "install-state/app.toml", directory)
        try write("next = \"2.0.102170\"\n", to: "install-state/phoenix.toml", directory)
        try write("distribution = \"phoenix\"\n", to: "launcher_settings.toml", directory)
        #expect(running(bundle, directory) == "0.0.429")

        try keep("phoenix-2.0.102170", directory)
        #expect(running(bundle, directory) == "2.0.102170")

        for settings in ["distribution = \"app\"\n", "distribution = \"another\"\n", ""] {
            try write(settings, to: "launcher_settings.toml", directory)
            #expect(running(bundle, directory) == "0.0.429", "\(settings)")
        }
    }

    @Test(arguments: [("ptb", "Discord PTB", "discordptb"), ("canary", "Discord Canary", "discordcanary")])
    func eachChannelHasAFolderOfItsOwn(channel: String, name: String, data: String) throws {
        let directory = try TemporaryDirectory()
        let bundle = try app(name, channel: channel, version: "0.0.280", in: directory)
        try keep("app-0.0.429", directory)
        #expect(running(bundle, directory) == nil)

        try keep("app-0.0.281", of: name, in: data, directory)
        #expect(running(bundle, directory) == "0.0.281")
    }

    @Test(arguments: ["0.0.429", "0.0.430", "0.1.0"])
    func anInstalledCopyNoOlderThanTheOneItOpensKeepsItsVersion(version: String) throws {
        let directory = try TemporaryDirectory()
        let bundle = try app(version: version, in: directory)
        try keep("app-0.0.429", directory)
        try write("next = \"0.0.429\"\n", to: "install-state/app.toml", directory)

        let read = try #require(AppInspector.inspect(bundle, home: home(directory)))
        #expect(read.runningVersion == nil && read.versionItRuns == version)
    }

    @Test func readsNothingForAnAppThatIsNotDiscords() throws {
        for (name, channel) in [("Discord", "nightly"), ("../Discord", "stable"), ("", "stable")] {
            let directory = try TemporaryDirectory()
            let bundle = try app(name, channel: channel, in: directory)
            try keep("app-0.0.429", directory)
            #expect(running(bundle, directory) == nil, "\(name), \(channel)")
        }
        // An older Discord, which carries its program in its bundle.
        let directory = try TemporaryDirectory()
        let bundle = try app(in: directory)
        try FileManager.default.removeItem(at: bundle.appending(path: "Contents/Resources/launcher.conf"))
        try keep("app-0.0.429", directory)
        #expect(running(bundle, directory) == nil)
    }

    @Test func asksMacOSForTheCopiesInAFolderItMayNotList() throws {
        let directory = try TemporaryDirectory()
        let launcher = try #require(DiscordLauncher(ofAppAt: app(in: directory)))
        for version in ["0.0.428", "0.0.429"] { try keep("app-\(version)", directory) }
        let data = home(directory).appending(path: "Library/Application Support/discord")
        let copies = ["discord/app-0.0.429", "discord/app-0.0.430", "elsewhere/app-0.0.999"].map {
            data.deletingLastPathComponent().appending(path: "\($0)/Discord.app", directoryHint: .isDirectory)
        }
        // It can be gone through but not listed, as macOS keeps it from an app without Full Disk Access.
        chmod(data.path(percentEncoded: false), 0o300)
        defer { chmod(data.path(percentEncoded: false), 0o700) }

        #expect(launcher.runningVersion(newerThan: "0.0.427", home: home(directory)) { copies } == "0.0.429")
        #expect(launcher.runningVersion(newerThan: "0.0.427", home: home(directory)) { [] } == nil)
    }

    @Test func tellsWhenDiscordUpdatedItself() async throws {
        let directory = try TemporaryDirectory()
        let bundle = try app(in: directory)
        try keep("app-0.0.428", directory)
        let listed = try #require(AppInspector.inspect(bundle, home: home(directory)))
        #expect(await !AppCatalog.runsAnotherVersion(oneOf: [listed], home: home(directory)))

        try keep("app-0.0.429", directory)
        try write("next = \"0.0.429\"\n", to: "install-state/app.toml", directory)

        #expect(await AppCatalog.runsAnotherVersion(oneOf: [listed], home: home(directory)))
        let readAgain = try #require(AppInspector.inspect(bundle, home: home(directory)))
        #expect(await !AppCatalog.runsAnotherVersion(oneOf: [readAgain], home: home(directory)))
    }
}
