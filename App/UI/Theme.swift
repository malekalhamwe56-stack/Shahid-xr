import ShahidCore
import SwiftUI

enum Theme {
    static let accent = Color(red: 0.55, green: 0.45, blue: 1.0)
    static let cyan = Color(red: 0.35, green: 0.85, blue: 0.95)
    static let background = Color(red: 0.03, green: 0.03, blue: 0.05)
    static let card = Color(red: 0.10, green: 0.10, blue: 0.13)
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
    }
}

extension ColorPreset {
    var localizedName: String { AppState.isArabic ? arabic : english }
}
