import PeelCore
import SwiftUI
import UniformTypeIdentifiers

struct ExclusionsSettingsView: View {
    @Environment(ExclusionsStore.self) private var exclusions
    @Environment(AppLibrary.self) private var library
    @Environment(OrphanLibrary.self) private var orphans
    @State private var isChoosingPaths = false
    @State private var isChoosingApp = false
    @State private var refused: [String] = []
    @State private var selectedPaths: Set<URL> = []
    @State private var selectedApps: Set<String> = []
    @State private var selectedGroups: Set<String> = []
    @State private var notForgotten: ListChange?

    private var paths: [URL] {
        exclusions.exclusions.paths.sorted { $0.path(percentEncoded: false) < $1.path(percentEncoded: false) }
    }

    private var apps: [String] {
        exclusions.exclusions.bundleIdentifiers.sorted()
    }

    /// A saved path does not say whether it names a folder, as one with no ending mostly does.
    private static func withItsKind(_ path: URL) -> URL {
        path.pathExtension.isEmpty ? URL(filePath: path.path(percentEncoded: false), directoryHint: .isDirectory) : path
    }

    private func appName(at place: URL) -> String? {
        let path = PathPattern.comparablePath(of: place)
        return library.apps.first { PathPattern.comparablePath(of: $0.url) == path }?.name
    }

    /// The tool a group was given to, beside the terminal symbol: a command by where it is, once Peel keeps that.
    private func tool(_ text: String, truncation: Text.TruncationMode) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "terminal")
            Text(verbatim: text)
                .lineLimit(1)
                .truncationMode(truncation)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    /// What an empty list says once the list is known: nothing while it can't be read, since the file holds what the
    /// person chose, and Checking… until it has been read.
    @ViewBuilder
    private func emptyList(_ words: LocalizedStringResource) -> some View {
        if exclusions.exclusions.isKnown {
            Text(words)
                .foregroundStyle(.secondary)
        } else if !exclusions.exclusions.isUnreadable {
            Text("Checking…")
                .foregroundStyle(.secondary)
        }
    }

    static let unreadableNote: LocalizedStringResource = "Peel removes and puts back nothing until it can read them or you start over. Adding or removing an entry starts over, keeping the old file beside the new one."

    private var unreadableDetail: String {
        exclusions.exclusions.whyUnreadable.said(after: String(localized: Self.unreadableNote), about: exclusions.file)
    }

    private var notSavedDetail: String {
        exclusions.whyNotSaved.said(after: String(localized: "Your latest changes work in Peel until it quits. When it opens again, and in the peel command, the list is as it was last saved."), about: exclusions.file)
    }

    static let ownersUnreadableTitle: LocalizedStringResource = "Peel cannot read this list"

    static let ownersUnreadableNote: LocalizedStringResource = "Orphaned Files lists these files again until it can. Starting over keeps the old list beside the new one."

    private var ownersUnreadable: String {
        orphans.whyOwnersUnreadable.said(
            after: String(localized: Self.ownersUnreadableNote), about: OrphanOwners.defaultURL
        )
    }

    /// What the tab says of the entries of the saved list Peel couldn't read, or nil when it read them all.
    static func unreadableEntriesNote(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return String(inflecting: "Peel could not read ^[\(count) entry](inflect: true) of the saved list, so it does not protect what is written there. Add what you need again below.")
    }

    private var isShowingRefusal: Binding<Bool> {
        Binding(get: { !refused.isEmpty }, set: { if !$0 { refused = [] } })
    }

    static let filesAndFoldersNote: LocalizedStringResource = "Peel never moves these, what is inside them, or a folder that holds one, and never puts anything back into them. Applications and Homebrew still list what is inside, but leave it alone. Clean Up on the Homebrew page still deletes the downloads Homebrew keeps."

    static let appsNote: LocalizedStringResource = "Peel never removes, resets, or puts back an excluded app, nor the folders named with its identifier. Its other files, such as plug-ins, are protected only once you add them to Files and Folders above."

    var body: some View {
        Form {
            if exclusions.exclusions.isUnreadable {
                Notice(
                    title: Text("Peel couldn’t read your exclusions"),
                    detail: Text(verbatim: unreadableDetail)
                ) {
                    StartOverButton(file: ExclusionStore.defaultURL, startedOver: "Started the list of exclusions over.") {
                        await exclusions.startOver()
                    }
                }
            }
            if exclusions.couldNotSave {
                Notice(
                    title: Text("Your exclusions couldn’t be saved"),
                    detail: Text(verbatim: notSavedDetail)
                ) {}
            }
            if let note = Self.unreadableEntriesNote(exclusions.exclusions.unreadableEntries) {
                Notice(title: Text("Some of your exclusions could not be read"), detail: Text(verbatim: note)) {}
            }
            Section {
                if paths.isEmpty {
                    emptyList("No file or folder is on this list yet.")
                } else {
                    List(selection: $selectedPaths) {
                        ForEach(paths, id: \.self) { path in
                            HStack(spacing: 8) {
                                AppIcon(url: Self.withItsKind(path))
                                    .frame(width: 16, height: 16)
                                Text(path.abbreviatedPath)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .tag(path)
                        }
                    }
                    .accessibilityLabel(Text("Files and Folders"))
                    .frame(height: settingsListHeight(rows: paths.count))
                    .scrollContentBackground(.hidden)
                    // The Delete key does what the Remove button does, as in other Mac lists.
                    .onDeleteCommand {
                        let removed = selectedPaths
                        selectedPaths = []
                        Task { await exclusions.remove(paths: Array(removed)) }
                    }
                }
                ListEditingButtons {
                    Button("Add Files or Folders…", systemImage: "plus") {
                        isChoosingPaths = true
                    }
                    .help(Text("Add Files or Folders…"))
                    Button("Remove", systemImage: "minus") {
                        let removed = selectedPaths
                        selectedPaths = []
                        Task { await exclusions.remove(paths: Array(removed)) }
                    }
                    .disabled(selectedPaths.isEmpty)
                    .help(Text("Remove"))
                }
            } header: {
                heading("Files and Folders", Self.filesAndFoldersNote)
            }

            Section {
                if apps.isEmpty {
                    emptyList("No app is on this list yet.")
                } else {
                    List(selection: $selectedApps) {
                        ForEach(apps, id: \.self) { identifier in
                            ExcludedAppRow(
                                app: library.apps.first { $0.bundleIdentifier == identifier }, identifier: identifier
                            )
                            .tag(identifier)
                        }
                    }
                    .accessibilityLabel(Text("Apps"))
                    .frame(height: settingsListHeight(rows: apps.count))
                    .scrollContentBackground(.hidden)
                    .onDeleteCommand {
                        let removed = selectedApps
                        selectedApps = []
                        Task { await exclusions.remove(bundleIdentifiers: Array(removed)) }
                    }
                }
                ListEditingButtons {
                    Button("Add App…", systemImage: "plus") {
                        isChoosingApp = true
                    }
                    .help(Text("Add App…"))
                    .popover(isPresented: $isChoosingApp, arrowEdge: .bottom) {
                        // An app with no identifier is left alone by where it is, as its Control-click menu does.
                        AppChooser(
                            apps: library.apps.filter { app in
                                app.bundleIdentifier.map { !exclusions.exclusions.excludes(bundleIdentifier: $0) }
                                    ?? !exclusions.exclusions.excludesByName(app.url)
                            }
                        ) { app in
                            isChoosingApp = false
                            Task {
                                if let identifier = app.bundleIdentifier {
                                    await exclusions.add(bundleIdentifier: identifier)
                                } else {
                                    refused = await exclusions.add(paths: [app.url]).map(\.abbreviatedPath)
                                }
                            }
                        }
                        .frame(width: 280)
                        .padding(10)
                    }
                    Button("Remove", systemImage: "minus") {
                        let removed = selectedApps
                        selectedApps = []
                        Task { await exclusions.remove(bundleIdentifiers: Array(removed)) }
                    }
                    .disabled(selectedApps.isEmpty)
                    .help(Text("Remove"))
                }
            } header: {
                heading("Apps", Self.appsNote)
            }

            Section {
                if let owners = orphans.owners {
                    let groups = owners.keys.sorted()
                    if groups.isEmpty {
                        Text("You have not said any orphaned files belong to an app or a tool.")
                            .foregroundStyle(.secondary)
                    } else {
                        List(selection: $selectedGroups) {
                            ForEach(groups, id: \.self) { group in
                                HStack(spacing: 8) {
                                    Text(verbatim: group)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    switch owners[group] {
                                    case .app(let identifier)?:
                                        let name = library.apps.first { $0.bundleIdentifier == identifier }?.name
                                        Text(verbatim: name ?? identifier)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    case .appWithNoIdentifier(let place)?:
                                        Text(verbatim: appName(at: place) ?? place.abbreviatedPath)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    case .formula(let name)?, .command(let name, nil)?:
                                        tool(name, truncation: .tail)
                                    case .command(_, let place?)?:
                                        tool(place.abbreviatedPath, truncation: .middle)
                                    case nil:
                                        EmptyView()
                                    }
                                }
                                .tag(group)
                            }
                        }
                        .accessibilityLabel(Text("Orphaned Files That Belong to an App or a Tool"))
                        .frame(height: settingsListHeight(rows: groups.count))
                        .scrollContentBackground(.hidden)
                        .onDeleteCommand { forgetSelectedGroups() }
                    }
                    ListEditingButtons {
                        Button("Remove", systemImage: "minus") { forgetSelectedGroups() }
                            .disabled(selectedGroups.isEmpty)
                            .help(Text("Remove"))
                    }
                } else {
                    HStack(spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(Self.ownersUnreadableTitle)
                            InfoNote(
                                about: Text(Self.ownersUnreadableTitle), detail: Text(verbatim: ownersUnreadable),
                                isAlbum: false
                            )
                        }
                        .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        StartOverButton(
                            file: OrphanOwners.defaultURL,
                            startedOver: "Started over the list of orphaned files that belong to an app or a tool."
                        ) {
                            await orphans.startOwnersOver()
                        }
                    }
                }
            } header: {
                heading("Orphaned Files That Belong to an App or a Tool", "Orphaned Files does not list these while the app or the command-line tool you said they belong to is installed. Nothing of them was moved. Remove one to list it again.")
            }
        }
        .groupedForm()
        // `.folder` is listed as well as `.item`: with `.item` alone, the panel doesn't let the user choose a
        // folder, even though a folder conforms to `.item`.
        .fileImporter(
            isPresented: $isChoosingPaths,
            allowedContentTypes: [.item, .folder],
            allowsMultipleSelection: true
        ) { result in
            guard let urls = try? result.get() else { return }
            // Excluding a folder as broad as the home folder or `/Applications` would leave the tools with little
            // or nothing to show, without saying why. A bare `/` would protect nothing: `Exclusions` ignores it.
            Task { refused = await exclusions.add(paths: urls).map(\.abbreviatedPath) }
        }
        .alert(
            "Peel couldn’t list these files again",
            isPresented: Binding(get: { notForgotten != nil }, set: { if !$0 { notForgotten = nil } })
        ) {
            Button("OK") {}
        } message: {
            if case .notSaved(let why) = notForgotten { Text(verbatim: orphans.ownersNotSaved(why)) }
        }
        .alert(refused.count == 1 ? "That folder can’t be excluded." : "These folders can’t be excluded.", isPresented: isShowingRefusal) {
            Button("OK") {}
        } message: {
            let paths = RemovalFailureAlert.firstItems(refused).joined(separator: "\n")
            refused.count == 1
                ? Text("That would hide too much from Peel. Choose the folders inside it that matter to you.\n\n\(paths)")
                : Text("That would hide too much from Peel. Choose the folders inside them that matter to you.\n\n\(paths)")
        }
    }
}

extension ExclusionsSettingsView {
    private func forgetSelectedGroups() {
        let forgotten = Array(selectedGroups)
        selectedGroups = []
        Task {
            let change = await orphans.forget(forgotten, from: library)
            if change != .saved { notForgotten = change }
        }
    }
}

struct ExcludedAppRow: View {
    let app: InstalledApp?
    let identifier: String

    var body: some View {
        HStack(spacing: 8) {
            if let app {
                AppIcon(url: app.url)
                    .frame(width: 16, height: 16)
            } else {
                Image(systemName: "questionmark.app")
                    .foregroundStyle(.secondary)
                    .accessibilityRepresentation { Text("Not installed") }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let app {
                    Text(verbatim: app.name)
                }
                Text(verbatim: identifier)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }
}
