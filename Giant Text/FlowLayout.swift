//
//  FlowLayout.swift
//  Giant Text
//
//  Created by Nathan Fennel on 7/27/25.
//

import SwiftUI
import CoreText

/// The presentation owns the viewport. This is deliberately independent of editor formatting,
/// stored device sizes and the previous sign on a different screen.
struct SignLayoutInput: Equatable, Sendable {
    let text: String
    let viewport: CGSize
    let serif: Bool
    let bold: Bool
    let italic: Bool
    let tracking: CGFloat
    let animated: Bool
}

struct SignLayout: Sendable {
    let lines: [String]
    let size: CGFloat

    static func font(size: CGFloat, serif: Bool, bold: Bool, italic: Bool) -> CTFont {
        let base = serif
            ? CTFontCreateWithName("TimesNewRomanPSMT" as CFString, size, nil)
            : (CTFontCreateUIFontForLanguage(.system, size, nil)
                ?? CTFontCreateWithName("Helvetica" as CFString, size, nil))
        var traits: CTFontSymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        return traits.isEmpty ? base : (CTFontCreateCopyWithSymbolicTraits(base, size, nil, traits, traits) ?? base)
    }

    private struct Row {
        let end: Int
        let value: String
        let count: Int
        let width: CGFloat
        let deficit: Int
    }

    private struct Path {
        var last: Row?
        var widest: CGFloat = 0
        var deficit = 0
        var raggedness = 0
        var characterCount = 0
        var previousEnd = 0
    }

    /// nil means the native renderer should remain visible, rather than blocking on a fit.
    static func refine(_ input: SignLayoutInput) async -> Self? {
        let worker = Task.detached(priority: .userInitiated) {
            fit(input, budget: .milliseconds(45))
        }
        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    static func fit(_ input: SignLayoutInput, budget: Duration = .milliseconds(45)) -> Self? {
        let clock = ContinuousClock()
        let deadline = clock.now + budget
        func shouldStop() -> Bool { Task.isCancelled || clock.now >= deadline }
        guard input.viewport.width.isFinite, input.viewport.height.isFinite,
              input.viewport.width > 0, input.viewport.height > 0 else {
            return Self(lines: [], size: 1)
        }
        // Very large pastes still render as one native Text, never a huge view tree.
        guard !shouldStop(), input.text.utf16.count <= 8_192 else { return nil }
        let words = input.text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return Self(lines: [], size: 1) }
        let sourceLength = words.reduce(words.count - 1) { $0 + $1.count }
        let tracking = input.tracking.isFinite ? input.tracking : 0
        let fontUnit: CGFloat = 100
        let type = font(size: fontUnit, serif: input.serif, bold: input.bold, italic: input.italic)
        let rowHeight = max(1.16, (CTFontGetAscent(type) + CTFontGetDescent(type) + max(0, CTFontGetLeading(type))) / fontUnit)
        let width = input.viewport.width * (input.animated ? 0.75 : 0.93)
        let height = input.viewport.height * (input.animated ? 0.73 : 0.91)
        var characterWidth: [Character: CGFloat] = [:]
        var lineWidths: [String: CGFloat] = [:]
        let fontAttribute = NSAttributedString.Key(kCTFontAttributeName as String)

        func unitWidth(_ value: String) -> CGFloat {
            func widthOf(_ string: String) -> CGFloat {
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [fontAttribute: type]))
                return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) / fontUnit
            }
            if !input.animated {
                if let cached = lineWidths[value] { return cached }
                let measured = widthOf(value)
                lineWidths[value] = measured
                return measured
            }
            return value.reduce(CGFloat.zero) { sum, character in
                if let width = characterWidth[character] { return sum + width }
                let width = widthOf(String(character))
                characterWidth[character] = width
                return sum + width
            }
        }

        func verticalSize(_ count: Int) -> CGFloat {
            height / (CGFloat(count) * rowHeight + CGFloat(max(0, count - 1)) * 0.10)
        }

        func measuredSize(_ lines: [String]) -> CGFloat? {
            var size = verticalSize(lines.count)
            for line in lines {
                guard !shouldStop() else { return nil }
                let lineWidth = unitWidth(line)
                let gapWidth = max(0, tracking) / 72 * CGFloat(max(0, line.count - 1))
                if lineWidth + gapWidth > 0 { size = min(size, width / (lineWidth + gapWidth)) }
            }
            return max(0.05, size)
        }

        if sourceLength < 12 {
            let line = words.joined(separator: " ")
            return measuredSize([line]).map { Self(lines: [line], size: $0) }
        }

        // Respect authored hard breaks when they already satisfy the display rules.
        let authored = input.text.components(separatedBy: .newlines)
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        if authored.count > 1, authored.allSatisfy({ line in
            let count = line.count
            return count >= 12 && (count <= 30 || !line.contains(" ")
                || (sourceLength > 100 && authored.count >= 4))
        }) {
            return measuredSize(authored).map { Self(lines: authored, size: $0) }
        }

        // Seed a complete layout before refinement. Limit line shaping work as well
        // as the search, and keep this result if no better complete fit is found.
        var baseline: [String] = []
        var pending = ""
        for word in words {
            guard !shouldStop() else { return nil }
            if pending.isEmpty {
                pending = word
            } else if pending.count + word.count + 1 <= 30 {
                pending += " " + word
            } else {
                baseline.append(pending)
                pending = word
            }
        }
        baseline.append(pending)
        guard let baselineSize = measuredSize(baseline) else { return nil }
        let fallback = Self(lines: baseline, size: baselineSize)
        guard words.count <= 180, !shouldStop() else { return fallback }

        let strict = search(words, limit: 30, requiredRows: 1)
        let extended = sourceLength > 100 && !shouldStop()
            ? search(words, limit: 48, requiredRows: 4) : nil
        let chosen = [strict, extended].compactMap { $0 }.min {
            if $0.deficit != $1.deficit { return $0.deficit < $1.deficit }
            if abs($0.size - $1.size) > max($0.size, $1.size) * 0.015 { return $0.size > $1.size }
            if $0.raggedness != $1.raggedness { return $0.raggedness < $1.raggedness }
            return $0.size > $1.size
        }
        guard let chosen else { return fallback }
        if chosen.deficit > 0, !shouldStop(), words.allSatisfy({ $0.count <= 30 }),
           let lines = regroupWhereNecessary(words.joined(separator: " ")), let size = measuredSize(lines) {
            return Self(lines: lines, size: size)
        }
        let baselineDeficit = baseline.reduce(0) { $0 + max(0, 12 - $1.count) }
        if baselineDeficit < chosen.deficit || (baselineDeficit == chosen.deficit && baselineSize > chosen.size * 1.015) {
            return fallback
        }
        return Self(lines: chosen.lines, size: chosen.size)

        // A word boundary can make the range impossible (e.g. a 29-letter word
        // followed by a two-letter word). Prefer all normal word breaks first;
        // only then permit a grapheme-safe split, without inserting a character.
        func regroupWhereNecessary(_ text: String) -> [String]? {
            let characters = Array(text)
            struct Split {
                let previous: Int
                let line: String
                let breaks: Int
                let imbalance: Int
            }
            var best = [Split?](repeating: nil, count: characters.count + 1)
            best[0] = Split(previous: 0, line: "", breaks: 0, imbalance: 0)
            for start in characters.indices {
                guard !shouldStop() else { return nil }
                guard let prior = best[start], !characters[start].isWhitespace else { continue }
                for length in 12...30 where start + length <= characters.count {
                    let end = start + length
                    guard !characters[end - 1].isWhitespace else { continue }
                    let boundaryIsSpace = end == characters.count || characters[end].isWhitespace
                    let next = end < characters.count && characters[end].isWhitespace ? end + 1 : end
                    let breaks = prior.breaks + (boundaryIsSpace ? 0 : 1)
                    let imbalance = prior.imbalance + (length - 21) * (length - 21)
                    if let old = best[next], (old.breaks, old.imbalance) <= (breaks, imbalance) { continue }
                    best[next] = Split(previous: start, line: String(characters[start..<end]), breaks: breaks, imbalance: imbalance)
                }
            }
            var cursor = characters.count
            var result: [String] = []
            while cursor > 0 {
                guard let split = best[cursor] else { return nil }
                result.append(split.line)
                cursor = split.previous
            }
            return result.reversed()
        }

        func search(_ words: [String], limit: Int, requiredRows: Int)
            -> (lines: [String], size: CGFloat, deficit: Int, raggedness: Int)? {
            let count = words.count
            var edges = [[Row]](repeating: [], count: count)
            for start in words.indices {
                guard !shouldStop() else { return nil }
                var line = ""
                var longWordLength = 0
                for end in start..<count {
                    guard !shouldStop() else { return nil }
                    let wordLength = words[end].count
                    if wordLength > 30 { longWordLength = max(longWordLength, wordLength) }
                    line += end == start ? words[end] : " " + words[end]
                    let length = line.count
                    // Attach a tiny neighbor to an indivisible long word if it
                    // avoids an orphan. Don't use it to waive the limit elsewhere.
                    let limitForRow = max(limit, longWordLength > 30 ? longWordLength + 12 : 0)
                    if length > limitForRow { break }
                    let widthAtReference = unitWidth(line) + max(0, tracking) / 72 * CGFloat(max(0, length - 1))
                    edges[start].append(Row(end: end + 1, value: line, count: length,
                        width: widthAtReference, deficit: max(0, 12 - length)))
                    if length >= limitForRow { break }
                }
            }
            var layers: [[Path?]] = [[Path()]+Array(repeating: nil, count: count)]
            var winner: (rows: Int, size: CGFloat, deficit: Int, raggedness: Int)?
            searchLayers: for number in 1...count {
                let previous = layers[number - 1]
                var next = [Path?](repeating: nil, count: count + 1)
                for start in words.indices {
                    guard !shouldStop() else { break searchLayers }
                    guard let prefix = previous[start] else { continue }
                    for edge in edges[start] {
                        let candidate = Path(last: edge, widest: max(prefix.widest, edge.width),
                            deficit: prefix.deficit + edge.deficit,
                            raggedness: prefix.raggedness + edge.count * edge.count,
                            characterCount: prefix.characterCount + edge.count, previousEnd: start)
                        if let old = next[edge.end] {
                            if candidate.deficit > old.deficit { continue }
                            if candidate.deficit == old.deficit {
                                if candidate.widest > old.widest + 0.005 { continue }
                                if abs(candidate.widest - old.widest) <= 0.005,
                                   candidate.raggedness >= old.raggedness { continue }
                            }
                        }
                        next[edge.end] = candidate
                    }
                }
                layers.append(next)
                guard number >= requiredRows, let complete = next[count] else { continue }
                if let winner, complete.deficit > winner.deficit { continue }
                // Reuse the widths already measured for every edge. In particular,
                // don't reshape every complete candidate, or rebuild its line array.
                let size = max(0.05, min(verticalSize(number),
                    complete.widest > 0 ? width / complete.widest : .infinity))
                let imbalance = number * complete.raggedness - complete.characterCount * complete.characterCount
                if let old = winner, complete.deficit == old.deficit {
                    let tolerance = max(size, old.size) * 0.015
                    if size < old.size - tolerance || (abs(size - old.size) <= tolerance && imbalance >= old.raggedness) {
                        continue
                    }
                }
                winner = (number, size, complete.deficit, imbalance)
            }
            guard let winner else { return nil }
            var lines: [String] = []
            var cursor = count
            for step in stride(from: winner.rows, through: 1, by: -1) {
                guard let path = layers[step][cursor], let row = path.last else { return nil }
                lines.append(row.value)
                cursor = path.previousEnd
            }
            return (lines.reversed(), winner.size, winner.deficit, winner.raggedness)
        }
    }
}

struct FlowLayout<Content: View>: View {
    let spacing: Double
    let maxLines: Int
    let content: () -> Content

    init(spacing: Double, maxLines: Int, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.maxLines = maxLines
        self.content = content
    }

    var body: some View {
        // Use HStack for backward compatibility
        // The line breaking logic is now handled by AnimatedTextDisplay
        HStack(spacing: spacing) {
            content()
        }
    }
}
