import AppKit
import PeelCore
import SwiftUI

struct ExtensionDetailView: View {
    static let widgetsNote: LocalizedStringResource = "Widgets are added and removed with Edit Widgets, in Notification Center or when you Control-click the wallpaper. Removing one for good means removing its app."

    static func categoryHelp(_ category: String) -> LocalizedStringResource {
        "macOS keeps it under \(category), as By Category in System Settings > General > Login Items & Extensions shows."
    }

    @Environment(AppLibrary.self) private var library
    let item: AppExtension

    /// How the app a system extension came with is removed when Peel never removes it from its page, as that page says.
    private var removedElsewhere: RemovedElsewhere? {
        item.containingApp(among: library.apps)?.removedElsewhere
    }

    var body: some View {
        Form {
            Section {
                header
                    .listRowSeparator(.hidden)
            }

            Section {
                LabeledContent("Identifier") {
                    Text(verbatim: item.identifier)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                        .help(Text(verbatim: item.identifier))
                }
                if let point = item.pointName {
                    LabeledContent("Plugs into") {
                        Text(verbatim: point)
                            .help(Text(verbatim: point))
                    }
                }
                if let category = item.categoryName {
                    LabeledContent("Category") {
                        Text(verbatim: category)
                            .help(Text(Self.categoryHelp(category)))
                    }
                }
                if let owner = item.appName {
                    LabeledContent("Comes with") {
                        HStack(spacing: 8) {
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(verbatim: owner)
                                if item.goneApp != nil {
                                    Text("No longer installed")
                                        .font(.caption)
                                }
                            }
                            if let app = item.appURL {
                                Button {
                                    Navigator.shared.requestedApp = app
                                    Navigator.shared.requestedTool = .applications
                                } label: {
                                    Label("Review in Applications", systemImage: "square.grid.2x2")
                                        .minimumTarget()
                                }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .help(Text("Review in Applications"))
                            }
                        }
                    }
                }
                if let version = item.shownVersion {
                    LabeledContent("Version") {
                        Text(verbatim: version)
                            .textSelection(.enabled)
                    }
                }
                if let team = item.teamIdentifier {
                    LabeledContent("Signed by") {
                        Text(verbatim: item.developer ?? team)
                            .font(item.developer == nil ? .callout.monospaced() : nil)
                            .textSelection(.enabled)
                            .help(Text(verbatim: team))
                    }
                }
                if item.showsItsState {
                    LabeledContent {
                        Text(item.shownElection.title)
                    } label: {
                        titled("State", item.stateExplanation)
                    }
                }
                if let reported = item.reportedState {
                    LabeledContent("macOS calls it") {
                        Text(verbatim: reported)
                            .font(.callout.monospaced())
                            .textSelection(.enabled)
                            .help(Text(verbatim: reported))
                    }
                }
            } header: {
                Text("What It Is")
            }
            .labeledContentStyle(.oneLine)

            if let url = item.url {
                Section {
                    // Not in Finder: moved alone, an extension breaks its app, or leaves macOS a record with no copy.
                    Text(url.abbreviatedPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(Text(verbatim: url.fullPath))
                } header: {
                    Text("Where")
                }
            }

            Section {
            } header: {
                HeadingWithActions {
                    heading("Turning It On and Off", explanation)
                } actions: {
                    switchButton
                }
            }
        }
        .groupedForm()
        .navigationTitle(Text(verbatim: item.name))
        .toolbar(removing: .title)
    }

    private var header: some View {
        PageHeader(systemImage: item.kind.systemImage) {
            Text(verbatim: item.name)
                .pageTitle()
                .help(Text(verbatim: item.name))
        } details: {
            FlowLayout {
                NoteBadge(
                    title: Text(item.kind.title), systemImage: item.kind.systemImage,
                    name: String(localized: item.kind.title),
                    detail: Text(kindNote)
                )
                NoteBadge(
                    title: Text("Listed only"), systemImage: "hand.raised",
                    name: String(localized: "Listed only"),
                    detail: Text(explanation)
                )
            }
        }
    }

    private var kindNote: LocalizedStringResource {
        switch item.kind {
        case .appExtension: "It came inside an app, and it goes when that app goes."
        case .systemExtension: "macOS installed this apart from the app that brought it, and keeps its own copy."
        }
    }

    @ViewBuilder
    private var switchButton: some View {
        switch item.turnedOnAndOffIn {
        case .systemSettings:
            Button("Open System Settings") {
                SystemSettings.page(AppExtensions.settingsURL).open()
            }
        case .safari:
            Button("Open Safari") {
                if let safari = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari") {
                    NSWorkspace.shared.openApplication(at: safari, configuration: NSWorkspace.OpenConfiguration())
                }
            }
        case .widgetGallery, .nowhere:
            EmptyView()
        }
    }

    private var explanation: LocalizedStringResource {
        switch (item.kind, item.turnedOnAndOffIn) {
        case (.systemExtension, _): item.systemExtensionNote(removedElsewhere: removedElsewhere)
        case (.appExtension, .systemSettings):
            "Peel doesn’t turn extensions on or off: macOS does. Removing one means removing the app it came with."
        case (.appExtension, .safari):
            "Peel doesn’t turn this on or off: Safari does, in Safari > Settings > Extensions, which also shows whether it is on. Removing it means removing the app it came with."
        case (.appExtension, .widgetGallery):
            Self.widgetsNote
        case (.appExtension, .nowhere):
            "Nothing turns this on or off: Shortcuts and Siri use it whenever someone asks for the app’s actions. Removing it means removing the app it came with."
        }
    }
}
