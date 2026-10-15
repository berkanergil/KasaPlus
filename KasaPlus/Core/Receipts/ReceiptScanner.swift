import Foundation
import UIKit
@preconcurrency import Vision

/// Fişten okunan bilgiler. Bulunamayan alanlar `nil` kalır.
struct ReceiptScanResult: Equatable, Sendable {
    var amount: Double?
    var date: Date?
    /// Genellikle fişin ilk satırı (mağaza adı) — not alanına önerilir.
    var merchant: String?
}

/// Fiş fotoğrafını küçültür ve cihazda (Vision) metin tanıma ile tutar,
/// tarih ve mağaza adını çıkarır. İnternet gerekmez.
enum ReceiptScanner {

    /// Fotoğrafı en fazla 1600 px kenara indirip JPEG'e çevirir (≈200–400 KB).
    static func compressedJPEG(from image: UIImage, maxDimension: CGFloat = 1600, quality: CGFloat = 0.6) -> Data? {
        let longest = max(image.size.width, image.size.height)
        let scale = longest > maxDimension ? maxDimension / longest : 1
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: quality)
    }

    /// Metin tanıma arka planda çalışır.
    static func scan(_ image: UIImage) async -> ReceiptScanResult {
        guard let cgImage = image.cgImage else { return ReceiptScanResult() }
        let lines: [String] = await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let observations = (request.results as? [VNRecognizedTextObservation]) ?? []
                // Yukarıdan aşağıya sıralı satırlar
                let sorted = observations.sorted { $0.boundingBox.maxY > $1.boundingBox.maxY }
                continuation.resume(returning: sorted.compactMap { $0.topCandidates(1).first?.string })
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["tr-TR", "en-US"]
            request.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: image.cgOrientation)
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try handler.perform([request])
                } catch {
                    continuation.resume(returning: [])
                }
            }
        }
        return ReceiptParser.parse(lines: lines)
    }
}

/// Fiş metnini yorumlayan saf fonksiyonlar (birim testi kolay).
enum ReceiptParser {

    /// Toplam satırını belirten sözcükler (büyük/küçük harf duyarsız).
    private static let totalKeywords = ["genel toplam", "toplam", "total", "tutar", "ödenecek", "odenecek"]
    /// Toplam sanılmaması gereken satırlar.
    private static let excludedKeywords = ["kdv", "topkdv", "vat", "tax", "para üstü", "nakit", "change", "ara toplam", "subtotal"]

    static func parse(lines: [String], calendar: Calendar = .turkish) -> ReceiptScanResult {
        var result = ReceiptScanResult()
        result.amount = totalAmount(in: lines)
        result.date = lines.lazy.compactMap { date(in: $0, calendar: calendar) }.first
        result.merchant = lines.lazy
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { line in
                line.count >= 3
                    && line.rangeOfCharacter(from: .letters) != nil
                    && amounts(in: line).isEmpty
                    && date(in: line, calendar: calendar) == nil
            }
        return result
    }

    /// Önce "TOPLAM" içeren satırdaki (ya da hemen altındaki) tutar; yoksa
    /// fişteki en büyük tutar.
    static func totalAmount(in lines: [String]) -> Double? {
        for (index, line) in lines.enumerated() {
            let lowered = line.lowercased(with: Locale(identifier: "tr_TR"))
            guard totalKeywords.contains(where: lowered.contains),
                  !excludedKeywords.contains(where: lowered.contains)
            else { continue }
            if let value = amounts(in: line).max() { return value }
            if index + 1 < lines.count, let value = amounts(in: lines[index + 1]).max() { return value }
        }
        return lines.flatMap { amounts(in: $0) }.max()
    }

    /// Satırdaki para tutarları: "1.250,50", "1,250.50", "250,00", "*250,00".
    /// Ondalık kısmı olmayan sayılar (fiş no, saat) alınmaz.
    static func amounts(in line: String) -> [Double] {
        let pattern = #"(?<![\d.,])(\d{1,3}(?:[.,\s]\d{3})*|\d+)([.,])(\d{2})(?!\d)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(line.startIndex..., in: line)
        return regex.matches(in: line, range: range).compactMap { match in
            guard let integerRange = Range(match.range(at: 1), in: line),
                  let fractionRange = Range(match.range(at: 3), in: line)
            else { return nil }
            let integer = line[integerRange].filter(\.isNumber)
            return Double("\(integer).\(line[fractionRange])")
        }
    }

    /// "05.10.2026", "05/10/2026", "2026-10-05", "05.10.26"
    static func date(in line: String, calendar: Calendar = .turkish) -> Date? {
        let patterns: [(String, (Int, Int, Int))] = [
            (#"(\d{4})[-./](\d{1,2})[-./](\d{1,2})"#, (3, 2, 1)),
            (#"(\d{1,2})[./-](\d{1,2})[./-](\d{4})"#, (1, 2, 3)),
            (#"(\d{1,2})[./-](\d{1,2})[./-](\d{2})(?!\d)"#, (1, 2, 3)),
        ]
        for (pattern, order) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line))
            else { continue }
            func group(_ index: Int) -> Int? {
                Range(match.range(at: index), in: line).flatMap { Int(line[$0]) }
            }
            guard let day = group(order.0), let month = group(order.1), var year = group(order.2),
                  (1...31).contains(day), (1...12).contains(month)
            else { continue }
            if year < 100 { year += 2000 }
            var components = DateComponents()
            components.year = year
            components.month = month
            components.day = day
            components.hour = 12
            if let date = calendar.date(from: components) { return date }
        }
        return nil
    }
}

private extension UIImage {
    var cgOrientation: CGImagePropertyOrientation {
        switch imageOrientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}
