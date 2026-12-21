import AppKit
import SwiftUI
import Testing

@MainActor
private final class Measured {
    var size: CGSize?
}

/// A view's own size where it is laid out, in a window, on the display's pixels. AppKit's fitting size is in whole
/// points, which on a Retina display reads up to a point more than SwiftUI gives the same view there.
@MainActor
enum OwnSize {
    static func of(_ view: some View) async throws -> CGSize {
        let measured = Measured()
        let alone = view.fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { measured.size = $0 }
            .frame(width: 2_000, height: 400, alignment: .topLeading)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 2_000, height: 400), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(rootView: alone)
        try await until("the view is laid out", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            return measured.size != nil
        }
        return measured.size ?? .zero
    }
}
