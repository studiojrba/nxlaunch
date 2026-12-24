import AppKit

/// A layout constraint whose constant is a 1080p base value re-applied through `UIScale`.
@MainActor
struct ScaledConstraint {
    let constraint: NSLayoutConstraint
    let base: CGFloat

    init(_ constraint: NSLayoutConstraint, _ base: CGFloat) {
        self.constraint = constraint
        self.base = base
    }

    func apply(scale: CGFloat) {
        constraint.constant = round(base * scale)
    }
}
