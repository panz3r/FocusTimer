import SwiftUI

/// Weather-style module card: a small uppercase title INSIDE the card
/// (optional leading icon, optional trailing accessory), then the
/// content. The stats window's card language — material background,
/// never `.glassEffect` (reserved for interactive controls).
struct StatsCard<Accessory: View, Content: View>: View {
    let title: LocalizedStringKey
    let icon: String?
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    init(title: LocalizedStringKey,
         icon: String? = nil,
         @ViewBuilder accessory: () -> Accessory = { EmptyView() },
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Spacer()
                accessory
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        // Liquid Glass, not a material — the cards stay light and pick up
        // what's behind them.
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12))
    }
}
