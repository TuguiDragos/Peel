import PeelCore
import SwiftUI

/// What the last vulnerability scan found in one formula, on its package's page: a section per severity, worst
/// first, each vulnerability with its summary whole, its identifiers, and what fixes it.
struct HomebrewVulnerabilitySections: View {
    let advisory: HomebrewAdvisory
    let package: HomebrewPackage
    /// What upgrades the formula in Terminal, shown under the report when the page offers no upgrade of its own.
    var upgradeCommand: String?

    static let howHomebrewChecked: LocalizedStringResource = "Homebrew checked this formula against OSV.dev, an open list of known vulnerabilities, leaving out those its own patches fix. “Fixed by its developers, version unknown” means OSV.dev names a fix but no version that carries it."

    static let checkedTheCurrentFormula: LocalizedStringResource = "Homebrew checked the current version of this formula, not the one installed on this Mac, since it cannot tell what that one was built from. Upgrade it and scan again for an answer about yours."

    static func found(in version: String, offering latest: String) -> LocalizedStringResource {
        "The scan of Homebrew found these in version \(version), installed on this Mac. Homebrew offers \(latest): once it is installed, scan again to see which of these it fixes."
    }

    static func found(in version: String) -> LocalizedStringResource {
        "The scan of Homebrew found these in version \(version), installed on this Mac. They leave this list once the formula is upgraded to a version with the fix and the scan runs again."
    }

    var body: some View {
        Section {
            Group {
                if advisory.checkedTheCurrentFormula {
                    Text(Self.checkedTheCurrentFormula)
                } else if package.waitsForAnUpgrade, let latest = package.latestVersion {
                    Text(Self.found(in: advisory.version, offering: latest))
                } else {
                    Text(Self.found(in: advisory.version))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if let upgradeCommand {
                CopyableLines(caption: nil, lines: [upgradeCommand])
            }
        } header: {
            heading("Known Vulnerabilities", Self.howHomebrewChecked)
        }
        let bySeverity = Dictionary(grouping: advisory.vulnerabilities, by: \.severity)
        ForEach(bySeverity.keys.sorted(by: >), id: \.self) { severity in
            let vulnerabilities = bySeverity[severity] ?? []
            Section {
                ForEach(vulnerabilities) { vulnerability in
                    HomebrewVulnerabilityRow(vulnerability: vulnerability)
                }
            } header: {
                SectionHeaderLine {
                    Label {
                        Text(severity.title)
                    } icon: {
                        Image(systemName: severity.symbol)
                            .foregroundStyle(severity.color)
                    }
                    .labelStyle(.inline)
                } count: {
                    Text("^[\(vulnerabilities.count) vulnerability](inflect: true)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } actions: {}
            }
        }
    }
}

private struct HomebrewVulnerabilityRow: View {
    let vulnerability: HomebrewVulnerability

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: vulnerability.summary.isEmpty ? vulnerability.id : vulnerability.summary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            FlowLayout(spacing: 10) {
                ForEach([vulnerability.id] + vulnerability.aliases, id: \.self) { identifier in
                    Link(destination: Links.vulnerability(identifier)) {
                        Text(verbatim: identifier)
                            .font(.caption.monospaced())
                            .minimumTarget()
                    }
                    .buttonStyle(keptAtRest: .link)
                    .help(Text(verbatim: Links.vulnerability(identifier).absoluteString))
                }
                vulnerability.fix.words
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }
}

extension HomebrewVulnerability.Severity {
    var title: LocalizedStringResource {
        switch self {
        case .critical: "Critical"
        case .high: "High"
        case .medium: "Medium"
        case .low: "Low"
        case .unknown: "Unrated"
        }
    }

    /// A shape of its own for each severity, so the mark is read without its color too.
    var symbol: String {
        switch self {
        case .critical: "exclamationmark.octagon.fill"
        case .high: "exclamationmark.triangle.fill"
        case .medium: "exclamationmark.circle.fill"
        case .low: "exclamationmark.circle"
        case .unknown: "questionmark.circle"
        }
    }

    var color: Color {
        switch self {
        case .critical: .red
        case .high: .orange
        case .medium: .yellow
        case .low, .unknown: .secondary
        }
    }
}

private extension HomebrewVulnerability.Fix {
    var words: Text {
        switch self {
        case .versions(let versions): Text("Fixed in \(versions.formatted(.list(type: .and)))")
        case .commits: Text("Fixed by its developers, version unknown")
        case .notListed: Text("No fix known yet")
        }
    }
}
