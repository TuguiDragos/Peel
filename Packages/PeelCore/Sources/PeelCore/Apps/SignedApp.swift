/// An app by the identifier it declares and the team that signed it, since any bundle can declare any identifier.
struct SignedApp: Hashable, Sendable {
    let identifier: String
    let team: String

    init(_ identifier: String, team: String) {
        self.identifier = identifier
        self.team = team
    }

    static let battery = SignedApp("co.palokaj.battery", team: "CAWM399GFD")
    static let wireshark = SignedApp("org.wireshark.Wireshark", team: "7Z6EMTD2C6")
}

extension InstalledApp {
    var signed: SignedApp? {
        guard let bundleIdentifier, let teamIdentifier else { return nil }
        return SignedApp(bundleIdentifier, team: teamIdentifier)
    }
}
