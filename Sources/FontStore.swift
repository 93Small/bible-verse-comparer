import Foundation
import AppKit
import CoreText
import os
import UniformTypeIdentifiers

/// Font Manager enumeration is relatively expensive and the Mac's installed families don't change while
/// the app is running, so they're listed once. Fonts the app loads itself (FontStore) aren't in that
/// list, even once usable, so they're added here. PDF rendering and the font picker share the result.
enum InstalledFontCatalog {
    private struct State {
        let system: [String]
        /// Each font store's loaded families, by its folder.
        var loaded = [URL: [String]]()
        var families: [String]
        var set: Set<String>
    }
    private static let current: OSAllocatedUnfairLock<State> = {
        let system = NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }.sorted()
        return OSAllocatedUnfairLock(initialState: State(system: system, families: system, set: Set(system)))
    }()
    /// Read from render tasks as well as the main thread.
    static var families: [String] { current.withLock { $0.families } }
    static var familySet: Set<String> { current.withLock { $0.set } }
    /// Records the families a font store has loaded.
    static func setLoaded(_ families: [String], by store: URL) {
        current.withLock { state in
            state.loaded[store] = families
            state.set = Set(state.system).union(state.loaded.values.joined())
            state.families = state.set.sorted()
        }
    }
}

/// Font files the user has loaded for PDF, PNG and SVG pages, copied into the app's storage and made
/// available to this app only (nothing is installed on the Mac). They're registered again at each launch.
struct FontStore: Sendable {
    let folder: URL

    static let shared = FontStore(folder: (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        ?? FileManager.default.temporaryDirectory).appendingPathComponent("Fonts", isDirectory: true))
    static let maxFileSize = 50 * 1_048_576
    /// TrueType, OpenType and collections of them (.ttf, .otf, .ttc).
    static let supportedTypes: [UTType] = [.font]

    /// One stored font file and the families it holds (a collection can hold several).
    struct LoadedFont: Identifiable, Equatable {
        let url: URL
        let families: [String]
        var id: URL { url }
        var fileName: String { url.lastPathComponent }
    }

    /// The families a font file holds; empty if it isn't a readable font.
    static func families(in url: URL) -> [String] {
        let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] ?? []
        let names = descriptors.compactMap { CTFontDescriptorCopyAttribute($0, kCTFontFamilyNameAttribute) as? String }
        return Array(Set(names)).sorted()
    }

    /// Every stored font file, in the order loaded.
    var fonts: [LoadedFont] {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return items.sorted { a, b in
            let dates = [a, b].map { (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast }
            return dates[0] < dates[1]
        }.compactMap { item in
            guard let file = (try? FileManager.default.contentsOfDirectory(at: item, includingPropertiesForKeys: nil))?.first else { return nil }
            let families = Self.families(in: file)
            return families.isEmpty ? nil : LoadedFont(url: file, families: families)
        }
    }

    /// Makes every stored font available to the app (at launch).
    func registerAll() {
        let fonts = fonts
        for font in fonts { CTFontManagerRegisterFontsForURL(font.url as CFURL, .process, nil) }
        InstalledFontCatalog.setLoaded(fonts.flatMap(\.families), by: folder)
    }

    /// Checks that the file is a font of reasonable size, copies it into the store and makes it available.
    /// Returns its families.
    func importFont(from source: URL) throws -> [String] {
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= Self.maxFileSize else { throw AppFailure("“\(source.lastPathComponent)” is larger than 50 MB. Choose a smaller font file.") }
        let families = Self.families(in: source)
        guard !families.isEmpty else { throw AppFailure("“\(source.lastPathComponent)” isn't a font this Mac can read. Choose a TrueType or OpenType font (.ttf, .otf or .ttc).") }
        // The same file loaded again is used where it is.
        if let existing = fonts.first(where: { $0.fileName == source.lastPathComponent && FileManager.default.contentsEqual(atPath: $0.url.path, andPath: source.path) }) {
            return existing.families
        }
        let destination = folder.appendingPathComponent(UUID().uuidString, isDirectory: true).appendingPathComponent(source.lastPathComponent)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: source, to: destination)
        var failure: Unmanaged<CFError>?
        guard CTFontManagerRegisterFontsForURL(destination as CFURL, .process, &failure) else {
            let installed = families.allSatisfy(InstalledFontCatalog.familySet.contains)
            try? FileManager.default.removeItem(at: destination.deletingLastPathComponent())
            // A font already installed on the Mac can't be loaded twice; it's in the list already.
            if installed { return families }
            throw AppFailure("“\(source.lastPathComponent)” couldn't be loaded: \((failure?.takeRetainedValue()).map { CFErrorCopyDescription($0) as String } ?? "the font may be damaged").")
        }
        InstalledFontCatalog.setLoaded(fonts.flatMap(\.families), by: folder)
        return families
    }

    /// Stops using a stored font file and deletes it.
    func remove(_ font: LoadedFont) {
        CTFontManagerUnregisterFontsForURL(font.url as CFURL, .process, nil)
        try? FileManager.default.removeItem(at: font.url.deletingLastPathComponent())
        InstalledFontCatalog.setLoaded(fonts.flatMap(\.families), by: folder)
    }
}
