import Foundation

/// What counts as "the same word" when counting and comparing.
enum WordMatching: String, CaseIterable, Codable, Identifiable, Sendable {
    /// The same spelling (ignoring case): "love" and "loved" are different words.
    case exact
    /// The same word in any form: love, loved, lovest, loveth and loving are one word, and so are
    /// spake, speak and spoken.
    case forms
    /// The same Hebrew or Greek word behind the English, by its Strong's number (KJV only): "love" in
    /// John 21:15 (agapaō) and 21:17 (phileō) are different words, while "charity" and "love" in
    /// 1 Corinthians 13 and 1 John 4 can be the same.
    case strongs

    var id: Self { self }
    var title: String {
        switch self {
        case .exact: "Exact spelling"
        case .forms: "Word forms"
        case .strongs: "Original language (Strong’s)"
        }
    }
    var summary: String {
        switch self {
        case .exact: "love and loved are different words"
        case .forms: "love, loved, loveth and loving are one word"
        case .strongs: "words translating the same Hebrew or Greek word are one word"
        }
    }
}

/// Reduces a word to a stem shared by its forms, with the King James Version's endings in mind
/// (-eth, -est, -edst) as well as today's (-s, -ed, -ing), and its common irregular verbs and plurals.
/// The stem is only a matching key ("lov" for love, loved, loveth), never shown.
enum WordForms {
    /// Irregular forms and the word they're a form of.
    private static let irregular: [String: String] = {
        let groups: [String: [String]] = [
            "be": ["am", "is", "are", "was", "were", "been", "being", "art", "wast", "wert"],
            "have": ["has", "hath", "had", "hast", "hadst", "having"],
            "do": ["does", "doth", "did", "didst", "doest", "doeth", "done", "doing"],
            "say": ["says", "saith", "said", "saidst", "sayest", "saying"],
            "go": ["goes", "goeth", "went", "gone", "going", "goest"],
            "come": ["came"], "speak": ["spake", "spoke", "spoken"], "give": ["gave", "given"],
            "take": ["took", "taken"], "make": ["made"], "know": ["knew", "known"],
            "see": ["saw", "seen", "seeth", "seest", "seeing"], "bring": ["brought"], "think": ["thought"],
            "seek": ["sought"], "eat": ["ate", "eaten"], "write": ["wrote", "written"], "smite": ["smote", "smitten"],
            "arise": ["arose", "arisen"], "bear": ["bare", "born", "borne"], "begin": ["began", "begun"],
            "fall": ["fell", "fallen"], "find": ["found"], "stand": ["stood"], "understand": ["understood"],
            "sit": ["sat"], "hear": ["heard"], "tell": ["told"], "sell": ["sold"], "keep": ["kept"],
            "sleep": ["slept"], "send": ["sent"], "build": ["built"], "hold": ["held"], "flee": ["fled"],
            "meet": ["met"], "sing": ["sang", "sung"], "drink": ["drank", "drunk"], "run": ["ran"],
            "shall": ["shalt"], "will": ["wilt"], "can": ["canst"], "slay": ["slew", "slain"],
            "fight": ["fought"], "catch": ["caught"], "teach": ["taught"], "buy": ["bought"],
            "forsake": ["forsook", "forsaken"], "choose": ["chose", "chosen"], "forget": ["forgot", "forgotten"],
            "beget": ["begat", "begotten"], "break": ["brake", "broke", "broken"], "drive": ["drove", "driven"],
            "ride": ["rode", "ridden"], "grow": ["grew", "grown"], "throw": ["threw", "thrown"], "draw": ["drew", "drawn"],
            "fly": ["flew", "flown"], "hide": ["hid", "hidden"], "win": ["won"], "swear": ["sware", "sworn"],
            "wear": ["wore", "worn"], "lay": ["laid"], "pay": ["paid"], "bless": ["blest"],
            "man": ["men"], "woman": ["women"], "child": ["children"], "brother": ["brethren"],
            "foot": ["feet"], "tooth": ["teeth"], "ox": ["oxen"],
            "die": ["died", "dieth", "diest", "dying"], "lie": ["lied", "lieth", "liest", "lying"],
        ]
        var map = [String: String]()
        for (word, forms) in groups { for form in forms { map[form] = word } }
        return map
    }()
    /// Words made from another word, counted as that word: the action (baptism, judgment, prayer), the one
    /// who does it (Baptist, keeper, redeemer), the quality (righteousness, faithful, glorious), the
    /// comparative (greater, holier) and the ordinal number (seventh). Plurals and possessives follow
    /// (judgments, keepers', righteousnesses). Lookalikes stay out: witness isn't wit, nor potter pot.
    private static let derived: [String: String] = {
        let families: [String: [String]] = [
            // A verb and the action, or the one who does it.
            "baptize": ["baptism", "baptist"], "judge": ["judgment", "judgement"], "command": ["commandment", "commander"], "deliver": ["deliverance", "deliverer"],
            "pray": ["prayer"], "inherit": ["inheritance", "inheritor"], "possess": ["possession", "possessor"], "transgress": ["transgression", "transgressor"],
            "afflict": ["affliction"], "appear": ["appearance"], "please": ["pleasure"], "displease": ["displeasure"], "prepare": ["preparation"],
            "desolate": ["desolation"], "divide": ["division", "divider"], "repent": ["repentance"], "oppress": ["oppression", "oppressor"],
            "create": ["creation", "creator", "creature"], "circumcise": ["circumcision"], "visit": ["visitation"], "punish": ["punishment"],
            "persecute": ["persecution", "persecutor"], "tempt": ["temptation", "tempter"], "interpret": ["interpretation", "interpreter"],
            "forgive": ["forgiveness"], "corrupt": ["corruption"], "instruct": ["instruction", "instructer", "instructor"], "condemn": ["condemnation"],
            "lament": ["lamentation"], "salute": ["salutation"], "separate": ["separation"], "appoint": ["appointment"], "confess": ["confession"],
            "consecrate": ["consecration"], "dedicate": ["dedication"], "imagine": ["imagination"], "exhort": ["exhortation"], "divine": ["divination"],
            "elect": ["election"], "meditate": ["meditation"], "marry": ["marriage"], "bury": ["burial"], "accept": ["acceptation", "acceptance"],
            "accuse": ["accusation", "accuser"], "commend": ["commendation"], "confirm": ["confirmation"], "consult": ["consultation", "consulter"],
            "declare": ["declaration"], "determine": ["determination"], "dispute": ["disputation", "disputer"], "examine": ["examination"],
            "manifest": ["manifestation"], "observe": ["observation", "observer"], "plant": ["plantation"], "vex": ["vexation"], "add": ["addition"],
            "affect": ["affection"], "communicate": ["communication"], "commune": ["communion"], "conclude": ["conclusion"], "convert": ["conversion"],
            "correct": ["correction"], "deride": ["derision"], "direct": ["direction"], "distribute": ["distribution"], "estimate": ["estimation"],
            "exact": ["exaction"], "execute": ["execution", "executioner"], "invade": ["invasion"], "persuade": ["persuasion"], "pollute": ["pollution"],
            "profess": ["profession"], "promote": ["promotion"], "provide": ["provision", "providence"], "rebel": ["rebellion"], "situate": ["situation"],
            "subject": ["subjection"], "translate": ["translation"], "contend": ["contention"], "accomplish": ["accomplishment"],
            "acknowledge": ["acknowledgement", "acknowledgment"], "advise": ["advisement"], "agree": ["agreement"], "ambush": ["ambushment"],
            "chastise": ["chastisement"], "content": ["contentment"], "divorce": ["divorcement"], "employ": ["employment"], "enlarge": ["enlargement"],
            "establish": ["establishment"], "govern": ["government", "governor"], "nourish": ["nourishment", "nourisher"], "pay": ["payment"],
            "acquaint": ["acquaintance"], "allow": ["allowance"], "assure": ["assurance"], "attend": ["attendance"], "continue": ["continuance", "continual"],
            "forbear": ["forbearance"], "further": ["furtherance"], "grieve": ["grievance", "grievous", "grievousness"], "perform": ["performance"],
            "resemble": ["resemblance"], "rid": ["riddance"], "utter": ["utterance"], "differ": ["difference"], "offend": ["offence", "offense", "offender"],
            "depart": ["departure"], "mix": ["mixt", "mixture"], "carry": ["carriage"], "till": ["tillage", "tiller"], "try": ["trial"], "grow": ["growth"],
            "steal": ["stealth"], "bond": ["bondage"], "weigh": ["weighty", "weightier"], "heal": ["healer"], "avenge": ["avenger"], "bake": ["baker"], "bear": ["bearer"],
            "blaspheme": ["blasphemer", "blasphemous"], "borrow": ["borrower"], "break": ["breaker"], "build": ["builder"], "buy": ["buyer"],
            "comfort": ["comforter"], "deal": ["dealer"], "deceive": ["deceiver"], "devour": ["devourer"], "discern": ["discerner"], "draw": ["drawer"],
            "dream": ["dreamer"], "dress": ["dresser"], "drive": ["driver"], "eat": ["eater"], "embroider": ["embroiderer"], "engrave": ["engraver"],
            "extortion": ["extortioner"], "finish": ["finisher"], "fish": ["fisher"], "fowl": ["fowler"], "gather": ["gatherer"], "gaze": ["gazer"],
            "give": ["giver"], "garden": ["gardener"], "hear": ["hearer"], "help": ["helper"], "hew": ["hewer"], "household": ["householder"], "hunt": ["hunter"],
            "idol": ["idolater", "idolatry"], "keep": ["keeper"], "labour": ["labourer"], "lead": ["leader"], "lend": ["lender"], "lift": ["lifter"], "love": ["lover"],
            "make": ["maker"], "mock": ["mocker"], "mourn": ["mourner"], "move": ["mover"], "murder": ["murderer"], "oversee": ["overseer"], "own": ["owner"],
            "play": ["player"], "preach": ["preacher"], "preserve": ["preserver"], "prison": ["prisoner"], "pursue": ["pursuer"], "rail": ["railer"],
            "raise": ["raiser"], "reap": ["reaper"], "rebuke": ["rebuker"], "receive": ["receiver"], "record": ["recorder"], "redeem": ["redeemer"],
            "refine": ["refiner"], "repair": ["repairer"], "reprove": ["reprover"], "respect": ["respecter"], "restore": ["restorer"], "reveal": ["revealer"],
            "revenge": ["revenger"], "reward": ["rewarder"], "ride": ["rider"], "rob": ["robber"], "rule": ["ruler"], "scorn": ["scorner", "scornful"],
            "sell": ["seller"], "set": ["setter"], "shame": ["shamer", "shameful"], "shear": ["shearer"], "shed": ["shedder"], "sing": ["singer"],
            "sin": ["sinner", "sinful"], "slay": ["slayer"], "sleep": ["sleeper"], "sojourn": ["sojourner"], "sow": ["sower"], "speak": ["speaker"],
            "spoil": ["spoiler"], "strike": ["striker"], "succour": ["succourer"], "take": ["taker"], "teach": ["teacher"], "travel": ["traveller", "traveler"],
            "tread": ["treader"], "treasure": ["treasurer"], "trouble": ["troubler", "troublous"], "watch": ["watcher", "watchful"], "weave": ["weaver"],
            "whisper": ["whisperer"], "work": ["worker"], "worship": ["worshipper", "worshiper"], "write": ["writer"], "counsel": ["counsellor", "counselor"],
            "debt": ["debtor"], "justify": ["justifier"], "purify": ["purifier"], "destroy": ["destroyer"], "strange": ["stranger"], "office": ["officer"],
            "psalm": ["psalmist"],
            // A quality and the word it's made from.
            "faith": ["faithful", "faithfulness"], "fear": ["fearful", "fearfulness"], "care": ["careful", "carefulness"], "bounty": ["bountiful", "bountifulness"],
            "cheer": ["cheerful", "cheerfulness"], "deceit": ["deceitful", "deceitfulness"], "forget": ["forgetful", "forgetfulness"],
            "joy": ["joyful", "joyfulness", "joyous"], "pain": ["painful", "painfulness"], "thank": ["thankful", "thankfulness"], "beauty": ["beautiful"],
            "despite": ["despiteful"], "doubt": ["doubtful"], "dread": ["dreadful"], "fruit": ["fruitful"], "hate": ["hateful"], "hurt": ["hurtful"],
            "law": ["lawful"], "mercy": ["merciful"], "mind": ["mindful"], "need": ["needful"], "pity": ["pitiful"], "plenty": ["plentiful"], "power": ["powerful"],
            "sorrow": ["sorrowful"], "woe": ["woeful"], "wonder": ["wonderful"], "wrath": ["wrathful"], "youth": ["youthful"], "slothful": ["slothfulness"],
            "skilful": ["skilfulness"], "courage": ["courageous"], "covet": ["covetous", "covetousness"], "danger": ["dangerous"], "desire": ["desirous"],
            "envy": ["envious"], "fame": ["famous"], "fury": ["furious"], "glory": ["glorious"], "glutton": ["gluttonous"], "marvel": ["marvellous", "marvelous"],
            "peril": ["perilous"], "prosper": ["prosperous", "prosperity"], "raven": ["ravenous"], "riot": ["riotous"], "ruin": ["ruinous"],
            "venom": ["venomous"], "virtue": ["virtuous"], "zeal": ["zealous"], "plenteous": ["plenteousness"], "malice": ["malicious", "maliciousness"],
            "captive": ["captivity"], "equal": ["equality"], "extreme": ["extremity"], "immortal": ["immortality"], "liberal": ["liberality"],
            "mortal": ["mortality"], "obscure": ["obscurity"], "partial": ["partiality"], "pure": ["purity", "pureness", "purer"], "secure": ["security"],
            "sincere": ["sincerity"], "solemn": ["solemnity"], "virgin": ["virginity"], "cruel": ["cruelty"], "safe": ["safety"], "certain": ["certainty"],
            "subtil": ["subtilty"], "memory": ["memorial"], "nature": ["natural"], "comely": ["comeliness"], "costly": ["costliness"],
            "crafty": ["craftiness"], "empty": ["emptiness"], "filthy": ["filthiness"], "godly": ["godliness"], "goodly": ["goodliness", "goodlier"],
            "greedy": ["greediness"], "guilty": ["guiltiness"], "haughty": ["haughtiness"], "heavy": ["heaviness", "heavier"], "holy": ["holiness", "holier"],
            "lofty": ["loftiness"], "lowly": ["lowliness"], "naughty": ["naughtiness"], "ready": ["readiness"], "ungodly": ["ungodliness"],
            "weary": ["weariness"], "bad": ["badness"], "bald": ["baldness"], "barren": ["barrenness"], "bitter": ["bitterness"], "black": ["blackness", "blacker"],
            "bless": ["blessedness"], "blind": ["blindness"], "blue": ["blueness"], "bold": ["boldness"], "bright": ["brightness"], "clean": ["cleanness"],
            "clear": ["clearness", "clearer"], "dark": ["darkness"], "dead": ["deadness"], "deep": ["deepness", "deeper"], "delicate": ["delicateness"],
            "dim": ["dimness"], "disquiet": ["disquietness"], "drunken": ["drunkenness"], "faint": ["faintness"], "fat": ["fatness", "fatter"],
            "feeble": ["feebleness", "feebler"], "few": ["fewness", "fewer"], "fierce": ["fierceness", "fiercer"], "foolish": ["foolishness"],
            "forward": ["forwardness"], "froward": ["frowardness"], "gentle": ["gentleness"], "glad": ["gladness"], "good": ["goodness"],
            "great": ["greatness", "greater"], "green": ["greenness"], "hard": ["hardness", "harder"], "high": ["highness", "higher"], "humble": ["humbleness"],
            "idle": ["idleness"], "kind": ["kindness"], "large": ["largeness"], "lean": ["leanness"], "lewd": ["lewdness"], "light": ["lightness", "lighter"],
            "mad": ["madness"], "meek": ["meekness"], "naked": ["nakedness"], "new": ["newness"], "old": ["oldness"], "pale": ["paleness"],
            "perfect": ["perfectness", "perfection"], "perverse": ["perverseness"], "plain": ["plainness"], "pleasant": ["pleasantness"],
            "profane": ["profaneness"], "quiet": ["quietness"], "red": ["redness"], "righteous": ["righteousness"], "rotten": ["rottenness"], "sad": ["sadness"],
            "salt": ["saltness"], "scarce": ["scarceness"], "sharp": ["sharpness", "sharper"], "sick": ["sickness"], "single": ["singleness"],
            "slack": ["slackness"], "sober": ["soberness"], "sound": ["soundness"], "stedfast": ["stedfastness"], "stout": ["stoutness"],
            "strait": ["straitness"], "stubborn": ["stubbornness"], "sweet": ["sweetness", "sweeter"], "tender": ["tenderness"],
            "terrible": ["terribleness"], "thick": ["thickness", "thicker"], "unclean": ["uncleanness"], "unprofitable": ["unprofitableness"],
            "unrighteous": ["unrighteousness"], "upright": ["uprightness"], "wanton": ["wantonness"], "waste": ["wasteness"],
            "weak": ["weakness", "weaker"], "wicked": ["wickedness"], "wide": ["wideness"], "wretched": ["wretchedness"],
            // Comparatives (the -est forms are already the word's own).
            "base": ["baser"], "broad": ["broader"], "close": ["closer"], "fair": ["fairer"], "fine": ["finer"], "fresh": ["fresher"], "less": ["lesser"],
            "long": ["longer"], "loud": ["louder"], "low": ["lower"], "narrow": ["narrower"], "near": ["nearer"], "often": ["oftener"], "poor": ["poorer"],
            "rich": ["richer"], "short": ["shorter"], "smooth": ["smoother"], "soft": ["softer"], "soon": ["sooner"], "sore": ["sorer"], "strong": ["stronger"],
            "swift": ["swifter"], "tall": ["taller"], "vile": ["viler"], "white": ["whiter"], "wise": ["wiser"], "young": ["younger"], "easy": ["easier"],
            "happy": ["happier"], "mighty": ["mightier"],
            // Ordinal numbers.
            "three": ["third"], "four": ["fourth"], "five": ["fifth"], "six": ["sixth"], "seven": ["seventh"], "eight": ["eighth"], "nine": ["ninth"], "ten": ["tenth"],
            "eleven": ["eleventh"], "twelve": ["twelfth"], "thirteen": ["thirteenth"], "fourteen": ["fourteenth"], "fifteen": ["fifteenth"],
            "sixteen": ["sixteenth"], "seventeen": ["seventeenth"], "eighteen": ["eighteenth"], "nineteen": ["nineteenth"], "twenty": ["twentieth"],
            "thirty": ["thirtieth"], "forty": ["fortieth"], "fifty": ["fiftieth"], "hundred": ["hundredth"], "thousand": ["thousandth"],
        ]
        var map = [String: String]()
        for (word, forms) in families { for form in forms { map[form] = word } }
        return map
    }()
    /// Words that only look like they end in -est, -eth or -ing.
    private static let unchanged: Set<String> = [
        "priest", "beast", "feast", "east", "west", "least", "forest", "harvest", "honest", "interest", "request",
        "guest", "breast", "chest", "conquest", "manifest", "earnest", "tempest", "wrest", "arrest", "unrest",
        "suggest", "digest", "molest", "modest", "protest", "contest", "behest", "crest", "quest", "invest",
        "morning", "evening", "nothing", "anything", "something", "everything", "king", "thing", "ring", "wing",
        "sing", "spring", "string", "bring", "sling", "swing", "sting", "cling", "during",
    ]
    private static let vowels = Set("aeiouy")

    /// The stem of a comparison key (lowercase, as `Comparison.keys(in:)` gives).
    static func stem(_ key: String) -> String {
        var word = key
        if word.hasSuffix("'s") { word.removeLast(2) }
        if let base = irregular[word] { return finish(base) }
        if let base = derived[word] { return stem(base) }
        guard word.count > 3, word.allSatisfy(\.isLetter), !unchanged.contains(word) else { return word }
        // A plural or verb -s first, so "offerings" goes on to lose its -ing.
        if let single = singular(word) {
            word = single
            if let base = irregular[word] { return finish(base) }
            // "righteousnesses" only loses its s.
            if let base = derived[word] ?? (word.hasSuffix("sse") ? derived[String(word.dropLast())] : nil) { return stem(base) }
            if unchanged.contains(word) { return word }
        }
        return finish(withoutVerbEnding(word))
    }

    /// "cities" → "city", "loves" → "love"; nil when the word doesn't end in a plural or verb -s
    /// (bless, Jesus, this).
    private static func singular(_ word: String) -> String? {
        if word.hasSuffix("ies"), word.count - 3 >= 2 { return word.dropLast(3) + "y" }
        guard word.hasSuffix("s"), !word.hasSuffix("ss"), !word.hasSuffix("us"), !word.hasSuffix("is"), word.count - 1 >= 3 else { return nil }
        return String(word.dropLast())
    }

    /// The word without one verb ending, longest first: -edst, -eth, -est, -ing, -ed, with -ied and its
    /// kin back to -y ("carried" → "carry"). An ending stays when too little (or no vowel) would be left.
    private static func withoutVerbEnding(_ word: String) -> String {
        let endings: [(suffix: String, keep: Int, replacement: String, needsVowel: Bool)] = [
            ("iedst", 2, "y", false), ("edst", 3, "", true), ("iest", 2, "y", false), ("ieth", 2, "y", false),
            ("ied", 2, "y", false), ("eth", 2, "", true), ("est", 2, "", true), ("ing", 3, "", true), ("ed", 3, "", true),
        ]
        for ending in endings where word.hasSuffix(ending.suffix) {
            // -eed is part of words like "need" and "seed".
            if ending.suffix == "ed" && word.hasSuffix("eed") { continue }
            let rest = word.dropLast(ending.suffix.count)
            guard rest.count >= ending.keep, !ending.needsVowel || rest.contains(where: vowels.contains) else { continue }
            return rest + ending.replacement
        }
        return word
    }

    /// A silent e goes, so "love" meets "lov(ed)", and a doubled final consonant is undoubled, so
    /// "sinn(ed)" meets "sin". Short words are left alone ("the", "add", "inn").
    private static func finish(_ word: String) -> String {
        var stem = word
        if stem.count > 3, stem.hasSuffix("e") { stem.removeLast() }
        if stem.count > 3, let last = stem.last, last == stem.dropLast().last, !"lsz".contains(last), !vowels.contains(last) {
            stem.removeLast()
        }
        return stem
    }
}
