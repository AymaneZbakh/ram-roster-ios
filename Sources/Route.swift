import SwiftUI

/// The way from one city to the other. The plane takes off when the page opens and settles at the top of the curve.
/// During the flight it is where the real one should be by the clock.
struct RouteArc: View {
    /// From 0 to 1 during the flight, nothing before and after.
    var progress: Double?
    var small = false
    /// White on the red card. On a white or black page the app's red, without the shadow.
    var color = Color.white
    @State private var place = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var target: Double { progress ?? 0.5 }
    private var moves: Bool { !reduced && Motion.allowed }

    var body: some View {
        let dot: CGFloat = small ? 7 : 12, plane: CGFloat = small ? 19 : 28, width: CGFloat = small ? 2.4 : 2.5
        GeometryReader { geo in
            let curve = Curve(size: geo.size, dot: dot, plane: plane)
            // The line stops short of the plane on both sides.
            let room = Double(plane / max(1, geo.size.width)), ahead = min(1, place + room * 0.62), behind = max(0, place - room * 0.5)
            let trail = LinearGradient(colors: [color.opacity(0.25), color], startPoint: .leading, endPoint: UnitPoint(x: max(0.05, place), y: 0.5))
            ZStack {
                FlowingDots(path: curve.path, from: ahead, color: color == .white ? .rose : color, width: width, moves: moves)
                // What is already flown, brighter near the plane.
                curve.path.trim(from: 0, to: behind)
                    .stroke(trail, style: StrokeStyle(lineWidth: width, lineCap: .round))
                Circle().fill(color).frame(width: dot, height: dot).position(curve.point(0))
                Circle().fill(color).frame(width: dot, height: dot).position(curve.point(1))
                Plane(size: plane, color: color, shadow: color == .white, sway: small ? 0.8 : 1.4, moves: moves).modifier(OnCurve(place: place, curve: curve))
            }
        }
        .onAppear { move(.timingCurve(0.35, 0, 0.15, 1, duration: 2.2).delay(0.3)) }
        .onChange(of: target) { move(.easeInOut(duration: 1.5)) }
        .accessibilityHidden(true)
    }

    private func move(_ animation: Animation) {
        if !moves { place = target } else { withAnimation(animation) { place = target } }
    }

    typealias Curve = RouteCurve

    private struct OnCurve: ViewModifier, Animatable {
        var place: Double
        let curve: Curve
        var animatableData: Double {
            get { place }
            set { place = newValue }
        }

        func body(content: Content) -> some View { content.rotationEffect(curve.angle(place)).position(curve.point(place)) }
    }
}

/// Gives way a little under the finger.
struct Pressed: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.975 : 1).animation(.spring(duration: 0.3, bounce: 0.3), value: configuration.isPressed)
    }
}
