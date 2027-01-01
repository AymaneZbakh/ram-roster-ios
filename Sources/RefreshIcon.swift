import SwiftUI

/// Ma Paie's refresh icon, with its own drawing and timings. The arrow turns while the app looks. Then it slows down and ends
/// its turn, while a green check draws itself in its place, or a red cross if the roster could not be refreshed. Two seconds later the arrow comes back.
struct RefreshIcon: View {
    let busy: Bool
    let mark: Mark?
    enum Mark { case check, cross }
    private var done: Bool { mark != nil }
    @State private var turn = Turn()
    @State private var settling: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            TimelineView(.animation(paused: turn.began == nil || still)) { time in
                Arrow().stroke(Color.primary, style: line(1.7)).rotationEffect(.degrees(still ? 0 : turn.angle(at: time.date)))
            }
            .opacity(done ? 0 : still && busy ? 0.4 : 1).animation(done ? .easeInOut(duration: 0.32) : .easeOut(duration: 0.3).delay(0.04), value: done)
            .scaleEffect(done ? 0.45 : 1).animation(done ? .easeIn(duration: 0.34) : .spring(duration: 0.5, bounce: 0.25).delay(0.04), value: done)
            // Out of sight, the arrow steps back a quarter turn, so it comes back moving forward.
            .rotationEffect(.degrees(done && !still ? -90 : 0)).animation(done ? .linear(duration: 0.01).delay(0.34) : .easeOut(duration: 0.5).delay(0.04), value: done)

            drawn(Check(), Color.leaf, mark == .check)
            drawn(Cross(), Color.brandText, mark == .cross)
        }
        .onChange(of: busy, initial: true) { _, busy in
            settling?.cancel()
            if busy { turn = Turn(began: .now) } else if turn.began != nil {
                turn.ended = .now
                settling = Task {
                    try? await Task.sleep(for: .seconds(turn.rest + 0.05))
                    if !Task.isCancelled { turn = Turn() }
                }
            }
        }
    }

    private func drawn(_ shape: some Shape, _ color: Color, _ on: Bool) -> some View {
        shape.trim(from: 0, to: on ? 1 : 0).stroke(color, style: line(2.1))
            .animation(on ? .timingCurve(0.3, 0.7, 0.2, 1, duration: 0.42).delay(0.06) : .easeIn(duration: 0.3), value: on)
            .opacity(on ? 1 : 0).animation(on ? .easeOut(duration: 0.2).delay(0.06) : .easeInOut(duration: 0.26), value: on)
            .scaleEffect(on ? 1 : 0.6).animation(on ? .spring(duration: 0.5, bounce: 0.25).delay(0.06) : .easeIn(duration: 0.3), value: on)
    }

    private func line(_ width: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }

    /// Where the arrow is: one turn a second, then the rest of the turn, starting at that speed and slowing down.
    struct Turn: Equatable {
        var began: Date?
        var ended: Date?
        private static let slowing = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.33, y: 0.5), endControlPoint: UnitPoint(x: 0.6, y: 1))

        private var last: (from: Double, to: Double) {
            guard let began, let ended else { return (0, 0) }
            let from = (360 * ended.timeIntervalSince(began)).truncatingRemainder(dividingBy: 360)
            return (from, from < 315 ? 360 : 720)
        }

        /// Seconds from the end of the look to the end of the turn.
        var rest: Double { (last.to - last.from) * 0.0042 }

        func angle(at now: Date) -> Double {
            guard let began else { return 0 }
            guard let ended, now >= ended else { return 360 * max(0, now.timeIntervalSince(began)) }
            return last.from + (last.to - last.from) * Self.slowing.value(at: min(1, now.timeIntervalSince(ended) / max(rest, 0.001)))
        }
    }

    /// Both drawings are Ma Paie's, on 20 points.
    private struct Arrow: Shape {
        func path(in rect: CGRect) -> Path {
            Path { p in
                p.addArc(center: CGPoint(x: 10, y: 10), radius: 6, startAngle: .zero, endAngle: .degrees(314.3), clockwise: false)
                p.move(to: CGPoint(x: 16, y: 3))
                p.addLine(to: CGPoint(x: 16, y: 7))
                p.addLine(to: CGPoint(x: 12, y: 7))
            }
            .applying(CGAffineTransform(scaleX: rect.width / 20, y: rect.height / 20))
        }
    }

    private struct Cross: Shape {
        func path(in rect: CGRect) -> Path {
            Path {
                $0.addLines([CGPoint(x: 5.5, y: 5.5), CGPoint(x: 14.5, y: 14.5)])
                $0.addLines([CGPoint(x: 14.5, y: 5.5), CGPoint(x: 5.5, y: 14.5)])
            }
            .applying(CGAffineTransform(scaleX: rect.width / 20, y: rect.height / 20))
        }
    }

    private struct Check: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.addLines([CGPoint(x: 4.5, y: 10.5), CGPoint(x: 8.2, y: 14.2), CGPoint(x: 15.5, y: 6)]) }.applying(CGAffineTransform(scaleX: rect.width / 20, y: rect.height / 20))
        }
    }
}
