import XCTest
@testable import OffhandCore

final class ChromeImportTests: XCTestCase {
    func testCopiesLoginsButNotExtensionsCachesOrTabs() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("offhand-import-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Default")
        let destination = root.appendingPathComponent("Copy")

        let files = [
            "Cookies", "Login Data", "History", "Bookmarks", "Network/Cookies",
            "Local Storage/leveldb/000003.log",
            "IndexedDB/https_docs.google.com_0.indexeddb.leveldb/CURRENT",
            "IndexedDB/chrome-extension_nkbihfbeogaeaoehlefnkodbefgpgknn_0.indexeddb.leveldb/CURRENT",
            "WebStorage/3013/IndexedDB/data", "WebStorage/3013/CacheStorage/big",
            "Preferences", "Secure Preferences", "Web Data",
            "Extensions/abc/1.0/manifest.json", "Local Extension Settings/abc/000003.log",
            "Sessions/Session_1", "Sessions_Encrypted/Session_1", "File System/000/p",
            "Service Worker/CacheStorage/big",
        ]
        for file in files {
            let url = source.appendingPathComponent(file)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(file.utf8).write(to: url)
        }

        try ChromeImport.copyAllowed(from: source, to: destination)

        func copied(_ path: String) -> Bool {
            FileManager.default.fileExists(atPath: destination.appendingPathComponent(path).path)
        }
        for path in ["Cookies", "Login Data", "History", "Bookmarks", "Network/Cookies", "Local Storage/leveldb/000003.log",
                     "IndexedDB/https_docs.google.com_0.indexeddb.leveldb/CURRENT", "WebStorage/3013/IndexedDB/data"] {
            XCTAssertTrue(copied(path), path)
        }
        for path in ["IndexedDB/chrome-extension_nkbihfbeogaeaoehlefnkodbefgpgknn_0.indexeddb.leveldb", "WebStorage/3013/CacheStorage",
                     "Preferences", "Secure Preferences", "Web Data", "Extensions", "Local Extension Settings",
                     "Sessions", "Sessions_Encrypted", "File System", "Service Worker"] {
            XCTAssertFalse(copied(path), path)
        }
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("Cookies"), encoding: .utf8), "Cookies")
    }
}
