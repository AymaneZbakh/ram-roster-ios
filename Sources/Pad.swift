import SwiftUI

@MainActor let isPad = UIDevice.current.userInterfaceIdiom == .pad

/// The app's words say "iPhone" and "phone". On an iPad they say "iPad".
@MainActor func here(_ words: String) -> String { isPad ? words.replacing("iPhone", with: "iPad").replacing("phone", with: "iPad") : words }

extension View {
    /// iPadOS 26 draws its close and resize buttons over the corner of a window. A bar at the top moves aside for them.
    @ViewBuilder func besideWindowButtons() -> some View {
        if #available(iOS 26.0, *), isPad { containerCornerOffset(.leading, sizeToFit: true) } else { self }
    }
}

/// What the right side of an iPad shows. There is none on an iPhone, or when the app shares the screen in a narrow window.
struct Side: Equatable {
    var duty: String?
}

/// Behind a main page: the sky where a duty is open next to it, or else plain white or black.
struct PageBack: View {
    let side: Side?

    var body: some View {
        Group {
            if side == nil { Color.base } else { Sky() }
        }
        .ignoresSafeArea()
    }
}

/// iPad: the page on the left, the chosen duty open on the right, as B737 W&B puts inputs and result side by side.
struct Columns<Page: View>: View {
    let side: Side?
    let times: Times
    @ViewBuilder var page: Page

    var body: some View {
        if let side {
            GeometryReader { geo in
                HStack(spacing: 0) {
                    page.frame(width: min(460, max(372, geo.size.width * 0.46)))
                    if let duty = side.duty { DutyPage(id: duty, times: times, inPane: true).id(duty) } else {
                        Text("Choose a duty to see it here").foregroundStyle(Color.onSky).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        } else { page }
    }
}
