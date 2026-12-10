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
struct SignLayoutInput: Equatable {
    let text: String
    let viewport: CGSize
    let serif: Bool
    let bold: Bool
    let italic: Bool
    let tracking: CGFloat
    let animated: Bool
}

struct SignLayout {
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
        var previousEnd = 0
    }

    static func fit(_ input: SignLayoutInput) -> Self {
        guard input.viewport.width.isFinite, input.viewport.height.isFinite,
              input.viewport.width > 0, input.viewport.height > 0 else {
            return Self(lines: [], size: 1)
        }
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
        let fontAttribute = NSAttributedString.Key(kCTFontAttributeName as String)

        func unitWidth(_ value: String) -> CGFloat {
            func widthOf(_ string: String) -> CGFloat {
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [fontAttribute: type]))
                return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) / fontUnit
            }
            if !input.animated { return widthOf(value) }
            return value.reduce(CGFloat.zero) { sum, character in
                if let width = characterWidth[character] { return sum + width }
                let width = widthOf(String(character))
                characterWidth[character] = width
                return sum + width
            }
        }

        func fitSize(_ lines: [String]) -> CGFloat {
            let vertical = height / (CGFloat(lines.count) * rowHeight + CGFloat(max(0, lines.count - 1)) * 0.10)
            return max(0.05, lines.reduce(vertical) { size, line in
                let lineWidth = unitWidth(line)
                let gapWidth = max(0, tracking) / 72 * CGFloat(max(0, line.count - 1))
                return lineWidth + gapWidth > 0 ? min(size, width / (lineWidth + gapWidth)) : size
            })
        }

        if sourceLength < 12 {
            let line = words.joined(separator: " ")
            return Self(lines: [line], size: fitSize([line]))
        }

        // Respect authored hard breaks when they already satisfy the display rules.
        let authored = input.text.components(separatedBy: .newlines)
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        if authored.count > 1, authored.allSatisfy({ line in
            let count = line.count
            return count >= 12 && (count <= 30 || !line.contains(" ")
                || (sourceLength > 100 && authored.count >= 4))
        }) {
            return Self(lines: authored, size: fitSize(authored))
        }

        // Long input may use wider lines, but never to fit in fewer than four.
        // Bound the search for unusually large pasted signs without dropping text.
        let cap = 180
        if words.count > cap {
            var lines: [String] = []
            for start in stride(from: 0, to: words.count, by: cap) {
                let part = Array(words[start..<min(start + cap, words.count)])
                lines.append(contentsOf: search(part, limit: 30, requiredRows: 1)?.lines ?? part)
            }
            return Self(lines: lines, size: fitSize(lines))
        }
        let strict = search(words, limit: 30, requiredRows: 1)
        let extended = sourceLength > 100 ? search(words, limit: 48, requiredRows: 4) : nil
        let chosen = [strict, extended].compactMap { $0 }.min {
            if $0.deficit != $1.deficit { return $0.deficit < $1.deficit }
            if abs($0.size - $1.size) > max($0.size, $1.size) * 0.015 { return $0.size > $1.size }
            return $0.raggedness < $1.raggedness
        }
        if let chosen {
            if chosen.deficit > 0, words.allSatisfy({ $0.count <= 30 }),
               let lines = regroupWhereNecessary(words.joined(separator: " ")) {
                return Self(lines: lines, size: fitSize(lines))
            }
            return Self(lines: chosen.lines, size: chosen.size)
        }
        return Self(lines: words, size: fitSize(words))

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
                var line = ""
                var longWordLength = 0
                for end in start..<count {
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
            var winner: (lines: [String], size: CGFloat, deficit: Int, raggedness: Int)?
            for number in 1...count {
                let previous = layers[number - 1]
                var next = [Path?](repeating: nil, count: count + 1)
                for start in words.indices {
                    guard let prefix = previous[start] else { continue }
                    for edge in edges[start] {
                        let candidate = Path(last: edge, widest: max(prefix.widest, edge.width),
                            deficit: prefix.deficit + edge.deficit,
                            raggedness: prefix.raggedness + edge.count * edge.count, previousEnd: start)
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
                var lines: [String] = []
                var cursor = count
                for step in stride(from: number, through: 1, by: -1) {
                    guard let path = layers[step][cursor], let row = path.last else { break }
                    lines.append(row.value)
                    cursor = path.previousEnd
                }
                lines.reverse()
                let size = fitSize(lines)
                let chars = lines.map(\.count)
                // Variance avoids a short-looking trailing row when fit is essentially tied.
                let imbalance = chars.count * complete.raggedness - chars.reduce(0, +) * chars.reduce(0, +)
                if let old = winner, complete.deficit == old.deficit {
                    let tolerance = max(size, old.size) * 0.015
                    if size < old.size - tolerance || (abs(size - old.size) <= tolerance && imbalance >= old.raggedness) {
                        continue
                    }
                }
                winner = (lines, size, complete.deficit, imbalance)
            }
            return winner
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
