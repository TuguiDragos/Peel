import AppKit

extension NSWindow {
    /// Every view of a kind it shows, or that `view` holds, once laid out.
    func views<Kind: NSView>(_ kind: Kind.Type, in view: NSView? = nil) -> [Kind] {
        layoutIfNeeded()
        func inside(_ view: NSView) -> [Kind] {
            view.subviews.flatMap { [$0 as? Kind].compactMap(\.self) + inside($0) }
        }
        return (view ?? contentView).map(inside) ?? []
    }

    /// How much of `view` is drawn, from 0 to 1.
    func opacity(of view: NSView) -> Double {
        sequence(first: view) { $0.superview }.reduce(1) { opacity, view in
            opacity * (view.layer.map { Double($0.opacity) } ?? view.alphaValue)
        }
    }
}
