import SwiftUI
import TipKit

/// Profil listesi: ekleme, ad değiştirme ve silme.
/// Son kalan profil silinemez; silerken içindeki kayıtların ne olacağı sorulur.
struct ProfileManagementView: View {

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    /// Profil düzenleme sayfası: `id` nil ise yeni profil.
    @State private var editorRequest: ProfileEditorRequest?
    @State private var pendingDeletion: Profile?
    @State private var pendingDeletionCount = 0

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(session.profiles) { profile in
                        Button {
                            editorRequest = ProfileEditorRequest(draft: ProfileDraft(profile: profile))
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
                    Text("İşlemler ve planlı ödemeler profile göre ayrı tutulur; kategoriler tüm profillerde ortaktır. Düzenlemek için profile dokunun, silmek için sola kaydırın.")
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
                        editorRequest = ProfileEditorRequest(draft: ProfileDraft(name: ""))
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Yeni profil")
                }
            }
            .sheet(item: $editorRequest) { request in
                ProfileEditorView(draft: request.draft)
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
                Text(
                    [
                        count == 0 ? L10n.text("Kayıt yok") : L10n.format("%lld kayıt", count),
                        profile.mainCurrency?.displayName,
                    ]
                    .compactMap { $0 }
                    .joined(separator: " · ")
                )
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

// MARK: - Profil ekleme / düzenleme

struct ProfileEditorRequest: Identifiable {
    let id = UUID()
    var draft: ProfileDraft
}

/// Profil adı ve (isteğe bağlı) profile özel ana para birimi.
struct ProfileEditorView: View {

    @Environment(AppSession.self) private var session
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State var draft: ProfileDraft
    @FocusState private var isNameFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("Ad") {
                    TextField("Örn. İş", text: $draft.name)
                        .textInputAutocapitalization(.words)
                        .focused($isNameFocused)
                }
                Section {
                    Picker(selection: $draft.mainCurrency) {
                        Text(L10n.format("Varsayılan (%@)", settings.defaultMainCurrency.displayName))
                            .tag(Currency?.none)
                        ForEach(Currency.allCases) { currency in
                            Text(currency.title).tag(Currency?.some(currency))
                        }
                    } label: {
                        Text("Ana para birimi")
                    }
                    .pickerStyle(.menu)
                } footer: {
                    Text("Bu profilin özet ve raporları seçilen para biriminde gösterilir.")
                }
            }
            .navigationTitle(draft.id == nil ? L10n.text("Yeni profil") : L10n.text("Profili düzenle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        if session.saveProfile(draft) { dismiss() }
                    }
                    .fontWeight(.semibold)
                    .disabled(!draft.isValid)
                }
            }
            .task { if draft.id == nil { isNameFocused = true } }
        }
        .presentationDetents([.medium])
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
