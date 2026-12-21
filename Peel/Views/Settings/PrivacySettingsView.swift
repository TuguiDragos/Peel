import SwiftUI

struct PrivacySettingsView: View {
    @AppStorage(SettingsKey.checksForAppUpdates, store: PeelPreferences.store) private var checksForAppUpdates = true

    private struct Host: Identifiable {
        let address: String
        let purpose: LocalizedStringResource
        var id: String { address }
    }

    private let hosts = [
        Host(address: "itunes.apple.com", purpose: "The latest version of apps installed from the App Store."),
        Host(address: "github.com", purpose: "Peel’s own update feed, the release feed of apps that update through GitHub, and wherever GitHub sends the download. Homebrew also updates itself and its taps from here when you ask it to update, upgrade, or repair its taps, and a tap you added from another address from there."),
        Host(address: "update.code.visualstudio.com", purpose: "The latest stable version of Visual Studio Code, asked about only while it is installed."),
        Host(address: "res.public.onecdn.static.microsoft", purpose: "The catalog of Microsoft AutoUpdate for Microsoft Excel, Word, PowerPoint, Outlook, and OneNote, each asked about only while it is installed."),
        Host(address: "api.github.com", purpose: "When you ask Homebrew to update or upgrade, it first asks here whether Homebrew itself, and each tap kept on GitHub, has changed."),
        Host(address: "formulae.brew.sh", purpose: "Homebrew’s own package list, downloaded when you ask Homebrew to update or upgrade."),
        Host(address: "ghcr.io", purpose: "Where Homebrew downloads the packages it upgrades, and wherever it redirects. A package with no ready-made build for your Mac downloads its source from the address its formula names, and a cask comes from its maker’s own address."),
        Host(address: "api.osv.dev", purpose: "The list of known vulnerabilities Homebrew checks formulae against."),
    ]

    struct Sent: Identifiable {
        let what: LocalizedStringResource
        let detail: LocalizedStringResource
        var id: String { what.key }
    }

    static let whatPeelSends = [
        Sent(what: "Usage data", detail: "Peel sends none and keeps no account."),
        Sent(what: "Update checks", detail: "Each check asks about one app: its own update feed, the catalog of Microsoft AutoUpdate, or the App Store for an app installed from it. The App Store is also told a country, since its answer depends on it. Together, the checks show the App Store and Microsoft which of their apps you have, and GitHub which of your apps update through it."),
        Sent(what: "Homebrew vulnerability scan", detail: "Only when you start it. It sends the source and version of each installed formula to api.osv.dev."),
        Sent(what: "Report an Issue", detail: "Only when you choose it. The address it opens carries your Peel and macOS versions and a table of what Peel read on this Mac and how Peel is set, in fixed words with no path or name. You see all of it before you send it."),
    ]

    static let homebrewGoesOnlineWhenAsked: LocalizedStringResource = "With this off, Peel contacts nothing on its own. Homebrew then goes online only when you ask it to: Repair Taps, the vulnerability scan, and Update Homebrew when Homebrew has to update before Peel can read it, and to get its own copy of Ruby again when a failed update left it behind. Your own Homebrew settings, in a brew.env file, can change that, and the Homebrew page then says what they change."

    var body: some View {
        Form {
            Section("What Peel Sends") {
                ForEach(Self.whatPeelSends) { sent in
                    row(Text(sent.what), sent.detail)
                }
            }

            Section {
                // Each purpose goes under its host's name, not beside it, so every row keeps the same layout
                // however long the purpose is, in any language.
                ForEach(hosts) { host in
                    row(Text(verbatim: host.address), host.purpose)
                }
                // Not an address, so unlike the host names above, this name is translated.
                row(Text("Each app’s own update feed"), "The address written inside the app, and wherever it redirects. For an update that waits, also the page of release notes the feed names, once per version, and again hours later when its server didn’t answer. When the feed names a page for each language, Peel asks for the one in yours, so that server can tell which language you read.")
                SettingSwitchRow(
                    title: "Check for app updates", isOn: $checksForAppUpdates,
                    detail: Self.homebrewGoesOnlineWhenAsked,
                    isForced: SettingsKey.isForced(SettingsKey.checksForAppUpdates)
                )
            } header: {
                Text("Hosts Peel Can Contact")
            }
        }
        .groupedForm()
    }

    private func row(_ name: Text, _ purpose: LocalizedStringResource) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            name
            Text(purpose)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
