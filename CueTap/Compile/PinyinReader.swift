import Foundation

/// A run of Chinese characters typed as one unit, with the letters that spell it.
struct PinyinWord: Codable, Hashable {
    let text: String
    let letters: String
}

/// Splits Chinese text into words and spells them, using the system's own Chinese tokenizer. Reading
/// whole words is what gets 银行 and 长大 right; a character-by-character transliteration does not.
struct PinyinReader {
    /// Readings given by the user. One applies where its text is made of whole words.
    var overrides: [String: String] = [:]

    /// The words of the text by the position they start at. Characters without a reading are left out.
    func words(in characters: [Character]) -> [Int: PinyinWord] {
        var result: [Int: PinyinWord] = [:]
        var position = 0
        while position < characters.count {
            guard ChineseInput.isHan(characters[position]) else { position += 1; continue }
            // Only Chinese goes to the tokenizer: kana nearby would make it read everything as Japanese.
            let run = Array(characters[position...].prefix(while: ChineseInput.isHan))
            var start = position
            var tokens = tokenize(String(run))[...]
            while !tokens.isEmpty {
                let word: PinyinWord
                if let (count, override) = longestOverride(at: tokens) {
                    tokens.removeFirst(count)
                    word = override
                } else { word = tokens.removeFirst() }
                if ChineseInput.isPinyin(word.letters), ChineseInput.isWord(word.text) { result[start] = word }
                start += word.text.count
            }
            position += run.count
        }
        return result
    }

    private func longestOverride(at tokens: ArraySlice<PinyinWord>) -> (count: Int, word: PinyinWord)? {
        guard !overrides.isEmpty else { return nil }
        var text = ""
        var best: (Int, PinyinWord)?
        for (index, token) in tokens.enumerated() {
            text += token.text
            guard text.utf16.count <= ChineseInput.maximumTextLength else { break }
            if let letters = overrides[text] { best = (index + 1, PinyinWord(text: text, letters: letters)) }
        }
        return best
    }

    /// Every character of the run ends up in a token; one the tokenizer passes over gets no letters.
    private func tokenize(_ run: String) -> [PinyinWord] {
        let text = run as NSString
        let locale = Locale(identifier: "zh_CN") as CFLocale
        guard let tokenizer = CFStringTokenizerCreate(nil, text, CFRange(location: 0, length: text.length), kCFStringTokenizerUnitWord, locale) else { return [] }
        var tokens: [PinyinWord] = []
        var end = 0
        func skip(to location: Int) {
            guard location > end else { return }
            for character in text.substring(with: NSRange(location: end, length: location - end)) {
                tokens.append(PinyinWord(text: String(character), letters: ""))
            }
        }
        while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
            let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            skip(to: range.location)
            let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String
            tokens.append(PinyinWord(text: text.substring(with: NSRange(location: range.location, length: range.length)),
                                     letters: Self.letters(from: latin ?? "")))
            end = range.location + range.length
        }
        skip(to: text.length)
        return tokens
    }

    /// nǚ'ér becomes nver, the way it is typed: no tones, no separators, v for ü.
    private static func letters(from latin: String) -> String {
        latin.precomposedStringWithCanonicalMapping.lowercased()
            .map { "üǖǘǚǜ".contains($0) ? "v" : String($0) }.joined()
            .folding(options: .diacriticInsensitive, locale: nil)
            .filter { !" '’".contains($0) }
    }
}
