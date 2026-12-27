import Foundation
import SQLite3
import CryptoKit

// Native SQLite database + ZIP. Each export owns and closes its connection.
enum Anki {
    static func cardCSS(options: Options) -> String {
        ".card{font-family:Georgia;line-height:1.65;text-align:left;color:black;background:white}.front{font-size:\(options.ankiFrontSize)pt}.back{font-size:\(options.ankiBackSize)pt}sub{font-size:58%}"
    }

    /// A note's GUID. Anki matches notes by GUID when importing, so the same deck name and note key update
    /// the note already there, while a different deck name keeps its own notes (and its own title card).
    static func guid(deckName: String, key: String) -> String {
        Insecure.SHA1.hash(data: Data("KJV-Swift:\(deckName)\u{1f}\(key)".utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
    }

    /// What a flash card's note is about: the verse's canonical reference (never the displayed one, which
    /// changes with the Psalm and book-name settings), plus its focus word, phrase or word-list word.
    static func noteKey(_ documents: Documents, _ flashcard: Documents.Flashcard) -> String {
        let reference = documents.comparison.verses[flashcard.verseIndex].verse.reference
        let suffix = (flashcard.focusWord?.key ?? flashcard.focusPhrase.map { "phrase:\($0.key)" } ?? flashcard.focusListWord.map { "list:\($0.key)" }).map { ":\($0)" } ?? ""
        return reference + suffix
    }

    static func package(_ documents: Documents, deckName: String) throws -> Data {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let database = folder.appendingPathComponent("collection.anki2")
        var db: OpaquePointer?
        guard sqlite3_open(database.path, &db) == SQLITE_OK, let db = db else { if let db = db { sqlite3_close(db) }; throw AppFailure("Cannot create Anki database.") }
        var closed = false
        defer { if !closed { sqlite3_close(db) } }
        func execute(_ sql: String) throws {
            guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw AppFailure("Anki SQLite: \(String(cString: sqlite3_errmsg(db)))") }
        }
        // Prepared statements are cached by SQL text and reused for every row.
        var statements = [String: OpaquePointer]()
        defer { for statement in statements.values { sqlite3_finalize(statement) } }
        func insert(_ sql: String, _ values: [String]) throws {
            let statement: OpaquePointer
            if let cached = statements[sql] {
                statement = cached
                sqlite3_reset(cached); sqlite3_clear_bindings(cached)
            } else {
                var prepared: OpaquePointer?
                guard sqlite3_prepare_v2(db, sql, -1, &prepared, nil) == SQLITE_OK, let prepared = prepared else { throw AppFailure(String(cString: sqlite3_errmsg(db))) }
                statements[sql] = prepared; statement = prepared
            }
            for (i, value) in values.enumerated() {
                let status = value.withCString { sqlite3_bind_text(statement, Int32(i + 1), $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
                guard status == SQLITE_OK else { throw AppFailure("Could not bind Anki field.") }
            }
            guard sqlite3_step(statement) == SQLITE_DONE else { throw AppFailure(String(cString: sqlite3_errmsg(db))) }
        }
        func json(_ value: Any) throws -> String { String(data: try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]), encoding: .utf8)! }
        try execute("""
        PRAGMA journal_mode=DELETE;
        PRAGMA synchronous=OFF;
        CREATE TABLE col(id integer primary key,crt integer not null,mod integer not null,scm integer not null,ver integer not null,dty integer not null,usn integer not null,ls integer not null,conf text not null,models text not null,decks text not null,dconf text not null,tags text not null);
        CREATE TABLE notes(id integer primary key,guid text not null,mid integer not null,mod integer not null,usn integer not null,tags text not null,flds text not null,sfld integer not null,csum integer not null,flags integer not null,data text not null);
        CREATE TABLE cards(id integer primary key,nid integer not null,did integer not null,ord integer not null,mod integer not null,usn integer not null,type integer not null,queue integer not null,due integer not null,ivl integer not null,factor integer not null,reps integer not null,lapses integer not null,left integer not null,odue integer not null,odid integer not null,flags integer not null,data text not null);
        CREATE TABLE revlog(id integer primary key,cid integer not null,usn integer not null,ease integer not null,ivl integer not null,lastIvl integer not null,factor integer not null,time integer not null,type integer not null);
        CREATE TABLE graves(usn integer not null,oid integer not null,type integer not null);
        CREATE INDEX ix_notes_usn ON notes(usn); CREATE INDEX ix_cards_usn ON cards(usn); CREATE INDEX ix_revlog_usn ON revlog(usn); CREATE INDEX ix_cards_nid ON cards(nid); CREATE INDEX ix_cards_sched ON cards(did,queue,due); CREATE INDEX ix_revlog_cid ON revlog(cid); CREATE INDEX ix_notes_csum ON notes(csum);
        BEGIN;
        """)
        let now = Int(Date().timeIntervalSince1970), base = Int64(Date().timeIntervalSince1970 * 1000)
        let modelID = 1794000001, deckID = 1794000002
        let fields: [[String: Any]] = ["Front", "Back"].enumerated().map { ["name": $0.element, "ord": $0.offset, "sticky": false, "rtl": false, "font": "Arial", "size": 20] }
        let model: [String: Any] = ["id": modelID, "name": "KJV Compared Verse (Swift)", "type": 0, "mod": now, "usn": -1, "sortf": 0, "did": deckID, "flds": fields, "tmpls": [["name": "Reference to verse", "ord": 0, "qfmt": "<div class=front>{{Front}}</div>", "afmt": "{{FrontSide}}<hr id=answer><div class=back>{{Back}}</div>", "bqfmt": "", "bafmt": "", "did": NSNull()]], "css": cardCSS(options: documents.options), "req": [[0, "all", [0]]], "latexPre": "", "latexPost": "", "tags": []]
        func deck(_ id: Int, _ name: String) -> [String: Any] { ["id": id, "name": name, "mod": now, "usn": -1, "desc": "", "dyn": 0, "collapsed": false, "browserCollapsed": false, "conf": 1, "extendNew": 0, "extendRev": 0, "newToday": [0,0], "revToday": [0,0], "lrnToday": [0,0], "timeToday": [0,0]] }
        let conf: [String: Any] = ["activeDecks": [deckID], "curDeck": deckID, "newSpread": 0, "collapseTime": 1200, "timeLim": 0, "estTimes": true, "dueCounts": true, "curModel": modelID, "nextPos": documents.flashcards.count + 1, "sortType": "noteFld", "sortBackwards": false, "addToCur": true]
        let config: [String: Any] = ["id": 1, "name": "Default", "mod": now, "usn": 0, "maxTaken": 60, "autoplay": true, "timer": 0, "replayq": true, "new": ["delays": [1,10], "ints": [1,4,0], "initialFactor": 2500, "order": 1, "perDay": 20, "bury": false, "separate": true], "rev": ["perDay": 200, "ease4": 1.3, "fuzz": 0.05, "ivlFct": 1, "maxIvl": 36500, "bury": false, "minSpace": 1], "lapse": ["delays": [10], "mult": 0, "minInt": 1, "leechFails": 8, "leechAction": 0]]
        try insert("INSERT INTO col VALUES(1,?,?,?,11,0,-1,0,?,?,?,?,?)", [String(now), String(base), String(base), try json(conf), try json([String(modelID): model]), try json(["1": deck(1,"Default"), String(deckID): deck(deckID,deckName)]), try json(["1": config]), "{}"])
        if documents.options.titlePage {
            // The title card, due before every other card, with the key on its back.
            let card = documents.titleCard()
            let front = documents.htmlRuns(card.front, links: false).replacingOccurrences(of: "\n", with: "<br>")
            let back = documents.htmlRuns(card.back, links: false).replacingOccurrences(of: "\n", with: "<br>")
            let sortField = "0. " + documents.title
            let checksum = Insecure.SHA1.hash(data: Data(sortField.utf8)).prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            let noteGUID = Self.guid(deckName: deckName, key: "title card")
            let id = String(base - 1)
            try insert("INSERT INTO notes VALUES(?,?,?,?,?,?,?,?,?,0,'')", [id,noteGUID,String(modelID),String(now),"-1"," KJV VerseComparer ",front + "\u{1f}" + back,sortField,String(checksum)])
            try insert("INSERT INTO cards VALUES(?,?,?,?,?,-1,0,0,?,0,0,0,0,0,0,0,0,'')", [id,id,String(deckID),"0",String(now),"0"])
        }
        for (position, flashcard) in documents.flashcards.enumerated() {
            let i = flashcard.verseIndex
            let reference = documents.reference(i)
            let front = documents.htmlRuns(documents.card(documents.options.cardFrontContent, flashcard: flashcard, numbered: true), links: false)
            let back = documents.htmlRuns(documents.cardBack(flashcard), links: false)
            let wordSuffix = (flashcard.focusWord?.text ?? flashcard.focusPhrase?.text ?? flashcard.focusListWord?.text).map { " — \($0)" } ?? ""
            let sortField = (documents.options.numberVerses ? "\(flashcard.number). " : "") + reference + wordSuffix
            let checksum = Insecure.SHA1.hash(data: Data(sortField.utf8)).prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            let noteGUID = Self.guid(deckName: deckName, key: noteKey(documents, flashcard))
            let id = String(base + Int64(position))
            try insert("INSERT INTO notes VALUES(?,?,?,?,?,?,?,?,?,0,'')", [id,noteGUID,String(modelID),String(now),"-1"," KJV VerseComparer ",front + "\u{1f}" + back,sortField,String(checksum)])
            try insert("INSERT INTO cards VALUES(?,?,?,?,?,-1,0,0,?,0,0,0,0,0,0,0,0,'')", [id,id,String(deckID),"0",String(now),String(position + 1)])
        }
        try execute("COMMIT;")
        // sqlite3_close fails while statements are still open.
        for statement in statements.values { sqlite3_finalize(statement) }
        statements.removeAll()
        guard sqlite3_close(db) == SQLITE_OK else { throw AppFailure("Could not close Anki database.") }; closed = true
        return try Zip.archive([("collection.anki2", try Data(contentsOf: database)), ("media", Data("{}".utf8))])
    }
}

/// Minimal in-memory ZIP writer for .apkg packages. Building the archive in-process replaces launching
/// /usr/bin/zip, which cost ~65 ms per export. Entries are DEFLATE-compressed when that makes them smaller.
enum Zip {
    static func archive(_ entries: [(name: String, data: Data)], date: Date = Date()) throws -> Data {
        var output = Data(), directory = Data()
        let (time, day) = dosDateTime(date)
        for entry in entries {
            guard entry.data.count < Int(UInt32.max), let name = entry.name.data(using: .utf8) else { throw AppFailure("Anki package entry is too large.") }
            // NSData's .zlib is raw DEFLATE (no zlib header), which is what ZIP method 8 expects.
            let deflated = try? (entry.data as NSData).compressed(using: .zlib) as Data
            let compress = deflated.map { $0.count < entry.data.count } ?? false
            let body = compress ? deflated! : entry.data
            // Classic ZIP stores sizes and offsets in 32 bits; fail cleanly rather than trap past 4 GB.
            guard let offset = UInt32(exactly: output.count) else { throw AppFailure("Anki package is too large.") }
            let crc = crc32(entry.data)
            func header(_ signature: UInt32, central: Bool) -> Data {
                var h = Data()
                h.append(le: signature)
                if central { h.append(le: UInt16(20)) }            // version made by
                h.append(le: UInt16(20))                            // version needed to extract
                h.append(le: UInt16(0x0800))                        // flags: UTF-8 names
                h.append(le: UInt16(compress ? 8 : 0))              // method: deflate or stored
                h.append(le: time); h.append(le: day)
                h.append(le: crc); h.append(le: UInt32(body.count)); h.append(le: UInt32(entry.data.count))
                h.append(le: UInt16(name.count)); h.append(le: UInt16(0)) // extra field length
                if central {
                    h.append(le: UInt16(0)); h.append(le: UInt16(0)) // comment length, disk number
                    h.append(le: UInt16(0)); h.append(le: UInt32(0)) // internal, external attributes
                    h.append(le: offset)
                }
                h.append(name)
                return h
            }
            output.append(header(0x04034b50, central: false))
            output.append(body)
            directory.append(header(0x02014b50, central: true))
        }
        guard let directoryOffset = UInt32(exactly: output.count), output.count + directory.count < Int(UInt32.max),
              entries.count <= Int(UInt16.max) else { throw AppFailure("Anki package is too large.") }
        output.append(directory)
        output.append(le: UInt32(0x06054b50)); output.append(le: UInt16(0)); output.append(le: UInt16(0))
        output.append(le: UInt16(entries.count)); output.append(le: UInt16(entries.count))
        output.append(le: UInt32(directory.count)); output.append(le: directoryOffset); output.append(le: UInt16(0))
        return output
    }

    private static let crcTable: [UInt32] = (0..<256).map { n in
        (0..<8).reduce(UInt32(n)) { c, _ in c & 1 == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
    }
    static func crc32(_ data: Data) -> UInt32 {
        ~data.reduce(UInt32.max) { crcTable[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
    }
    private static func dosDateTime(_ date: Date) -> (UInt16, UInt16) {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max(1980, c.year ?? 1980)
        let time = (c.hour ?? 0) << 11 | (c.minute ?? 0) << 5 | (c.second ?? 0) / 2
        let day = (year - 1980) << 9 | (c.month ?? 1) << 5 | (c.day ?? 1)
        return (UInt16(time), UInt16(day))
    }
}

private extension Data {
    mutating func append<T: FixedWidthInteger>(le value: T) { Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) } }
}
