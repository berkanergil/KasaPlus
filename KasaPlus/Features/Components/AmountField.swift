import SwiftUI

/// Tutar girişi için ortak alan. Uygulamadaki tüm tutar alanları bunu kullanır.
///
/// `TextField(value:format:)` yerine metin tabanlı çalışır; böylece:
/// * Alan boşken (tutar 0) "0" görünmez, yalnızca ipucu metni durur —
///   yani 0 varken 8'e basınca "08" değil "8" yazılır.
/// * Yazarken binlik ayırıcı canlı eklenir: "1.250.000,50" (seçili dile göre
///   nokta ya da virgül). Ayırıcılar yalnızca görünümdür; tutar etkilenmez.
/// * Elle yazılan baştaki sıfırlar temizlenir ("007" → "7"), ama "0,5" korunur.
/// * Ondalık ayırıcı olarak hem "," hem "." kabul edilir (klavye başka dilde
///   olsa bile), seçili dilin ayırıcısına çevrilir; en fazla 2 ondalık hane.
/// * Metin yeniden biçimlenince imleç yazılan yerde kalır (iOS 18+).
/// * Tutar dışarıdan değişirse (hızlı tutar butonları, sıfırla, kayıt düzenleme)
///   alan kendini günceller.
struct AmountField: View {

    @Binding var amount: Double
    var tint: Color = .primary
    var fontSize: CGFloat = 34
    /// Verilirse tutarın önünde para biriminin sembolü (₺, $, €, £) gösterilir.
    var currency: Currency? = nil
    /// Dışarıdaki bir `@FocusState`'e bağlanmak için (ör. klavye araç çubuğu).
    var focus: FocusState<Bool>.Binding? = nil

    @State private var text: String = ""
    /// Alana en son yazdığımız biçimli metin. Kullanıcının yaptığı değişiklik bu
    /// metinle karşılaştırılarak bulunur.
    @State private var formatted: String = ""
    @State private var cursorRequest: AmountInput.CursorRequest?

    private var separators: AmountInput.Separators { .current }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if let currency {
                Text(currency.symbol)
                    .font(.system(size: fontSize * 0.8, weight: .semibold, design: .rounded))
                    .foregroundStyle(tint.opacity(0.6))
                    .accessibilityHidden(true)
            }
            if let focus {
                field.focused(focus)
            } else {
                field
            }
        }
        .onAppear { setText(AmountInput.display(amount, separators: separators)) }
        .onChange(of: text) { _, newValue in
            guard newValue != formatted else { return }
            let result = AmountInput.edit(old: formatted, new: newValue, separators: separators)
            formatted = result.text
            cursorRequest = AmountInput.CursorRequest(offset: result.cursor)
            if text != result.text { text = result.text }
            let parsed = AmountInput.value(of: result.text, separators: separators)
            if parsed != amount { amount = parsed }
        }
        .onChange(of: amount) { _, newValue in
            // Yalnızca değişiklik dışarıdan geldiyse metni yeniden kur;
            // böylece kullanıcı "8," yazarken alan "8"e dönmez.
            if AmountInput.value(of: text, separators: separators) != newValue {
                setText(AmountInput.display(newValue, separators: separators))
            }
        }
    }

    @ViewBuilder
    private var field: some View {
        let placeholder = "0\(separators.decimal)00"
        Group {
            if #available(iOS 18.0, *) {
                CursorKeepingTextField(placeholder: placeholder, text: $text, cursorRequest: cursorRequest)
            } else {
                TextField(placeholder, text: $text)
            }
        }
        .keyboardType(.decimalPad)
        .font(.system(size: fontSize, weight: .semibold, design: .rounded))
        .foregroundStyle(tint)
        .accessibilityLabel(currency.map { L10n.format("Tutar (%@)", $0.title) } ?? L10n.text("Tutar"))
    }

    private func setText(_ value: String) {
        formatted = value
        text = value
    }
}

/// İmleci biçimlemeden sonra doğru yere taşıyan alan (iOS 18'in seçim API'si).
@available(iOS 18.0, *)
private struct CursorKeepingTextField: View {
    let placeholder: String
    @Binding var text: String
    let cursorRequest: AmountInput.CursorRequest?

    @State private var selection: TextSelection?

    var body: some View {
        TextField(placeholder, text: $text, selection: $selection)
            .onChange(of: cursorRequest) { _, request in
                guard let request else { return }
                let offset = min(max(request.offset, 0), text.count)
                selection = TextSelection(insertionPoint: text.index(text.startIndex, offsetBy: offset))
            }
    }
}

// MARK: - Metin ↔ sayı

/// Tutar metninin biçimlenmesi. Görünümden bağımsız saf fonksiyonlardır.
///
/// Metin iç tarafta "mantıksal" karakterlere indirgenir: rakamlar ve ondalık
/// için ".". Binlik ayırıcılar mantıksal metinde yer almaz; her değişiklikten sonra
/// yeniden eklenir ve imleç mantıksal konuma göre geri yerleştirilir.
enum AmountInput {

    struct Separators: Equatable {
        var decimal: Character
        var grouping: Character

        static var current: Separators {
            let locale = Formatters.locale
            let decimal = locale.decimalSeparator?.first ?? ","
            var grouping = locale.groupingSeparator?.first ?? (decimal == "," ? "." : ",")
            if grouping == decimal { grouping = decimal == "," ? "." : "," }
            return Separators(decimal: decimal, grouping: grouping)
        }
    }

    struct CursorRequest: Equatable {
        let offset: Int
        let token = UUID()
    }

    /// Tam kısmın en fazla basamak sayısı (Double hassasiyetini aşmamak için).
    static let maxIntegerDigits = 12

    /// Kullanıcının `old` metni `new` metnine çevirdiği düzenlemeyi uygular.
    /// - Returns: Biçimli metin ve imlecin karakter ofseti.
    static func edit(old: String, new: String, separators: Separators) -> (text: String, cursor: Int) {
        let oldChars = Array(old)
        let newChars = Array(new)

        // Değişen bölüm: ortak önek ve sonek dışındaki kısım.
        var prefix = 0
        while prefix < oldChars.count, prefix < newChars.count, oldChars[prefix] == newChars[prefix] {
            prefix += 1
        }
        var suffix = 0
        while suffix < oldChars.count - prefix, suffix < newChars.count - prefix,
              oldChars[oldChars.count - 1 - suffix] == newChars[newChars.count - 1 - suffix] {
            suffix += 1
        }
        let removed = oldChars[prefix ..< oldChars.count - suffix]
        let inserted = newChars[prefix ..< newChars.count - suffix]

        var head = logical(oldChars[..<prefix], separators: separators)
        let tail = logical(oldChars[(oldChars.count - suffix)...], separators: separators)
        let insertedLogical = interpret(inserted, separators: separators)

        // Yalnızca bir binlik ayırıcı silindiyse (geri tuşu ayırıcının hemen
        // arkasındaysa) önündeki rakam silinir; yoksa tuş işe yaramamış görünürdü.
        if insertedLogical.isEmpty, !removed.isEmpty,
           logical(removed, separators: separators).isEmpty, !head.isEmpty {
            head.removeLast()
        }

        var characters = head + insertedLogical + tail
        var cursor = head.count + insertedLogical.count
        normalize(&characters, cursor: &cursor)

        // Çok uzun tam kısım: değişiklik reddedilir.
        let integerDigits = characters.firstIndex(of: ".") ?? characters.count
        if integerDigits > maxIntegerDigits {
            let previous = logical(oldChars[...], separators: separators)
            let restored = format(previous, separators: separators)
            let oldCursor = logical(oldChars[..<prefix], separators: separators).count
            return (restored, displayOffset(forLogical: oldCursor, in: restored, separators: separators))
        }

        let text = format(characters, separators: separators)
        return (text, displayOffset(forLogical: cursor, in: text, separators: separators))
    }

    static func value(of text: String, separators: Separators = .current) -> Double {
        var normalized = String(logical(Array(text)[...], separators: separators))
        if normalized.hasSuffix(".") { normalized.removeLast() }
        guard !normalized.isEmpty else { return 0 }
        return Double(normalized) ?? 0
    }

    /// 0 için boş metin döndürür; ipucu metni ("0,00") görünür kalsın diye.
    static func display(_ value: Double, separators: Separators = .current) -> String {
        guard value != 0 else { return "" }
        let rounded = (value * 100).rounded() / 100
        let raw: String
        if rounded == rounded.rounded(), abs(rounded) < 1e15 {
            raw = String(Int64(rounded))
        } else {
            raw = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), rounded)
        }
        return format(Array(raw), separators: separators)
    }

    // MARK: - Yardımcılar

    /// Biçimli metni rakamlara ve "." ondalık işaretine indirger.
    private static func logical(_ characters: ArraySlice<Character>, separators: Separators) -> [Character] {
        characters.compactMap { character in
            if character.isASCII, character.isNumber { return character }
            if character == separators.decimal { return "." }
            return nil
        }
    }

    /// Kullanıcının yazdığı/yapıştırdığı metin. Tek başına yazılan "," ya da "."
    /// her zaman ondalık sayılır. Yapıştırılan "1.250,50" gibi metinde yalnızca
    /// ardından en fazla 2 rakam gelen son ayırıcı ondalıktır.
    private static func interpret(_ characters: ArraySlice<Character>, separators: Separators) -> [Character] {
        let isSeparator: (Character) -> Bool = { $0 == "," || $0 == "." || $0 == separators.decimal || $0 == separators.grouping }
        let lastSeparator = characters.lastIndex(where: isSeparator)
        var result: [Character] = []
        for index in characters.indices {
            let character = characters[index]
            if character.isASCII, character.isNumber {
                result.append(character)
            } else if isSeparator(character), index == lastSeparator {
                let digitsAfter = characters[characters.index(after: index)...].filter { $0.isNumber }.count
                if digitsAfter <= 2 { result.append(".") }
            }
        }
        return result
    }

    /// Tek ondalık işareti, baştaki sıfırlar ve en fazla 2 ondalık hane.
    private static func normalize(_ characters: inout [Character], cursor: inout Int) {
        // Yalnızca ilk ondalık işareti kalır.
        var seenDecimal = false
        var index = 0
        while index < characters.count {
            if characters[index] == "." {
                if seenDecimal {
                    characters.remove(at: index)
                    if index < cursor { cursor -= 1 }
                    continue
                }
                seenDecimal = true
            }
            index += 1
        }
        // ",5" → "0,5"
        if characters.first == "." {
            characters.insert("0", at: 0)
            cursor += 1
        }
        // "08" → "8". Tek başına "0" ve "0,5" olduğu gibi kalır.
        while characters.count > 1, characters[0] == "0", characters[1] != "." {
            characters.removeFirst()
            if cursor > 0 { cursor -= 1 }
        }
        // En fazla 2 ondalık hane.
        if let dot = characters.firstIndex(of: "."), characters.count - dot - 1 > 2 {
            characters.removeSubrange((dot + 3)...)
        }
        cursor = min(max(cursor, 0), characters.count)
    }

    /// Mantıksal metne binlik ayırıcıları ve dilin ondalık ayırıcısını ekler.
    private static func format(_ characters: [Character], separators: Separators) -> String {
        guard !characters.isEmpty else { return "" }
        let dot = characters.firstIndex(of: ".")
        let integer = characters[..<(dot ?? characters.count)]
        var grouped: [Character] = []
        for (offset, digit) in integer.enumerated() {
            if offset > 0, (integer.count - offset) % 3 == 0 { grouped.append(separators.grouping) }
            grouped.append(digit)
        }
        if let dot {
            grouped.append(separators.decimal)
            grouped.append(contentsOf: characters[(dot + 1)...])
        }
        return String(grouped)
    }

    /// Mantıksal konumu (binlik ayırıcılar hariç) biçimli metindeki ofsete çevirir.
    private static func displayOffset(forLogical logicalOffset: Int, in text: String, separators: Separators) -> Int {
        guard logicalOffset > 0 else { return 0 }
        var count = 0
        for (offset, character) in text.enumerated() where character != separators.grouping {
            count += 1
            if count == logicalOffset { return offset + 1 }
        }
        return text.count
    }
}
