import Foundation
@testable import PeelCore

extension SearchEnvironment {
    /// This environment on a Mac where macOS knows only `copies` of an app. A test with the identifier of an app that
    /// exists says which, since the Mac it runs on may have that app.
    func knowing(copies: [URL]) -> SearchEnvironment {
        var environment = self
        environment.knownCopies = { _ in copies }
        return environment
    }
}
