import Foundation

public enum MyanmarText {
    /// Returns true when the scalar belongs to the Myanmar Unicode block (or Myanmar Extended-B).
    public static func isMyanmarScalar(_ scalar: UnicodeScalar) -> Bool {
        let value = scalar.value
        return (0x1000...0x109F).contains(value) || (0xAA60...0xAA7F).contains(value)
    }

    /// Returns true when the scalar is a Myanmar combining mark (dependent vowel, medial, virama/asat, or tone sign).
    public static func isMyanmarCombiningScalar(_ scalar: UnicodeScalar) -> Bool {
        let value = scalar.value
        return (0x102B...0x103F).contains(value)
            || (0x1056...0x1059).contains(value)
            || (0x105E...0x1060).contains(value)
            || (0x1062...0x1064).contains(value)
            || (0x1067...0x106D).contains(value)
            || (0x1071...0x1074).contains(value)
            || (0x1082...0x108D).contains(value)
            || value == 0x108F
            || (0x109A...0x109D).contains(value)
    }

    /// Returns true when `text` contains any Myanmar script scalar.
    public static func containsMyanmarScript(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isMyanmarScalar)
    }

    /// Strips zero-width formatting characters, collapses consecutive whitespace,
    /// and removes erroneous spaces immediately before Myanmar combining marks.
    public static func normalize(_ raw: String) -> String {
        var result = String()
        result.reserveCapacity(raw.count)
        var previousWasSpace = true
        var lastNonSpaceScalar: UnicodeScalar?

        for scalar in raw.unicodeScalars {
            switch scalar.value {
            case 0x200B, 0xFEFF, 0x00AD:
                continue
            default:
                break
            }

            if scalar.properties.isWhitespace {
                if !previousWasSpace {
                    result.append(" ")
                    previousWasSpace = true
                }
            } else {
                if previousWasSpace,
                   result.hasSuffix(" "),
                   isMyanmarCombiningScalar(scalar),
                   let prev = lastNonSpaceScalar,
                   isMyanmarScalar(prev) {
                    result.removeLast()
                }
                result.unicodeScalars.append(scalar)
                previousWasSpace = false
                lastNonSpaceScalar = scalar
            }
        }

        if result.hasSuffix(" ") {
            result.removeLast()
        }
        return result
    }

    public static func normalizedOr(_ raw: String, fallback: String) -> String {
        let cleaned = normalize(raw)
        return cleaned.isEmpty ? fallback : cleaned
    }

    public static func optionalNormalized(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let cleaned = normalize(raw)
        return cleaned.isEmpty ? nil : cleaned
    }

    private enum SortToken: Equatable {
        case number(UInt64, Int)
        case text(String)
    }

    private static func asciiDigitValue(_ scalar: UnicodeScalar) -> UInt64? {
        let v = scalar.value
        if v >= 0x30 && v <= 0x39 {
            return UInt64(v - 0x30)
        }
        if v >= 0x1040 && v <= 0x1049 {
            return UInt64(v - 0x1040)
        }
        return nil
    }

    private static func tokenizeNatural(_ input: String) -> [SortToken] {
        var tokens: [SortToken] = []
        let scalars = Array(input.unicodeScalars)
        var index = 0

        while index < scalars.count {
            if asciiDigitValue(scalars[index]) != nil {
                var value: UInt64 = 0
                var length = 0
                while index < scalars.count, let digit = asciiDigitValue(scalars[index]) {
                    let (multiplied, overflowMul) = value.multipliedReportingOverflow(by: 10)
                    if overflowMul {
                        value = .max
                    } else {
                        let (added, overflowAdd) = multiplied.addingReportingOverflow(digit)
                        value = overflowAdd ? .max : added
                    }
                    length += 1
                    index += 1
                }
                tokens.append(.number(value, length))
            } else {
                var buffer = String()
                while index < scalars.count && asciiDigitValue(scalars[index]) == nil {
                    buffer.unicodeScalars.append(scalars[index])
                    index += 1
                }
                tokens.append(.text(buffer.lowercased()))
            }
        }
        return tokens
    }

    /// Natural comparison supporting both ASCII (`0-9`) and Myanmar (`၀-၉`) numerals.
    public static func naturalCompare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let leftTokens = tokenizeNatural(lhs)
        let rightTokens = tokenizeNatural(rhs)

        for (left, right) in zip(leftTokens, rightTokens) {
            switch (left, right) {
            case let (.number(lv, ll), .number(rv, rl)):
                if lv != rv { return lv < rv ? .orderedAscending : .orderedDescending }
                if ll != rl { return ll < rl ? .orderedAscending : .orderedDescending }
            case let (.text(lt), .text(rt)):
                if lt != rt { return lt < rt ? .orderedAscending : .orderedDescending }
            case (.number, .text):
                return .orderedAscending
            case (.text, .number):
                return .orderedDescending
            }
        }

        if leftTokens.count != rightTokens.count {
            return leftTokens.count < rightTokens.count ? .orderedAscending : .orderedDescending
        }
        if lhs == rhs { return .orderedSame }
        return lhs < rhs ? .orderedAscending : .orderedDescending
    }

    public static func naturalSortAscending(_ lhs: String, _ rhs: String) -> Bool {
        naturalCompare(lhs, rhs) == .orderedAscending
    }

    public static func truncateGraphemes(_ input: String, maxLength: Int) -> String {
        guard maxLength > 0 else { return "" }
        if input.count <= maxLength {
            return input
        }
        let keep = max(0, maxLength - 1)
        return String(input.prefix(keep)) + "…"
    }

    /// Computes a deterministic 1-2 character monogram for teacher seal avatars.
    public static func teacherMonogram(_ name: String) -> String {
        let cleaned = normalize(name)
        let parts = cleaned.split(separator: " ").filter { !$0.isEmpty }
        if parts.count >= 2,
           let first = parts[0].first,
           let second = parts[1].first {
            return String([first, second]).uppercased()
        }
        if let first = cleaned.first {
            return String(first).uppercased()
        }
        return "D"
    }
}

public enum DhammaFormatting {
    public static func formatNumber(_ value: Int) -> String {
        value.formatted(.number.grouping(.automatic))
    }

    public static func formatNumber(_ value: Int64) -> String {
        value.formatted(.number.grouping(.automatic))
    }

    public static func formatDuration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    public static func formatBytes(_ bytes: Int64) -> String {
        let clamped = max(0, bytes)
        let gb = 1_073_741_824.0
        let mb = 1_048_576.0
        let kb = 1_024.0
        let value = Double(clamped)
        if value >= gb {
            return String(format: "%.1f GB", value / gb)
        }
        if value >= mb {
            return String(format: "%.1f MB", value / mb)
        }
        if value >= kb {
            return String(format: "%.0f KB", value / kb)
        }
        return "\(clamped) B"
    }

    public static func formatRate(_ rate: Float) -> String {
        if abs(rate - rate.rounded()) < 0.01 {
            return "\(Int(rate.rounded()))×"
        }
        let tenths = rate * 10
        if abs(tenths - tenths.rounded()) < 0.01 {
            return String(format: "%.1f×", rate)
        }
        return String(format: "%.2f×", rate)
    }
}
