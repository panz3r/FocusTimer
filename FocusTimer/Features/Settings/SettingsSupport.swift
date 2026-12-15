import SwiftUI

// MARK: - The SystemUI-style kit (2.x redesign, Vorssaint-modeled)
//
// Icon-tile rows with captions, grouped into thematic cards — the
// system Settings shape. Every pane is on this kit.

/// One rounded group of related controls, with an optional heading.
struct SettingsCard<Content: View>: View {
    let title: LocalizedStringKey?
    let content: Content

    init(title: LocalizedStringKey? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                // OUTSIDE the card, bold — one clear step above the rows.
                Text(title).font(.headline)
            }
            VStack(alignment: .leading, spacing: 13) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Where a row's text column starts, so follow-up controls line up with it.
let settingsRowTextInset: CGFloat = 38

/// Icon tile, title, one-line caption and the control on the right —
/// the System Settings row shape.
struct SettingsRow<Accessory: View>: View {
    let symbol: String?
    let title: LocalizedStringKey
    var caption: LocalizedStringKey? = nil
    let accessory: Accessory

    init(symbol: String?, title: LocalizedStringKey, caption: LocalizedStringKey? = nil,
         @ViewBuilder accessory: () -> Accessory) {
        self.symbol = symbol
        self.title = title
        self.caption = caption
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: 12) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 26, height: 26)
                    .background(Color.accentColor.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body)   // explicit semantic size (scales with the user's text settings)
                if let caption {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            accessory
        }
    }
}

/// A switch row: title/caption leading, switch trailing.
struct SettingsSwitchRow: View {
    let symbol: String
    let title: LocalizedStringKey
    var caption: LocalizedStringKey? = nil
    @Binding var isOn: Bool

    var body: some View {
        SettingsRow(symbol: symbol, title: title, caption: caption) {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }
}

/// A menu-picker row: the menu beside the title while the row fits,
/// under the title (lined up with the text) when it doesn't.
struct SettingsMenuRow<Value: Hashable, Options: View>: View {
    let symbol: String?
    let title: LocalizedStringKey
    @Binding var selection: Value
    @ViewBuilder let options: () -> Options

    var body: some View {
        ViewThatFits(in: .horizontal) {
            SettingsRow(symbol: symbol, title: title) { menu }
            VStack(alignment: .leading, spacing: 8) {
                SettingsRow(symbol: symbol, title: title) { EmptyView() }
                menu
                    .padding(.leading, settingsRowTextInset)
            }
        }
    }

    private var menu: some View {
        Picker(title, selection: $selection) { options() }
            .labelsHidden()
            .fixedSize()
    }
}
