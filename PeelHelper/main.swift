import Foundation
import PeelPrivileged

// Reading a signature checks its certificates, which Security warns about on the main thread, so the helper reads its
// own on another thread first, and the two reads below take what it found.
let signatureRead = DispatchSemaphore(value: 0)
Thread.detachNewThread { [signatureRead] in
    _ = (CodeSigning.currentTeam, CodeSigning.currentBuild)
    signatureRead.signal()
}
signatureRead.wait()

// Clients must be signed by the helper's own team and be no older a build than the helper, so an older copy of Peel is
// never served. A helper with no team or signed build does not run, nor one whose file was replaced since it started.
guard let teamIdentifier = CodeSigning.currentTeam, let build = CodeSigning.currentBuild else {
    exit(EXIT_FAILURE)
}

let requirement = CodeSigning.requirement(
    identifier: HelperIdentity.appIdentifier,
    teamIdentifier: teamIdentifier,
    minimumBuild: build
)
let listener = NSXPCListener(machServiceName: HelperIdentity.machServiceName)
listener.setConnectionCodeSigningRequirement(requirement)
let lifetime = HelperLifetime()
let delegate = HelperListenerDelegate(lifetime: lifetime, codeSigningRequirement: requirement)
listener.delegate = delegate
HelperStart.run(build: build)
listener.resume()
lifetime.start()
dispatchMain()
