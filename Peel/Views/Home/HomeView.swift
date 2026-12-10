import PeelCore
import SwiftUI

struct HomeView: View {
    @Environment(HomeModel.self) private var home
    @Environment(HelperModel.self) private var helper
    @Environment(\.titleBarHeight) private var barHeight
    @State private var isRescanning = false

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                // Built once the window's title bar is known, so no frame shows the halves off its middle, even when
                // the bar comes with a change their motion would animate them through.
                if let barHeight {
                    HomeHalves(page: proxy.size, barHeight: barHeight) {
                        HomeContent()
                        HomePermissionsContent()
                    }
                    .motion(.step, .movement, value: home.states)
                    .motion(.step, .movement, value: helper.changing)
                }
            }
        }
        .navigationTitle(Text(Tool.home.title))
        // The greeting serves as the page's title, so the smaller title in the toolbar is removed. The
        // navigation title stays set, so the window keeps its name in Mission Control and the Window menu.
        .toolbar(removing: .title)
        // Every tool has a button in the toolbar, and the window would change height between pages if its
        // toolbar came and went. Here the button checks the permissions and the free disk space again.
        .toolbar {
            ToolbarItem {
                RescanButton(isRunning: $isRescanning) {
                    await home.refresh()
                }
            }
        }
        .task { await home.readFreeSpace() }
    }
}

/// Draws the greeting again at each of its changes, and as it appears, so it is never the one of an hour gone by. A
/// jump of the time it knows nothing of builds it again from that moment (`TimeChanges`).
private struct GreetingChanges: TimelineSchedule {
    func entries(from startDate: Date, mode: TimelineScheduleMode) -> some Sequence<Date> {
        Greeting.changes(from: startDate)
    }
}

private struct GreetingTitle: View {
    let date: Date

    var body: some View {
        if let years = Greeting.yearsOld(on: date) {
            BirthdayGreeting(years: years)
        } else {
            Text(Greeting.at(date).title)
                .greeting()
                .foregroundStyle(Album.ink)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

struct BirthdayGreeting: View {
    let years: Int
    @State private var isNoteOpen = false
    @State private var isPointing = false

    var body: some View {
        Button { isNoteOpen.toggle() } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Greeting.birthday.title)
                    .greeting()
                    .foregroundStyle(isPointing ? Album.orangeInk : Album.ink)
                Image(systemName: "birthday.cake.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Album.orangeOnCream)
                    .frame(width: 38, height: 38)
                    .sticker(radius: 19, fill: Album.cream, edge: 3)
                    .rotationEffect(.degrees(8))
                    .besideWords(in: Text.greetingFont)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .motion(.touch, value: isPointing)
        .onHover { isPointing = $0 }
        .accessibilityAddTraits(.isHeader)
        .popover(isPresented: $isNoteOpen, arrowEdge: .bottom) {
            BirthdayNote(years: years)
        }
    }
}

struct BirthdayNote: View {
    let years: Int

    var body: some View {
        NoteCard(
            heading: Text(verbatim: String(inflecting: "Peel is ^[\(years) year](inflect: true) old")),
            detail: Text("On October 8, 2026, I put Peel on GitHub for everyone. Thank you for trusting it with your Mac.\n**-Dragoș**"),
            symbol: "birthday.cake.fill",
            isAlbum: true
        )
    }
}

extension Text {
    static let greetingFont = Font.system(size: 26, weight: .bold, design: .rounded)
}

private extension Text {
    func greeting() -> some View {
        font(Self.greetingFont)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

struct HomeContent: View {
    @Environment(HomeModel.self) private var home
    @Environment(LifetimeStats.self) private var stats
    @State private var isPointingAtDevice = false
    /// The moment the greeting is for, when it is not now: `HomeSnapshot` draws Peel's birthday with it.
    private let date: Date?

    init(date: Date? = nil) {
        self.date = date
    }

    var body: some View {
        BusyShown(isBusy: home.device == nil) { isWaiting in
            if let device = home.device, !isWaiting {
                VStack(spacing: 0) {
                    Group {
                        if let date {
                            GreetingTitle(date: date)
                        } else {
                            TimelineView(GreetingChanges()) { context in
                                GreetingTitle(date: context.date)
                            }
                            .id(TimeChanges.shared.revision)
                        }
                    }
                    deviceCard(device).padding(.top, 38)
                    specs(device).padding(.top, 22)
                    StorageStrip(storage: device.storage, isAlbum: true).padding(.top, 44)
                    if stats.hasCleaned {
                        totals.padding(.top, 40)
                    }
                }
            } else {
                ProgressView().controlSize(.small).opacity(isWaiting ? 1 : 0)
            }
        }
        .padding(EdgeInsets(HomeArrangement.summaryMargins))
    }

    private func deviceCard(_ device: DeviceInfo) -> some View {
        Button { home.openAboutThisMac() } label: {
            VStack(spacing: 10) {
                if let image = device.image {
                    DieCut(image: image)
                        .frame(width: 104, height: 104)
                        .rotationEffect(.degrees(4))
                        .accessibilityHidden(true)
                }
                Text(verbatim: device.model)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(isPointingAtDevice ? Album.orangeInk : Album.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .motion(.touch, value: isPointingAtDevice)
        .onHover { isPointingAtDevice = $0 }
        .help(Text("Show About in System Settings"))
        .accessibilityHint(Text("Show About in System Settings"))
    }

    /// What Peel has moved to the Trash, from the same counters the menu bar panel reads. The biggest single
    /// removal is shown only in the menu bar panel, since a fourth sticker doesn't fit the column.
    private var totals: some View {
        HStack(spacing: 10) {
            DeviceSticker(
                value: stats.bytesFreed.text,
                amount: Double(stats.bytesFreed.known),
                label: "Moved to the Trash",
                fill: Album.orange,
                ink: Album.onOrange,
                labelOpacity: 1,
                width: 86,
                radius: 16,
                angle: -3
            )
            DeviceSticker(
                value: stats.appsRemoved.shortCount,
                amount: Double(stats.appsRemoved),
                label: stats.appsLabel,
                fill: Album.charcoal, ink: .white, width: 60, radius: 30, angle: 3
            )
            DeviceSticker(
                value: stats.itemsRemoved.shortCount,
                amount: Double(stats.itemsRemoved),
                label: stats.itemsLabel,
                fill: Album.cream, ink: Album.charcoal, width: 60, radius: 10, angle: -2
            )
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private func specs(_ device: DeviceInfo) -> some View {
        HStack(spacing: 12) {
            DeviceSticker(
                value: device.chipName,
                label: "Chip",
                fill: Album.charcoal,
                ink: .white,
                width: 62,
                radius: 12,
                angle: -4
            )
            DeviceSticker(
                value: device.memory.formatted(.byteCount(style: .memory)),
                label: "Memory",
                fill: Album.cream,
                ink: Album.charcoal,
                width: 66,
                radius: 33,
                angle: 3
            )
            DeviceSticker(
                value: device.systemVersion,
                label: "macOS",
                fill: Album.quietFill,
                ink: Album.ink,
                width: 76,
                radius: 31,
                angle: -1.5
            )
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
