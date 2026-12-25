import Foundation

/// Offline Pāli–Myanmar–English doctrinal reference entry for Dhamma study.
public struct DhammaGlossaryEntry: Identifiable, Equatable, Hashable, Codable, Sendable {
    public let id: String
    public let pali: String
    public let myanmar: String
    public let english: String
    public let definition: String
    public let aliases: [String]

    public init(
        id: String,
        pali: String,
        myanmar: String,
        english: String,
        definition: String,
        aliases: [String] = []
    ) {
        self.id = id
        self.pali = pali
        self.myanmar = myanmar
        self.english = english
        self.definition = definition
        self.aliases = aliases
    }
}

/// Time-aligned transcript segment generated on-device for offline MP3 talks.
public struct TranscriptSegment: Identifiable, Equatable, Hashable, Codable, Sendable {
    public let id: String
    public let startTime: Double
    public let endTime: Double
    public let text: String

    public init(id: String = UUID().uuidString.lowercased(), startTime: Double, endTime: Double, text: String) {
        self.id = id
        self.startTime = max(0, startTime)
        self.endTime = max(startTime, endTime)
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum DhammaGlossary {
    public static let entries: [DhammaGlossaryEntry] = [
        DhammaGlossaryEntry(
            id: "anicca", pali: "Anicca", myanmar: "အနိစ္စ", english: "Impermanence",
            definition: "The characteristic of all conditioned phenomena arising, changing, and passing away without permanence.",
            aliases: ["impermanent", "inconstancy"]
        ),
        DhammaGlossaryEntry(
            id: "dukkha", pali: "Dukkha", myanmar: "ဒုက္ခ", english: "Unsatisfactoriness / Suffering",
            definition: "The inherent stress, vulnerability, or inability of conditioned experience to provide lasting satisfaction.",
            aliases: ["suffering", "stress"]
        ),
        DhammaGlossaryEntry(
            id: "anatta", pali: "Anatta", myanmar: "အနတ္တ", english: "Non-self",
            definition: "The truth that no phenomenon—bodily or mental—constitutes an independent, permanent self or soul.",
            aliases: ["not-self", "non-self"]
        ),
        DhammaGlossaryEntry(
            id: "vipassana", pali: "Vipassanā", myanmar: "ဝိပဿနာ", english: "Insight",
            definition: "Direct meditative seeing into the true nature of mind and matter as impermanent, stressful, and non-self.",
            aliases: ["vipassana", "insight meditation"]
        ),
        DhammaGlossaryEntry(
            id: "samatha", pali: "Samatha", myanmar: "သမထ", english: "Calm / Tranquility",
            definition: "Concentration practice that quiets the mind and develops collectedness (samādhi).",
            aliases: ["tranquility", "calm"]
        ),
        DhammaGlossaryEntry(
            id: "sati", pali: "Sati", myanmar: "သတိ", english: "Mindfulness",
            definition: "Clear, non-reactive presence and remembrance of what is occurring in the body, feelings, mind, and dhammas.",
            aliases: ["mindfulness", "awareness"]
        ),
        DhammaGlossaryEntry(
            id: "satipatthana", pali: "Satipaṭṭhāna", myanmar: "သတိပဋ္ဌာန်", english: "Foundations of Mindfulness",
            definition: "The four establishments of mindfulness: body (kāya), feelings (vedanā), "
                + "mind (citta), and mental qualities (dhamma).",
            aliases: ["satipatthana", "mahasatipatthana"]
        ),
        DhammaGlossaryEntry(
            id: "paticcasamuppada", pali: "Paṭiccasamuppāda", myanmar: "ပဋိစ္စသမုပ္ပါဒ်", english: "Dependent Origination",
            definition: "The twelve-link causal sequence explaining how ignorance and craving perpetuate suffering and becoming.",
            aliases: ["paticcasamuppada", "dependent origination"]
        ),
        DhammaGlossaryEntry(
            id: "vedana", pali: "Vedanā", myanmar: "ဝေဒနာ", english: "Feeling Tone",
            definition: "The pleasant, unpleasant, or neutral affective tone accompanying every contact of sense and mind.",
            aliases: ["vedana", "sensation", "feeling"]
        ),
        DhammaGlossaryEntry(
            id: "citta", pali: "Citta", myanmar: "စိတ်", english: "Mind / Consciousness",
            definition: "Knowing consciousness together with its shifting states; contemplated directly in cittānupassanā.",
            aliases: ["cittanupassana", "mind"]
        ),
        DhammaGlossaryEntry(
            id: "nama-rupa", pali: "Nāma-Rūpa", myanmar: "နာမ်ရုပ်", english: "Mind and Matter",
            definition: "The psycho-physical totality of experience: mental phenomena (nāma) and physical form (rūpa).",
            aliases: ["namarupa", "mind-body"]
        ),
        DhammaGlossaryEntry(
            id: "tanha", pali: "Taṇhā", myanmar: "တဏှာ", english: "Craving",
            definition: "Thirst or longing for sensual pleasure, existence, or non-existence; the proximate cause of suffering.",
            aliases: ["tanha", "craving"]
        ),
        DhammaGlossaryEntry(
            id: "upadana", pali: "Upādāna", myanmar: "ဥပါဒါန်", english: "Clinging / Grasping",
            definition: "Intensified attachment to pleasures, views, rules/observances, or notions of self.",
            aliases: ["upadana", "clinging"]
        ),
        DhammaGlossaryEntry(
            id: "avijja", pali: "Avijjā", myanmar: "အဝိဇ္ဇာ", english: "Ignorance",
            definition: "Not-knowing of the Four Noble Truths and the three characteristics of existence.",
            aliases: ["avijja", "ignorance"]
        ),
        DhammaGlossaryEntry(
            id: "khandha", pali: "Khandha", myanmar: "ခန္ဓာ", english: "Five Aggregates",
            definition: "Form, feeling, perception, mental formations, and consciousness comprising conditioned living experience.",
            aliases: ["aggregates", "khandhas"]
        ),
        DhammaGlossaryEntry(
            id: "metta", pali: "Mettā", myanmar: "မေတ္တာ", english: "Loving-Kindness",
            definition: "Unconditional goodwill and friendliness toward oneself and all beings without partiality.",
            aliases: ["metta", "loving-kindness", "loving kindness"]
        ),
        DhammaGlossaryEntry(
            id: "karuna", pali: "Karuṇā", myanmar: "ကရုဏာ", english: "Compassion",
            definition: "The heart's wish for beings to be free from suffering and its causes.",
            aliases: ["karuna", "compassion"]
        ),
        DhammaGlossaryEntry(
            id: "mudita", pali: "Muditā", myanmar: "မုဒိတာ", english: "Appreciative Joy",
            definition: "Gladness in the well-being, wholesome success, and good fortune of others.",
            aliases: ["mudita", "sympathetic joy"]
        ),
        DhammaGlossaryEntry(
            id: "upekkha", pali: "Upekkhā", myanmar: "ဥပေက္ခာ", english: "Equanimity",
            definition: "Balanced steadiness of mind free from clinging or aversion in the face of changing conditions.",
            aliases: ["upekkha", "equanimity"]
        ),
        DhammaGlossaryEntry(
            id: "abhidhamma", pali: "Abhidhamma", myanmar: "အဘိဓမ္မာ", english: "Higher Teaching",
            definition: "Analytical Theravāda mapping of consciousness, mental factors, matter, "
                + "and Nibbāna with their conditional relations.",
            aliases: ["abhidhamma", "cetasika"]
        ),
        DhammaGlossaryEntry(
            id: "samadhi", pali: "Samādhi", myanmar: "သမာဓိ", english: "Concentration",
            definition: "Unified steadiness of mind supporting clarity and insight into present-moment experience.",
            aliases: ["samadhi", "collectedness"]
        ),
        DhammaGlossaryEntry(
            id: "panna", pali: "Paññā", myanmar: "ပညာ", english: "Wisdom",
            definition: "Liberating discernment that penetrates conditioned reality and sees the path to cessation.",
            aliases: ["panna", "wisdom", "insight"]
        ),
        DhammaGlossaryEntry(
            id: "sila", pali: "Sīla", myanmar: "သီလ", english: "Virtue / Ethics",
            definition: "Wholesome conduct of speech, action, and livelihood that steadies the mind for meditation.",
            aliases: ["sila", "ethics", "morality"]
        ),
        DhammaGlossaryEntry(
            id: "kamma", pali: "Kamma", myanmar: "ကံ", english: "Intentional Action",
            definition: "Volitional actions of body, speech, and mind (cetanā) and their lawful moral consequences.",
            aliases: ["karma", "kamma", "cetana"]
        ),
        DhammaGlossaryEntry(
            id: "nibbana", pali: "Nibbāna", myanmar: "နိဗ္ဗာန်", english: "Liberation / Unbinding",
            definition: "The unconditioned peace reached with the final extinguishing of greed, hatred, and delusion.",
            aliases: ["nirvana", "nibbana"]
        ),
        DhammaGlossaryEntry(
            id: "anapanasati", pali: "Ānāpānasati", myanmar: "အာနာပါနဿတိ", english: "Mindfulness of Breathing",
            definition: "Cultivating calm and insight through steady awareness of the natural in-breath and out-breath.",
            aliases: ["anapana", "breathing"]
        ),
        DhammaGlossaryEntry(
            id: "jhana", pali: "Jhāna", myanmar: "ဈာန်", english: "Meditative Absorption",
            definition: "Refined stages of deep unification and stillness developed through Samatha meditation.",
            aliases: ["jhana", "absorption"]
        ),
        DhammaGlossaryEntry(
            id: "patthana", pali: "Paṭṭhāna", myanmar: "ပဋ္ဌာန်း", english: "Conditional Relations",
            definition: "The seventh book of the Abhidhamma detailing the 24 modes of conditionality (paccaya).",
            aliases: ["patthana", "paccaya"]
        ),
        DhammaGlossaryEntry(
            id: "sankhara", pali: "Saṅkhāra", myanmar: "သင်္ခါရ", english: "Formations",
            definition: "Volitional impulses or conditioned phenomena arising from causes and destined to pass away.",
            aliases: ["sankhara", "formations"]
        ),
        DhammaGlossaryEntry(
            id: "kilesa", pali: "Kilesa", myanmar: "ကိလေသာ", english: "Defilements",
            definition: "Unwholesome mental states—such as greed, aversion, and delusion—that agitate and cloud awareness.",
            aliases: ["kilesa", "defilements"]
        ),
        DhammaGlossaryEntry(
            id: "bojjhanga", pali: "Bojjhaṅga", myanmar: "ဗောဇ္ဈင်", english: "Factors of Awakening",
            definition: "Mindfulness, investigation, energy, joy, tranquility, concentration, and equanimity.",
            aliases: ["bojjhanga", "awakening"]
        ),
        DhammaGlossaryEntry(
            id: "magga", pali: "Magga", myanmar: "မဂ်", english: "Noble Eightfold Path",
            definition: "The integrated path of wisdom, ethics, and meditation leading to the end of suffering.",
            aliases: ["magga", "eightfold path"]
        ),
        DhammaGlossaryEntry(
            id: "dana", pali: "Dāna", myanmar: "ဒါန", english: "Generosity",
            definition: "Wholehearted giving that loosens stinginess and cultivates a spacious, joyful heart.",
            aliases: ["dana", "generosity"]
        ),
        DhammaGlossaryEntry(
            id: "yoniso", pali: "Yoniso Manasikāra", myanmar: "ယောနိသောမနသိကာရ", english: "Wise Attention",
            definition: "Attending to experience from its root causes in a way that nurtures wholesome qualities and insight.",
            aliases: ["yoniso", "wise attention"]
        ),
    ]

    public static func search(_ rawQuery: String) -> [DhammaGlossaryEntry] {
        let query = MyanmarText.normalize(rawQuery).lowercased()
        guard !query.isEmpty else { return entries }
        return entries.filter { entry in
            entry.pali.lowercased().contains(query)
                || entry.myanmar.contains(query)
                || entry.english.lowercased().contains(query)
                || entry.definition.lowercased().contains(query)
                || entry.aliases.contains(where: { $0.lowercased().contains(query) })
        }
    }

    public static func matchingTerms(in text: String) -> [DhammaGlossaryEntry] {
        let normalized = MyanmarText.normalize(text).lowercased()
        guard !normalized.isEmpty else { return [] }
        return entries.filter { entry in
            normalized.contains(entry.myanmar)
                || normalized.contains(entry.id)
                || normalized.contains(entry.pali.lowercased())
                || entry.aliases.contains(where: { normalized.contains($0.lowercased()) })
        }
    }
}
