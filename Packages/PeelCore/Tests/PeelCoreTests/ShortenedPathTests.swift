@testable import PeelCore
import Testing

struct ShortenedPathTests {
    @Test func aLongPathLosesItsMiddleNamesFromTheEndAndKeepsItsFirstAndLast() {
        #expect(ShortenedPath.forms(of: "/Users/someone/elsewhere/disks/minikube") == [
            "/Users/someone/elsewhere/disks/minikube",
            "/Users/someone/elsewhere/…/minikube",
            "/Users/someone/…/minikube",
            "/Users/…/minikube",
        ])
    }

    @Test func aPathInTheHomeKeepsTheTilde() {
        #expect(ShortenedPath.forms(of: "~/Library/Caches") == ["~/Library/Caches", "~/…/Caches"])
    }

    @Test func aShortPathStaysWhole() {
        #expect(ShortenedPath.forms(of: "/Volumes/Data") == ["/Volumes/Data"])
        #expect(ShortenedPath.forms(of: "~/Caches") == ["~/Caches"])
        #expect(ShortenedPath.forms(of: "/") == ["/"])
    }

    @Test func theShorterFormsOfAPathWithASlashAtItsEndLeaveTheSlashOut() {
        #expect(ShortenedPath.forms(of: "/Volumes/Data/Caches/") == ["/Volumes/Data/Caches/", "/Volumes/…/Caches"])
    }
}
