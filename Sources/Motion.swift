import SwiftUI
import UIKit

/// Slow movements that never stop. iOS runs them by itself, so the app does not redraw the red card 30 times a second.
/// On an iPad that card stays on the screen next to the open duty.
enum Motion {
    /// The tests stop the movement, because they wait for the screen to be still. So does Low Power Mode.
    static var allowed: Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "calm") { return false }
        #endif
        return !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    /// There and back, for ever, as a slow wave.
    static func wave(_ path: String, _ from: CGFloat, _ to: CGFloat, half seconds: Double) -> CABasicAnimation {
        let wave = steady(path, from, to, every: seconds)
        wave.autoreverses = true
        wave.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        return wave
    }

    /// The same again and again, at one speed.
    static func steady(_ path: String, _ from: CGFloat, _ to: CGFloat, every seconds: Double) -> CABasicAnimation {
        let steady = CABasicAnimation(keyPath: path)
        (steady.fromValue, steady.toValue, steady.duration, steady.repeatCount) = (from, to, seconds, .infinity)
        // Stays when the app goes to the background, or else nothing would move after coming back.
        steady.isRemovedOnCompletion = false
        steady.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        return steady
    }
}

/// A view of iOS whose layers move. It starts once it is on the screen and its size is known.
class MovingView: UIView {
    var moves = false { didSet { if moves != oldValue { setNeedsLayout() } } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        place()
        if moves, window != nil, !bounds.isEmpty { start() } else { stop() }
        CATransaction.commit()
    }

    func place() {}
    func start() {}
    func stop() {}
}

/// The app's red with a soft light that drifts across it, and a shade on the other side. The words on it stay easy to read.
struct RedLight: View {
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View { Lights(moves: !reduced && Motion.allowed).accessibilityHidden(true) }

    private struct Lights: UIViewRepresentable {
        let moves: Bool

        func makeUIView(context: Context) -> LightsView { LightsView(frame: .zero) }
        func updateUIView(_ view: LightsView, context: Context) { view.moves = moves }
    }
}

final class LightsView: MovingView {
    private let shade = LightsView.glow(UIColor(red: 0.32, green: 0, blue: 0.09, alpha: 0.6)), light = LightsView.glow(UIColor(red: 1, green: 0.42, blue: 0.48, alpha: 0.34))
    private var started = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(Color.brand)
        clipsToBounds = true
        layer.addSublayer(shade)
        layer.addSublayer(light)
    }

    required init?(coder: NSCoder) { nil }

    /// Full in the middle, gone at the edge.
    private static func glow(_ color: UIColor) -> CAGradientLayer {
        let glow = CAGradientLayer()
        glow.type = .radial
        glow.colors = [color.cgColor, color.withAlphaComponent(0).cgColor]
        (glow.startPoint, glow.endPoint) = (CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1, y: 1))
        return glow
    }

    override func place() {
        let wide = bounds.width, high = bounds.height
        shade.bounds = CGRect(x: 0, y: 0, width: 1.5 * wide, height: 1.5 * wide)
        light.bounds = CGRect(x: 0, y: 0, width: 1.2 * wide, height: 1.2 * wide)
        // Where they stand when nothing moves.
        shade.position = CGPoint(x: 0.15 * wide, y: 1.05 * high)
        light.position = CGPoint(x: 0.85 * wide, y: 0.12 * high)
    }

    override func start() {
        guard started != bounds.size || light.animation(forKey: "across") == nil else { return }
        started = bounds.size
        let wide = bounds.width, high = bounds.height
        light.add(Motion.wave("position.x", wide, 0, half: 6.98), forKey: "across")
        light.add(Motion.wave("position.y", -0.08 * high, 0.32 * high, half: 9.97), forKey: "down")
        shade.add(Motion.wave("position.x", 0, wide, half: 6.98), forKey: "across")
    }

    override func stop() { [shade, light].forEach { $0.removeAllAnimations() } }
}

/// The dots that flow towards the destination, one step a second.
struct FlowingDots: View, Animatable {
    let path: Path
    /// Where the plane is, from 0 to 1. The dots start there.
    var from: Double
    let color: Color
    let width: CGFloat
    let moves: Bool
    @Environment(\.colorScheme) private var scheme

    var animatableData: Double {
        get { from }
        set { from = newValue }
    }

    var body: some View {
        let ink = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light))
        // A new path, so that the first dot is always a whole one.
        Dots(path: path.trimmedPath(from: min(1, max(0, from)), to: 1).cgPath, ink: ink, width: width, moves: moves)
    }

    private struct Dots: UIViewRepresentable {
        let path: CGPath
        let ink: UIColor
        let width: CGFloat
        let moves: Bool

        func makeUIView(context: Context) -> DotsView { DotsView(frame: .zero) }

        func updateUIView(_ view: DotsView, context: Context) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            (view.line.path, view.line.strokeColor, view.line.lineWidth) = (path, ink.cgColor, width)
            CATransaction.commit()
            view.moves = moves
        }
    }
}

final class DotsView: MovingView {
    let line = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        line.fillColor = nil
        line.lineCap = .round
        line.lineDashPattern = [0.1, 8]
        layer.addSublayer(line)
    }

    required init?(coder: NSCoder) { nil }

    override func place() { line.frame = bounds }

    override func start() {
        if line.animation(forKey: "flow") == nil { line.add(Motion.steady("lineDashPhase", 0, -8.1, every: 1), forKey: "flow") }
    }

    override func stop() { line.removeAllAnimations() }
}

/// The plane, which rises and sinks a little.
struct Plane: View {
    let size: CGFloat
    let color: Color
    let shadow: Bool
    /// How far it goes up and down.
    let sway: CGFloat
    let moves: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light))
        Picture(size: size, ink: ink, shadow: shadow, sway: sway, moves: moves).frame(width: size * 1.5, height: size * 1.5)
    }

    private struct Picture: UIViewRepresentable {
        let size: CGFloat
        let ink: UIColor
        let shadow: Bool
        let sway: CGFloat
        let moves: Bool

        func makeUIView(context: Context) -> PlaneView { PlaneView(frame: .zero) }

        func updateUIView(_ view: PlaneView, context: Context) {
            view.show(size, ink, shadow)
            view.sway = sway
            view.moves = moves
        }
    }
}

final class PlaneView: MovingView {
    private let plane = CALayer()
    private var shown: (size: CGFloat, ink: UIColor, shadow: Bool)?
    var sway: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        plane.contentsGravity = .center
        layer.addSublayer(plane)
    }

    required init?(coder: NSCoder) { nil }

    /// Drawn once, with its shadow in the picture, so iOS has nothing to work out while it moves.
    func show(_ size: CGFloat, _ ink: UIColor, _ shadow: Bool) {
        if let shown, shown.size == size, shown.ink == ink, shown.shadow == shadow { return }
        shown = (size, ink, shadow)
        guard let symbol = UIImage(systemName: "airplane", withConfiguration: UIImage.SymbolConfiguration(pointSize: size))?.withTintColor(ink, renderingMode: .alwaysOriginal) else { return }
        let room = CGSize(width: symbol.size.width + 20, height: symbol.size.height + 20)
        let picture = UIGraphicsImageRenderer(size: room).image { drawing in
            if shadow { drawing.cgContext.setShadow(offset: CGSize(width: 0, height: 4), blur: 6, color: UIColor(red: 0.25, green: 0, blue: 0.06, alpha: 0.5).cgColor) }
            symbol.draw(at: CGPoint(x: 10, y: 10))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        (plane.contents, plane.contentsScale) = (picture.cgImage, picture.scale)
        CATransaction.commit()
    }

    override func place() {
        plane.bounds = bounds
        plane.position = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    override func start() {
        if plane.animation(forKey: "sway") == nil { plane.add(Motion.wave("transform.translation.y", -sway, sway, half: 1.85), forKey: "sway") }
    }

    override func stop() { plane.removeAllAnimations() }
}
