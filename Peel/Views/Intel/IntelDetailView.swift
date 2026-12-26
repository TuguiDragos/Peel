import AppKit
import PeelCore
import SwiftUI

struct IntelDetailView: View {
    @Environment(AppLibrary.self) private var library
    @Environment(PluginLibrary.self) private var plugins
    @Environment(BackgroundItemLibrary.self) private var backgroundItems
    @Environment(PackageLibrary.self) private var packages
    @Environment(HomebrewLibrary.self) private var homebrew
    /// The package that installed a Java runtime, whose page can move it.
    @State private var receipt: PackageReceipt.ID?
    let finding: IntelFinding

    /// When `app` was last opened, for an app or a bundle inside one. Read from the list, which follows it, since
    /// a new date is no reason to scan again.
    private func lastOpened(of app: InstalledApp?) -> Date? {
        switch finding.kind {
        case .app, .insideApp: app?.lastUsedDate
        case .plugin, .driver, .backgroundItem, .commandLineTool, .javaRuntime: nil
        }
    }

    var body: some View {
        // Found once for the whole page: it walks every app.
        let app = AppCatalog.app(holding: finding.url, among: library.apps)
        Form {
            Section {
                header
                    .listRowSeparator(.hidden)
            }

            Section {
                Text(finding.explanation(onAppleSilicon: HostArchitecture.isAppleSilicon))
                    .font(.callout)
                if #available(macOS 27, *), HostArchitecture.isAppleSilicon, finding.loadsThroughAnApp {
                    Text(Self.rosettaChoiceAfterTheUpdate)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                // Where nothing loads it, Rosetta would change nothing, so nothing here sends the person to install it.
                if finding.noLongerLoaded == nil, !HostArchitecture.isAppleSilicon {
                    Text("On an Apple silicon Mac it would need Rosetta.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else if finding.noLongerLoaded == nil {
                    if Rosetta.isInstalled {
                        // After macOS 27, Apple keeps Rosetta only for older games, which is why this says "most"
                        // rather than "all" (developer.apple.com/news, Rosetta).
                        Text("macOS 27 is the last release that runs most Intel software through Rosetta. Apple keeps it for older games.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        // A Mac that had Rosetta does not get it back after upgrading to macOS 27. Without it, Intel
                        // software does not run at all, so the text must not say it runs through Rosetta.
                        Text(finding.withoutRosetta)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        if !finding.kind.offersRosettaWhenOpened {
                            CopyableLines(
                                caption: Text("Run this in Terminal to install Rosetta, then follow its instructions."),
                                lines: [Rosetta.installCommand]
                            )
                        }
                    }
                    // The list also names Intel apps that are only installed, so it matters without Rosetta too.
                    if DeviceInfo.listsIntelBasedApps {
                        HStack(spacing: 8) {
                            Text(Self.intelBasedAppsList)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 8)
                            Button("Open System Settings") {
                                SystemSettings.page(DeviceInfo.aboutURL).open()
                            }
                        }
                    }
                }
            } header: {
                Text("Why It Matters")
            }

            Section {
                LabeledContent("Where") {
                    Text(verbatim: finding.url.abbreviatedPath)
                        .textSelection(.enabled)
                        .help(Text(verbatim: finding.url.fullPath))
                    ShowInFinderButton(url: finding.url)
                }
                .labeledContentStyle(.oneLine)
                LabeledContent("Size") {
                    Text(finding.size.byteCount).monospacedDigit()
                }
                if !finding.backgroundItems.isEmpty {
                    LabeledContent("Background Items") {
                        Text(verbatim: finding.backgroundItems.formatted(.list(type: .and)))
                            .textSelection(.enabled)
                    }
                }
                if let lastOpened = lastOpened(of: app) {
                    LabeledContent {
                        Text(lastOpened, format: .sinceNow)
                    } label: {
                        finding.kind == .insideApp ? Text("App last opened") : Text("Last opened")
                    }
                }
                if let app, let status = library.shownUpdateStatus(of: app) {
                    Self.updates(UpdateStatusBadge(
                        app: app,
                        status: status,
                        isChecking: library.appsCheckingForUpdates.contains(app.id),
                        failure: library.updateFailures[app.id],
                        cannotCheck: library.whyItCannotCheck(app),
                        brew: homebrew.wordForTerminal
                    ))
                }
            } header: {
                Text("Details")
            }

            Section {
                let package = Self.package(
                    holding: finding, among: homebrew.packages, of: homebrew.installation?.prefix
                )
                let advice = Self.advice(for: finding, hasReceipt: receipt != nil)
                // Shown once Homebrew has answered, or the button to its page would take its place a moment later.
                let isLeftToTerminal = advice.isToRemoveIt && package == nil
                    && (homebrew.packages != nil || !homebrew.isInstalled)
                let command = isLeftToTerminal
                    ? finding.formula?.uninstallCommand ?? finding.cask?.uninstallCommand : nil
                HStack(spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(advice.step)
                            .font(.body.weight(.semibold))
                        if let why = advice.why {
                            InfoNote(about: Text(advice.step), detail: Text(why), isAlbum: false)
                        }
                    }
                    Spacer(minLength: 8)
                    if advice.isToRemoveIt {
                        review(of: app, package: package).buttonStyle(.borderedProminent)
                    } else {
                        review(of: app, package: package)
                    }
                }
                if let command {
                    CopyableLines(caption: Text("Run this in Terminal to uninstall it."), lines: [command])
                }
            } header: {
                Text("What to Do About It")
            }
        }
        .groupedForm()
        .task(id: finding.url) {
            guard finding.kind == .javaRuntime else { return }
            receipt = await PackageReceipts.receipts(installing: finding.url).first?.id
        }
        .navigationTitle(Text(verbatim: finding.name))
        .toolbar(removing: .title)
    }

    static func updates(_ badge: some View) -> some View {
        LabeledContent("Updates") {
            badge.besideWords(in: .body)
        }
    }

    /// The formula or cask that installed it, when the Homebrew page lists it: that page reads one Homebrew, which
    /// may be another than the one that installed it.
    static func package(
        holding finding: IntelFinding, among packages: [HomebrewPackage]?, of prefix: URL?
    ) -> HomebrewPackage.ID? {
        let installed: (name: String, kind: HomebrewPackage.Kind, prefix: URL)? =
            finding.formula.map { ($0.name, .formula, $0.prefix) } ?? finding.cask.map { ($0.token, .cask, $0.prefix) }
        guard let installed,
              prefix.map(PathPattern.comparablePath(of:)) == PathPattern.comparablePath(of: installed.prefix)
        else { return nil }
        return packages?.first { $0.kind == installed.kind && $0.name == installed.name }?.id
    }

    /// The button that leads to the page where this can be dealt with.
    @ViewBuilder
    private func review(of app: InstalledApp?, package: HomebrewPackage.ID?) -> some View {
        if let app {
            Button("Review in Applications") {
                library.selection = app.id
                // Selecting the app does not switch tools by itself, so Applications is requested too.
                Navigator.shared.requestedTool = .applications
            }
        } else if finding.isOnThePlugInsPage {
            Button("Review in Plug-ins") {
                plugins.selection = finding.url
                Navigator.shared.requestedTool = .plugins
            }
        } else if let receipt {
            Button("Review in Package Receipts") {
                packages.selection = receipt
                Navigator.shared.requestedTool = .packages
            }
        } else if let package {
            Button("Review in Homebrew") {
                homebrew.selection = .package(package)
                Navigator.shared.requestedTool = .homebrew
            }
        } else if let job = finding.job {
            Button("Review in Background Items") {
                backgroundItems.selection = job
                Navigator.shared.requestedTool = .backgroundItems
            }
        } else if finding.kind == .javaRuntime, finding.formula == nil {
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([finding.url])
            }
        }
    }

    static let rosettaChoiceAfterTheUpdate: LocalizedStringResource = "An app set to open using Rosetta before the update to macOS 27 now opens natively. To load this with Rosetta, select Open using Rosetta again in the Get Info window of the app that loads it."
    static let intelBasedAppsList: LocalizedStringResource = "System Settings > General > About > Intel-based Apps lists the apps macOS 28 will not run. Peel also looks inside apps and at plug-ins and drivers."

    /// What to do about a finding: the step, and why in a circled i beside it.
    struct Advice {
        let step: LocalizedStringResource
        var why: LocalizedStringResource?
        /// False where the step is another one, so the button to the page that removes it isn't the one to press first.
        var isToRemoveIt = true
    }

    /// A driver, a tool in `/usr/local`, or a plug-in the Plug-ins page doesn't list is left to the software that
    /// installed it, which knows what else goes with it. For an app, Apple says to look for its new version first
    /// (support.apple.com/102527).
    static func advice(
        for finding: IntelFinding, hasReceipt: Bool, onAppleSilicon: Bool = HostArchitecture.isAppleSilicon
    ) -> Advice {
        guard onAppleSilicon || finding.noLongerLoaded != nil else {
            return Advice(
                step: "Nothing to do on this Mac",
                why: "It runs natively here. Being built for Intel only matters on a Mac with Apple silicon.",
                isToRemoveIt: false
            )
        }
        let withItsSoftware = Advice(
            step: "To remove it, use the software it came with",
            why: "The software that installed it may have an uninstaller of its own."
        )
        // A Mac can have two Homebrews, each with a package of the same name.
        if let formula = finding.formula {
            let homebrew = formula.prefix.fullPath
            return finding.kind == .javaRuntime
                ? Advice(
                    step: "To remove it, use Homebrew",
                    why: "The Homebrew in \(homebrew) installed it with the formula \(formula.name), so uninstall that formula rather than moving the folder."
                )
                : Advice(
                    step: "Installed by Homebrew",
                    why: "It goes when the Homebrew in \(homebrew) uninstalls the formula \(formula.name)."
                )
        }
        if let cask = finding.cask {
            return Advice(
                step: "Installed by Homebrew",
                why: "It goes when the Homebrew in \(cask.prefix.fullPath) uninstalls the cask \(cask.token)."
            )
        }
        switch finding.kind {
        case .driver, .commandLineTool:
            return withItsSoftware
        case .app where finding.prefersIntel:
            return Advice(
                step: "Look for an update",
                why: "The app already has a version for Apple silicon. Its maker decides which one opens first.",
                isToRemoveIt: false
            )
        case .app:
            return Advice(
                step: "Look for a version for Apple silicon",
                why: "Look in the App Store, on the website of its maker, or for Check for Updates in the app. If there is none and you no longer need the app, remove it in Applications.",
                isToRemoveIt: false
            )
        case .insideApp:
            return Advice(
                step: "Comes with its app", why: "It cannot be removed on its own. An update of the app may replace it.",
                isToRemoveIt: false
            )
        case .plugin:
            return finding.isOnThePlugInsPage ? Advice(step: "To remove it, use Plug-ins") : withItsSoftware
        case .backgroundItem:
            return Advice(
                step: withItsSoftware.step,
                why: "Background Items moves only the file of the job, not the program it runs."
            )
        case .javaRuntime where hasReceipt:
            return Advice(
                step: "To remove it, use Package Receipts",
                why: "A package installed it, so Package Receipts can move it and History can put it back."
            )
        case .javaRuntime:
            return Advice(
                step: "To remove it, use Finder",
                why: "A Java runtime is its folder. Finder asks for an administrator password where needed."
            )
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 18) {
            AppIcon(url: finding.url)
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: finding.name)
                    .pageTitle()
                    .help(Text(verbatim: finding.name))
                if finding.owner != nil, let subtitle = finding.subtitle {
                    Text(subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                FlowLayout {
                    NoteBadge(
                        title: Text(finding.badge.title), systemImage: "cpu",
                        name: String(localized: finding.badge.title),
                        detail: Text(finding.badge.detail)
                    )
                    Badge(
                        title: Text(finding.pluginCategory?.title ?? finding.kind.title),
                        systemImage: finding.kind.systemImage
                    )
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
    }
}
