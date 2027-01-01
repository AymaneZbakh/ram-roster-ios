import CoreImage
import SwiftUI
import UIKit

/// The sky behind an open duty: a few clouds in light, stars in dark. It melts into the page's white or black.
/// Everything is measured from the top and by the width, so that a second one laid over the first fits it exactly.
struct Sky: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Color.base.overlay {
            GeometryReader { geo in
                if geo.size.width > 0 {
                    Image(uiImage: SkyPicture.of(geo.size.width, dark: scheme == .dark)).resizable()
                        .frame(width: geo.size.width, height: SkyPicture.depth(geo.size.width))
                }
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The sky, drawn once and kept. It lies behind the page and once more under the bar. Drawn live, with its blurred clouds,
/// it was a lot of work on the large screen of an iPad.
@MainActor enum SkyPicture {
    /// Middle, half width and half height, in the points of a picture 300 wide on an iPhone and 560 on an iPad.
    private static let clouds: [(x: Double, y: Double, w: Double, h: Double)] = [
        (50, 80, 58, 13), (80, 68, 34, 13), (240, 116, 66, 14), (215, 102, 34, 14), (180, 36, 46, 9),
        (385, 74, 62, 13), (415, 61, 36, 13), (520, 128, 60, 14), (495, 115, 34, 13), (330, 158, 48, 10),
    ]
    private static var kept: [String: UIImage] = [:]

    private static func unit(_ width: Double) -> Double { width / (width > 600 ? 560 : 300) }
    /// How far down the sky goes.
    static func depth(_ width: Double) -> Double { 260 * unit(width) }

    /// Made for a few widths only and fitted to the page, so that dragging the edge of a window does not draw a new one each time.
    /// Close to the true width, or else the stars would change their size.
    static func of(_ width: Double, dark: Bool) -> UIImage {
        let step = width > 600 ? 100.0 : 20, wide = (width / step).rounded(.up) * step, id = "\(wide) \(dark)"
        if let picture = kept[id] { return picture }
        let picture = draw(wide, dark)
        if kept.count > 5 { kept = [:] }
        kept[id] = picture
        return picture
    }

    private static func draw(_ width: Double, _ dark: Bool) -> UIImage {
        let unit = unit(width), depth = depth(width), size = CGSize(width: width, height: depth), all = CGRect(origin: .zero, size: size)
        /// Full at the top, gone where the page's own colour starts.
        func strength(_ y: Double) -> Double { min(1, max(0, (1 - y / depth) / 0.45)) }
        let format = UIGraphicsImageRendererFormat()
        // The clouds are soft, so they need no fine points.
        format.scale = dark ? 2 : 1
        format.opaque = false
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let soft = dark ? nil : blurred(renderer.image { drawing in
            for cloud in clouds {
                UIColor(white: 1, alpha: 0.85 * strength(cloud.y * unit)).setFill()
                drawing.cgContext.fillEllipse(in: CGRect(x: (cloud.x - cloud.w) * unit, y: (cloud.y - cloud.h) * unit, width: 2 * cloud.w * unit, height: 2 * cloud.h * unit))
            }
        }, 7 * unit)
        return renderer.image { drawing in
            let blue = dark ? UIColor(red: 0.043, green: 0.078, blue: 0.188, alpha: 1) : UIColor(red: 0.663, green: 0.812, blue: 0.949, alpha: 1)
            if let fade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [blue.cgColor, blue.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1]) {
                drawing.cgContext.drawLinearGradient(fade, start: .zero, end: CGPoint(x: 0, y: depth), options: [])
            }
            soft?.draw(in: all)
            guard dark else { return }
            // Always the same stars, in the same places.
            var seed = 7
            func chance() -> Double {
                seed = seed * 16807 % 2_147_483_647
                return Double(seed) / 2_147_483_647
            }
            for _ in 0..<Int(width * depth / 1450) {
                let x = chance() * width, y = chance() * depth, r = 0.5 + chance() * 1.1, light = 0.25 + chance() * 0.6
                UIColor(white: 1, alpha: light * strength(y)).setFill()
                drawing.cgContext.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
            }
        }
    }

    private static func blurred(_ image: UIImage, _ radius: Double) -> UIImage? {
        guard let sharp = image.cgImage else { return nil }
        let input = CIImage(cgImage: sharp)
        guard let soft = CIContext().createCGImage(input.applyingGaussianBlur(sigma: radius), from: input.extent) else { return nil }
        return UIImage(cgImage: soft)
    }
}

extension Color {
    /// Small words written straight on the sky. Apple's grey is too pale there.
    static let onSky = Color.primary.opacity(0.72)
}
