import Foundation
import PeelCore

/// The web addresses Peel opens. Each is written only here, so a change reaches every place that uses it.
enum Links {
    static let author = URL(string: "https://tuguidragos.com")!
    static let repository = URL(string: "https://github.com/TuguiDragos/Peel")!
    static let guide = URL(string: "https://github.com/TuguiDragos/Peel/blob/main/GUIDE.md")!
    /// A new discussion in the Reviews category, on that category's form.
    static let review = URL(string: "https://github.com/TuguiDragos/Peel/discussions/new?category=reviews")!
    static let sponsor = URL(string: "https://github.com/sponsors/TuguiDragos")!
    static let license = URL(string: "https://www.gnu.org/licenses/gpl-3.0.html")!
    static let argumentParser = URL(string: "https://github.com/apple/swift-argument-parser")!
    static let blobatar = URL(string: "https://github.com/Alain00/blobatar")!
    static let sparkle = URL(string: "https://github.com/sparkle-project/Sparkle")!
    static let appleIntelligenceGuide = URL(string: "https://support.apple.com/guide/mac-help/mchlb2e44f94/mac")!

    /// A vulnerability's page on OSV.dev, which shows every record its API returns, under any of its identifiers.
    static func vulnerability(_ identifier: String) -> URL {
        URL(string: "https://osv.dev/vulnerability/")!.appending(component: identifier)
    }

    /// The address of a new GitHub issue on the bug report form, with Peel's environment already filled in.
    ///
    /// Nothing is sent from here: the browser opens a form the user can edit or close. Peel fills in only its
    /// version, the macOS version, the processor type, and `read`, the states Home read in fixed words
    /// (`HomeModel.whatPeelRead`), each in the form's own field. It never adds a path, a name, or what is installed on
    /// the Mac, because Settings > Privacy promises that only Homebrew's vulnerability scan sends that.
    static func report(read: String) -> URL {
        var components = URLComponents(url: repository.appending(path: "issues/new"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "template", value: "bug_report.yml"),
            URLQueryItem(name: "version", value: AppVersion.display),
            URLQueryItem(name: "macos", value: systemVersion),
            URLQueryItem(name: "mac", value: HostArchitecture.isAppleSilicon ? "Apple silicon" : "Intel"),
            URLQueryItem(name: "peel-read", value: read),
        ]
        return components?.url ?? repository
    }

    /// The macOS version and build number, written the same way in every language so that all reports read
    /// alike. `operatingSystemVersionString` is not used because it is localized.
    private static var systemVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        var size = 0
        sysctlbyname("kern.osversion", nil, &size, nil, 0)
        var build = [UInt8](repeating: 0, count: size)
        sysctlbyname("kern.osversion", &build, &size, nil, 0)
        let number = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        let code = String(decoding: build.prefix { $0 != 0 }, as: UTF8.self)
        return code.isEmpty ? number : "\(number) (\(code))"
    }
}
