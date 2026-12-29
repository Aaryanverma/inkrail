import Foundation
#if canImport(CryptoKit)
import CryptoKit
#elseif canImport(Glibc)
import Glibc
#endif

/// One content-addressed JPEG per library. Only repository coders receive this
/// context. All file operations run under the repository's library lock.
final class LibraryPhotos {
    static let key = CodingUserInfoKey(rawValue: "Inkrail.LibraryPhotos")!
    let folder: URL
    private let fm: FileManager
    private var loaded: [String: Polaroid] = [:]
    private(set) var failedReads = 0

    init(root: URL, fileManager: FileManager) {
        folder = root.appendingPathComponent("Photos", isDirectory: true)
        fm = fileManager
    }

    // A save decodes the primary and backup to compare their contents. Reuse
    // the verified prints, but never hide a disk change from a later operation.
    func reset() {
        loaded.removeAll()
        failedReads = 0
    }

    static func digest(_ data: Data) -> String? {
        #if canImport(CryptoKit)
        let bytes = SHA256.hash(data: data)
        #else
        // Standalone Swift core checks on Linux have no CryptoKit. Use the
        // system OpenSSL library without adding a package dependency on Mac.
        guard let library = dlopen("libcrypto.so.3", RTLD_LAZY) ?? dlopen("libcrypto.so", RTLD_LAZY) else { return nil }
        defer { dlclose(library) }
        typealias Hash = @convention(c) (UnsafeRawPointer?, Int, UnsafeMutablePointer<UInt8>) -> UnsafeMutablePointer<UInt8>?
        guard let symbol = dlsym(library, "SHA256") else { return nil }
        let hash = unsafeBitCast(symbol, to: Hash.self)
        var bytes = [UInt8](repeating: 0, count: 32)
        guard data.withUnsafeBytes({ hash($0.baseAddress, $0.count, &bytes) }) != nil else { return nil }
        #endif
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func validHash(_ hash: String) -> Bool {
        hash.utf8.count == 64 && hash.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private func attributes(_ url: URL) throws -> [FileAttributeKey: Any]? {
        do { return try fm.attributesOfItem(atPath: url.path) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
    }

    private func file(_ hash: String, createFolder: Bool) throws -> URL {
        guard Self.validHash(hash) else { throw CocoaError(.fileReadCorruptFile) }
        let type = try attributes(folder)?[.type] as? FileAttributeType
        if createFolder, type == nil {
            try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        } else if type != .typeDirectory {
            throw CocoaError(.fileReadNoPermission, userInfo: [NSFilePathErrorKey: folder.path])
        }
        return folder.appendingPathComponent(hash + ".jpg")
    }

    private func bytes(at url: URL) throws -> Data? {
        guard let info = try attributes(url) else { return nil }
        guard info[.type] as? FileAttributeType == .typeRegular,
              let size = info[.size] as? NSNumber, size.intValue <= Polaroid.maximumBytes else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: url.path])
        }
        return try Data(contentsOf: url)
    }

    func verifiedPhoto(_ hash: String) throws -> Polaroid {
        let url = try file(hash, createFolder: false)
        guard let data = try bytes(at: url), let photo = Polaroid(jpeg: data), photo.sha256 == hash else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return photo
    }

    func read(_ hash: String) throws -> Polaroid {
        if let cached = loaded[hash] { return cached }
        do {
            let photo = try verifiedPhoto(hash)
            if loaded.count >= Polaroid.maximumCount { loaded.removeAll(keepingCapacity: true) }
            loaded[hash] = photo
            return photo
        } catch {
            failedReads += 1
            throw error
        }
    }

    func store(_ photo: Polaroid) throws -> String {
        guard let hash = photo.sha256 else { throw CocoaError(.featureUnsupported) }
        if loaded[hash] != nil { return hash }
        let url = try file(hash, createFolder: true)
        if let existing = try bytes(at: url) {
            // Never replace an unexpected file at a content-addressed path.
            guard existing == photo.jpeg else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: url.path])
            }
        } else {
            let staged = folder.appendingPathComponent("\(UUID()).pending")
            try photo.jpeg.write(to: staged, options: .withoutOverwriting)
            defer { try? fm.removeItem(at: staged) }
            try fm.moveItem(at: staged, to: url)
        }
        loaded[hash] = photo
        return hash
    }
}
