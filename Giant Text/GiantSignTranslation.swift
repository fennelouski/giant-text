#if os(iOS)
import SwiftUI
import Translation
import NaturalLanguage

/// The translation preview never replaces the document or creates history entries.
/// Explicit translation requests may use Apple's download UI. The idle warmer
/// has an entirely separate installed-only path, available from iOS 26.
@MainActor
protocol SignTranslationEngine {
    var canPrewarm: Bool { get }
    func languages() async -> [String]
    func availability(from: String, to: String) async -> SignLanguageStatus
    func translateInstalled(_ text: String, from: String, to: String) async throws -> String
}

enum SignLanguageStatus: String, Equatable {
    case installed, supported, unsupported, unknown
    var title: String {
        switch self {
        case .installed: String(localized: "Ready offline")
        case .supported: String(localized: "Download required")
        case .unsupported: String(localized: "Unavailable for this source")
        case .unknown: String(localized: "Choose source language")
        }
    }
}

@MainActor
struct AppleSignTranslationEngine: SignTranslationEngine {
    var canPrewarm: Bool { if #available(iOS 26.0, *) { true } else { false } }
    private var availability: LanguageAvailability {
        if #available(iOS 26.4, *) { LanguageAvailability(preferredStrategy: .lowLatency) }
        else { LanguageAvailability() }
    }
    func languages() async -> [String] {
        await availability.supportedLanguages.map(\.minimalIdentifier)
    }
    func availability(from: String, to: String) async -> SignLanguageStatus {
        if from == to { return .unsupported }
        switch await availability.status(from: .init(identifier: from), to: .init(identifier: to)) {
        case .installed: return .installed
        case .supported: return .supported
        case .unsupported: return .unsupported
        @unknown default: return .unknown
        }
    }
    func translateInstalled(_ text: String, from: String, to: String) async throws -> String {
        guard #available(iOS 26.0, *) else { throw TranslationError.unsupportedLanguagePairing }
        let source = Locale.Language(identifier: from), target = Locale.Language(identifier: to)
        let session: TranslationSession
        if #available(iOS 26.4, *) {
            session = TranslationSession(installedSource: source, target: target, preferredStrategy: .lowLatency)
        } else {
            session = TranslationSession(installedSource: source, target: target)
        }
        // Apple's installedSource initializer cannot request model downloads.
        guard !session.canRequestDownloads, await session.isReady else { throw TranslationError.notInstalled }
        return try await withTaskCancellationHandler {
            try await SignTextSegments.translate(text, session: session)
        } onCancel: {
            Task { @MainActor in session.cancel() }
        }
    }
}

/// Don't ask a translator to reinterpret a phone number, score, price, line
/// break, leading zero, or whitespace at the edge of a segment.
struct SignTextSegments {
    struct Part { let text: String; let translate: Bool }
    static func split(_ text: String) -> [Part] {
        let pattern = #"\r\n|[\r\n\u0085\u2028\u2029]|[+−-]?[\p{N}]+(?:[.,:/\-–][\p{N}]+)*"#
        let regex = try! NSRegularExpression(pattern: pattern)
        let ns = text as NSString
        var parts: [Part] = []
        func prose(_ value: String) {
            guard !value.isEmpty else { return }
            let start = value.firstIndex(where: { !$0.isWhitespace })
            guard let start, let last = value.lastIndex(where: { !$0.isWhitespace }) else {
                parts.append(.init(text: value, translate: false)); return
            }
            let end = value.index(after: last)
            if start != value.startIndex { parts.append(.init(text: String(value[..<start]), translate: false)) }
            let middle = String(value[start..<end])
            let hasLetters = middle.unicodeScalars.contains { CharacterSet.letters.contains($0) }
            parts.append(.init(text: middle, translate: hasLetters))
            if end != value.endIndex { parts.append(.init(text: String(value[end...]), translate: false)) }
        }
        var cursor = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            prose(ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor)))
            parts.append(.init(text: ns.substring(with: match.range), translate: false))
            cursor = NSMaxRange(match.range)
        }
        prose(ns.substring(from: cursor))
        return parts
    }
    static func reconstruct(_ parts: [Part], translated: [String]) -> String {
        var index = 0
        return parts.map { part in
            guard part.translate, translated.indices.contains(index) else { return part.text }
            defer { index += 1 }
            return translated[index]
        }.joined()
    }
    @MainActor static func translate(_ text: String, session: TranslationSession) async throws -> String {
        let parts = split(text)
        let requests = parts.filter(\.translate).enumerated().map { index, part in
            TranslationSession.Request(sourceText: part.text, clientIdentifier: String(index))
        }
        guard !requests.isEmpty else { return text }
        try Task.checkCancellation()
        let responses = try await session.translations(from: requests)
        try Task.checkCancellation()
        var outputs = [String?](repeating: nil, count: requests.count)
        for response in responses {
            if let id = response.clientIdentifier, let index = Int(id), outputs.indices.contains(index) {
                outputs[index] = response.targetText
            }
        }
        guard outputs.allSatisfy({ $0 != nil }) else { throw TranslationError.internalError }
        return reconstruct(parts, translated: outputs.compactMap { $0 })
    }
}

@MainActor @Observable
final class GiantSignTranslation {
    struct Request: Equatable {
        let id: UUID
        let generation: UUID
        let source: String
        let target: String
        let original: String
    }
    struct Preview: Equatable { let target: String; let text: String }
    private struct Key: Hashable { let generation: UUID; let source: String; let target: String }
    @ObservationIgnored private let engine: any SignTranslationEngine
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var warmTask: Task<Void, Never>?
    @ObservationIgnored private var pickerTask: Task<Void, Never>?
    @ObservationIgnored private var explicitTask: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var cache: [Key: String] = [:]
    @ObservationIgnored private var original = ""
    private(set) var supported: [String] = []
    private(set) var languagesLoaded = false
    private(set) var statuses: [String: SignLanguageStatus] = [:]
    private(set) var detectedSource: String?
    private(set) var manualSource: String?
    private(set) var target: String
    private(set) var preview: Preview?
    private(set) var request: Request?
    private(set) var configuration: TranslationSession.Configuration?
    private(set) var busy = false
    var showingPicker = false
    var error: String?
    var source: String? { manualSource ?? detectedSource }
    var canPrewarm: Bool { engine.canPrewarm }
    var hasTranslatableText: Bool { original.unicodeScalars.contains { CharacterSet.letters.contains($0) } }

    init(engine: (any SignTranslationEngine)? = nil, debounce: Duration = .seconds(2), defaults: UserDefaults = .standard) {
        self.engine = engine ?? AppleSignTranslationEngine(); self.debounce = debounce; self.defaults = defaults
        target = defaults.string(forKey: "giantText.translationTarget") ?? "es"
    }
    func updateOriginal(_ text: String) {
        guard !text.utf8.elementsEqual(original.utf8) else { return }
        original = text; generation = UUID(); cache.removeAll(); preview = nil
        cancelExplicit(); warmTask?.cancel(); pickerTask?.cancel(); statuses = [:]
        detectedSource = Self.detect(text)
        warm()
        if showingPicker { refreshPicker() }
    }
    func restore() { preview = nil; cancelExplicit(); warm() }
    func suspend() { warmTask?.cancel(); pickerTask?.cancel(); cancelExplicit() }
    func resume() { warm(); if showingPicker { refreshPicker() } }
    func chooseSource(_ value: String?) {
        manualSource = value; generation = UUID(); cache.removeAll(); preview = nil
        cancelExplicit(); warmTask?.cancel(); statuses = [:]; warm(); refreshPicker()
    }
    func chooseTarget(_ value: String) {
        target = value; defaults.set(value, forKey: "giantText.translationTarget")
        showingPicker = false
        requestTranslation()
    }
    func showPicker() { showingPicker = true; refreshPicker() }
    func status(_ language: String) -> SignLanguageStatus { statuses[language] ?? .unknown }
    func refreshPicker() {
        pickerTask?.cancel()
        let id = generation, source = source
        pickerTask = Task { [weak self] in
            guard let self else { return }
            let languages = await engine.languages()
            guard !Task.isCancelled, id == generation else { return }
            supported = Array(Set(languages)).sorted { Self.name($0).localizedCompare(Self.name($1)) == .orderedAscending }
            languagesLoaded = true
            guard let source else { return }
            for language in supported {
                guard !Task.isCancelled, id == generation else { return }
                let result = await engine.availability(from: source, to: language)
                guard !Task.isCancelled, id == generation else { return }
                statuses[language] = result
            }
        }
    }
    func toggle() {
        if preview != nil || busy { restore(); return }
        requestTranslation()
    }
    private func requestTranslation() {
        guard hasTranslatableText else {
            error = String(localized: "This sign has no words to translate. Numbers and punctuation stay unchanged."); return
        }
        guard let source else { showPicker(); return }
        guard source != target else { error = String(localized: "Choose a different target language."); showPicker(); return }
        cancelExplicit(); warmTask?.cancel(); preview = nil
        let current = Request(id: UUID(), generation: generation, source: source, target: target, original: original)
        let key = Key(generation: generation, source: source, target: target)
        if let translated = cache[key] { preview = Preview(target: target, text: translated); return }
        request = current; busy = true
        explicitTask = Task { [weak self] in
            guard let self else { return }
            let status = await engine.availability(from: current.source, to: current.target)
            guard !Task.isCancelled, request == current else { return }
            statuses[current.target] = status
            switch status {
            case .installed where engine.canPrewarm:
                do { let text = try await engine.translateInstalled(current.original, from: current.source, to: current.target); finish(current, text: text) }
                catch is CancellationError { abandon(current) }
                catch { if request == current { fail(current, error) } }
            case .installed, .supported:
                // Only reached from an explicit tap. Apple owns any download consent UI.
                if #available(iOS 26.4, *) {
                    configuration = .init(source: .init(identifier: current.source), target: .init(identifier: current.target), preferredStrategy: .lowLatency)
                } else {
                    configuration = .init(source: .init(identifier: current.source), target: .init(identifier: current.target))
                }
            case .unsupported, .unknown:
                abandon(current); error = String(localized: "This language pair isn't available on this device. Choose another language."); showPicker()
            }
        }
    }
    func completeExplicit(session: TranslationSession, for captured: Request?) async {
        guard let captured, request == captured else { return }
        guard session.sourceLanguage?.minimalIdentifier == captured.source,
              session.targetLanguage?.minimalIdentifier == captured.target else { return }
        do { let text = try await SignTextSegments.translate(captured.original, session: session); finish(captured, text: text) }
        catch is CancellationError { abandon(captured) }
        catch { fail(captured, error) }
    }
    private func finish(_ current: Request, text: String) {
        guard !Task.isCancelled, request == current, current.generation == generation else { return }
        cache[Key(generation: generation, source: current.source, target: current.target)] = text
        preview = Preview(target: current.target, text: text)
        abandon(current)
        warm()
    }
    private func fail(_ current: Request, _ cause: any Error) {
        guard request == current else { return }
        abandon(current)
        error = String(localized: "Translation couldn't finish. Your original sign is unchanged. Check language availability and try again.")
    }
    private func abandon(_ current: Request) {
        guard request == current else { return }
        request = nil; busy = false; configuration = nil
    }
    private func cancelExplicit() { explicitTask?.cancel(); explicitTask = nil; request = nil; busy = false; configuration = nil }
    private func warm() {
        warmTask?.cancel()
        guard request == nil, engine.canPrewarm, let source, hasTranslatableText else { return }
        let id = generation, text = original, preferred = target, delay = debounce
        warmTask = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self, !Task.isCancelled, id == generation else { return }
            let options = await engine.languages()
            guard !Task.isCancelled, id == generation else { return }
            // Single session at a time; all installed pairs for this generation only.
            let languages = Array(Set(options)).sorted { ($0 == preferred ? 0 : 1, $0) < ($1 == preferred ? 0 : 1, $1) }
            for language in languages where language != source {
                guard !Task.isCancelled, id == generation else { return }
                let key = Key(generation: id, source: source, target: language)
                guard cache[key] == nil else { continue }
                let availability = await engine.availability(from: source, to: language)
                guard !Task.isCancelled, id == generation else { return }
                statuses[language] = availability
                guard availability == .installed else { continue }
                do {
                    let translated = try await engine.translateInstalled(text, from: source, to: language)
                    guard !Task.isCancelled, id == generation else { return }
                    cache[key] = translated
                } catch { if Task.isCancelled { return } }
            }
        }
    }
    static func detect(_ text: String) -> String? {
        // A short label or proper noun has unreliable automatic identification.
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        guard letters >= 5 else { return nil }
        let recognizer = NLLanguageRecognizer(); recognizer.processString(text)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 2).sorted { $0.value > $1.value }
        guard let best = hypotheses.first, best.value >= 0.65,
              hypotheses.count < 2 || best.value - hypotheses[1].value >= 0.2 else { return nil }
        return Locale.Language(identifier: best.key.rawValue).minimalIdentifier
    }
    static func name(_ code: String) -> String { Locale.current.localizedString(forIdentifier: code) ?? code }
    static func flag(_ code: String) -> String {
        let flags = ["ar":"🇸🇦", "ar-AE":"🇦🇪", "ca":"🇦🇩", "zh":"🇨🇳", "zh-Hans":"🇨🇳", "zh-Hant":"🇹🇼", "zh-TW":"🇹🇼", "cs":"🇨🇿", "da":"🇩🇰", "nl":"🇳🇱", "en":"🇬🇧", "fr":"🇫🇷", "de":"🇩🇪", "el":"🇬🇷", "he":"🇮🇱", "hi":"🇮🇳", "hu":"🇭🇺", "id":"🇮🇩", "it":"🇮🇹", "ja":"🇯🇵", "ko":"🇰🇷", "ms":"🇲🇾", "no":"🇳🇴", "pl":"🇵🇱", "pt":"🇵🇹", "ro":"🇷🇴", "ru":"🇷🇺", "sk":"🇸🇰", "es":"🇪🇸", "sv":"🇸🇪", "th":"🇹🇭", "tr":"🇹🇷", "uk":"🇺🇦", "vi":"🇻🇳"]
        return flags[code] ?? flags[String(code.split(separator: "-").first ?? "")] ?? "🌐"
    }
}
#endif

#if os(iOS)
struct SignLanguagePicker: View {
    @Bindable var translation: GiantSignTranslation
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("Original language") {
                    Picker("From", selection: Binding(get: { translation.manualSource ?? "" }, set: { translation.chooseSource($0.isEmpty ? nil : $0) })) {
                        Text(translation.detectedSource.map { "Automatic (\(GiantSignTranslation.name($0)))" } ?? String(localized: "Automatic (uncertain)" )).tag("")
                        ForEach(translation.supported, id: \.self) { code in
                            Text("\(GiantSignTranslation.flag(code))  \(GiantSignTranslation.name(code))").tag(code)
                        }
                    }
                    .accessibilityIdentifier("TranslationSourcePicker")
                    if translation.source == nil {
                        Text("Short or ambiguous signs need a source language. Choose it above before translating.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section("Translate into") {
                    if translation.supported.isEmpty {
                        if translation.languagesLoaded { Text("No supported translation languages were reported by this device.") }
                        else { ProgressView("Checking supported languages…") }
                    }
                    ForEach(translation.supported, id: \.self) { code in
                        let status = translation.status(code)
                        Button {
                            translation.chooseTarget(code)
                        } label: {
                            HStack(spacing: 12) {
                                Text(GiantSignTranslation.flag(code)).font(.title2)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(GiantSignTranslation.name(code)).foregroundStyle(.primary)
                                    Text(status.title).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if code == translation.target { Image(systemName: "checkmark.circle.fill").accessibilityLabel("Selected") }
                            }
                        }
                        .disabled(translation.source == nil || status == .unsupported || status == .unknown)
                        .accessibilityIdentifier("TranslationTarget-\(code)")
                    }
                }
                Section {
                    Text("Translations stay on your device. A language marked Download required will ask for your permission before downloading. Your original sign is preserved.")
                    if !translation.canPrewarm { Text("On this iOS version, translation starts when you tap a language.") }
                }.font(.footnote).foregroundStyle(.secondary)
            }
            .navigationTitle("Languages")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            .task { translation.refreshPicker() }
        }
    }
}
#endif
