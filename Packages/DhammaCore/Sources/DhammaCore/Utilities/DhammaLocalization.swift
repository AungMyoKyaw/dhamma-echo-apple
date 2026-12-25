import Foundation

/// Deterministic bilingual (`en` / `my`) localization helper for `DhammaCore` labels.
/// Resolves strings explicitly against the supplied `Locale` instead of relying on host `Bundle.main`.
public enum DhammaLocalization {
    public static func isMyanmar(_ locale: Locale) -> Bool {
        let code = locale.language.languageCode?.identifier ?? locale.identifier
        return code.lowercased().hasPrefix("my")
    }

    public static func text(_ english: String, my myanmar: String, locale: Locale) -> String {
        isMyanmar(locale) ? myanmar : english
    }

    public static func formatMinutes(_ minutes: Int, locale: Locale) -> String {
        isMyanmar(locale) ? "\(minutes) မိနစ်" : "\(minutes) min"
    }

    public static func formatSyncedTime(_ date: Date, locale: Locale) -> String {
        let timeString = date.formatted(date: .omitted, time: .shortened)
        return isMyanmar(locale)
            ? "ချိတ်ဆက်ပြီး \(timeString)"
            : "Synced \(timeString)"
    }

    public static func formatSyncError(_ message: String, locale: Locale) -> String {
        isMyanmar(locale)
            ? "ချိတ်ဆက်မှု ရပ်တန့်ထားသည်: \(message)"
            : "Sync paused: \(message)"
    }
}
