import SwiftUI

extension EnvironmentValues {
    @Entry var windowAlerts = WindowAlerts.outsideAnyWindow
}

/// The root of a window, which shows what its pages were told, one at a time.
private struct ShowsAlerts: ViewModifier {
    let alerts: WindowAlerts
    let window: WindowAlerts?

    func body(content: Content) -> some View {
        content
            .environment(\.windowAlerts, alerts)
            .alert(
                alerts.current?.title ?? Text(verbatim: ""),
                isPresented: Binding(get: { alerts.current != nil }, set: { if !$0 { alerts.dismissCurrent() } }),
                presenting: alerts.current
            ) { alert in
                if let step = alert.step {
                    Button(step.title, action: step.take)
                }
                if alert.isAQuestion {
                    Button("Cancel", role: .cancel) {}
                } else {
                    Button("OK") {}
                        .keyboardShortcut(.defaultAction)
                }
            } message: { $0.message }
            .onAppear { alerts.opens() }
            .onDisappear {
                if let window { alerts.closes(leavingTheRestTo: window) }
            }
    }
}

/// A popover stays open under an alert of its own, while one of its window closes it.
private struct ShowsAlertsOfItsOwn: ViewModifier {
    @Environment(\.windowAlerts) private var window
    @State private var alerts = WindowAlerts()

    func body(content: Content) -> some View {
        content.showsAlerts(alerts, leavingTheRestTo: window)
    }
}

extension View {
    /// `window` shows what comes once this view has gone, such as a Settings window that closed.
    func showsAlerts(_ alerts: WindowAlerts, leavingTheRestTo window: WindowAlerts? = nil) -> some View {
        modifier(ShowsAlerts(alerts: alerts, window: window))
    }

    func showsAlertsOfItsOwn() -> some View {
        modifier(ShowsAlertsOfItsOwn())
    }
}
