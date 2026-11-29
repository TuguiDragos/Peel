import PeelCore
import SwiftUI

struct SSHTab: View {
    @Environment(SSHLibrary.self) private var ssh
    @State private var isConfirmingTurnAllOff = false

    static let whereTheyAreKept: LocalizedStringResource = "Peel keeps these in a file of its own, not in your ~/.ssh/config."

    var body: some View {
        Form {
            if let state = ssh.state {
                Section {
                    SSHLinesRow(isIncluded: state.isIncluded)
                } footer: {
                    if let why = ssh.whyRefused {
                        StatusLabel(title: Text(verbatim: why.peelsSettingsNotSaved(at: ssh.file)), tint: .accentColor)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if state.settings == nil {
                        StatusLabel(
                            title: Text(verbatim: state.whyUnreadable.peelsSettingsUnreadable(at: ssh.file)),
                            tint: .accentColor
                        )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if state.accepted == nil {
                        NotedStatus(
                            title: Text(TerminalPage.didNotAnswer("ssh")), note: Text(TerminalPage.offUntilItAnswers),
                            tint: .accentColor
                        )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("What ~/.ssh/config sets earlier for a server stays in force, since ssh uses the first value it finds.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    ForEach(SSHSetting.allCases, id: \.self) { setting in
                        TerminalSwitchRow(
                            title: setting.title,
                            detail: setting.detail,
                            footnote: setting.lines.joined(separator: "\n"),
                            isOn: Binding(
                                get: { ssh.state?.settings?.contains(setting) == true },
                                set: { ssh.set(setting, to: $0) }
                            ),
                            isDisabled: !ssh.isOffered(setting)
                        )
                    }
                } header: {
                    Text("Connections")
                }
            }
        }
        .formStyle(.grouped)
        .edgeBar(.bottom) {
            TurnAllOffBar(
                explanation: Self.whereTheyAreKept,
                hasSomethingOn: ssh.hasSomethingOn
            ) {
                isConfirmingTurnAllOff = true
            }
        }
        .alert("Turn off all SSH settings?", isPresented: $isConfirmingTurnAllOff) {
            Button("Turn All Off") { ssh.turnAllOff() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("New connections use only what ~/.ssh/config sets.")
        }
    }
}

private struct SSHLinesRow: View {
    @Environment(SSHLibrary.self) private var ssh
    let isIncluded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if isIncluded {
                    Label {
                        Text("ssh reads Peel’s settings")
                    } icon: {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color.accentColor)
                    }
                    .labelStyle(.inline)
                } else {
                    Label {
                        Text("ssh doesn’t read Peel’s settings yet")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.accentColor)
                    }
                    .labelStyle(.inline)
                }
                InfoNote(
                    name: String(localized: "Peel’s settings file"),
                    detail: Text("ssh reads these from a file Peel keeps, through two lines at the end of ~/.ssh/config, so your own file stays as it is. Turn All Off empties the file Peel keeps."),
                    footnote: Text(verbatim: ssh.lines.joined(separator: "\n"))
                )
            }
            .font(.body.weight(.semibold))
            if isIncluded {
                Text("From ~/.ssh/config")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                CopyableLines(
                    caption: Text("Run this once in Terminal to add Peel’s lines at the end of ~/.ssh/config, after what you set for each server."),
                    lines: [SSHFile.command(adding: ssh.lines, to: ssh.config, home: .homeDirectory)]
                )
            }
        }
        .padding(.vertical, 4)
    }
}
