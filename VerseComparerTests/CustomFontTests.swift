import Testing
import Foundation
import AppKit
import PDFKit
@testable import Bible_Verse_Comparer

/// Loading a font file that isn't installed and using it for the pages. Each test has its own store.
@Suite("Custom fonts", .serialized)
@MainActor
struct CustomFontTests {
    /// A font file whose family isn't installed: a stand-in for one the user downloaded. It's the test
    /// bundle's Gochi Hand (SIL Open Font License, Fixtures/GochiHand-OFL.txt), so the tests run on any Mac,
    /// CI runners included. If this Mac has Gochi Hand installed, it's a font file macOS ships but hasn't
    /// activated, from /System/Library/AssetsV2. Nil if this Mac has neither.
    static let uninstalledFont: URL? = {
        let installed = InstalledFontCatalog.familySet
        func notInstalled(_ file: URL) -> Bool {
            let families = FontStore.families(in: file)
            return families.count == 1 && !installed.contains(families[0])
        }
        if let bundled = Bundle(for: FixtureBundleToken.self).url(forResource: "GochiHand-Regular", withExtension: "ttf"),
           notInstalled(bundled) {
            return bundled
        }
        let root = URL(fileURLWithPath: "/System/Library/AssetsV2", isDirectory: true)
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return nil }
        for case let file as URL in files where ["ttf", "otf"].contains(file.pathExtension.lowercased()) && notInstalled(file) {
            return file
        }
        return nil
    }()

    static func temporaryFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("CustomFontTests-\(UUID().uuidString)", isDirectory: true)
    }

    @Test func aLoadedFontIsUsedForThePages() throws {
        let source = try #require(Self.uninstalledFont)
        let family = FontStore.families(in: source)[0]
        let store = FontStore(folder: Self.temporaryFolder())
        defer { store.fonts.forEach(store.remove); try? FileManager.default.removeItem(at: store.folder) }
        #expect(!InstalledFontCatalog.familySet.contains(family))

        #expect(try store.importFont(from: source) == [family])
        #expect(store.fonts.map(\.families) == [[family]])
        #expect(InstalledFontCatalog.familySet.contains(family) && InstalledFontCatalog.families.contains(family))

        var options = Options()
        options.pdfFont = family
        let documents = Documents(comparison: Comparison(bundledBible.select("John 3:16").verses), options: options)
        #expect(documents.fonts(size: 12, family: family)[0].familyName == family)
        // The PDF embeds the font.
        let pdf = try #require(PDFDocument(data: try documents.pdf().data))
        let fonts = try #require(pdf.page(at: 0)?.pageRef?.dictionary).fontNames
        let postScript = try #require(NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: 12)?.fontName)
        #expect(fonts.contains { $0.hasSuffix(postScript) }, "fonts in the PDF: \(fonts)")
    }

    @Test func loadingTheSameFileTwiceKeepsOneCopy() throws {
        let source = try #require(Self.uninstalledFont)
        let store = FontStore(folder: Self.temporaryFolder())
        defer { store.fonts.forEach(store.remove); try? FileManager.default.removeItem(at: store.folder) }
        _ = try store.importFont(from: source)
        _ = try store.importFont(from: source)
        #expect(store.fonts.count == 1)
    }

    @Test func removingAFontStopsUsingIt() throws {
        let source = try #require(Self.uninstalledFont)
        let family = FontStore.families(in: source)[0]
        let store = FontStore(folder: Self.temporaryFolder())
        defer { try? FileManager.default.removeItem(at: store.folder) }
        _ = try store.importFont(from: source)
        store.remove(try #require(store.fonts.first))
        #expect(store.fonts.isEmpty)
        #expect(!InstalledFontCatalog.familySet.contains(family))
        // The pages fall back to the default font.
        let fonts = Documents(comparison: Comparison(bundledBible.select("John 3:16").verses), options: Options()).fonts(size: 12, family: family)
        #expect(fonts[0].familyName == Options.defaultPDFFont)
    }

    @Test func filesThatArentFontsAreRefused() throws {
        let folder = Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fake = folder.appendingPathComponent("Not a font.ttf")
        try Data("hello".utf8).write(to: fake)
        let store = FontStore(folder: folder.appendingPathComponent("Store", isDirectory: true))
        #expect(throws: AppFailure.self) { try store.importFont(from: fake) }
        #expect(store.fonts.isEmpty)
    }

    /// The app loads the font, chooses it, and lists it; removing it goes back to the default font.
    @Test func theAppChoosesALoadedFontAndForgetsItWhenRemoved() async throws {
        let source = try #require(Self.uninstalledFont)
        let family = FontStore.families(in: source)[0]
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        defer { try? FileManager.default.removeItem(at: model.fontStore.folder) }
        #expect(model.fontStore.folder != FontStore.shared.folder, "tests never touch the user's fonts")
        model.loadFonts(from: [source])
        #expect(model.options.pdfFont == family)
        #expect(model.loadedFonts.flatMap(\.families) == [family])
        model.removeFont(try #require(model.loadedFonts.first))
        #expect(model.loadedFonts.isEmpty)
        #expect(model.options.pdfFont == Options.defaultPDFFont)
    }
}

private extension CGPDFDictionaryRef {
    /// The BaseFont names of the page's fonts.
    var fontNames: [String] {
        var resources: CGPDFDictionaryRef?, fonts: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(self, "Resources", &resources), let resources,
              CGPDFDictionaryGetDictionary(resources, "Font", &fonts), let fonts else { return [] }
        final class Names { var list = [String]() }
        let names = Names()
        CGPDFDictionaryApplyBlock(fonts, { _, object, info in
            var font: CGPDFDictionaryRef?, base: UnsafePointer<CChar>?
            if CGPDFObjectGetValue(object, .dictionary, &font), let font, CGPDFDictionaryGetName(font, "BaseFont", &base), let base {
                Unmanaged<Names>.fromOpaque(info!).takeUnretainedValue().list.append(String(cString: base))
            }
            return true
        }, Unmanaged.passUnretained(names).toOpaque())
        return names.list
    }
}

/// Finds the test bundle, which holds the font fixture (Bundle.main is the app that hosts the tests).
private final class FixtureBundleToken {}
