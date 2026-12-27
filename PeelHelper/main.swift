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

// Neither is known once the helper's file was replaced after it started, so such a helper does not run.
guard let helper = HelperListener(
    team: CodeSigning.currentTeam, build: CodeSigning.currentBuild,
    on: NSXPCListener(machServiceName: HelperIdentity.machServiceName)
) else {
    exit(EXIT_FAILURE)
}
helper.start()
dispatchMain()
