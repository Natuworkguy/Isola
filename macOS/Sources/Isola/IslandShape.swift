import SwiftUI

/// The island's outline, in one path so every part of it can move at once: rounded all round where it floats, flaring
/// into the top edge of the screen where it hangs from it, and sagging in the middle as it melts away.
struct IslandShape: Shape {
    /// The top corners, where it floats. Zero where it hangs from the top edge.
    var top: CGFloat
    var bottom: CGFloat
    /// How far it flares out where it meets the top edge.
    var shoulder: CGFloat
    /// How far the middle of its bottom edge hangs down.
    var sag: CGFloat = 0

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(.init(top, bottom), .init(shoulder, sag)) }
        set {
            top = newValue.first.first
            bottom = newValue.first.second
            shoulder = newValue.second.first
            sag = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard rect.width > 0, rect.height > 0 else { return path }
        let half = rect.width / 2
        let flare = top > 0.5 ? 0 : min(max(shoulder, 0), rect.height / 2)
        let topRadius = min(max(top, 0), rect.height / 2, half)
        let bottomRadius = min(max(bottom, 0), topRadius > 0 ? rect.height / 2 : rect.height - flare, half)
        // How much of each side a corner may use, so two corners on one side never run into each other.
        let topRoom = min(rect.height / 2, half)
        let bottomRoom = topRadius > 0 ? min(rect.height / 2, half) : min(rect.height - flare, half)

        if topRadius > 0 {
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            corner(&path, CGPoint(x: rect.maxX, y: rect.minY), from: CGVector(dx: -1, dy: 0), to: CGVector(dx: 0, dy: 1),
                   radius: topRadius, room: topRoom)
        } else {
            path.move(to: CGPoint(x: rect.minX - flare, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX + flare, y: rect.minY))
            path.addCurve(to: CGPoint(x: rect.maxX, y: rect.minY + flare),
                          control1: CGPoint(x: rect.maxX + flare * 0.4477, y: rect.minY),
                          control2: CGPoint(x: rect.maxX, y: rect.minY + flare * 0.4477))
        }
        corner(&path, CGPoint(x: rect.maxX, y: rect.maxY), from: CGVector(dx: 0, dy: -1), to: CGVector(dx: -1, dy: 0),
               radius: bottomRadius, room: bottomRoom)
        let edge = Self.extent(bottomRadius, bottomRoom)
        if abs(sag) > 0.05 {
            let right = rect.maxX - edge, left = rect.minX + edge
            let reach = (right - left) / 2 * 0.45
            path.addCurve(to: CGPoint(x: rect.midX, y: rect.maxY + sag),
                          control1: CGPoint(x: right - reach, y: rect.maxY),
                          control2: CGPoint(x: rect.midX + reach, y: rect.maxY + sag))
            path.addCurve(to: CGPoint(x: left, y: rect.maxY),
                          control1: CGPoint(x: rect.midX - reach, y: rect.maxY + sag),
                          control2: CGPoint(x: left + reach, y: rect.maxY))
        }
        corner(&path, CGPoint(x: rect.minX, y: rect.maxY), from: CGVector(dx: 1, dy: 0), to: CGVector(dx: 0, dy: -1),
               radius: bottomRadius, room: bottomRoom)
        if topRadius > 0 {
            corner(&path, CGPoint(x: rect.minX, y: rect.minY), from: CGVector(dx: 0, dy: 1), to: CGVector(dx: 1, dy: 0),
                   radius: topRadius, room: topRoom)
        } else {
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + flare))
            path.addCurve(to: CGPoint(x: rect.minX - flare, y: rect.minY),
                          control1: CGPoint(x: rect.minX, y: rect.minY + flare * 0.4477),
                          control2: CGPoint(x: rect.minX - flare * 0.4477, y: rect.minY))
        }
        path.closeSubpath()
        return path
    }

    /// A continuous corner starts turning before a plain arc would, as far out as there is room for.
    private static func extent(_ radius: CGFloat, _ room: CGFloat) -> CGFloat {
        max(min(radius * 1.35, room), min(radius, room))
    }

    private func corner(_ path: inout Path, _ point: CGPoint, from: CGVector, to: CGVector, radius: CGFloat, room: CGFloat) {
        let extent = Self.extent(radius, room)
        // The handles that put the middle of the curve where an arc of this radius has it.
        let handle = max((radius * 2.343 - extent) / 3, 0)
        path.addLine(to: CGPoint(x: point.x + from.dx * extent, y: point.y + from.dy * extent))
        path.addCurve(to: CGPoint(x: point.x + to.dx * extent, y: point.y + to.dy * extent),
                      control1: CGPoint(x: point.x + from.dx * handle, y: point.y + from.dy * handle),
                      control2: CGPoint(x: point.x + to.dx * handle, y: point.y + to.dy * handle))
    }
}

/// Everything around the island, so its shadow can be clipped to the outside.
struct OutsideShape<Inner: Shape>: Shape {
    var inner: Inner

    var animatableData: Inner.AnimatableData {
        get { inner.animatableData }
        set { inner.animatableData = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path(rect.insetBy(dx: -AppState.maxShadowReach, dy: -AppState.maxShadowReach))
        path.addPath(inner.path(in: rect))
        return path
    }
}
