import AppKit
import PeelCore
import SwiftUI

@available(macOS 27, *)
struct AppleIntelligenceSection: View {
    var body: some View {
        Section {
            ForEach(AppleIntelligenceSwitch.allCases, id: \.self) { feature in
                AppleIntelligenceRow(feature: feature)
            }
        } header: {
            heading(
                "Apple Intelligence",
                "Peel does not change these. Each button opens the place where Apple says to turn that feature off."
            )
        }
    }
}

@available(macOS 27, *)
struct AppleIntelligenceRow: View {
    let feature: AppleIntelligenceSwitch

    var body: some View {
        MarksAfterLines(spacing: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(feature.words.title)
                            .font(.body.weight(.semibold))
                        if let note = feature.words.note {
                            InfoNote(about: Text(feature.words.title), detail: Text(note), isAlbum: false)
                        }
                    }
                    Text(feature.words.place)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
            }
        } marks: {
            button
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var button: some View {
        switch feature.place {
        case .settings(let address):
            Button("Open System Settings") {
                SystemSettings.page(address).open()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        case .app(let identifier):
            let app = Self.apps[identifier]
            Button("Open \(app?.name ?? identifier)") {
                guard let url = app?.url else { return }
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(app == nil)
        }
    }

    /// Each app the rows open, with its name as Finder shows it, read once.
    private static let apps: [String: (url: URL, name: String)] = {
        var apps: [String: (url: URL, name: String)] = [:]
        for case .app(let identifier) in AppleIntelligenceSwitch.allCases.map(\.place) where apps[identifier] == nil {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) else { continue }
            apps[identifier] = (url, AppInspector.displayName(of: url))
        }
        return apps
    }()
}

extension AppleIntelligenceSwitch {
    struct Words {
        let title: LocalizedStringResource
        /// Where the switch is, in macOS's own words.
        let place: LocalizedStringResource
        var note: LocalizedStringResource?
    }

    var words: Words {
        switch self {
        case .siri: Words(
            title: "Siri AI (Beta)",
            place: "System Settings > Siri > Turn Off Siri",
            note: "To keep Siri without Siri AI, turn Siri on again and select Use Siri Classic."
        )
        case .notificationSummaries: Words(
            title: "Notification summaries", place: "System Settings > Notifications > Summarize Notifications"
        )
        case .messagesSummaries: Words(title: "Messages summaries", place: "Messages > Settings > Summarize Messages")
        case .emailSummaries: Words(
            title: "Email summaries", place: "Mail > Settings > Viewing > Summarize Message Previews"
        )
        case .smartReplies: Words(
            title: "Personalized Smart Replies in Mail", place: "Mail > Settings > Composing > Personalize Smart Replies"
        )
        case .writingPrompts: Words(
            title: "Writing Prompts in Journal", place: "Journal > Settings > General > Get Writing Prompts"
        )
        case .screenTime: Words(
            title: "Siri in Screen Time",
            place: "System Settings > Screen Time > Content & Privacy > Siri",
            note: "Turn off Siri AI there, or block capabilities such as Writing Assistance."
        )
        }
    }
}
