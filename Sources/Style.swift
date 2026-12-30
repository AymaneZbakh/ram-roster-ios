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

    /// Keeps a bar above scrolling content, which fades out under it.
    func pinnedBar<Bar: View>(over color: Color = .base, @ViewBuilder _ bar: () -> Bar) -> some View {
        calmEdges().modifier(FloatingBar(edge: .top, color: color, bar: bar()))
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
    let color: Color
    let bar: Bar
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: edge, spacing: 0) {
            // Always in the page's own light or dark look, whatever scrolls underneath.
            bar.background { EdgeFade(edge: edge, color: color) }.environment(\.colorScheme, scheme)
        }
    }
}

/// Lets content melt into the page as it slides under a bar, with Ma Paie's measured fade: solid from the edge of the
/// screen to just inside the bar, then clearing slowly at first and faster towards the page, until 15 points past the bar.
struct EdgeFade: View {
    let edge: VerticalEdge
    var color = Color.base

    private var stops: [Gradient.Stop] {
        (0...8).map { step in
            let t = Double(step) / 8
            return Gradient.Stop(color: color.opacity(1 - pow(t, 1.5)), location: t)
        }
    }

    var body: some View {
        let top = edge == .top
        VStack(spacing: 0) {
            if top { color }
            LinearGradient(stops: stops, startPoint: top ? .top : .bottom, endPoint: top ? .bottom : .top).frame(height: 61)
            if !top { color }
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

    var body: some View {
        Text(text).font(.caption.weight(.semibold)).foregroundStyle(Color.amberText)
            .padding(.horizontal, 8).padding(.vertical, 2).background(Color.amberCard, in: Capsule())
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
                Text(title).font(.title.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                Spacer()
                RoundButton(icon: "xmark", label: "Close") { dismiss() }
            }
            .padding(.leading, 20).padding(.trailing, 16).padding(.top, 14).padding(.bottom, 10)
        }
        .presentationBackground(Color.base)
        .tint(Color.brandText)
    }
}

/// The app icon as a tile: a calendar page cut into bands, like the Ma Paie tail fin.
struct LogoTile: View {
    var size: CGFloat = 42

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(Color.brand)
            .overlay { Self.mark.applying(CGAffineTransform(scaleX: size / 1024, y: size / 1024)).fill(.white) }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    private static let mark = Path { p in
        for x in [344, 616] as [CGFloat] { p.addRoundedRect(in: CGRect(x: x, y: 206, width: 64, height: 110), cornerSize: CGSize(width: 32, height: 32)) }
        p.addPath(Path(roundedRect: CGRect(x: 248, y: 276, width: 528, height: 164), cornerRadii: RectangleCornerRadii(topLeading: 72, topTrailing: 72)))
        p.addRect(CGRect(x: 248, y: 488, width: 528, height: 112))
        p.addPath(Path(roundedRect: CGRect(x: 248, y: 648, width: 528, height: 160), cornerRadii: RectangleCornerRadii(bottomLeading: 72, bottomTrailing: 72)))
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
    }
}
