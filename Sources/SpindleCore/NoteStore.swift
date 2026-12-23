import Foundation
import Darwin

public enum NoteStoreError: Error, Equatable {
    case emptyNote
    case folderMissing(String)
    case noteMissing(String)
    case permissionDenied(String)
    case notUTF8(String)
    case io(String)
}

public struct NoteStore: Sendable {
    public init() {}

    /// Creates a new .md file, never overwriting: "title.md", "title 2.md", "title 3.md"...
    public func create(text: String, in folder: FolderRef, addDate: Bool, now: Date, calendar: Calendar) throws -> URL {
        guard !NoteText.isBlank(text) else { throw NoteStoreError.emptyNote }

        let folderPath = folder.url.path
        var info = stat()
        guard stat(folderPath, &info) == 0 else {
            throw Self.mapErrno(errno, missing: .folder(folderPath), fallbackPath: folderPath)
        }
        guard (info.st_mode & S_IFMT) == S_IFDIR else { throw NoteStoreError.folderMissing(folderPath) }

        let title = NoteText.title(for: text, now: now, calendar: calendar)
        let bytes = Array(NoteText.newNote(text: text, addDate: addDate, now: now, calendar: calendar).utf8)
        let nfcFolder = folderPath.precomposedStringWithCanonicalMapping

        var number = 1
        while true {
            let fileName = (number == 1 ? "\(title).md" : "\(title) \(number).md").precomposedStringWithCanonicalMapping
            let fullPath = Self.join(nfcFolder, fileName)
            let candidateURL = Self.nfcFileURL(fullPath)

            var coordinatorError: NSError?
            var outcome: Result<CreateAttempt, NoteStoreError>?
            let coordinator = NSFileCoordinator(filePresenter: nil)
            coordinator.coordinate(writingItemAt: candidateURL, options: [], error: &coordinatorError) { _ in
                outcome = Self.createExclusive(path: fullPath, bytes: bytes, folderPath: folderPath)
            }

            if let error = coordinatorError {
                throw Self.mapCoordinatorError(error, missing: .folder(folderPath), fallbackPath: fullPath)
            }
            guard let outcome else { throw NoteStoreError.io("file coordination produced no result") }
            switch outcome {
            case .success(.created):
                return candidateURL
            case .success(.exists):
                number += 1
            case .failure(let error):
                throw error
            }
        }
    }

    /// Makes the folder and any missing parents inside an existing vault. Fine if it is already there.
    public func createFolder(_ folder: FolderRef) throws {
        // mkdir with the NFC name; FileManager would store Hangul decomposed.
        var path = folder.vaultPath
        var info = stat()
        guard stat(path, &info) == 0 else { throw Self.mapErrno(errno, missing: .folder(path), fallbackPath: path) }
        for part in folder.relativePath.precomposedStringWithCanonicalMapping.split(separator: "/") {
            path = Self.join(path, String(part))
            if mkdir(path, 0o755) != 0, errno != EEXIST {
                throw Self.mapErrno(errno, missing: .folder(path), fallbackPath: path)
            }
            guard stat(path, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR else {
                throw NoteStoreError.io(String(cString: strerror(ENOTDIR)))
            }
        }
    }

    /// Re-reads the file right before writing and only ever appends bytes at the end.
    public func append(text: String, to file: URL, headingSuffix: String, now: Date, calendar: Calendar) throws {
        guard !NoteText.isBlank(text) else { throw NoteStoreError.emptyNote }

        let filePath = file.path
        var coordinatorError: NSError?
        var outcome: Result<Void, NoteStoreError>?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(writingItemAt: file, options: [], error: &coordinatorError) { url in
            outcome = Self.performAppend(
                path: url.path,
                text: text,
                headingSuffix: headingSuffix,
                now: now,
                calendar: calendar
            )
        }

        if let error = coordinatorError {
            throw Self.mapCoordinatorError(error, missing: .note(filePath), fallbackPath: filePath)
        }
        guard let outcome else { throw NoteStoreError.io("file coordination produced no result") }
        try outcome.get()
    }

    // MARK: - Create

    private enum CreateAttempt {
        case created
        case exists
    }

    private static func join(_ dir: String, _ name: String) -> String {
        dir.hasSuffix("/") ? dir + name : dir + "/" + name
    }

    /// `URL(fileURLWithPath:)` stores the path decomposed; build a file URL that keeps
    /// the NFC path bytes so the returned URL's `path` is the NFC one.
    private static func nfcFileURL(_ path: String) -> URL {
        let nfc = path.precomposedStringWithCanonicalMapping
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "%?#")
        if let encoded = nfc.addingPercentEncoding(withAllowedCharacters: allowed),
           let url = URL(string: "file://" + encoded),
           url.isFileURL
        {
            return url
        }
        return URL(fileURLWithPath: nfc)
    }

    private static func createExclusive(path: String, bytes: [UInt8], folderPath: String) -> Result<CreateAttempt, NoteStoreError> {
        let fd = open(path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o644)
        if fd < 0 {
            let code = errno
            if code == EEXIST { return .success(.exists) }
            return .failure(mapErrno(code, missing: .folder(folderPath), fallbackPath: path))
        }

        var written = 0
        var writeError: Int32?
        bytes.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            while written < bytes.count {
                let n = Darwin.write(fd, base + written, bytes.count - written)
                if n < 0 {
                    if errno == EINTR { continue }
                    writeError = errno
                    break
                }
                if n == 0 {
                    writeError = EIO
                    break
                }
                written += n
            }
        }

        if let writeError {
            Darwin.close(fd)
            unlink(path)
            return .failure(mapErrno(writeError, missing: .folder(folderPath), fallbackPath: path))
        }
        if Darwin.close(fd) != 0 {
            let code = errno
            unlink(path)
            return .failure(mapErrno(code, missing: .folder(folderPath), fallbackPath: path))
        }
        return .success(.created)
    }

    // MARK: - Append

    private static func performAppend(
        path: String,
        text: String,
        headingSuffix: String,
        now: Date,
        calendar: Calendar
    ) -> Result<Void, NoteStoreError> {
        let readFD = open(path, O_RDONLY | O_CLOEXEC)
        if readFD < 0 {
            let code = errno
            return .failure(mapErrno(code, missing: .note(path), fallbackPath: path))
        }
        var existingData = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        var readError: Int32?
        readLoop: while true {
            let n = buffer.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return 0 }
                return Darwin.read(readFD, base, raw.count)
            }
            if n < 0 {
                if errno == EINTR { continue }
                readError = errno
                break readLoop
            }
            if n == 0 { break readLoop }
            existingData.append(contentsOf: buffer[0..<n])
        }
        Darwin.close(readFD)
        if let readError {
            return .failure(mapErrno(readError, missing: .note(path), fallbackPath: path))
        }
        guard let existing = String(data: existingData, encoding: .utf8) else {
            return .failure(.notUTF8(path))
        }

        let originalLength = existingData.count
        let appendix = NoteText.appendix(
            existing: existing,
            text: text,
            headingSuffix: headingSuffix,
            now: now,
            calendar: calendar
        )
        let bytes = Array(appendix.utf8)

        let fd = open(path, O_WRONLY | O_APPEND | O_CLOEXEC)
        if fd < 0 {
            let code = errno
            return .failure(mapErrno(code, missing: .note(path), fallbackPath: path))
        }

        var written = 0
        var writeError: Int32?
        bytes.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            while written < bytes.count {
                let n = Darwin.write(fd, base + written, bytes.count - written)
                if n < 0 {
                    if errno == EINTR { continue }
                    writeError = errno
                    break
                }
                if n == 0 {
                    writeError = EIO
                    break
                }
                written += n
            }
        }

        if let writeError {
            // Roll back only when the file is exactly "original + what we wrote".
            var info = stat()
            if fstat(fd, &info) == 0, Int(info.st_size) == originalLength + written {
                _ = ftruncate(fd, off_t(originalLength))
            }
            Darwin.close(fd)
            return .failure(mapErrno(writeError, missing: .note(path), fallbackPath: path))
        }
        if Darwin.close(fd) != 0 {
            let code = errno
            return .failure(mapErrno(code, missing: .note(path), fallbackPath: path))
        }
        return .success(())
    }

    // MARK: - Error mapping

    private enum MissingKind {
        case folder(String)
        case note(String)
    }

    private static func mapErrno(_ code: Int32, missing: MissingKind, fallbackPath: String) -> NoteStoreError {
        switch code {
        case EACCES, EPERM:
            return .permissionDenied(fallbackPath)
        case ENOENT, ENOTDIR:
            switch missing {
            case .folder(let path): return .folderMissing(path)
            case .note(let path): return .noteMissing(path)
            }
        default:
            return .io(String(cString: strerror(code)))
        }
    }

    private static func mapCoordinatorError(_ error: NSError, missing: MissingKind, fallbackPath: String) -> NoteStoreError {
        let ns = error as NSError
        if ns.domain == NSPOSIXErrorDomain {
            return mapErrno(Int32(ns.code), missing: missing, fallbackPath: fallbackPath)
        }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            let mapped = mapCoordinatorError(underlying, missing: missing, fallbackPath: fallbackPath)
            if case .io = mapped {
                // Keep looking at the outer error.
            } else {
                return mapped
            }
        }
        if ns.domain == NSCocoaErrorDomain {
            switch ns.code {
            case NSFileWriteNoPermissionError, NSFileReadNoPermissionError:
                return .permissionDenied(fallbackPath)
            case NSFileNoSuchFileError, NSFileReadNoSuchFileError:
                switch missing {
                case .folder(let path): return .folderMissing(path)
                case .note(let path): return .noteMissing(path)
                }
            default:
                break
            }
        }
        return .io(ns.localizedDescription)
    }
}
