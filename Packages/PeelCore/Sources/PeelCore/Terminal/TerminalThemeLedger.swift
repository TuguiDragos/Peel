public struct TerminalThemeLedger {
    public enum Outcome: Sendable, Equatable {
        case changed
        case unchanged
        case terminalIsOpen
        case managed
        case refused
        /// Terminal's profiles cannot be read, so nothing is written over them.
        case unreadable
    }

    public private(set) var before: [TerminalProfileRole: String]?
    public private(set) var chosen: String?
    public private(set) var written: [String: String]

    public init(stored: [String: Any] = [:]) {
        before = (stored["before"] as? [String: String]).map { names in
            Dictionary(
                uniqueKeysWithValues: names.compactMap { role, name in
                    TerminalProfileRole(rawValue: role).map { ($0, name) }
                }
            )
        }
        chosen = stored["chosen"] as? String
        written = stored["written"] as? [String: String] ?? [:]
    }

    public var stored: [String: Any] {
        var stored: [String: Any] = ["written": written]
        if let before {
            stored["before"] = Dictionary(uniqueKeysWithValues: before.map { ($0.key.rawValue, $0.value) })
        }
        if let chosen {
            stored["chosen"] = chosen
        }
        return stored
    }

    public enum PuttingBack: Sendable, Equatable {
        case givesBackAProfile
        case onlyTakesThemesOut
    }

    /// What Put Back would do now, or nil when it would change nothing. Profiles that can't be read may hold anything.
    public func puttingBack(in terminal: some TerminalSettingsStoring) -> PuttingBack? {
        guard before != nil else { return nil }
        guard let profiles = terminal.profiles() else { return .givesBackAProfile }
        let given = rolesToPutBack(among: profiles, in: terminal)
        if given.contains(where: { terminal.profileName(for: $0.key) != $0.value }) { return .givesBackAProfile }
        return themesToTakeOut(among: profiles, leaving: given, in: terminal).isEmpty ? nil : .onlyTakesThemesOut
    }

    public func theme(in terminal: some TerminalSettingsStoring) -> TerminalTheme? {
        let name = terminal.profileName(for: .newWindows)
        return TerminalThemeCatalog.all.first { $0.profileName == name }
    }

    public func options(in terminal: some TerminalSettingsStoring) -> Set<TerminalOption>? {
        guard let theme = theme(in: terminal), let profile = terminal.profiles()?[theme.profileName] else { return nil }
        return Set(TerminalOption.allCases.filter { $0.isOn(in: profile) })
    }

    public mutating func set(
        _ option: TerminalOption,
        to isOn: Bool,
        in terminal: some TerminalSettingsStoring
    ) -> Outcome {
        guard !terminal.isTerminalOpen else { return .terminalIsOpen }
        guard !terminal.isManaged else { return .managed }
        guard let name = theme(in: terminal)?.profileName else { return .unchanged }
        guard var profiles = terminal.profiles() else { return .unreadable }
        guard var profile = profiles[name], option.isOn(in: profile) != isOn else { return .unchanged }
        let isStillPeels = written[name] != nil && TerminalProfile.fingerprint(of: profile) == written[name]
        option.set(isOn, in: &profile)
        profiles[name] = profile
        guard terminal.setProfiles(profiles) else { return .refused }
        if isStillPeels {
            written[name] = TerminalProfile.fingerprint(of: profile)
        }
        return .changed
    }

    public mutating func use(_ theme: TerminalTheme, in terminal: some TerminalSettingsStoring) throws -> Outcome {
        guard !terminal.isTerminalOpen else { return .terminalIsOpen }
        guard !terminal.isManaged else { return .managed }
        let name = theme.profileName
        let settings = try TerminalProfile.settings(for: theme, options: options(in: terminal) ?? [])
        guard let fingerprint = TerminalProfile.fingerprint(of: settings) else { return .refused }
        guard var profiles = terminal.profiles() else { return .unreadable }
        let isStillPeels =
            written[name] != nil && profiles[name].flatMap(TerminalProfile.fingerprint(of:)) == written[name]
        let rewritesProfile = profiles[name] == nil || (isStillPeels && written[name] != fingerprint)
        let isInUse = TerminalProfileRole.allCases.allSatisfy { terminal.profileName(for: $0) == name }
        guard rewritesProfile || !isInUse else { return .unchanged }
        if rewritesProfile {
            profiles[name] = settings
            guard terminal.setProfiles(profiles) else { return .refused }
            written[name] = fingerprint
        }
        if before == nil {
            before = Dictionary(uniqueKeysWithValues: TerminalProfileRole.allCases.compactMap { role in
                terminal.profileName(for: role).map { (role, $0) }
            })
        }
        chosen = name
        for role in TerminalProfileRole.allCases {
            guard terminal.setProfileName(name, for: role) else { return .refused }
        }
        return .changed
    }

    public mutating func putBack(in terminal: some TerminalSettingsStoring) -> Outcome {
        guard before != nil else { return .unchanged }
        guard !terminal.isTerminalOpen else { return .terminalIsOpen }
        guard !terminal.isManaged else { return .managed }
        guard var profiles = terminal.profiles() else { return .unreadable }
        let given = rolesToPutBack(among: profiles, in: terminal)
        let themes = themesToTakeOut(among: profiles, leaving: given, in: terminal)
        for role in TerminalProfileRole.allCases {
            guard let profile = given[role] else { continue }
            guard terminal.setProfileName(profile, for: role) else { return .refused }
        }
        if !themes.isEmpty {
            themes.forEach { profiles[$0] = nil }
            guard terminal.setProfiles(profiles) else { return .refused }
        }
        self.before = nil
        chosen = nil
        written = [:]
        return .changed
    }

    /// The profile each role gets back. A role on another profile was changed by the person and stays, unless the theme
    /// is gone: Terminal itself moves a role off a profile deleted there, which is no choice of a profile.
    private func rolesToPutBack(
        among profiles: [String: [String: Any]], in terminal: some TerminalSettingsStoring
    ) -> [TerminalProfileRole: String?] {
        let isGone = chosen.map { profiles[$0] == nil } ?? false
        // Terminal adds its own profiles, and names one for a role that names none, only as it first opens. After
        // that, a role with no name, or with the name of a deleted profile, opens with any of them.
        let (hasSetItselfUp, initial) = (terminal.hasSetItselfUp, terminal.initialProfileName)
        return TerminalProfileRole.allCases.reduce(into: [:]) { given, role in
            guard isGone || terminal.profileName(for: role) == chosen else { return }
            let earlier = before?[role]
            let stillThere = [earlier, initial].compactMap(\.self).first { profiles[$0] != nil }
            given.updateValue(hasSetItselfUp ? stillThere : earlier, forKey: role)
        }
    }

    /// The themes of Peel still as Peel wrote them that no role is on once the roles have what they get back.
    private func themesToTakeOut(
        among profiles: [String: [String: Any]], leaving given: [TerminalProfileRole: String?],
        in terminal: some TerminalSettingsStoring
    ) -> [String] {
        let inUse = Set(TerminalProfileRole.allCases.compactMap { given[$0] ?? terminal.profileName(for: $0) })
        return written.filter { name, fingerprint in
            !inUse.contains(name) && profiles[name].flatMap(TerminalProfile.fingerprint(of:)) == fingerprint
        }.map(\.key)
    }
}
