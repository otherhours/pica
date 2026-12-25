import CryptoKit
import Foundation

public struct ParsedCSV: Equatable, Sendable {
  public var headers: [String]
  public var rows: [[String]]
  public var delimiter: Character

  public init(headers: [String], rows: [[String]], delimiter: Character = ",") {
    self.headers = headers
    self.rows = rows
    self.delimiter = delimiter
  }

  public var headerFingerprint: String {
    CSVParser.fingerprint(headers: headers)
  }
}

public enum CSVError: Error, LocalizedError, Equatable {
  case unreadableEncoding
  case emptyFile
  case invalidColumnMapping(String)

  public var errorDescription: String? {
    switch self {
    case .unreadableEncoding:
      return "Could not decode the file as UTF-8, Windows-1252, or ISO Latin-1 text."
    case .emptyFile:
      return "The CSV file appears to be empty."
    case .invalidColumnMapping(let detail):
      return "Invalid column mapping: \(detail)"
    }
  }
}

public enum CSVParser {
  public static func sha256Hex(of data: Data) -> String {
    let digest = SHA256.hash(data: data)
    return digest.map { String(format: "%02x", $0) }.joined()
  }

  public static func decodeText(from data: Data) throws -> String {
    if var text = String(data: data, encoding: .utf8) {
      if text.hasPrefix("\u{FEFF}") {
        text.removeFirst()
      }
      return text
    }
    if let text = String(data: data, encoding: .windowsCP1252) {
      return text
    }
    if let text = String(data: data, encoding: .isoLatin1) {
      return text
    }
    throw CSVError.unreadableEncoding
  }

  /// Strict RFC-4180 parser handling quoted commas, escaped double quotes (`""`),
  /// multiline quoted values, CRLF/CR/LF line endings, and optional leading preamble rows.
  public static func parse(
    data: Data,
    skipRows: Int = 0,
    delimiter: Character? = nil
  ) throws -> ParsedCSV {
    let text = try decodeText(from: data)
    return try parse(string: text, skipRows: skipRows, delimiter: delimiter)
  }

  public static func parse(
    string: String,
    skipRows: Int = 0,
    delimiter: Character? = nil
  ) throws -> ParsedCSV {
    let chosenDelimiter = delimiter ?? detectDelimiter(in: string)
    let rawRows = tokenize(string, delimiter: chosenDelimiter)
      .filter { row in row.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }

    let startIndex = max(0, min(skipRows, rawRows.count))
    guard startIndex < rawRows.count else {
      throw CSVError.emptyFile
    }

    let headerRow = rawRows[startIndex].map {
      $0.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let dataRows = rawRows.dropFirst(startIndex + 1).map { row -> [String] in
      if row.count == headerRow.count {
        return row
      } else if row.count < headerRow.count {
        return row + Array(repeating: "", count: headerRow.count - row.count)
      } else {
        return Array(row.prefix(headerRow.count))
      }
    }

    return ParsedCSV(headers: headerRow, rows: Array(dataRows), delimiter: chosenDelimiter)
  }

  public static func fingerprint(headers: [String]) -> String {
    let normalized = headers
      .map { header -> String in
        header
          .lowercased()
          .trimmingCharacters(in: .whitespacesAndNewlines)
          .components(separatedBy: CharacterSet.alphanumerics.inverted)
          .filter { !$0.isEmpty }
          .joined(separator: "_")
      }
      .filter { !$0.isEmpty }
      .sorted()
      .joined(separator: "|")
    let digest = SHA256.hash(data: Data(normalized.utf8))
    return digest.prefix(12).map { String(format: "%02x", $0) }.joined()
  }

  public static func suggestProfile(
    headers: [String],
    sampleRows: [[String]],
    accountKind: AccountKind = .checking,
    suggestedName: String = "New Bank Format"
  ) -> BankProfile {
    func findHeader(matching candidates: [String]) -> String? {
      let lowered = headers.map { ($0, $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)) }
      for candidate in candidates {
        if let exact = lowered.first(where: { $0.1 == candidate }) {
          return exact.0
        }
      }
      for candidate in candidates {
        if let partial = lowered.first(where: { $0.1.contains(candidate) }) {
          return partial.0
        }
      }
      return nil
    }

    let dateCol = findHeader(matching: [
      "posting date", "posted date", "transaction date", "trans date", "date", "posted",
    ]) ?? headers.first ?? ""

    let descCol = findHeader(matching: [
      "description", "merchant", "payee", "name", "memo", "details", "narrative",
    ]) ?? headers.dropFirst().first ?? dateCol

    let debitCol = findHeader(matching: ["debit", "withdrawal", "outflow", "charge"])
    let creditCol = findHeader(matching: ["credit", "deposit", "inflow", "payment"])
    let amountCol = (debitCol != nil && creditCol != nil)
      ? nil
      : findHeader(matching: ["amount", "amt", "total", "value"])

    let catCol = findHeader(matching: ["category", "type"])

    // Sample dates for format detection
    var dateSamples: [String] = []
    if let idx = headers.firstIndex(of: dateCol) {
      dateSamples = sampleRows.prefix(12).compactMap { row in
        idx < row.count ? row[idx] : nil
      }
    }
    let detectedFormat = DateHelpers.detectDateFormat(from: dateSamples)

    // Infer sign convention conservatively from account kind, filename hints, and sample polarity shape.
    var convention: SignConvention = .positiveIsInflow
    if let amtCol = amountCol, let idx = headers.firstIndex(of: amtCol) {
      let parsed = sampleRows.compactMap { row in
        idx < row.count ? MoneyFormatter.parseCents(row[idx]) : nil
      }.filter { $0 != 0 }
      let positives = parsed.filter { $0 > 0 }
      let negatives = parsed.filter { $0 < 0 }
      let lowerName = suggestedName.lowercased()
      let nameSuggestsCard = lowerName.contains("credit")
        || lowerName.contains("card")
        || lowerName.contains("visa")
        || lowerName.contains("mastercard")
        || lowerName.contains("amex")
        || lowerName.contains("chase")
        || lowerName.contains("-cc")
        || lowerName.hasSuffix("cc")

      if accountKind == .credit && positives.count > negatives.count {
        convention = .positiveIsOutflow
      } else if !positives.isEmpty && !negatives.isEmpty {
        let posAvg = Double(positives.reduce(0, +)) / Double(positives.count)
        let negAvg = Double(negatives.map { abs($0) }.reduce(0, +)) / Double(negatives.count)
        // Classic credit card export shape: many small positive charges vs. fewer large negative payments.
        if (nameSuggestsCard && positives.count >= negatives.count)
          || (positives.count >= negatives.count * 3 && negAvg >= posAvg * 2.5) {
          convention = .positiveIsOutflow
        }
      }
    }

    return BankProfile(
      name: suggestedName,
      headerFingerprint: fingerprint(headers: headers),
      dateColumn: dateCol,
      dateFormat: detectedFormat,
      descriptionColumn: descCol,
      amountColumn: amountCol,
      debitColumn: (debitCol != nil && creditCol != nil) ? debitCol : nil,
      creditColumn: (debitCol != nil && creditCol != nil) ? creditCol : nil,
      categoryHintColumn: catCol,
      signConvention: convention,
      skipRows: 0
    )
  }

  private static func detectDelimiter(in text: String) -> Character {
    let firstLines = text
      .split(whereSeparator: { $0.isNewline })
      .prefix(5)
      .joined(separator: "\n")
    let candidates: [Character] = [",", ";", "\t"]
    var best: Character = ","
    var bestScore = -1

    for cand in candidates {
      let count = firstLines.filter { $0 == cand }.count
      if count > bestScore {
        bestScore = count
        best = cand
      }
    }
    return best
  }

  private static func tokenize(_ text: String, delimiter: Character) -> [[String]] {
    var rows: [[String]] = []
    var currentRow: [String] = []
    var field = ""
    var inQuotes = false

    let chars = Array(text)
    var i = 0
    while i < chars.count {
      let ch = chars[i]

      if inQuotes {
        if ch == "\"" {
          if i + 1 < chars.count && chars[i + 1] == "\"" {
            field.append("\"")
            i += 2
            continue
          } else {
            inQuotes = false
            i += 1
            continue
          }
        } else {
          field.append(ch)
          i += 1
          continue
        }
      }

      if ch == "\"" && field.isEmpty {
        inQuotes = true
        i += 1
      } else if ch == delimiter {
        currentRow.append(field)
        field = ""
        i += 1
      } else if ch == "\r\n" || ch == "\n" || ch == "\r" {
        currentRow.append(field)
        rows.append(currentRow)
        currentRow = []
        field = ""
        i += 1
      } else {
        field.append(ch)
        i += 1
      }
    }

    if !field.isEmpty || !currentRow.isEmpty {
      currentRow.append(field)
      rows.append(currentRow)
    }

    return rows
  }
}
