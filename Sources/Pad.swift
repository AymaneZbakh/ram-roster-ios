import SwiftUI

@MainActor let isPad = UIDevice.current.userInterfaceIdiom == .pad

/// What the right side of an iPad shows. There is none on an iPhone, or when the app shares the screen in a narrow window.
struct Side: Equatable {
    var duty: String?
}

/// iPad: the page on the left, the chosen duty open on the right, as B737 W&B puts inputs and result side by side.
struct Columns<Page: View>: View {
    let side: Side?
    let times: Times
    @ViewBuilder var page: Page

    var body: some View {
        if let side {
            GeometryReader { geo in
                HStack(spacing: 4) {
                    page.frame(width: min(460, max(372, geo.size.width * 0.46)))
                    Group {
                        if let duty = side.duty { DutyPage(id: duty, times: times, inPane: true).id(duty) } else {
                            Text("Choose a duty to see it here").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.card)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                    .padding(.trailing, 16).padding(.top, 16).padding(.bottom, 12)
                }
            }
        } else { page }
    }
}
