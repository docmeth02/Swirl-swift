import Foundation
import Crypto

/// RFC 2 §4.1 file types.
enum FileType: Int {
    case file = 0
    case directory = 1
    case uploads = 2
    case dropBox = 3
}

struct FileEntry {
    let path: String
    let type: FileType
    let size: Int64
    let created: Date
    let modified: Date

    var listingFields: [String] {
        [path, String(type.rawValue), String(size), WiredDate.string(created), WiredDate.string(modified)]
    }
}

/// Maps Wired paths ("/Uploads/foo.zip") onto the files directory, and keeps
/// per-folder metadata (folder type, comments) in hidden `.wired` folders,
/// the way the original server did.
final class FileStore {
    let root: URL
    let showDotFiles: Bool
    private let metadataName = ".wired"

    init(root: URL, showDotFiles: Bool) {
        self.root = root.standardizedFileURL
        self.showDotFiles = showDotFiles
    }

    // MARK: Paths

    /// Normalizes a client path to "/a/b". Returns nil for paths that try to
    /// climb out of the files directory or reach hidden metadata.
    func normalize(_ path: String) -> String? {
        var components: [String] = []
        for part in path.split(separator: "/", omittingEmptySubsequences: true) {
            let c = String(part)
            if c == "." { continue }
            if c == ".." { return nil }
            if c == metadataName { return nil }
            if c.hasPrefix(".") && !showDotFiles { return nil }
            if c.contains("\0") { return nil }
            components.append(c)
        }
        return "/" + components.joined(separator: "/")
    }

    func url(for normalizedPath: String) -> URL {
        var url = root
        for c in normalizedPath.split(separator: "/") { url.appendPathComponent(String(c)) }
        return url
    }

    /// Normalizes and resolves in one step; throws 520 for unusable paths.
    func resolve(_ path: String) throws -> (path: String, url: URL) {
        guard let p = normalize(path) else { throw WiredError(.fileNotFound) }
        return (p, url(for: p))
    }

    static func parent(of path: String) -> String {
        let parts = path.split(separator: "/")
        return "/" + parts.dropLast().joined(separator: "/")
    }

    static func name(of path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? ""
    }

    static func join(_ dir: String, _ name: String) -> String {
        dir == "/" ? "/" + name : dir + "/" + name
    }

    // MARK: Existence

    func exists(_ url: URL) -> (exists: Bool, isDirectory: Bool) {
        var isDir: ObjCBool = false
        let e = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        return (e, isDir.boolValue)
    }

    // MARK: Folder types

    func folderType(of url: URL) -> FileType {
        let typeURL = url.appendingPathComponent(metadataName).appendingPathComponent("type")
        guard let s = try? String(contentsOf: typeURL, encoding: .utf8),
              let n = Int(s.trimmingCharacters(in: .whitespacesAndNewlines)),
              let t = FileType(rawValue: n), t != .file else { return .directory }
        return t
    }

    func setFolderType(_ type: FileType, of url: URL) throws {
        let meta = url.appendingPathComponent(metadataName)
        try FileManager.default.createDirectory(at: meta, withIntermediateDirectories: true)
        let typeURL = meta.appendingPathComponent("type")
        if type == .directory {
            try? FileManager.default.removeItem(at: typeURL)
        } else {
            try "\(type.rawValue)\n".write(to: typeURL, atomically: true, encoding: .utf8)
        }
    }

    func type(of url: URL) -> FileType {
        exists(url).isDirectory ? folderType(of: url) : .file
    }

    /// Paths of every folder from the root down to `path` (optionally including it).
    private func ancestors(of path: String, includingSelf: Bool) -> [String] {
        let parts = path.split(separator: "/").map(String.init)
        let n = includingSelf ? parts.count : max(0, parts.count - 1)
        return (0..<n).map { "/" + parts[0...$0].joined(separator: "/") }
    }

    /// True if `path` lies inside (or is, when `includingSelf`) a drop box.
    func isInDropBox(_ path: String, includingSelf: Bool) -> Bool {
        ancestors(of: path, includingSelf: includingSelf).contains { folderType(of: url(for: $0)) == .dropBox }
    }

    /// RFC 2 §4.1: "upload" covers uploads and drop box folders (and their
    /// subfolders); "upload-anywhere" is needed everywhere else.
    func canUpload(into dir: String, privileges: Privileges) -> Bool {
        if privileges.has(.uploadAnywhere) { return true }
        guard privileges.has(.upload) else { return false }
        return ancestors(of: dir, includingSelf: true).contains {
            let t = folderType(of: url(for: $0))
            return t == .uploads || t == .dropBox
        }
    }

    // MARK: Comments

    private func commentsURL(forItemAt url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(metadataName).appendingPathComponent("comments")
    }

    private func readComments(_ file: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: file) else { return [:] }
        var result: [String: String] = [:]
        for record in data.split(separator: Wired.RS) {
            let parts = record.split(separator: Wired.FS, maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            result[String(decoding: parts[0], as: UTF8.self)] = String(decoding: parts[1], as: UTF8.self)
        }
        return result
    }

    private func writeComments(_ comments: [String: String], to file: URL) throws {
        if comments.isEmpty {
            try? FileManager.default.removeItem(at: file)
            return
        }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = Data()
        for (name, comment) in comments.sorted(by: { $0.key < $1.key }) {
            data.append(contentsOf: Array(name.utf8)); data.append(Wired.FS)
            data.append(contentsOf: Array(comment.utf8)); data.append(Wired.RS)
        }
        try data.write(to: file, options: .atomic)
    }

    func comment(for url: URL) -> String {
        readComments(commentsURL(forItemAt: url))[url.lastPathComponent] ?? ""
    }

    func setComment(_ comment: String, for url: URL) throws {
        let file = commentsURL(forItemAt: url)
        var comments = readComments(file)
        comments[url.lastPathComponent] = comment.isEmpty ? nil : comment
        try writeComments(comments, to: file)
    }

    /// Carries a comment along when an item is moved or renamed.
    func moveComment(from: URL, to: URL) {
        let c = comment(for: from)
        guard !c.isEmpty else { return }
        try? setComment("", for: from)
        try? setComment(c, for: to)
    }

    func removeComment(for url: URL) {
        try? setComment("", for: url)
    }

    // MARK: Listings

    private func visibleChildren(of url: URL) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        return names.filter { name in
            if name == metadataName { return false }
            if name.hasPrefix(".") && !showDotFiles { return false }
            return true
        }
    }

    func entry(path: String, url: URL) -> FileEntry? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        let modified = attrs[.modificationDate] as? Date ?? Date(timeIntervalSince1970: 0)
        let created = attrs[.creationDate] as? Date ?? modified
        let isDir = (attrs[.type] as? FileAttributeType) == .typeDirectory
        if isDir {
            return FileEntry(path: path, type: folderType(of: url), size: Int64(visibleChildren(of: url).count),
                             created: created, modified: modified)
        }
        // Follow symlinks for size so linked files show their real size.
        let size = (try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path))?[.size] as? NSNumber
        return FileEntry(path: path, type: .file, size: size?.int64Value ?? 0, created: created, modified: modified)
    }

    func list(path: String) -> [FileEntry] {
        let dirURL = url(for: path)
        return visibleChildren(of: dirURL)
            .compactMap { entry(path: FileStore.join(path, $0), url: dirURL.appendingPathComponent($0)) }
            // RFC 2 §7.4.4 says "sorted by filename, descending"; clients sort
            // for themselves, so we send a stable alphabetical order.
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// How many levels below a folder a recursive listing goes, as on the
    /// original server (WD_FILES_MAX_LEVEL).
    static let maximumListingDepth = 20

    /// Everything below `path`, each folder followed by what is in it. What
    /// is in a drop box is left out unless `includeDropBoxes`.
    func listRecursive(path: String, includeDropBoxes: Bool) -> [FileEntry] {
        var result: [FileEntry] = []
        /// `above` are the folders on the way down to `dir`, by their real paths.
        func walk(_ dir: String, level: Int, above: [String]) {
            for entry in list(path: dir) {
                result.append(entry)
                guard entry.type != .file, level < Self.maximumListingDepth,
                      includeDropBoxes || entry.type != .dropBox else { continue }
                // A folder that a link leads back up to is not gone into again.
                let real = url(for: entry.path).resolvingSymlinksInPath().path
                if above.contains(real) { continue }
                walk(entry.path, level: level + 1, above: above + [real])
            }
        }
        walk(path, level: 1, above: [url(for: path).resolvingSymlinksInPath().path])
        return result
    }

    func search(_ query: String, includeDropBoxes: Bool, limit: Int = 1000) -> [FileEntry] {
        var results: [FileEntry] = []
        var stack: [String] = ["/"]
        while let dir = stack.popLast(), results.count < limit {
            let dirURL = url(for: dir)
            for name in visibleChildren(of: dirURL) {
                let path = FileStore.join(dir, name)
                let childURL = dirURL.appendingPathComponent(name)
                let (_, isDir) = exists(childURL)
                if name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil,
                   let e = entry(path: path, url: childURL) {
                    results.append(e)
                    if results.count >= limit { break }
                }
                if isDir {
                    if !includeDropBoxes && folderType(of: childURL) == .dropBox { continue }
                    // Don't follow symlinked folders, to avoid cycles.
                    if (try? childURL.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true { continue }
                    stack.append(path)
                }
            }
        }
        return results
    }

    /// Total number of files and bytes, for the 200 Server Information message.
    func statistics() -> (count: Int, size: Int64) {
        var count = 0
        var size: Int64 = 0
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                                     options: [.skipsHiddenFiles]) else { return (0, 0) }
        for case let url as URL in e {
            guard let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), v.isRegularFile == true else { continue }
            count += 1
            size += Int64(v.fileSize ?? 0)
        }
        return (count, size)
    }

    func freeSpace(at url: URL) -> Int64 {
        let attrs = try? FileManager.default.attributesOfFileSystem(forPath: url.path)
        return (attrs?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
    }

    // MARK: Checksums

    /// The "Wired checksum": SHA-1 of the first megabyte, as lowercase hex.
    static func wiredChecksum(of url: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        var hasher = Insecure.SHA1()
        var remaining = Wired.checksumLength
        while remaining > 0 {
            guard let chunk = try? handle.read(upToCount: min(65536, remaining)), !chunk.isEmpty else { break }
            hasher.update(data: chunk)
            remaining -= chunk.count
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func size(of url: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }
}
