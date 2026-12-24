public import Foundation

/// An agent an organization manages its Macs with, which the organization's IT administrator removes.
public struct ManagedAgent: Sendable, Hashable {
    public let name: String
    public let page: URL?
    /// The command its maker's page gives a person who installed it for their own Mac, for an agent one can.
    let ownCommand: OwnCommand?

    struct OwnCommand: Sendable, Hashable {
        let maker: String
        let program: String
        let arguments: String
    }

    /// Whether whose it is depends on whether an organization enrolled this Mac: an agent a person can also install.
    public var dependsOnDeviceManagement: Bool { ownCommand != nil }

    /// Whether an organization removes it: always, but for an agent a person can also install on a Mac that `profiles`
    /// says no organization enrolled.
    public var isTheOrganizations: Bool {
        ownCommand == nil || DeviceManagement.enrollment != .notEnrolled
    }

    /// The maker's own step while it isn't the organization's: the command from the maker's page, offered only where
    /// the maker puts the program and only root can change it, as every maker's command run with `sudo` is.
    public var makersUninstaller: MakersUninstaller? {
        makersUninstaller(
            isOnTheMac: { !URL(filePath: $0).isMissing }, isOnlyRoots: MakersUninstaller.onlyRootCanChange
        )
    }

    func makersUninstaller(isOnTheMac: (String) -> Bool, isOnlyRoots: (URL) -> Bool) -> MakersUninstaller? {
        guard !isTheOrganizations, let own = ownCommand, let page else { return nil }
        let program = URL(filePath: own.program)
        let step: MakersUninstaller.Step = if !isOnTheMac(own.program) {
            .notOnTheMac
        } else if isOnlyRoots(program) {
            .command("sudo \(program.wordForTheShell(home: .homeDirectory)) \(own.arguments)")
        } else {
            .notTrusted
        }
        return MakersUninstaller(maker: own.maker, step: step, instructions: page, removes: nil)
    }

    /// The identifiers an agent's parts begin with, or ones its maker's apps for a home use too, which are the agent's
    /// only beside an app of one of its own families.
    struct Family: Sendable, ExpressibleByStringLiteral {
        let prefix: String
        var isSharedWithTheMakersHomeApps = false

        init(stringLiteral prefix: String) {
            self.prefix = prefix
        }

        static func sharedWithTheMakersHomeApps(_ prefix: String) -> Family {
            var family = Family(stringLiteral: prefix)
            family.isSharedWithTheMakersHomeApps = true
            return family
        }

        func holds(_ identifier: String) -> Bool {
            identifier == prefix || identifier.hasPrefix(prefix + ".")
        }
    }

    private typealias Agent = (team: String, families: [Family], name: String, page: String?, own: OwnCommand?)

    /// Each agent's signing team and the identifiers its parts begin with, from its maker's documentation or signed
    /// releases or, for CrowdStrike, SentinelOne and the team of Jamf Pro, as several administrators' guides agree.
    private static let known: [Agent] = [
        (
            "483DWKW443", ["com.jamf.protect"], "Jamf Protect",
            "https://learn.jamf.com/r/en-US/jamf-protect-documentation/Uninstalling_Jamf_Protect", nil
        ),
        // Jamf Pro's parts only: Composer and Jamf Admin, also `com.jamfsoftware`, are an administrator's tools.
        (
            "483DWKW443", [
                "com.jamfsoftware.selfservice.mac", "com.jamf.selfserviceplus", "com.jamfsoftware.management-action",
                "com.jamfsoftware.jamf", "com.jamfsoftware.task", "com.jamfsoftware.startupitem", "com.jamf.management",
                "com.jamf.remoteassist",
            ], "Jamf Pro", "https://learn.jamf.com/r/en-US/jamf-pro-documentation-current/Unmanaging_Computers", nil
        ),
        (
            "7AGZNQ2S2T", ["com.vmware.carbonblack.cloud", "com.carbonblack.defense.kext"], "Carbon Black Cloud",
            "https://techdocs.broadcom.com/us/en/carbon-black/cloud/carbon-black-cloud-sensors/index/cbc-sensor-installation-guide-tile/GUID-9513D8F4-36FE-44B2-AEE9-A40FE4100368-en/GUID-5D8769C1-B476-417C-8701-F6EDCFA86A6E-en.html",
            nil
        ),
        (
            "DE8Y96K9QP", ["com.cisco.endpoint.svc"], "Cisco Secure Endpoint",
            "https://www.cisco.com/c/en/us/support/docs/security/amp-endpoints/216232-manual-uninstall-procedure-for-amp-for-e.html",
            nil
        ),
        (
            "2BT3HPN62Z", ["co.elastic"], "Elastic Agent",
            "https://www.elastic.co/docs/reference/fleet/uninstall-elastic-agent",
            OwnCommand(maker: "Elastic", program: "/Library/Elastic/Agent/elastic-agent", arguments: "uninstall")
        ),
        ("X9E956P446", ["com.crowdstrike.falcon"], "CrowdStrike Falcon", nil, nil),
        (
            "CLRUMG7LZ6", ["com.qualys.cloud-agent"], "Qualys Cloud Agent",
            "https://docs.qualys.com/en/ca/latest/agents/uninstall_agent_command.htm", nil
        ),
        (
            "UL6CGN7MAL", ["com.rapid7.ir_agent"], "Rapid7 Insight Agent",
            "https://docs.rapid7.com/insight-agent/mac-installation/", nil
        ),
        // Trend Micro Antivirus for a home carries the same iCore, with the same team. The agent serves four consoles,
        // each with its own way to remove it, so no page is given.
        (
            "E8P47U2H32", ["com.trendmicro.tmsm", .sharedWithTheMakersHomeApps("com.trendmicro.icore")],
            "TrendAI Security Agent for Mac", nil, nil
        ),
        (
            "4388XWHPGW", ["com.forcepoint.neo"], "Forcepoint Agent",
            "https://help.forcepoint.com/endpoint/en-us/dse_agent/guid-c3003548-4dbb-4659-a7b0-b0d3b87be80c.html", nil
        ),
        (
            "T4SK8ZXCXG", ["com.googlecode.munki"], "Munki", "https://github.com/munki/munki/wiki/Removing-Munki", nil
        ),
        ("T4SK8ZXCXG", ["io.macadmins.outset"], "Outset", "https://github.com/macadmins/outset/wiki/Uninstall", nil),
        ("4AYE5J54KN", ["com.sentinelone"], "SentinelOne", nil, nil),
    ]

    /// The agent signed by `team` whose families hold `identifier`. A family shared with the maker's apps for a home
    /// counts only while `installed` holds an app of the agent's own families, so never without that list.
    static func of(team: String?, identifier: String?, installed: [InstalledApp]? = nil) -> ManagedAgent? {
        guard let team, let identifier = identifier?.lowercased(),
              let agent = known.first(where: { agent in
                  agent.team == team && agent.families.contains { family in
                      family.holds(identifier)
                          && (!family.isSharedWithTheMakersHomeApps || hasAnOwnApp(agent, among: installed))
                  }
              })
        else { return nil }
        return ManagedAgent(name: agent.name, page: agent.page.flatMap(URL.init(string:)), ownCommand: agent.own)
    }

    /// Whether an agent's family holds `identifier`, whoever signed what bears it.
    static func isInAFamily(_ identifier: String) -> Bool {
        !teams(naming: identifier).isEmpty
    }

    /// The teams of the agents whose families hold `identifier`.
    static func teams(naming identifier: String) -> Set<String> {
        let identifier = identifier.lowercased()
        return Set(known.filter { $0.families.contains { $0.holds(identifier) } }.map(\.team))
    }

    private static func hasAnOwnApp(_ agent: Agent, among installed: [InstalledApp]?) -> Bool {
        (installed ?? []).contains { app in
            app.teamIdentifier == agent.team && app.bundleIdentifier.map { identifier in
                agent.families.contains { !$0.isSharedWithTheMakersHomeApps && $0.holds(identifier.lowercased()) }
            } == true
        }
    }
}
