// The look shared with B737 W&B and Ma Paie: glass, cards, and the fade under the bars.
import SwiftUI

extension View {
    /// Apple's Liquid Glass on iOS 26 and later, a frosted material before that.
    @ViewBuilder func glass<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if let tint { shape.fill(tint) }
                    shape.stroke(Color.primary.opacity(0.12), lineWidth: 1)
                }
            }
        }
    }

    /// Keeps a bar above scrolling content, which fades out under it, into the sky if the page has one.
    func pinnedBar<Bar: View>(sky: Bool = false, @ViewBuilder _ bar: () -> Bar) -> some View {
        calmEdges().modifier(FloatingBar(edge: .top, sky: sky, bar: bar()))
    }

    /// iOS turns its own edge effect dark when something red scrolls under it, even in light mode. The app draws the top fade itself.
    @ViewBuilder private func calmEdges() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(true, for: .top).scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            self
        }
    }

    /// One line of a card.
    func row() -> some View {
        padding(.horizontal, 16).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .contentShape(Rectangle())
    }
}

private struct FloatingBar<Bar: View>: ViewModifier {
    let edge: VerticalEdge
    let sky: Bool
    let bar: Bar
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: edge, spacing: 0) {
            // Always in the page's own light or dark look, whatever scrolls underneath.
            bar.background { EdgeFade(edge: edge, sky: sky) }.environment(\.colorScheme, scheme)
        }
    }
}

/// Lets content melt into the page as it slides under a bar, with Ma Paie's measured fade: solid from the edge of the
/// screen to just inside the bar, then clearing slowly at first and faster towards the page, until 15 points past the bar.
struct EdgeFade: View {
    let edge: VerticalEdge
    var sky = false

    private var stops: [Gradient.Stop] {
        (0...8).map { step in
            let t = Double(step) / 8
            return Gradient.Stop(color: .black.opacity(1 - pow(t, 1.5)), location: t)
        }
    }

    var body: some View {
        let top = edge == .top
        Group {
            if sky { Sky() } else { Color.base }
        }
        .mask {
            VStack(spacing: 0) {
                if top { Color.black }
                LinearGradient(stops: stops, startPoint: top ? .top : .bottom, endPoint: top ? .bottom : .top).frame(height: 61)
                if !top { Color.black }
            }
        }
        .padding(top ? .bottom : .top, -15)
        .ignoresSafeArea(edges: top ? [.top, .horizontal] : [.bottom, .horizontal])
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

/// Hairline between two lines of a card.
struct Line: View {
    var body: some View { Divider().padding(.horizontal, 16) }
}

/// Big title above a card, with an optional small note next to it and something to touch on the right.
struct Heading<Side: View>: View {
    let title: String
    var note = ""
    @ViewBuilder var side: Side

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
            if !note.isEmpty { Text(note).font(.subheadline).foregroundStyle(.secondary) }
            Spacer(minLength: 8)
            side
        }
        .padding(.horizontal, 4).padding(.top, 26).padding(.bottom, 10)
    }
}

extension Heading where Side == EmptyView {
    init(title: String, note: String = "") { self.init(title: title, note: note) { EmptyView() } }
}

/// A line of settings: words on the left, a control on the right.
struct Setting<Control: View>: View {
    let title: String
    var note = ""
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            control
        }
        .row()
    }
}

/// The filled or hollow dot in front of a line.
struct Dot: View {
    let color: Color
    var hollow = false

    var body: some View {
        Circle().strokeBorder(color, lineWidth: hollow ? 2.5 : 4.5).frame(width: 9, height: 9).accessibilityHidden(true)
    }
}

struct Badge: View {
    let text: String
    /// Blue instead of amber.
    var calm = false

    var body: some View {
        Text(text).font(.caption.weight(.semibold)).foregroundStyle(calm ? Color.seaText : Color.amberText)
            .padding(.horizontal, 8).padding(.vertical, 2).background(calm ? Color.seaCard : Color.amberCard, in: Capsule())
    }
}

/// Round glass button, as in the top bar.
struct RoundButton: View {
    let icon: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.title3).frame(width: 46, height: 46).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glass(Circle(), interactive: true)
        .accessibilityLabel(label)
    }
}

/// The one big red button of a page.
struct RedLabel: View {
    let text: String

    var body: some View {
        Text(text).font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 54).background(Color.brand, in: Capsule()).contentShape(Capsule())
    }
}

/// A sheet with a big title, a close button, and the same fade under them as the main pages.
struct SheetPage<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content }.padding(.horizontal, 16).padding(.bottom, 24).frame(maxWidth: 700).frame(maxWidth: .infinity)
        }
        .background(Color.base)
        .pinnedBar {
            HStack {
                Text(title).font(.title.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader).accessibilityHidden(title.isEmpty)
                Spacer()
                RoundButton(icon: "xmark", label: "Close") { dismiss() }
            }
            .padding(.leading, 20).padding(.trailing, 16).padding(.top, 14).padding(.bottom, 10)
        }
        .presentationBackground(Color.base)
        .tint(Color.brandText)
    }
}

/// The app icon as a tile: a rooster with a swept-back comb and curled tail feathers.
struct LogoTile: View {
    var size: CGFloat = 42

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(Color.brand)
            .overlay { Self.mark.applying(CGAffineTransform(scaleX: size / 1024, y: size / 1024).translatedBy(x: -14, y: -2)).fill(.white) }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    /// Drawn on the icon's own 1024 points.
    private static let mark = Path { p in
        func curve(_ ax: CGFloat, _ ay: CGFloat, _ bx: CGFloat, _ by: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            p.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: ax, y: ay), control2: CGPoint(x: bx, y: by))
        }
        p.move(to: CGPoint(x: 476, y: 866))
        curve(476, 790, 462, 736, 428, 704)
        curve(404, 682, 372, 680, 344, 700)
        curve(340, 662, 360, 632, 398, 616)
        curve(350, 604, 306, 622, 280, 668)
        curve(264, 610, 296, 556, 358, 538)
        curve(296, 526, 246, 554, 224, 622)
        curve(190, 494, 262, 376, 384, 366)
        curve(476, 360, 542, 418, 556, 512)
        curve(600, 446, 612, 372, 596, 300)
        curve(520, 348, 412, 330, 364, 236)
        curve(468, 274, 512, 232, 548, 192)
        curve(584, 154, 640, 152, 668, 196)
        curve(702, 184, 738, 194, 764, 226)
        curve(732, 224, 716, 240, 718, 264)
        curve(720, 288, 740, 300, 768, 298)
        curve(806, 296, 832, 314, 830, 344)
        curve(828, 380, 772, 396, 712, 374)
        curve(780, 446, 800, 538, 736, 612)
        curve(676, 680, 556, 728, 548, 866)
        p.closeSubpath()
    }
}

/// A two-way switch: a lens sliding inside a glass capsule, like the tab bar.
struct GlassSwitch<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    let title: (Value) -> String
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let on = option == selection
                Button {
                    withAnimation(.bouncy(duration: 0.4)) { selection = option }
                } label: {
                    Text(title(option))
                        .font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(on ? Color.brandText : Color.primary)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .background {
                    if on { Capsule().fill(Color.primary.opacity(0.1)).matchedGeometryEffect(id: "lens", in: space) }
                }
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .glass(Capsule(), interactive: true)
        .sensoryFeedback(.selection, trigger: selection)
        // A name given to the whole switch must not replace the names of the choices.
        .accessibilityElement(children: .contain)
    }
}
