import SwiftUI
import TipKit

/// Profil listesi: ekleme, ad değiştirme ve silme.
/// Son kalan profil silinemez; silerken içindeki kayıtların ne olacağı sorulur.
struct ProfileManagementView: View {

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    /// Ad girme penceresi: `nil` kapalı; `id` nil ise yeni profil.
    @State private var nameRequest: ProfileDraft?
    @State private var nameText = ""
    @State private var pendingDeletion: Profile?
    @State private var pendingDeletionCount = 0

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(session.profiles) { profile in
                        Button {
                            nameText = profile.name
                            nameRequest = ProfileDraft(profile: profile)
                        } label: {
                            row(for: profile)
                        }
                        .tint(.primary)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if session.hasMultipleProfiles {
                                Button(role: .destructive) {
                                    prepareDeletion(of: profile)
                                } label: {
                                    Label("Sil", systemImage: "trash")
                                }
                                .tint(AppTheme.expense)
                            }
                        }
                    }
                } footer: {
                    Text("İşlemler ve planlı ödemeler profile göre ayrı tutulur; kategoriler ve bankalar tüm profillerde ortaktır. Adı değiştirmek için profile dokunun, silmek için sola kaydırın.")
                }
            }
            .navigationTitle("Profiller")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        nameText = ""
                        nameRequest = ProfileDraft(name: "")
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Yeni profil")
                }
            }
            .alert(
                nameRequest?.id == nil ? L10n.text("Yeni profil") : L10n.text("Profili yeniden adlandır"),
                isPresented: Binding(
                    get: { nameRequest != nil },
                    set: { if !$0 { nameRequest = nil } }
                )
            ) {
                TextField("Örn. İş", text: $nameText)
                    .textInputAutocapitalization(.words)
                Button("Vazgeç", role: .cancel) { nameRequest = nil }
                Button("Kaydet") {
                    if var draft = nameRequest {
                        draft.name = nameText
                        if draft.isValid { session.saveProfile(draft) }
                    }
                    nameRequest = nil
                }
            }
            .confirmationDialog(
                L10n.format("%@ profilini sil", "\"\(pendingDeletion?.name ?? "")\""),
                isPresented: Binding(
                    get: { pendingDeletion != nil },
                    set: { if !$0 { pendingDeletion = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let profile = pendingDeletion {
                    deletionActions(for: profile)
                }
            } message: {
                Text(deletionMessage)
            }
        }
    }

    private func row(for profile: Profile) -> some View {
        HStack(spacing: 12) {
            Image(systemName: profile.isDefault ? "person.fill" : "briefcase.fill")
                .font(.footnote)
                .foregroundStyle(AppTheme.accent)
                .frame(width: 34, height: 34)
                .background(AppTheme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                let count = session.profileRecordCount(id: profile.id)
                Text(count == 0 ? L10n.text("Kayıt yok") : L10n.format("%lld kayıt", count))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            if profile.id == session.activeProfileID {
                Text("Kullanımda")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.accent)
            }
        }
    }

    // MARK: - Silme

    private func prepareDeletion(of profile: Profile) {
        pendingDeletionCount = session.profileRecordCount(id: profile.id)
        pendingDeletion = profile
    }

    private var deletionMessage: String {
        pendingDeletionCount == 0
            ? L10n.text("Bu profilde kayıt yok.")
            : L10n.format("Bu profilde %lld kayıt (işlem ve planlı ödeme) var. Bu kayıtlara ne olsun?", pendingDeletionCount)
    }

    @ViewBuilder
    private func deletionActions(for profile: Profile) -> some View {
        if pendingDeletionCount > 0 {
            ForEach(session.profiles.filter { $0.id != profile.id }) { target in
                Button(L10n.format("Kayıtları %@ profiline taşı", "\"\(target.name)\"")) {
                    session.deleteProfile(id: profile.id, policy: .moveRecords(to: target.id))
                    pendingDeletion = nil
                }
            }
            Button("Profili ve kayıtlarını sil", role: .destructive) {
                session.deleteProfile(id: profile.id, policy: .deleteRecords)
                pendingDeletion = nil
            }
        } else {
            Button("Profili sil", role: .destructive) {
                session.deleteProfile(id: profile.id, policy: .deleteRecords)
                pendingDeletion = nil
            }
        }
        Button("Vazgeç", role: .cancel) { pendingDeletion = nil }
    }
}

// MARK: - Profil değiştirici (Özet ekranının üstünde)

/// Etkin profili tek dokunuşla değiştiren açılır menü.
struct ProfileSwitcherMenu: View {

    @Environment(AppSession.self) private var session
    @State private var isManagerPresented = false

    var body: some View {
        Menu {
            Picker("Profil", selection: Binding(
                get: { session.activeProfileID ?? UUID() },
                set: { session.selectProfile(id: $0) }
            )) {
                ForEach(session.profiles) { profile in
                    Text(profile.name).tag(profile.id)
                }
            }
            Divider()
            Button {
                isManagerPresented = true
            } label: {
                Label("Profilleri yönet", systemImage: "person.2")
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "person.crop.circle")
                Text(session.activeProfile?.name ?? L10n.text("Profil"))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.secondarySystemGroupedBackground), in: Capsule())
        }
        .accessibilityLabel(L10n.format("Profil: %@", session.activeProfile?.name ?? ""))
        .popoverTip(ProfileTip())
        .sheet(isPresented: $isManagerPresented) {
            ProfileManagementView()
        }
    }
}
