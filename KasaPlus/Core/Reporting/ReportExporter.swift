import Foundation
import UIKit

/// Raporlar ekranındaki dönemi CSV (Excel) ve PDF olarak dışa aktarır.
/// Dosyalar geçici klasöre yazılır ve paylaşma ekranıyla gönderilir.
@MainActor
enum ReportExporter {

    struct Content {
        let profileName: String?
        let range: PeriodRange
        let currency: Currency
        let summary: PeriodSummary
        let expenseBreakdown: [CategoryBreakdownItem]
        let transactions: [FinanceTransaction]
        let categoryName: (UUID) -> String
    }

    // MARK: - CSV

    /// Türkçe Excel'in doğrudan açabilmesi için ondalık ayırıcı virgülse alanlar
    /// noktalı virgülle ayrılır; dosya UTF-8 BOM ile başlar.
    static func csv(_ content: Content) throws -> URL {
        let decimal = Formatters.locale.decimalSeparator ?? ","
        let separator = decimal == "," ? ";" : ","
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm"

        func field(_ value: String) -> String {
            guard value.contains(separator) || value.contains("\"") || value.contains("\n") else { return value }
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        func number(_ value: Double) -> String {
            String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
                .replacingOccurrences(of: ".", with: decimal)
        }

        var lines: [String] = []
        lines.append([
            L10n.text("Tarih"), L10n.text("Tür"), L10n.text("Kategori"), L10n.text("Tutar"),
            L10n.text("Para birimi"), L10n.text("Ödeme Yöntemi"),
            L10n.text("Not"), L10n.text("Fiş"),
        ].map(field).joined(separator: separator))

        for item in content.transactions.sorted(by: { $0.date < $1.date }) {
            lines.append([
                dateFormatter.string(from: item.date),
                item.type.title,
                content.categoryName(item.categoryID),
                number(item.amount * item.type.signMultiplier),
                item.currency.code,
                item.paymentMethod.title,
                item.note ?? "",
                item.hasReceipt ? L10n.text("Var") : "",
            ].map(field).joined(separator: separator))
        }

        let text = "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
        let url = fileURL(for: content, extension: "csv")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    // MARK: - PDF

    static func pdf(_ content: Content) throws -> URL {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842) // A4
        let margin: CGFloat = 40
        let width = page.width - margin * 2
        let renderer = UIGraphicsPDFRenderer(bounds: page)

        let title = UIFont.systemFont(ofSize: 20, weight: .bold)
        let heading = UIFont.systemFont(ofSize: 13, weight: .semibold)
        let body = UIFont.systemFont(ofSize: 10)
        let bodyBold = UIFont.systemFont(ofSize: 10, weight: .semibold)
        let secondary = UIColor.darkGray
        let income = UIColor(red: 0.12, green: 0.55, blue: 0.33, alpha: 1)
        let expense = UIColor(red: 0.80, green: 0.20, blue: 0.22, alpha: 1)

        let data = renderer.pdfData { context in
            var y = margin

            func newPageIfNeeded(_ height: CGFloat) {
                if y + height > page.height - margin {
                    context.beginPage()
                    y = margin
                }
            }
            func draw(_ text: String, font: UIFont, color: UIColor = .black, x: CGFloat, width: CGFloat, alignment: NSTextAlignment = .left) {
                let style = NSMutableParagraphStyle()
                style.alignment = alignment
                style.lineBreakMode = .byTruncatingTail
                (text as NSString).draw(
                    in: CGRect(x: x, y: y, width: width, height: font.lineHeight + 2),
                    withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style]
                )
            }
            func rule() {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: margin, y: y))
                path.addLine(to: CGPoint(x: margin + width, y: y))
                UIColor.lightGray.setStroke()
                path.lineWidth = 0.5
                path.stroke()
            }

            context.beginPage()

            // Başlık
            // Başlık: raporun ait olduğu profil (ör. "Kişisel", "İş").
            draw(content.profileName ?? L10n.text("Rapor"), font: title, x: margin, width: width)
            y += 28
            let subtitle = content.range.title
            draw(subtitle, font: body, color: secondary, x: margin, width: width)
            y += 26

            // Özet
            let money = { (value: Double) in Formatters.money(value, currency: content.currency) }
            let columns: [(String, String, UIColor)] = [
                (L10n.text("Gelir"), money(content.summary.income), income),
                (L10n.text("Gider"), money(content.summary.expense), expense),
                (L10n.text("Net"), Formatters.money(content.summary.net, currency: content.currency, showsSign: true),
                 content.summary.net >= 0 ? income : expense),
            ]
            let columnWidth = width / 3
            for (index, column) in columns.enumerated() {
                draw(column.0, font: body, color: secondary, x: margin + columnWidth * CGFloat(index), width: columnWidth)
            }
            y += 14
            for (index, column) in columns.enumerated() {
                draw(column.1, font: heading, color: column.2, x: margin + columnWidth * CGFloat(index), width: columnWidth)
            }
            y += 30

            // Kategori dağılımı
            if !content.expenseBreakdown.isEmpty {
                draw(L10n.text("Kategori Dağılımı"), font: heading, x: margin, width: width)
                y += 20
                for item in content.expenseBreakdown {
                    newPageIfNeeded(16)
                    draw(item.name, font: body, x: margin, width: width * 0.6)
                    draw(Formatters.percent(item.share * 100), font: body, color: secondary, x: margin + width * 0.6, width: width * 0.15, alignment: .right)
                    draw(money(item.total), font: bodyBold, x: margin + width * 0.75, width: width * 0.25, alignment: .right)
                    y += 15
                }
                y += 16
            }

            // İşlemler
            newPageIfNeeded(40)
            draw(L10n.text("İşlemler"), font: heading, x: margin, width: width)
            y += 20
            let dateFormatter = Formatters.shortDay
            for item in content.transactions.sorted(by: { $0.date < $1.date }) {
                newPageIfNeeded(16)
                draw(dateFormatter.string(from: item.date), font: body, color: secondary, x: margin, width: width * 0.14)
                draw(content.categoryName(item.categoryID), font: body, x: margin + width * 0.14, width: width * 0.28)
                draw(item.note ?? "", font: body, color: secondary, x: margin + width * 0.42, width: width * 0.33)
                draw(
                    Formatters.money(item.amount * item.type.signMultiplier, currency: item.currency, showsSign: true),
                    font: bodyBold,
                    color: item.type == .income ? income : expense,
                    x: margin + width * 0.75, width: width * 0.25, alignment: .right
                )
                y += 15
            }
            y += 8
            newPageIfNeeded(20)
            rule()
            y += 6
            draw(
                L10n.format("%@ tarihinde oluşturuldu.", Formatters.dateTime.string(from: .now)),
                font: body, color: secondary, x: margin, width: width
            )
        }

        let url = fileURL(for: content, extension: "pdf")
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: - Dosya adı

    private static func fileURL(for content: Content, extension fileExtension: String) -> URL {
        let parts = ["Kasa+", content.profileName, content.range.title].compactMap { $0 }
        let name = parts.joined(separator: " ")
            .components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>"))
            .joined(separator: "-")
        return FileManager.default.temporaryDirectory.appendingPathComponent("\(name).\(fileExtension)")
    }
}
