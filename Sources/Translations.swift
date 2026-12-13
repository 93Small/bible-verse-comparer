import Foundation

/// The Bible translations built into the app, all in the public domain. Each is a folder of book files
/// laid out like the KJV's, so a translation is just a Bible folder the app ships with.
enum Translation: String, CaseIterable, Identifiable, Sendable {
    case kjv = "KJV", asv = "ASV", ylt = "YLT", bsb = "BSB"

    var id: Self { self }
    var name: String {
        switch self {
        case .kjv: "King James Version (1769)"
        case .asv: "American Standard Version (1901)"
        case .ylt: "Young’s Literal Translation (1898)"
        case .bsb: "Berean Standard Bible (2023)"
        }
    }
    /// "KJV — King James Version (1769)", for menus.
    var menuTitle: String { "\(rawValue) — \(name)" }

    /// The translation's folder inside the app (or another bundle, for tests).
    func folder(in bundle: Bundle = .main) -> URL? {
        guard let resources = bundle.resourceURL else { return nil }
        return self == .kjv
            ? resources.appendingPathComponent("Bible Books")
            : resources.appendingPathComponent("Translations").appendingPathComponent(rawValue)
    }

    /// The built-in translation in `folder`, if it is one.
    static func at(_ folder: URL?, in bundle: Bundle = .main) -> Translation? {
        guard let folder = folder?.standardizedFileURL else { return nil }
        return allCases.first { $0.folder(in: bundle)?.standardizedFileURL == folder }
    }
}
