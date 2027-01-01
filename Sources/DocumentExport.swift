import AppKit
import CoreText

/// The export formats built from the marked runs: the title page, HTML, RTF, the preview, and PDFs.
extension Documents {
    // MARK: Title page

    /// The title page's (or title card's) title.
    var title: String {
        let typed = options.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? Options.defaultTitle : typed
    }

    /// What the output covers, under the title: "288 verses: Psalm 3:1–4; Psalm 5:1–12; …", with runs of
    /// consecutive verses as ranges and a long list cut short.
    func titleSummary() -> String {
        let shown = Array(outputVerses)
        var ranges = [String]()
        var start = 0
        for (position, index) in shown.enumerated() {
            let verse = comparison.verses[index].verse
            let next = position + 1 < shown.count ? comparison.verses[shown[position + 1]].verse : nil
            // A range ends where the next verse isn't the following verse of the same chapter.
            guard next.map({ $0.book != verse.book || $0.chapter != verse.chapter || $0.number != verse.number + 1 }) ?? true else { continue }
            let first = shown[start]
            ranges.append(first == index ? reference(index) : "\(reference(first))–\(verse.number)")
            start = position + 1
        }
        let listed = 12
        let more = ranges.count > listed ? "; and \(ranges.count - listed) more" : ""
        return "\(shown.count) \(shown.count == 1 ? "verse" : "verses"): " + ranges.prefix(listed).joined(separator: "; ") + more
    }

    /// The key on the title page: a line for each kind of marking in use, each sample marked as the verses
    /// are, with what it means. Unlike `legend()`, it's there whether or not count numbers are on.
    func keyLines() -> [[Run]] {
        var lines = [[Run]]()
        func sample(_ label: String, word: Int? = nil, phrase: Int? = nil) -> [Run] {
            markedSample(label, word: word, phrase: phrase)
        }
        let separator = Run(text: " · ")
        if options.markWords {
            lines.append([Run(text: "Words used ")] + sample("once", word: 1) + [separator] + sample("twice", word: 2) + [separator]
                         + sample("three times", word: 3) + [Run(text: " in the whole list. Words used more often are left unmarked.")])
        }
        if options.markPhrases && !comparison.phraseCandidates.isEmpty {
            lines.append([Run(text: "Shared phrases used ")] + sample("twice", phrase: 2) + [separator] + sample("three times", phrase: 3) + [separator]
                         + sample("four times", phrase: 4) + [Run(text: " in the list.")])
        }
        if options.uniqueBeginning.enabled {
            lines.append([marked(Run(text: "Opening words"), unique: .beginning)] + (marker(.beginning).map { [Run(text: " "), $0] } ?? [])
                         + [Run(text: " begin a verse in a way no other verse in the list does.")])
        }
        if options.uniqueEnding.enabled {
            lines.append((marker(.ending).map { [$0, Run(text: " ")] } ?? []) + [marked(Run(text: "Closing words"), unique: .ending)]
                         + [Run(text: " end a verse in a way no other verse in the list does.")])
        }
        let p = options.phraseMarking
        let wordReferences = options.markWords && options.showWordReferences
        let phraseReferences = options.markPhrases && !comparison.phraseCandidates.isEmpty && p.showReferences
        // Skipped with no verses: the example reference is one of the list's verses.
        if (wordReferences || phraseReferences) && !comparison.verses.isEmpty {
            // A verse of the list as the example, as the key above the preview does.
            let example = comparison.verses.count > 1 ? 1 : 0
            let what = wordReferences && phraseReferences ? "word or phrase" : wordReferences ? "word" : "phrase"
            var line: [Run]
            if options.referencePlacement == .endOfVerse {
                line = [Run(text: "verse. "), Run(text: "[\(what): ", subscripted: true), Run(text: reference(example), color: .darkGray, subscripted: true), Run(text: "]", subscripted: true),
                        Run(text: " After each verse, the other verses each marked \(what) is in.")]
            } else {
                line = [Run(text: what), Run(text: "[", subscripted: true), Run(text: reference(example), color: .darkGray, subscripted: true), Run(text: "]", subscripted: true),
                        Run(text: " The other verses a marked \(what) is in.")]
            }
            if options.directions { line.append(Run(text: " “<” is earlier in the list, “>” later.")) }
            lines.append(line)
        }
        for entry in listKeys {
            let name = Run(text: options.wordLists[entry.list].name, list: listColor(entry.list)).styled(options.wordLists[entry.list].style)
            var line = [Run]()
            if let opening = openingMarker(entry.list) { line.append(opening) }
            line.append(name)
            line.append(contentsOf: listMarkers(entry.list))
            line.append(Run(text: ": words from this list."))
            lines.append(line)
        }
        if lines.isEmpty { lines.append([Run(text: "Nothing is marked.")]) }
        return lines
    }

    /// The title card of flash cards: the title and what's covered on the front, the key on the back.
    func titleCard() -> (front: [Run], back: [Run]) {
        let front = [Run(text: title, bold: true), Run(text: "\n"), Run(text: titleSummary(), color: .darkGray)]
        var back = [Run(text: "Key", bold: true)]
        for line in keyLines() { back.append(Run(text: "\n")); back.append(contentsOf: line) }
        return (front, back)
    }

    /// The title page of the HTML output: the title, what's covered and the key, then a page break when printed.
    private func titlePageHTML() -> String {
        "<section class=\"title-page\"><h1>\(escapeHTML(title))</h1><p class=\"summary\">\(escapeHTML(titleSummary()))</p><h2>Key</h2>"
            + keyLines().map { "<p>\(htmlRuns($0, links: false))</p>" }.joined() + "</section>"
    }

    /// With `verseData` (and no links), a run naming another verse carries it as `data-verse`, which the
    /// app's preview uses to open that verse; in a saved file it's inert.
    func htmlRuns(_ runs: [Run], links: Bool, verseData: Bool = false) -> String {
        var result = ""
        appendHTML(runs, to: &result, links: links, verseData: verseData)
        return result
    }
    /// Writes the runs straight into `result`: each run's tags open outermost first around its escaped
    /// text and close in reverse, rather than wrapping (and copying) the text once per tag.
    func appendHTML(_ runs: [Run], to result: inout String, links: Bool, verseData: Bool = false) {
        var closing = [String]()
        closing.reserveCapacity(8)
        for run in runs {
            closing.removeAll(keepingCapacity: true)
            // Outermost first, the reverse of the order each wraps the text in.
            if run.superscripted { result += "<sup>"; closing.append("</sup>") }
            if run.subscripted { result += "<sub>"; closing.append("</sub>") }
            if links, let target = run.target {
                result += "<a href=\"#verse-"
                result += String(target)
                result += "\">"
                closing.append("</a>")
            } else if verseData, let target = run.target {
                result += "<span data-verse=\""
                result += String(target)
                result += "\">"
                closing.append("</span>")
            }
            let css = run.backgroundsBelow.isEmpty && run.list == nil ? run.background.flatMap { htmlHighlightColors[$0.rawValue] } : background(for: run).map(Self.cssColor)
            let color = colorIndex(of: run)
            // The page's text is black already, so plain text needs no styling of its own.
            if color != RunColor.black.rawValue || css != nil {
                result += "<span style=\"color:"
                result += htmlTextColors[color]
                if let css {
                    result += ";background-color:"
                    result += css
                }
                result += "\">"
                closing.append("</span>")
            }
            if run.dottedUnderline { result += "<span style=\"text-decoration:underline dotted\">"; closing.append("</span>") }
            if run.underline { result += "<u>"; closing.append("</u>") }
            if run.thickUnderline { result += "<span style=\"text-decoration:underline;text-decoration-thickness:0.14em\">"; closing.append("</span>") }
            if run.doubleUnderline { result += "<span style=\"text-decoration:underline double\">"; closing.append("</span>") }
            if run.italic { result += "<em>"; closing.append("</em>") }
            if run.bold { result += "<strong>"; closing.append("</strong>") }
            if run.note {
                var escaped = ""
                appendEscapedHTML(run.text, to: &escaped)
                result += escaped.replacingOccurrences(of: "\n", with: "<br>")
            } else {
                appendEscapedHTML(run.text, to: &result)
            }
            for tag in closing.reversed() { result += tag }
        }
    }
    func html() -> Data {
        // Rendering stops early once its preview is superseded (the cancelled result is thrown away).
        // The title page has the whole key, so the count-number key isn't repeated under it.
        var body = ""
        body.reserveCapacity(outputVerses.count * 380 + 1024)
        if options.titlePage {
            body += titlePageHTML()
            body += "\n"
        } else if showsLegend {
            body += "<p class=\"legend\">"
            appendHTML(legend(), to: &body, links: false)
            body += "</p>\n"
        }
        var first = true
        for index in outputVerses where !Task.isCancelled {
            body += first ? "<p id=\"verse-" : "\n<p id=\"verse-"
            body += String(index)
            body += "\">"
            first = false
            appendHTML(full(index), to: &body, links: options.htmlLinks)
            body += "</p>"
        }
        return Data("""
        <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>\(escapeHTML(title))</title><style>
        body{font-family:Georgia,serif;font-size:\(options.htmlSize)pt;line-height:1.65;max-width:60em;margin:2em auto;padding:0 1em;color:black;background:white}sub,sup{font-size:58%}sup{line-height:0}.legend{font-size:85%}a{color:inherit}p{margin:0 0 1em}p:target{outline:2px solid #9bbbaa}.title-page{margin-bottom:2.5em;padding-bottom:1.5em;border-bottom:1px solid #ccc;break-after:page;page-break-after:always}.title-page h1{font-size:2em;margin:0 0 .3em}.title-page h2{font-size:1.15em;margin:1.4em 0 .5em}.summary{color:#555} @media print{body{margin:0;max-width:none}.title-page{border:none}}
        </style></head><body>\(body)</body></html>
        """.utf8)
    }
    func rtf() -> Data {
        func appendEscaped(_ text: String, to out: inout String) {
            let plainASCII = text.utf8.allSatisfy { b in
                b < 128 && b != 92 && b != 123 && b != 125 && b != 10
            }
            if plainASCII {
                out += text
                return
            }
            for unit in text.utf16 {
                switch unit {
                case 92: out += "\\\\"
                case 123: out += "\\{"
                case 125: out += "\\}"
                case 10: out += "\\line "
                case 0...127: out.unicodeScalars.append(UnicodeScalar(UInt8(unit)))
                default: out += "\\u\(Int16(bitPattern: unit))?"
                }
            }
        }
        // The color table holds the text colors, then each highlight color as it's first used (numbered
        // from 1, after the table's leading "auto" entry); overlapping highlights are one layered color.
        // RTF has no transparency, so a partly transparent highlight is blended with white instead, which
        // looks the same on a white page.
        func onWhite(_ color: NSColor) -> NSColor {
            let c = color.usingColorSpace(.sRGB) ?? .black, a = c.alphaComponent
            return NSColor(srgbRed: c.redComponent * a + 1 - a, green: c.greenComponent * a + 1 - a, blue: c.blueComponent * a + 1 - a, alpha: 1)
        }
        func entry(_ color: NSColor) -> String {
            let c = color.usingColorSpace(.sRGB) ?? .black
            return "\\red\(Int((c.redComponent * 255).rounded()))\\green\(Int((c.greenComponent * 255).rounded()))\\blue\(Int((c.blueComponent * 255).rounded()));"
        }
        var table = textColors.map(entry)
        var shadeIndex = [String: Int]()
        func shadeTag(for color: NSColor) -> String {
            let key = entry(onWhite(color))
            let index: Int
            if let existing = shadeIndex[key] {
                index = existing
            } else {
                table.append(key)
                index = table.count
                shadeIndex[key] = index
            }
            return "\\cb\(index)\\chcbpat\(index)"
        }
        // Cache shading tags for single RunColor highlights so color-space conversion happens at most once per color.
        var slotShading = [String?](repeating: nil, count: RunColor.allCases.count)
        let normalPrefix = "{\\f0\\fs\(Int((options.rtfSize * 2).rounded()))\\cf"
        let smallPrefix = "{\\f0\\fs\(Int((options.rtfSize * 0.58 * 2).rounded()))\\cf"
        let colorStrings = (1...textColors.count).map(String.init)
        var result = ""
        result.reserveCapacity(outputVerses.count * 500 + 1024)
        func append(_ runs: [Run]) {
            for run in runs {
                let color = colorIndex(of: run)
                result += run.small ? smallPrefix : normalPrefix
                result += colorStrings[color]
                // \cb is the background TextEdit and Cocoa read; \chcbpat is the shading Word reads.
                if run.backgroundsBelow.isEmpty && run.list == nil {
                    if let slot = run.background {
                        if let cached = slotShading[slot.rawValue] {
                            result += cached
                        } else if let highlight = highlightColors[slot.rawValue] {
                            let tag = shadeTag(for: highlight)
                            slotShading[slot.rawValue] = tag
                            result += tag
                        }
                    }
                } else if let highlight = background(for: run) {
                    result += shadeTag(for: highlight)
                }
                if run.bold { result += "\\b" }
                if run.italic { result += "\\i" }
                if run.doubleUnderline { result += "\\uldb" }
                else if run.thickUnderline { result += "\\ulth" }
                else if run.underline { result += "\\ul" }
                else if run.dottedUnderline { result += "\\uld" }
                if run.subscripted { result += "\\sub" }
                else if run.superscripted { result += "\\super" }
                result += " "
                if options.rtfLinks, let target = run.target {
                    result += "{\\field{\\*\\fldinst HYPERLINK \\\\l \"verse"
                    result += String(target)
                    result += "\"}{\\fldrslt "
                    appendEscaped(run.text, to: &result)
                    result += "}}"
                } else {
                    appendEscaped(run.text, to: &result)
                }
                result += "}"
            }
        }
        if options.titlePage {
            // The title, larger; what's covered, in gray; the key; then a page break before the verses.
            result += "\\pard\\sa240 {\\f0\\fs\(Int((options.rtfSize * 3.6).rounded()))\\b "
            appendEscaped(title, to: &result)
            result += "}\\par\n\\pard\\sa360 "
            append([Run(text: titleSummary(), color: .darkGray)])
            result += "\\par\n\\pard\\sa120 "
            append([Run(text: "Key", bold: true)])
            result += "\\par\n"
            for line in keyLines() {
                result += "\\pard\\sa120 "
                append(line)
                result += "\\par\n"
            }
            result += "\\page\n"
        } else if showsLegend {
            result += "\\pard\\sa180 "
            append(legend())
            result += "\\par\n"
        }
        for index in outputVerses where !Task.isCancelled {
            result += "\\pard\\sa180 {\\*\\bkmkstart verse"
            result += String(index)
            result += "}{\\*\\bkmkend verse"
            result += String(index)
            result += "}"
            append(full(index))
            result += "\\par\n"
        }
        let header = "{\\rtf1\\ansi\\deff0{\\fonttbl{\\f0 Georgia;}}{\\colortbl;\(table.joined())}\\uc1\n"
        var fullRTF = ""
        fullRTF.reserveCapacity(header.utf8.count + result.utf8.count + 1)
        fullRTF += header
        fullRTF += result
        fullRTF += "}"
        return Data(fullRTF.utf8)
    }
    /// The eight fonts a render can need (regular, bold, italic, bold italic; each full size and small),
    /// indexed by `Run.fontIndex`, so name lookups happen once per render rather than per run.
    /// `family` is a font family name (PDFs use `Options.pdfFont`); one that isn't installed falls back
    /// to Times New Roman, then the system font. A family without a bold or italic face uses its regular one.
    func fonts(size: Double, family: String = Options.defaultPDFFont) -> [NSFont] {
        let manager = NSFontManager.shared
        let family = InstalledFontCatalog.familySet.contains(family) ? family : Options.defaultPDFFont
        return (0..<8).map { index in
            let italic = index & 4 != 0, bold = index & 2 != 0, small = index & 1 != 0
            let actual = CGFloat(size * (small ? 0.58 : 1))
            let traits: NSFontTraitMask = [bold ? .boldFontMask : [], italic ? .italicFontMask : []]
            if let font = manager.font(withFamily: family, traits: traits, weight: 5, size: actual) { return font }
            let regular = manager.font(withFamily: family, traits: [], weight: 5, size: actual)
                ?? NSFont.systemFont(ofSize: actual, weight: bold ? .bold : .regular)
            return manager.convert(regular, toHaveTrait: traits)
        }
    }
    func attributes(_ run: Run, size: Double, fonts: [NSFont]) -> [NSAttributedString.Key: Any] {
        var attrs: [NSAttributedString.Key: Any] = [.font: fonts[run.fontIndex], .foregroundColor: textColors[colorIndex(of: run)]]
        if let highlight = background(for: run) { attrs[.backgroundColor] = highlight }
        if run.doubleUnderline { attrs[.underlineStyle] = NSUnderlineStyle.double.rawValue }
        else if run.thickUnderline { attrs[.underlineStyle] = NSUnderlineStyle.thick.rawValue }
        else if run.underline { attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        else if run.dottedUnderline { attrs[.underlineStyle] = NSUnderlineStyle.single.union(.patternDot).rawValue }
        if run.subscripted { attrs[.baselineOffset] = -size / 4 }
        if run.superscripted { attrs[.baselineOffset] = size / 3 }
        return attrs
    }

    /// Cache key for attributed-string style dictionaries when building rich-text previews.
    struct AttributedStyleKey: Hashable {
        let font: Int
        let color: Int
        let background: Int
        let flags: UInt8
        let list: Int
        let belowHash: Int

        init(_ run: Run) {
            font = run.fontIndex
            color = run.color.rawValue
            background = run.background?.rawValue ?? -1
            flags = (run.underline ? 1 : 0) | (run.doubleUnderline ? 2 : 0) | (run.thickUnderline ? 4 : 0)
                | (run.dottedUnderline ? 8 : 0) | (run.subscripted ? 16 : 0) | (run.superscripted ? 32 : 0)
            list = run.list ?? -1
            if run.backgroundsBelow.isEmpty {
                belowHash = 0
            } else {
                var h = 1
                for slot in run.backgroundsBelow { h = h &* 31 &+ (slot.rawValue + 1) }
                belowHash = h
            }
        }
    }

    /// Collects text with the attributes of each piece, then adds it all to an attributed string at once.
    /// Appending one small NSAttributedString per run was most of the time spent building a long preview.
    struct StyledTextBuilder {
        // An empty NSDictionary never changes, so sharing it is safe.
        nonisolated(unsafe) private static let noAttributes = NSDictionary()
        private var text = ""
        private var spans = [(range: NSRange, attributes: NSDictionary)]()
        /// Length so far in UTF-16 units, as NSAttributedString counts.
        private(set) var length = 0

        /// `attributes` is an NSDictionary so a style made once is handed over as is, not converted
        /// from a Swift dictionary again for every piece.
        mutating func append(_ string: String, _ attributes: NSDictionary = Self.noAttributes) {
            let count = string.utf16.count
            guard count > 0 else { return }
            text += string
            spans.append((NSRange(location: length, length: count), attributes))
            length += count
        }

        /// Adds the text to the end of `output`, each piece with exactly its own attributes (pieces
        /// without any get none, as an appended plain NSAttributedString would).
        func write(to output: NSMutableAttributedString) {
            let start = output.length
            output.beginEditing()
            output.replaceCharacters(in: NSRange(location: start, length: 0), with: text)
            let cfOutput = output as CFMutableAttributedString
            for span in spans {
                CFAttributedStringSetAttributes(cfOutput, CFRange(location: start + span.range.location, length: span.range.length), span.attributes as CFDictionary, true)
            }
            output.endEditing()
        }
    }

    /// Attribute dictionaries already made for one size and paragraph style, plain and with a verse link.
    final class AttributeCache {
        fileprivate var styles = [AttributedStyleKey: NSDictionary]()
        fileprivate var linked = [LinkedStyle: NSDictionary]()
        fileprivate struct LinkedStyle: Hashable { let style: AttributedStyleKey; let target: Int }
    }

    /// Appends `runs` directly into `output`, reusing cached attribute dictionaries per style.
    func appendAttributed(
        _ runs: [Run], to output: inout StyledTextBuilder, size: Double, fonts: [NSFont],
        cache: AttributeCache, links: Bool = false, paragraphStyle: NSParagraphStyle? = nil
    ) {
        func make(_ run: Run) -> NSDictionary {
            var attrs = attributes(run, size: size, fonts: fonts)
            if let paragraphStyle { attrs[.paragraphStyle] = paragraphStyle }
            return attrs as NSDictionary
        }
        func withLink(_ base: NSDictionary, _ target: Int) -> NSDictionary {
            guard let url = URL(string: "verse:\(target)") else { return base }
            let linked = base.mutableCopy() as! NSMutableDictionary
            linked[NSAttributedString.Key.link] = url as NSURL
            return linked
        }
        for run in runs {
            // Runs with backgrounds below aren't cached: their key only hashes those backgrounds.
            let key = run.backgroundsBelow.isEmpty ? AttributedStyleKey(run) : nil
            let base: NSDictionary
            if let key, let cached = cache.styles[key] {
                base = cached
            } else {
                base = make(run)
                if let key { cache.styles[key] = base }
            }
            if links, let target = run.target {
                if let key {
                    let linkedKey = AttributeCache.LinkedStyle(style: key, target: target)
                    if let cached = cache.linked[linkedKey] {
                        output.append(run.text, cached)
                    } else {
                        let linked = withLink(base, target)
                        cache.linked[linkedKey] = linked
                        output.append(run.text, linked)
                    }
                } else {
                    output.append(run.text, withLink(base, target))
                }
            } else {
                output.append(run.text, base)
            }
        }
    }

    func attributed(_ runs: [Run], size: Double, links: Bool = false) -> NSAttributedString {
        attributed(runs, size: size, fonts: fonts(size: size), links: links)
    }
    /// With `links`, a run listing another verse links to it ("verse:N"), for the on-screen previews.
    private func attributed(_ runs: [Run], size: Double, fonts: [NSFont], links: Bool = false) -> NSAttributedString {
        var builder = StyledTextBuilder()
        appendAttributed(runs, to: &builder, size: size, fonts: fonts, cache: AttributeCache(), links: links)
        let result = NSMutableAttributedString(string: "")
        builder.write(to: result)
        return result
    }
    /// The verses as styled text: the RTF preview, and the HTML preview's styled-text mode (at the HTML size).
    func preview(size: Double? = nil) -> NSAttributedString {
        let size = size ?? options.rtfSize
        var output = StyledTextBuilder()
        let fonts = fonts(size: size)
        let styleCache = AttributeCache()
        if options.titlePage {
            appendAttributed([Run(text: title, bold: true)], to: &output, size: size * 1.8, fonts: self.fonts(size: size * 1.8), cache: AttributeCache())
            output.append("\n")
            appendAttributed([Run(text: titleSummary(), color: .darkGray)], to: &output, size: size, fonts: fonts, cache: styleCache)
            output.append("\n\n")
            appendAttributed([Run(text: "Key", bold: true)], to: &output, size: size, fonts: fonts, cache: styleCache)
            for line in keyLines() {
                output.append("\n")
                appendAttributed(line, to: &output, size: size, fonts: fonts, cache: styleCache)
            }
            // On screen the verses follow after a rule, where printing would start a new page.
            output.append("\n\n\u{2014}\u{2014}\u{2014}\n\n", [NSAttributedString.Key.font: fonts[0], .foregroundColor: NSColor.gray] as NSDictionary)
        } else if showsLegend {
            appendAttributed(legend(), to: &output, size: size, fonts: fonts, cache: styleCache)
            output.append("\n\n")
        }
        // Each verse's heading is marked, so Go to Verse and the links can find it.
        var anchors = [(verse: Int, range: NSRange)]()
        for i in outputVerses where !Task.isCancelled {
            let start = output.length
            appendAttributed(full(i), to: &output, size: size, fonts: fonts, cache: styleCache, links: true)
            let headingLength = heading(i).reduce(0) { $0 + $1.text.utf16.count }
            anchors.append((i, NSRange(location: start, length: min(max(headingLength, 1), output.length - start))))
            output.append("\n\n")
        }
        let result = NSMutableAttributedString(string: "")
        output.write(to: result)
        result.beginEditing()
        // Keep reading space in the on-screen text without changing the exported document.
        let readingStyle = NSMutableParagraphStyle()
        readingStyle.lineSpacing = size * 0.18
        result.addAttribute(.paragraphStyle, value: readingStyle, range: NSRange(location: 0, length: result.length))
        for anchor in anchors where anchor.range.length > 0 {
            result.addAttribute(.verseAnchor, value: anchor.verse, range: anchor.range)
            result.addAttribute(.kern, value: size * 0.025, range: anchor.range)
        }
        result.endEditing()
        return result
    }
    struct PDFResult { let data: Data; let overflowing: [String]; var anchors = [Int: PDFAnchor](); var svgPages = [String]() }
    /// What goes on which page; PDFRenderer does the measuring, line breaking, fitting and drawing.
    func pdf() throws -> PDFResult {
        let renderer = try PDFRenderer(self)
        defer { renderer.close() }
        // The verses start on a new page after a title page.
        var newPageForVerses = false
        if options.titlePage {
            if options.flashcards {
                // A card of its own, scaled to fit the card like any other.
                let card = titleCard()
                try renderer.draw(card.front, reference: "The title card", destination: nil, forcePage: true, pointSize: options.pdfFrontSize, scaleToFit: true)
                try renderer.draw(card.back, reference: "The title card's key", destination: nil, forcePage: true, pointSize: options.pdfBackSize, scaleToFit: true, side: .back)
            } else {
                let size = options.pdfSize
                try renderer.draw([Run(text: title, bold: true)], reference: "The title", destination: nil, forcePage: false, pointSize: min(576, size * 1.8), spacingAfter: CGFloat(size) * 0.5)
                try renderer.draw([Run(text: titleSummary(), color: .darkGray)], reference: "The title page's list of verses", destination: nil, forcePage: false, pointSize: size, spacingAfter: CGFloat(size) * 1.5)
                try renderer.draw([Run(text: "Key", bold: true)], reference: "The key's heading", destination: nil, forcePage: false, pointSize: size, spacingAfter: CGFloat(size) * 0.4)
                for line in keyLines() {
                    try renderer.draw(line, reference: "The key", destination: nil, forcePage: false, pointSize: size, spacingAfter: CGFloat(size) * 0.5)
                }
                newPageForVerses = true
            }
        } else if showsLegend && !options.flashcards {
            // Flash cards keep strict front/back page pairs, so the count-number key only appears on normal pages.
            try renderer.draw(legend(), reference: "The count-marker key", destination: nil, forcePage: false, pointSize: options.pdfSize)
        }
        if options.flashcards {
            for flashcard in flashcards.prefix(verseLimit ?? .max) where !Task.isCancelled {
                let reference = reference(flashcard.verseIndex)
                try renderer.draw(card(options.cardFrontContent, flashcard: flashcard, numbered: true), reference: reference, destination: nil, forcePage: true, pointSize: options.pdfFrontSize, scaleToFit: options.flashcardScaling.scalesFront)
                try renderer.draw(cardBack(flashcard), reference: reference, destination: flashcard.destination, forcePage: true, pointSize: options.pdfBackSize, scaleToFit: options.flashcardScaling.scalesBack, side: .back)
            }
        } else if outputVerses.count >= 32 {
            try renderer.drawVerses(outputVerses, forceFirstPage: newPageForVerses, pointSize: options.pdfSize)
        } else {
            for index in outputVerses where !Task.isCancelled {
                let reference = reference(index)
                try renderer.draw(full(index), reference: reference, destination: index, forcePage: newPageForVerses, pointSize: options.pdfSize)
                newPageForVerses = false
            }
        }
        renderer.close()
        return PDFResult(data: renderer.data as Data, overflowing: renderer.overflow, anchors: renderer.anchors, svgPages: renderer.svgPages)
    }

    /// The concordance as a PDF, using the PDF page size and text size. It's a running list, so flash-card
    /// layout never applies and long reference lists simply continue onto the next page.
    func concordancePDF() throws -> Data { try concordancePages().data }

    /// The concordance's pages: the PDF, and the SVG pages when `recordsSVG` is on.
    func concordancePages() throws -> PDFResult {
        var settings = options
        settings.flashcards = false
        settings.allowBreaks = true
        settings.pdfLinks = false
        var documents = Documents(comparison: comparison, options: settings)
        documents.backgroundStore = backgroundStore
        documents.recordsSVG = recordsSVG
        let concordance = concordance()
        let size = settings.pdfSize
        let renderer = try PDFRenderer(documents)
        defer { renderer.close() }
        try renderer.draw([Run(text: concordance.title, bold: true)], reference: "The concordance title", destination: nil, forcePage: false, pointSize: min(576, size * 1.8))
        try renderer.draw([Run(text: concordance.summary, color: .darkGray)], reference: "The concordance summary", destination: nil, forcePage: false, pointSize: size)
        // Entries are single lines, so they sit closer together than verse paragraphs; a heading keeps
        // room for its first entry below it.
        let entryHeight = CGFloat(size * 1.25 + 2)
        for section in concordance.sections where !Task.isCancelled {
            try renderer.draw([Run(text: section.title, bold: true)], reference: "The “\(section.title)” heading", destination: nil, forcePage: false, pointSize: min(576, size * 1.4), spacingAfter: CGFloat(size) * 0.3, keepWithNext: entryHeight)
            for entry in section.entries {
                try renderer.draw(documents.concordanceRuns(entry), reference: "The concordance entry “\(entry.word)”", destination: nil, forcePage: false, pointSize: size, spacingAfter: CGFloat(size) * 0.25)
            }
        }
        renderer.close()
        return PDFResult(data: renderer.data as Data, overflowing: [], svgPages: renderer.svgPages)
    }
}
