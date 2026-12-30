import SwiftUI

/// The sky behind an open duty: a few clouds in light, stars in dark. It melts into the page's white or black.
/// Everything is measured from the top and by the width, so that a second one laid over the first fits it exactly.
struct Sky: View {
    @Environment(\.colorScheme) private var scheme

    /// Middle, half width and half height, in the points of a picture 300 wide on an iPhone and 560 on an iPad.
    private static let clouds: [(x: Double, y: Double, w: Double, h: Double)] = [
        (50, 80, 58, 13), (80, 68, 34, 13), (240, 116, 66, 14), (215, 102, 34, 14), (180, 36, 46, 9),
        (385, 74, 62, 13), (415, 61, 36, 13), (520, 128, 60, 14), (495, 115, 34, 13), (330, 158, 48, 10),
    ]

    var body: some View {
        let dark = scheme == .dark
        Color.base.overlay {
            Canvas { context, size in
                let width = Double(size.width), unit = width / (width > 600 ? 560 : 300), depth = 260 * unit
                let blue = dark ? Color(red: 0.043, green: 0.078, blue: 0.188) : Color(red: 0.663, green: 0.812, blue: 0.949)
                context.fill(Path(CGRect(x: 0, y: 0, width: width, height: depth)), with: .linearGradient(Gradient(colors: [blue, blue.opacity(0)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: depth)))
                /// Full at the top, gone where the page's own colour starts.
                func strength(_ y: Double) -> Double { min(1, max(0, (1 - y / depth) / 0.45)) }
                if dark {
                    // Always the same stars, in the same places.
                    var seed = 7
                    func chance() -> Double {
                        seed = seed * 16807 % 2_147_483_647
                        return Double(seed) / 2_147_483_647
                    }
                    for _ in 0..<Int(width * depth / 1450) {
                        let x = chance() * width, y = chance() * depth, r = 0.5 + chance() * 1.1, light = 0.25 + chance() * 0.6
                        context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(light * strength(y))))
                    }
                } else {
                    context.drawLayer { layer in
                        layer.addFilter(.blur(radius: 7 * unit))
                        for cloud in Self.clouds {
                            let place = CGRect(x: cloud.x - cloud.w, y: cloud.y - cloud.h, width: 2 * cloud.w, height: 2 * cloud.h).applying(CGAffineTransform(scaleX: unit, y: unit))
                            layer.fill(Path(ellipseIn: place), with: .color(.white.opacity(0.85 * strength(cloud.y * unit))))
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension Color {
    /// Small words written straight on the sky. Apple's grey is too pale there.
    static let onSky = Color.primary.opacity(0.72)
}
