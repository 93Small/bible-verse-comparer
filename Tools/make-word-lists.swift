// Generates the app's preloaded word lists from the bundled KJV with Apple's NaturalLanguage tagger.
// Run from the project folder:  xcrun swift Tools/make-word-lists.swift
// It writes Resources/Word Lists/*.txt (one entry per line), which ship with the app.
import Foundation
import NaturalLanguage

struct Book: Decodable { let chapters: [Chapter] }
struct Chapter: Decodable { let verses: [V] }
struct V: Decodable { let text: String }

let folder = URL(fileURLWithPath: "Resources/Bible Books")
let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "json" && $0.lastPathComponent != "Books.json" }
var texts = [String]()
for file in files {
    let book = try JSONDecoder().decode(Book.self, from: Data(contentsOf: file))
    for chapter in book.chapters { texts += chapter.verses.map(\.text) }
}

/// Everything the tagger and the text say about one word (by lowercase key).
struct Tally {
    var spellings = [String: Int]()
    var noun = 0, verb = 0, other = 0
    var person = 0, place = 0, organization = 0
    var lowercase = 0, capitalizedMidSentence = 0, sentenceStart = 0
    var total = 0
    /// KJV phrasing around a name: "son of X", "X begat" point to a person; "land of X", "to X" to a place.
    var personContext = 0, placeContext = 0, weakPlaceContext = 0
}
var tallies = [String: Tally]()
let tagger = NLTagger(tagSchemes: [.lexicalClass, .nameType])
let options: NLTagger.Options = [.omitPunctuation, .omitWhitespace]
for text in texts {
    tagger.string = text
    var names = [Range<String.Index>: NLTag]()
    tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType, options: options) { tag, range in
        if let tag { names[range] = tag }
        return true
    }
    tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .lexicalClass, options: options) { tag, range in
        let word = String(text[range])
        guard word.first?.isLetter == true else { return true }
        let key = word.lowercased().replacingOccurrences(of: "’", with: "'")
        var tally = tallies[key] ?? Tally()
        tally.total += 1
        tally.spellings[word, default: 0] += 1
        switch tag { case .noun?: tally.noun += 1; case .verb?: tally.verb += 1; default: tally.other += 1 }
        switch names[range] { case .personalName?: tally.person += 1; case .placeName?: tally.place += 1; case .organizationName?: tally.organization += 1; default: break }
        let before = text[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
        let startsSentence = before.isEmpty || ".?!:;".contains(before.last!)
        if word == word.lowercased() { tally.lowercase += 1 } else if startsSentence { tally.sentenceStart += 1 } else { tally.capitalizedMidSentence += 1 }
        let previous = before.lowercased().split(whereSeparator: { !$0.isLetter }).suffix(2).joined(separator: " ")
        let next = text[range.upperBound...].lowercased().split(whereSeparator: { !$0.isLetter }).prefix(2).joined(separator: " ")
        let personBefore = ["son of", "sons of", "daughter of", "daughters of", "wife of", "father of", "brother of", "mother of", "name was", "and called", "him called", "said unto", "spake unto", "servant of", "house of"]
        let personAfter = ["begat", "said", "answered", "the son", "his son", "the daughter", "his wife", "his brother", "his father", "died", "and his sons", "the priest", "the prophet", "the king"]
        let placeBefore = ["land of", "city of", "cities of", "wilderness of", "mount", "river", "valley of", "plain of", "dwelt in", "pitched in", "encamped in", "departed from", "removed from", "went down to", "went up to", "the way of", "gate of", "coast of", "coasts of", "border of", "borders of", "king of"]
        let weakPlaceBefore = ["to", "unto", "from", "in", "into", "at", "toward", "out of"]
        if personBefore.contains(where: { previous.hasSuffix($0) }) || personAfter.contains(where: { next.hasPrefix($0) }) { tally.personContext += 1 }
        else if placeBefore.contains(where: { previous.hasSuffix($0) }) { tally.placeContext += 1 }
        else if weakPlaceBefore.contains(where: { previous == $0 || previous.hasSuffix(" " + $0) }) { tally.weakPlaceContext += 1 }
        tallies[key] = tally
        return true
    }
}

func display(_ tally: Tally) -> String { tally.spellings.max { $0.value < $1.value }!.key }
// Proper nouns: essentially never written in lowercase (capitalized mid-sentence, or only seen opening a verse).
// "I" and "O" are capitalized pronouns/interjections, not names.
/// Names of persons that the context ("unto the LORD") would otherwise make look like places.
let divine: Set<String> = ["god", "lord", "almighty", "jehovah", "jah", "christ", "jesus", "messiah", "messias", "emmanuel", "immanuel", "godhead"]
/// Proper names that are neither people nor places: months, feasts, idols, stars, untranslated words.
let curatedThings: Set<String> = ["amen", "alpha", "omega", "anathema", "maranatha", "urim", "thummim", "pentecost", "purim", "selah", "higgaion",
    "raca", "mammon", "abib", "zif", "bul", "ethanim", "nisan", "adar", "sivan", "elul", "chisleu", "tebeth", "sebat", "leviathan", "behemoth",
    "arcturus", "orion", "pleiades", "mazzaroth", "corban", "ephphatha", "talitha", "cumi", "eloi", "sabachthani", "hosanna", "alleluia",
    "nehushtan", "wormwood", "baal", "baalim", "ashtaroth", "ashtoreth", "dagon", "molech", "moloch", "chemosh", "milcom", "nisroch", "rimmon",
    "tammuz", "bel", "nebo", "diana", "jupiter", "mercurius", "castor", "pollux", "remphan", "chiun", "succothbenoth", "nergal", "ashima",
    "nibhaz", "tartak", "adrammelech", "anammelech", "michtam", "maschil", "shiggaion", "neginoth", "nehiloth", "sheminith", "gittith",
    "alamoth", "muthlabben", "aijeleth", "shoshannim", "mahalath", "jeduthun", "jonathelemrechokim", "shushaneduth", "lilith"]
let proper = tallies.filter { key, t in
    guard key != "i" && key != "o", t.lowercase * 20 <= t.total else { return false }
    if t.capitalizedMidSentence > 0 { return true }
    // Seen only opening verses: a name only with some evidence of being one.
    return t.sentenceStart > 0 && (t.person + t.place + t.organization + t.personContext + t.placeContext > 0 || curatedThings.contains(key))
}
let common = tallies.filter { proper[$0.key] == nil }
let tagged = { (t: Tally) in Double(max(t.noun + t.verb + t.other, 1)) }
/// Archaic verb endings the tagger misreads: "-eth" (abideth) and "-est" (abhorrest) when ever tagged a verb.
func archaicVerb(_ key: String, _ t: Tally) -> Bool {
    (key.hasSuffix("eth") && key != "teeth" && key.count > 4) || (key.hasSuffix("est") && t.verb > 0 && key.count > 5)
}
let verbs = common.filter { archaicVerb($0.key, $0.value) || Double($0.value.verb) / tagged($0.value) >= 0.4 }
let nouns = common.filter { !archaicVerb($0.key, $0.value) && Double($0.value.noun) / tagged($0.value) >= 0.4 }
/// Which name lists a proper noun belongs to, from the tagger's name types and the KJV context, plus
/// "-ite(s)"/"-ians" for peoples. A name with strong evidence both ways (Israel) goes in both.
func kinds(_ key: String, _ t: Tally) -> Set<String> {
    if curatedThings.contains(key) { return ["thing"] }
    // Patriarchs whose names are also their tribes' lands.
    if ["israel", "judah", "ephraim", "manasseh", "benjamin", "reuben", "simeon", "gad", "asher", "dan", "naphtali", "zebulun", "issachar", "edom", "moab"].contains(key) { return ["person", "place"] }
    if divine.contains(key) || key.hasSuffix("ite") || key.hasSuffix("ites") || key.hasSuffix("ians") || key.hasSuffix("ims") { return ["person"] }
    let person = Double(t.person * 2 + t.personContext * 2), place = Double(t.place * 2 + t.placeContext * 2) + Double(t.weakPlaceContext) * 0.5
    let total = person + place
    if total == 0 { return ["unknown"] }
    var result = Set<String>()
    if person / total >= 0.3 { result.insert("person") }
    if place / total >= 0.3 { result.insert("place") }
    return result
}
let people = proper.filter { kinds($0.key, $0.value).contains("person") }
let places = proper.filter { kinds($0.key, $0.value).contains("place") }
let things = proper.filter { kinds($0.key, $0.value).contains("thing") }
let unknown = proper.filter { kinds($0.key, $0.value).contains("unknown") }
print("unclassified names", unknown.count, unknown.keys.sorted().prefix(40).joined(separator: " "))

let out = URL(fileURLWithPath: "Resources/Word Lists", isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
func write(_ name: String, _ words: [String: Tally]) throws {
    let entries = words.values.map(display).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    try (entries.joined(separator: "\n") + "\n").write(to: out.appendingPathComponent(name + ".txt"), atomically: true, encoding: .utf8)
    print(name, entries.count, entries.prefix(12).joined(separator: ", "))
}
try write("Place Names", places)
try write("Nouns", nouns)
try write("Proper Nouns", proper)
try write("Verbs", verbs)
try write("Names of People", people)
try write("Names of Things", things)
print("verses", texts.count, "distinct words", tallies.count)
