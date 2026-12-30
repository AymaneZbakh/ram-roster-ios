import SwiftUI

/// Gives its content the seconds that pass, for slow movements. It stands still with Reduce Motion, in Low Power Mode, and out of sight.
struct Alive<Content: View>: View {
    @ViewBuilder let content: (Double) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @State private var seen = true

    /// The tests stop the movement, because they wait for the screen to be still.
    static var allowed: Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "calm") { return false }
        #endif
        return !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduced || phase != .active || !seen || !Self.allowed)) { time in
            content(time.date.timeIntervalSinceReferenceDate)
        }
        .modifier(InSight(seen: $seen))
    }
}

private struct InSight: ViewModifier {
    @Binding var seen: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18, *) { content.onScrollVisibilityChange(threshold: 0.02) { seen = $0 } } else { content }
    }
}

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

    var body: some View {
        let dot: CGFloat = small ? 7 : 12, plane: CGFloat = small ? 19 : 28, width: CGFloat = small ? 2.4 : 2.5
        GeometryReader { geo in
            let curve = Curve(size: geo.size, dot: dot, plane: plane)
            // The line stops short of the plane on both sides.
            let room = Double(plane / max(1, geo.size.width)), ahead = min(1, place + room * 0.62), behind = max(0, place - room * 0.5)
            let trail = LinearGradient(colors: [color.opacity(0.25), color], startPoint: .leading, endPoint: UnitPoint(x: max(0.05, place), y: 0.5))
            Alive { seconds in
                let flow = -8.1 * seconds.truncatingRemainder(dividingBy: 1), sway = sin(seconds * 1.7) * (small ? 0.8 : 1.4)
                ZStack {
                    // The dots flow towards the destination, one step a second.
                    curve.path.trim(from: ahead, to: 1)
                        .stroke(color == .white ? Color.rose : color, style: StrokeStyle(lineWidth: width, lineCap: .round, dash: [0.1, 8], dashPhase: flow))
                    // What is already flown, brighter near the plane.
                    curve.path.trim(from: 0, to: behind)
                        .stroke(trail, style: StrokeStyle(lineWidth: width, lineCap: .round))
                    Circle().fill(color).frame(width: dot, height: dot).position(curve.point(0))
                    Circle().fill(color).frame(width: dot, height: dot).position(curve.point(1))
                    Image(systemName: "airplane").font(.system(size: plane)).foregroundStyle(color).shadow(color: color == .white ? Color(red: 0.25, green: 0, blue: 0.06).opacity(0.5) : .clear, radius: 3, y: 4).offset(y: sway).modifier(OnCurve(place: place, curve: curve))
                }
            }
        }
        .onAppear { move(.timingCurve(0.35, 0, 0.15, 1, duration: 2.2).delay(0.3)) }
        .onChange(of: target) { move(.easeInOut(duration: 1.5)) }
        .accessibilityHidden(true)
    }

    private func move(_ animation: Animation) {
        if reduced || !Alive<EmptyView>.allowed { place = target } else { withAnimation(animation) { place = target } }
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

/// The app's red with a soft light that drifts across it, and a shade on the other side. The words on it stay easy to read.
struct RedLight: View {
    var body: some View {
        Alive { seconds in
            let turn = seconds * 0.45, across = 0.5 * cos(turn), down = 0.12 + 0.2 * sin(turn * 0.7)
            GeometryReader { geo in
                ZStack {
                    Color.brand
                    RadialGradient(colors: [Color(red: 0.32, green: 0, blue: 0.09).opacity(0.6), .clear], center: UnitPoint(x: 0.5 - across, y: 1.05), startRadius: 0, endRadius: geo.size.width * 0.75)
                    RadialGradient(colors: [Color(red: 1, green: 0.42, blue: 0.48).opacity(0.34), .clear], center: UnitPoint(x: 0.5 + across, y: down), startRadius: 0, endRadius: geo.size.width * 0.6)
                }
            }
        }
    }
}

/// Gives way a little under the finger.
struct Pressed: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.975 : 1).animation(.spring(duration: 0.3, bounce: 0.3), value: configuration.isPressed)
    }
}
