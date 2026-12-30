import SwiftUI

/// The line from one city to the other, for the red card and the widgets.
struct RouteCurve {
    var size: CGSize
    var dot: CGFloat
    var plane: CGFloat
    var flat = false

    private var ends: (left: CGPoint, right: CGPoint, bend: CGPoint) {
        let base = flat ? size.height / 2 : size.height - dot / 2 - 1, top = flat ? base : plane / 2
        return (CGPoint(x: dot / 2, y: base), CGPoint(x: size.width - dot / 2, y: base), CGPoint(x: size.width / 2, y: 2 * top - base))
    }

    var path: Path {
        Path {
            $0.move(to: ends.left)
            $0.addQuadCurve(to: ends.right, control: ends.bend)
        }
    }

    func point(_ t: Double) -> CGPoint {
        let (a, c, b) = ends, u = 1 - t
        return CGPoint(x: u * u * a.x + 2 * u * t * b.x + t * t * c.x, y: u * u * a.y + 2 * u * t * b.y + t * t * c.y)
    }

    /// Nose up while climbing, down while landing.
    func angle(_ t: Double) -> Angle {
        let (a, c, b) = ends, u = 1 - t
        return .radians(atan2(u * (b.y - a.y) + t * (c.y - b.y), u * (b.x - a.x) + t * (c.x - b.x)))
    }
}
