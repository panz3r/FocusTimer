import SwiftUI

/// Social pane: provider selection (None / Supabase / Webhook), the
/// per-provider connection fields, the local identity, and the friend
/// list. The Social configuration state + bindings live here (they are
/// only used by this pane).
struct SocialPane: View {
    @State private var socialConfig = SocialConfig.load()
    @State private var selectedFriend: FriendRow.ID?

    /// Id-stable editing rows for the friend list: ForEach-over-indices
    /// + removals makes SwiftUI recycle row views and write stale text
    /// back through the shifted bindings (removals resurrected). The
    /// rows are the edit surface; the config's [String] derives from
    /// them on every change.
    private struct FriendRow: Identifiable, Equatable {
        let id = UUID()
        var name: String
    }
    @State private var friendRows: [FriendRow] = []

    init() {
        let config = SocialConfig.load()
        _socialConfig = State(initialValue: config)
        _friendRows = State(initialValue: config.usernames.map { FriendRow(name: $0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsCard(title: "Backend") {
                SettingsMenuRow(symbol: "person.2",
                                title: "Provider",
                                selection: socialProvider) {
                    Text("None").tag(SocialConfig.Provider.none)
                    Text("Supabase").tag(SocialConfig.Provider.supabase)
                    Text("Webhook").tag(SocialConfig.Provider.webhook)
                }
                if socialProvider.wrappedValue == .supabase {
                    SettingsRow(symbol: "link",
                                title: "Supabase URL",
                                caption: "Your project's URL") {
                        TextField("https://…supabase.co", text: supabaseURL)
                            .textFieldStyle(.plain)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 170)
                    }
                    SettingsRow(symbol: "key",
                                title: "Anon key",
                                caption: "The publishable key (not the secret one)") {
                        SecureField("sb_publishable_…", text: anonKey)
                            .textFieldStyle(.plain)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 170)
                    }
                }
                if socialProvider.wrappedValue == .webhook {
                    SettingsRow(symbol: "link",
                                title: "Webhook URL",
                                caption: "POSTs today's stats and the friend list") {
                        TextField("https://…", text: webhookURL)
                            .textFieldStyle(.plain)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 170)
                    }
                }
                if socialProvider.wrappedValue != .none {
                    SettingsRow(symbol: "lock",
                                title: "Bearer token",
                                caption: "Optional — for endpoints that require auth") {
                        SecureField("optional", text: bearerToken)
                            .textFieldStyle(.plain)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 170)
                    }
                    SettingsRow(symbol: "at",
                                title: "Username",
                                caption: "Your identity on the backend") {
                        TextField("you", text: socialUsername)
                            .textFieldStyle(.plain)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 170)
                            .autocorrectionDisabled()
                    }
                }
            }

            if socialProvider.wrappedValue != .none {
                // The Xcode "Custom Paths" list-editor, with the title
                // OUTSIDE the card (the kit's section-header treatment).
                VStack(alignment: .leading, spacing: 8) {
                    Text("Friend list")
                        .font(.headline)
                    VStack(alignment: .leading, spacing: 0) {
                        ScrollView {
                            if friendRows.isEmpty {
                                Text("No friends yet")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 40)
                            } else {
                                VStack(spacing: 0) {
                                    ForEach($friendRows) { $row in
                                        TextField("friend", text: $row.name)
                                            .textFieldStyle(.plain)
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 7)
                                            .background(selectedFriend == row.id
                                                        ? Color.accentColor.opacity(0.15)
                                                        : Color.clear)
                                            .contentShape(Rectangle())
                                            .onTapGesture { selectedFriend = row.id }
                                            .onChange(of: row.name) { _, newValue in
                                                let cleaned = newValue.trimmingCharacters(in: .whitespaces).lowercased()
                                                if cleaned != newValue { row.name = cleaned }
                                            }
                                    }
                                }
                            }
                        }
                        .frame(height: 150)
                        Divider()
                        HStack(spacing: 4) {
                            Button {
                                guard friendRows.count < 25 else { return }
                                friendRows.append(FriendRow(name: ""))
                                selectedFriend = friendRows.last?.id
                                syncFriends()
                            } label: {
                                Image(systemName: "plus")
                            }
                            .disabled(friendRows.count >= 25)

                            Button {
                                guard let id = selectedFriend else { return }
                                friendRows.removeAll { $0.id == id }
                                selectedFriend = nil
                                syncFriends()
                            } label: {
                                Image(systemName: "minus")
                            }
                            .disabled(selectedFriend == nil)

                            Spacer()
                            Text("\(socialConfig.usernames.count) of 25")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                    }
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .onChange(of: friendRows) { syncFriends() }
            }
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Bindings

    private var socialProvider: Binding<SocialConfig.Provider> {
        Binding(
            get: { socialConfig.provider },
            set: { socialConfig.provider = $0; saveSocialConfig() }
        )
    }

    private var supabaseURL: Binding<String> {
        Binding(
            get: { socialConfig.baseURL?.absoluteString ?? "" },
            set: {
                let trimmed = $0.trimmingCharacters(in: .whitespaces)
                socialConfig.baseURL = trimmed.isEmpty ? nil : URL(string: trimmed)
                saveSocialConfig()
            }
        )
    }

    private var anonKey: Binding<String> {
        Binding(
            get: { socialConfig.anonKey ?? "" },
            set: { socialConfig.anonKey = $0.isEmpty ? nil : $0; saveSocialConfig() }
        )
    }

    private var webhookURL: Binding<String> {
        Binding(
            get: { socialConfig.baseURL?.absoluteString ?? "" },
            set: {
                let trimmed = $0.trimmingCharacters(in: .whitespaces)
                socialConfig.baseURL = trimmed.isEmpty ? nil : URL(string: trimmed)
                saveSocialConfig()
            }
        )
    }

    private var bearerToken: Binding<String> {
        Binding(
            get: { socialConfig.bearerToken ?? "" },
            set: {
                let trimmed = $0.trimmingCharacters(in: .whitespaces)
                socialConfig.bearerToken = trimmed.isEmpty ? nil : trimmed
                saveSocialConfig()
            }
        )
    }

    private var socialUsername: Binding<String> {
        Binding(
            get: { socialConfig.username ?? "" },
            set: {
                let trimmed = $0.trimmingCharacters(in: .whitespaces).lowercased()
                socialConfig.username = trimmed.isEmpty ? nil : trimmed
                saveSocialConfig()
            }
        )
    }

    private func syncFriends() {
        socialConfig.usernames = friendRows
            .map { $0.name.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }
        saveSocialConfig()
    }

    private func saveSocialConfig() {
        socialConfig.save()
    }
}
