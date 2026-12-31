import AppKit
import SwiftUI

/// How everything in the island moves, in one place. Springs, so a move that is interrupted carries its speed into the
/// next one instead of starting over. With Reduce Motion on, nothing travels or bounces: things fade.
enum Motion {
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private static func spring(_ duration: Double, _ bounce: Double) -> Animation {
        reduced ? .easeOut(duration: 0.2) : .spring(duration: duration, bounce: bounce)
    }

    /// Growing: into the open island, a banner or a card. A little past its size, then back.
    static var open: Animation { spring(0.5, 0.24) }
    /// Shrinking: quicker, and it hardly bounces.
    static var close: Animation { spring(0.42, 0.1) }
    /// The closed island making room for something, or giving it up.
    static var settle: Animation { spring(0.45, 0.2) }
    /// The pointer arriving, and buttons under it.
    static var touch: Animation { spring(0.28, 0.35) }
    /// What is inside, arriving once the shape is on its way, and leaving ahead of it.
    static var arrive: Animation { reduced ? .easeOut(duration: 0.2) : .smooth(duration: 0.32).delay(0.07) }
    static var leave: Animation { .easeOut(duration: reduced ? 0.15 : 0.16) }
}

/// Out of focus, a little small and see-through: how content is before it arrives and after it leaves.
private struct Unfocused: ViewModifier {
    let on: Bool
    let scale: CGFloat
    let anchor: UnitPoint

    func body(content: Content) -> some View {
        content
            .scaleEffect(on ? scale : 1, anchor: anchor)
            .blur(radius: on ? 9 : 0)
            .opacity(on ? 0 : 1)
    }
}

extension AnyTransition {
    /// Content of the island coming into focus as the shape makes room for it, and going out of focus ahead of it.
    static func focus(scale: CGFloat = 0.92, anchor: UnitPoint = .top) -> AnyTransition {
        guard !Motion.reduced else { return .opacity }
        let blurred = AnyTransition.modifier(active: Unfocused(on: true, scale: scale, anchor: anchor),
                                             identity: Unfocused(on: false, scale: scale, anchor: anchor))
        return .asymmetric(insertion: blurred.animation(Motion.arrive), removal: blurred.animation(Motion.leave))
    }

    static var blurFade: AnyTransition { focus(scale: 0.98, anchor: .center) }
}

/// Every button in the island: it gives under the pointer and springs back.
struct PressStyle: ButtonStyle {
    var scale: CGFloat = 0.9

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !Motion.reduced ? scale : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(Motion.touch, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressStyle {
    static var press: PressStyle { PressStyle() }
    /// For something big, which gives less.
    static var pressCard: PressStyle { PressStyle(scale: 0.97) }
}

extension Color {
    private static var contrast: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }
    /// Words beside the main ones, on the island.
    static var islandSecondary: Color { .white.opacity(contrast ? 0.85 : 0.6) }
    /// Cards and quiet buttons on the island, and the same under the pointer.
    static var islandFill: Color { .white.opacity(contrast ? 0.2 : 0.1) }
    static var islandFillHover: Color { .white.opacity(contrast ? 0.3 : 0.16) }
}
