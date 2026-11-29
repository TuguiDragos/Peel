import PeelCore
import SwiftUI

struct ToolsTab: View {
    @Environment(TerminalToolLibrary.self) private var tools
    @Environment(ShellLibrary.self) private var shell

    /// The startup file zsh reads, as the Shell tab knows it, or the usual one until that is known.
    private var zshrc: String {
        shell.state?.startupFile?.abbreviatedPath ?? "~/.zshrc"
    }

    static func linesGoIn(_ zshrc: String) -> LocalizedStringResource {
        "Their lines go in \(zshrc) in the order they are listed here."
    }

    /// What the tools for the shell say under them: that their lines, written for zsh, don't apply while Terminal
    /// opens another shell, as the Shell tab says, and otherwise where they go, with what more there is in a note.
    static func shellNote(
        _ state: ShellLibrary.State?, zshrc: String
    ) -> (text: LocalizedStringResource, note: LocalizedStringResource?) {
        if let state, !state.isZsh {
            let text: LocalizedStringResource = state.shell == .bash
                ? "Terminal opens bash, so these lines, written for zsh, do not apply."
                : "Terminal opens a shell other than zsh, so these lines, written for zsh, do not apply."
            return (text, nil)
        }
        guard state?.zshrcNotKnown == true else { return (linesGoIn(zshrc), nil) }
        let assumed: LocalizedStringResource = "These lines assume ~/.zshrc"
        let why: LocalizedStringResource = "Peel cannot tell which .zshrc zsh reads. Ask zsh on the Shell tab to find out."
        return (assumed, why)
    }

    static let unrunnableBrew: LocalizedStringResource = "The `brew` you chose cannot run now"

    static let unrunnableBrewNote: LocalizedStringResource =
        "Peel runs only the `brew` you chose, so it runs none until that one can run or you choose another."

    var body: some View {
        Form {
            if let state = tools.state {
                if let unrunnable = state.unrunnable {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            NotedStatus(title: Text(Self.unrunnableBrew), note: Text(Self.unrunnableBrewNote))
                            unrunnable.refusal.explanation
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                } else if let refused = state.refused {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            StatusLabel(title: Text("Peel doesn’t run this `brew`."))
                            if let brew = refused.brew {
                                Text(brew.abbreviatedPath)
                                    .font(.caption.monospaced())
                            }
                            refused.refusal.explanation
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                } else if state.prefix == nil {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 5) {
                                Text("Install Homebrew first")
                                    .font(.body.weight(.semibold))
                                Link(destination: Homebrew.website) { Text(verbatim: "brew.sh").minimumTarget() }
                                    .font(.caption)
                            }
                            CopyableLines(
                                caption: Text("These tools install with Homebrew. Run this in Terminal: its script says what it will do and waits before doing it."),
                                lines: [Homebrew.installCommand]
                            )
                        }
                        .padding(.vertical, 4)
                    }
                }
                ForEach(TerminalTool.Group.allCases, id: \.self) { group in
                    Section {
                        ForEach(TerminalTool.allCases.filter { $0.group == group }, id: \.self) { tool in
                            TerminalToolRow(tool: tool, state: state, zshrc: zshrc)
                        }
                    } header: {
                        Text(group.title)
                    } footer: {
                        if group == .shell {
                            let note = Self.shellNote(shell.state, zshrc: zshrc)
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(note.text)
                                if let more = note.note {
                                    InfoNote(about: Text(note.text), detail: Text(more), isAlbum: false)
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct TerminalToolRow: View {
    @Environment(TerminalToolLibrary.self) private var tools
    let tool: TerminalTool
    let state: TerminalToolLibrary.State
    let zshrc: String

    var body: some View {
        let isInstalled = state.installed.contains(tool)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(verbatim: tool.name)
                    .font(.body.weight(.semibold))
                InfoNote(
                    name: tool.name,
                    detail: Text(tool.detail(brew: state.brew)),
                    link: tool.project
                )
                Spacer(minLength: 8)
                if isInstalled {
                    Label {
                        Text("Installed")
                    } icon: {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color.accentColor)
                    }
                    .labelStyle(.inline)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            Text(tool.summary)
                .font(.caption)
                .foregroundStyle(.secondary)
            switch tools.availability(of: tool) {
            case nil:
                Text("Asking Homebrew…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .unknownToHomebrew?:
                StatusLabel(title: Text("Homebrew no longer offers it."), tint: .accentColor)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .retired(let retirement)?:
                StatusLabel(title: retirement.title, tint: .accentColor)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                retirement.explanation(now: .now)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            case .available?:
                let setups = tool.setup(prefix: state.folder ?? Self.defaultPrefix)
                if !isInstalled || !setups.isEmpty {
                    let title: LocalizedStringKey =
                        if isInstalled { "Set up" } else if setups.isEmpty { "Install" } else { "Install and set up" }
                    DisclosureGroup(title) {
                        VStack(alignment: .leading, spacing: 6) {
                            if !isInstalled {
                                CopyableLines(
                                    caption: setups.isEmpty ? nil : Text("Install"),
                                    lines: [tool.installCommand(brew: state.brew)]
                                )
                            }
                            ForEach(setups, id: \.lines) { setup in
                                CopyableLines(caption: Text(setup.place.caption(zshrc: zshrc)), lines: setup.lines)
                            }
                        }
                        .padding(.top, 4)
                    }
                    .disclosureGroupStyle(ButtonDisclosureStyle())
                }
            }
        }
        .padding(.vertical, 4)
    }

    #if arch(arm64)
    private static let defaultPrefix = URL(filePath: "/opt/homebrew", directoryHint: .isDirectory)
    #else
    private static let defaultPrefix = URL(filePath: "/usr/local", directoryHint: .isDirectory)
    #endif
}
