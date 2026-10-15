import Foundation

/// Sık girilen bir kayıt; kayıt ekranında tek dokunuşla satırı doldurur.
struct FavoriteEntry: Identifiable, Hashable, Sendable {
    let id: String
    let type: TransactionType
    let categoryID: UUID
    let amount: Double
    let currency: Currency
    let note: String
    let paymentMethod: PaymentMethod
    /// Kaç kez girildiği
    let count: Int
}

/// Geçmiş kayıtlardan öneri üreten saf fonksiyonlar. Tamamen cihazda çalışır;
/// ayrı bir veri modeli ya da kurulum gerektirmez.
enum EntrySuggestions {

    /// Hesaplamada kullanılan sade kayıt görünümü.
    struct Record: Sendable {
        let type: TransactionType
        let categoryID: UUID
        let amount: Double
        let currency: Currency
        let note: String?
        let paymentMethod: PaymentMethod
            let date: Date
    }

    // MARK: - Favoriler

    /// Aynı kategori, tutar, para birimi ve notla en az `minimumCount` kez
    /// girilen kayıtlar; en sık ve en yeni olanlar önce.
    static func favorites(
        from records: [Record],
        type: TransactionType,
        limit: Int = 6,
        minimumCount: Int = 2
    ) -> [FavoriteEntry] {
        struct Group {
            var latest: Record
            var count: Int
        }
        var groups: [String: Group] = [:]
        for record in records where record.type == type {
            let key = [
                record.type.rawValue,
                record.categoryID.uuidString,
                String(format: "%.2f", record.amount),
                record.currency.rawValue,
                normalize(record.note ?? ""),
            ].joined(separator: "|")
            if var group = groups[key] {
                group.count += 1
                if record.date > group.latest.date { group.latest = record }
                groups[key] = group
            } else {
                groups[key] = Group(latest: record, count: 1)
            }
        }
        return groups
            .filter { $0.value.count >= minimumCount }
            .sorted { lhs, rhs in
                lhs.value.count != rhs.value.count
                    ? lhs.value.count > rhs.value.count
                    : lhs.value.latest.date > rhs.value.latest.date
            }
            .prefix(limit)
            .map { key, group in
                FavoriteEntry(
                    id: key,
                    type: group.latest.type,
                    categoryID: group.latest.categoryID,
                    amount: group.latest.amount,
                    currency: group.latest.currency,
                    note: group.latest.note ?? "",
                    paymentMethod: group.latest.paymentMethod,
                    count: group.count
                )
            }
    }

    // MARK: - Kategori önerisi

    /// Not → kategori eşleşmeleri. Aynı notla en sık seçilen kategori önerilir;
    /// tam eşleşme yoksa notun ilk kelimesine bakılır ("Migros Kadıköy" → Market).
    struct CategoryIndex: Sendable {
        fileprivate var exact: [String: UUID] = [:]
        fileprivate var firstWord: [String: UUID] = [:]

        func suggestion(for note: String, type: TransactionType) -> UUID? {
            let key = EntrySuggestions.normalize(note)
            guard !key.isEmpty else { return nil }
            if let match = exact[type.rawValue + "|" + key] { return match }
            guard let word = EntrySuggestions.firstWord(of: key) else { return nil }
            return firstWord[type.rawValue + "|" + word]
        }
    }

    static func categoryIndex(from records: [Record]) -> CategoryIndex {
        var exactCounts: [String: [UUID: (count: Int, latest: Date)]] = [:]
        var wordCounts: [String: [UUID: (count: Int, latest: Date)]] = [:]

        func add(_ key: String, _ record: Record, to table: inout [String: [UUID: (count: Int, latest: Date)]]) {
            var entry = table[key, default: [:]][record.categoryID] ?? (0, .distantPast)
            entry.count += 1
            entry.latest = max(entry.latest, record.date)
            table[key, default: [:]][record.categoryID] = entry
        }

        for record in records {
            let note = normalize(record.note ?? "")
            guard !note.isEmpty else { continue }
            add(record.type.rawValue + "|" + note, record, to: &exactCounts)
            if let word = firstWord(of: note) {
                add(record.type.rawValue + "|" + word, record, to: &wordCounts)
            }
        }

        func best(_ table: [String: [UUID: (count: Int, latest: Date)]]) -> [String: UUID] {
            table.compactMapValues { candidates in
                candidates.max { lhs, rhs in
                    lhs.value.count != rhs.value.count
                        ? lhs.value.count < rhs.value.count
                        : lhs.value.latest < rhs.value.latest
                }?.key
            }
        }
        return CategoryIndex(exact: best(exactCounts), firstWord: best(wordCounts))
    }

    // MARK: - Yardımcılar

    static func normalize(_ text: String) -> String {
        text.lowercased(with: Locale(identifier: "tr_TR"))
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// En az 3 harfli ilk kelime.
    static func firstWord(of normalized: String) -> String? {
        guard let word = normalized.split(separator: " ").first, word.count >= 3 else { return nil }
        return String(word)
    }
}
