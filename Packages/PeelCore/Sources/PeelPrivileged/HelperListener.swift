public import Foundation

/// Takes Peel's connections for the helper, and serves each only while the code behind it meets `requirement`.
public final class HelperListener: NSObject, NSXPCListenerDelegate {
    let requirement: String
    private let listener: NSXPCListener
    private let build: String
    private let lifetime: HelperLifetime

    /// Serves Peel signed by the helper's own `team` and no older a build than the helper's own, so an older copy of
    /// Peel is never served. Nil without both, since such a helper could not tell whom to serve.
    public convenience init?(team: String?, build: String?, on listener: @autoclosure () -> NSXPCListener) {
        guard let team, let build else { return nil }
        self.init(
            build: build,
            requirement: CodeSigning.requirement(
                identifier: HelperIdentity.appIdentifier, teamIdentifier: team, minimumBuild: build
            ),
            lifetime: HelperLifetime(), on: listener()
        )
    }

    init(build: String, requirement: String, lifetime: HelperLifetime, on listener: NSXPCListener) {
        self.build = build
        self.requirement = requirement
        self.lifetime = lifetime
        self.listener = listener
        super.init()
        listener.setConnectionCodeSigningRequirement(requirement)
        listener.delegate = self
    }

    public func start() {
        start(
            in: HelperLedger.defaultFolder, earlierFolder: HelperLedger.earlierFolder,
            homeDirectory: UserAuthorization.homeDirectory(of:)
        )
    }

    func start(in folder: String, earlierFolder: String, homeDirectory: (uid_t) -> String?) {
        HelperStart.run(
            build: build, folder: folder, earlierFolder: earlierFolder, isADebugBuild: CodeSigning.isADebugBuild,
            homeDirectory: homeDirectory
        )
        listener.resume()
        lifetime.start()
    }

    /// Takes Peel's connection from any account: each request is served only for an administrator, or with an
    /// administrator's approval (`HelperRequest.caller`).
    public func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        lifetime.connectionOpened()

        // The listener checks the code only when it connects; with this, a message from any other code closes the
        // connection (`NSXPCConnection.h`), so a connection handed to another process is never served.
        connection.setCodeSigningRequirement(requirement)
        connection.exportedInterface = HelperOperations.exportedInterface()
        connection.exportedObject = HelperService(lifetime: lifetime)
        connection.invalidationHandler = { [lifetime] in
            lifetime.connectionClosed()
        }
        connection.resume()
        return true
    }
}
