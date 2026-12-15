import PeelCore
import SwiftUI

/// The note on the page of an agent the IT administrator removes.
struct ManagedAgentNotice: View {
    let agent: ManagedAgent

    var body: some View {
        Notice(
            title: Text(Self.title(of: agent)), detail: Text(Self.detail(of: agent)), kind: .note,
            link: agent.page.map { ($0, String(localized: "Instructions from \(agent.name)")) }
        ) {}
    }

    /// An agent a person can also install may be theirs, since Peel cannot tell who installed it on an enrolled Mac.
    static func title(of agent: ManagedAgent) -> LocalizedStringResource {
        agent.dependsOnDeviceManagement
            ? "\(agent.name) is removed by whoever installed it"
            : "Your organization manages this Mac with \(agent.name)"
    }

    static func detail(of agent: ManagedAgent) -> LocalizedStringResource {
        agent.dependsOnDeviceManagement
            ? "On a Mac an organization manages, its IT administrator removes it. Otherwise, follow the instructions from \(agent.name)."
            : "Your IT administrator removes it."
    }
}
