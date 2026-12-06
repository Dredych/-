import CryptoKit
import Foundation
import Photos

enum BridgeError: LocalizedError {
    case photoAccess
    case malformedManifest
    case missingFile(String)
    case checksum(String)
    case album(String)

    var errorDescription: String? {
        switch self {
        case .photoAccess: return "Нет полного доступа к медиатеке"
        case .malformedManifest: return "Манифест задания повреждён"
        case .missingFile(let name): return "Файл не найден: \(name)"
        case .checksum(let name): return "Контрольная сумма не совпала: \(name)"
        case .album(let name): return "Не удалось подготовить альбом: \(name)"
        }
    }
}

final class MediaImportService {
    private let manager = FileManager.default
    private let decoder = JSONDecoder()
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    var inboxURL: URL {
        let documents = manager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let inbox = documents.appendingPathComponent("MediaBridgeJobs", isDirectory: true)
        try? manager.createDirectory(at: inbox, withIntermediateDirectories: true)
        return inbox
    }

    func pendingJobs() -> [PendingJob] {
        let folders = (try? manager.contentsOfDirectory(
            at: inboxURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return folders.compactMap { directory in
            let manifestURL = directory.appendingPathComponent("manifest.json")
            let resultURL = directory.appendingPathComponent("result.json")
            guard manager.fileExists(atPath: manifestURL.path),
                  !manager.fileExists(atPath: resultURL.path),
                  let manifest = try? readManifest(at: manifestURL) else { return nil }
            return PendingJob(
                id: manifest.jobId,
                name: manifest.name,
                itemCount: manifest.items.count + (manifest.photos?.count ?? 0),
                directory: directory,
                autoImport: manifest.autoImport == true
            )
        }.sorted { $0.id < $1.id }
    }

    func pendingCleanupJobs() -> [URL] {
        let folders = (try? manager.contentsOfDirectory(
            at: inboxURL, includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles])) ?? []
        return folders.filter { directory in
            manager.fileExists(atPath: directory.appendingPathComponent("cleanup.json").path) &&
            !manager.fileExists(atPath: directory.appendingPathComponent("cleanup_result.json").path)
        }
    }

    func cleanupJob(at directory: URL) async throws {
        let resultURL = directory.appendingPathComponent("result.json")
        let cleanupURL = directory.appendingPathComponent("cleanup_result.json")
        do {
            let result = try decoder.decode(BridgeResult.self, from: Data(contentsOf: resultURL))
            guard result.status == "done" else { throw BridgeError.malformedManifest }
            try await authorizePhotos()
            let ids = result.assetIds ?? []
            guard !ids.isEmpty else { throw BridgeError.malformedManifest }
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
            if assets.count > 0 {
                var selected: [PHAsset] = []
                assets.enumerateObjects { asset, _, _ in selected.append(asset) }
                try await performChanges {
                    PHAssetChangeRequest.deleteAssets(selected as NSArray)
                }
            }
            let manifest = try readManifest(at: directory.appendingPathComponent("manifest.json"))
            for item in manifest.items {
                try? manager.removeItem(at: directory.appendingPathComponent(item.video))
                if let cover = item.cover {
                    try? manager.removeItem(at: directory.appendingPathComponent(cover))
                }
            }
            for photo in manifest.photos ?? [] {
                try? manager.removeItem(at: directory.appendingPathComponent(photo.file))
            }
            try Data("{\"status\":\"done\"}".utf8).write(to: cleanupURL, options: .atomic)
        } catch {
            let payload = ["status": "error", "error": error.localizedDescription]
            if let data = try? JSONSerialization.data(withJSONObject: payload) {
                try? data.write(to: cleanupURL, options: .atomic)
            }
            throw error
        }
    }

    func readManifest(at url: URL) throws -> BridgeManifest {
        guard let manifest = try? decoder.decode(BridgeManifest.self, from: Data(contentsOf: url)),
              manifest.schema == 1,
              (!manifest.items.isEmpty || !(manifest.photos ?? []).isEmpty) else { throw BridgeError.malformedManifest }
        return manifest
    }

    func importJob(_ job: PendingJob, progress: @escaping (Double, String) -> Void) async throws -> BridgeResult {
        let manifest = try readManifest(at: job.directory.appendingPathComponent("manifest.json"))
        try await authorizePhotos()
        var videoAlbum: PHAssetCollection?
        if !manifest.items.isEmpty {
            videoAlbum = try await fetchOrCreateAlbum(named: manifest.album)
        }
        var coverAlbum: PHAssetCollection?
        if manifest.items.contains(where: { $0.cover != nil }) {
            coverAlbum = try await fetchOrCreateAlbum(named: "FuckOS Covers")
        }
        var avatarAlbum: PHAssetCollection?
        if !(manifest.photos ?? []).isEmpty {
            avatarAlbum = try await fetchOrCreateAlbum(named: "FuckOS Avatars")
        }
        let formatter = ISO8601DateFormatter()
        let importDate = Date()
        var importedVideos = 0
        var importedCovers = 0
        var importedPhotos = 0
        var assetIds: [String] = []
        let total = manifest.items.count + manifest.items.filter { $0.cover != nil }.count + (manifest.photos?.count ?? 0)
        var completed = 0

        do {
            for (position, item) in manifest.items.sorted(by: { $0.order < $1.order }).enumerated() {
                let videoURL = job.directory.appendingPathComponent(item.video)
                try verify(videoURL, expected: item.videoSha256)
                progress(Double(completed) / Double(total), "Импортирую видео \(importedVideos + 1)/\(manifest.items.count)")
                let videoDate = manifest.autoImport == true
                    ? importDate.addingTimeInterval(-Double(position) * 2)
                    : formatter.date(from: item.creationDate)
                guard let videoAlbum else { throw BridgeError.album(manifest.album) }
                let assetId = try await importVideo(videoURL, date: videoDate, album: videoAlbum)
                assetIds.append(assetId)
                importedVideos += 1
                completed += 1

                if let coverName = item.cover, let coverHash = item.coverSha256 {
                    let coverURL = job.directory.appendingPathComponent(coverName)
                    try verify(coverURL, expected: coverHash)
                    progress(Double(completed) / Double(total), "Импортирую обложку \(importedCovers + 1)")
                    guard let coverAlbum else { throw BridgeError.album("FuckOS Covers") }
                    try await importImage(coverURL, date: videoDate, album: coverAlbum)
                    importedCovers += 1
                    completed += 1
                }
            }
            for (position, photo) in (manifest.photos ?? []).sorted(by: { $0.order < $1.order }).enumerated() {
                let photoURL = job.directory.appendingPathComponent(photo.file)
                try verify(photoURL, expected: photo.sha256)
                progress(Double(completed) / Double(total), "Импортирую фото \(importedPhotos + 1)/\(manifest.photos?.count ?? 0)")
                let photoDate = manifest.autoImport == true
                    ? importDate.addingTimeInterval(-Double(position) * 2)
                    : formatter.date(from: photo.creationDate)
                guard let avatarAlbum else { throw BridgeError.album("FuckOS Avatars") }
                try await importImage(photoURL, date: photoDate, album: avatarAlbum)
                importedPhotos += 1
                completed += 1
            }
            let result = BridgeResult(
                schema: 1, jobId: manifest.jobId, status: "done",
                importedVideos: importedVideos, importedCovers: importedCovers,
                importedPhotos: importedPhotos,
                completedAt: ISO8601DateFormatter().string(from: Date()), error: nil,
                assetIds: assetIds
            )
            try write(result, to: job.directory)
            progress(1, "Готово")
            return result
        } catch {
            let result = BridgeResult(
                schema: 1, jobId: manifest.jobId, status: "error",
                importedVideos: importedVideos, importedCovers: importedCovers,
                importedPhotos: importedPhotos,
                completedAt: ISO8601DateFormatter().string(from: Date()),
                error: error.localizedDescription, assetIds: assetIds
            )
            try? write(result, to: job.directory)
            throw error
        }
    }

    private func verify(_ url: URL, expected: String) throws {
        guard manager.fileExists(atPath: url.path) else { throw BridgeError.missingFile(url.lastPathComponent) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let data = try? handle.read(upToCount: 4 * 1024 * 1024)
            guard let data, !data.isEmpty else { return false }
            hasher.update(data: data)
            return true
        }) {}
        let actual = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard actual.caseInsensitiveCompare(expected) == .orderedSame else {
            throw BridgeError.checksum(url.lastPathComponent)
        }
    }

    private func write(_ result: BridgeResult, to directory: URL) throws {
        let data = try encoder.encode(result)
        let final = directory.appendingPathComponent("result.json")
        let temporary = directory.appendingPathComponent("result.json.tmp")
        try data.write(to: temporary, options: .atomic)
        try? manager.removeItem(at: final)
        try manager.moveItem(at: temporary, to: final)
    }

    private func authorizePhotos() async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else { throw BridgeError.photoAccess }
    }

    private func fetchAlbum(named name: String) -> PHAssetCollection? {
        let result = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        var match: PHAssetCollection?
        result.enumerateObjects { collection, _, stop in
            if collection.localizedTitle == name { match = collection; stop.pointee = true }
        }
        return match
    }

    private func fetchOrCreateAlbum(named name: String) async throws -> PHAssetCollection {
        if let existing = fetchAlbum(named: name) { return existing }
        var placeholder: PHObjectPlaceholder?
        try await performChanges {
            placeholder = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: name).placeholderForCreatedAssetCollection
        }
        guard let identifier = placeholder?.localIdentifier else { throw BridgeError.album(name) }
        let collection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [identifier], options: nil)
        guard let created = collection.firstObject else { throw BridgeError.album(name) }
        return created
    }

    private func importVideo(_ url: URL, date: Date?, album: PHAssetCollection) async throws -> String {
        var assetId: String?
        try await performChanges {
            guard let request = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url),
                  let placeholder = request.placeholderForCreatedAsset else { return }
            assetId = placeholder.localIdentifier
            request.creationDate = date
            PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray)
        }
        guard let assetId else { throw BridgeError.missingFile(url.lastPathComponent) }
        return assetId
    }

    private func importImage(_ url: URL, date: Date?, album: PHAssetCollection) async throws {
        try await performChanges {
            guard let request = PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url),
                  let placeholder = request.placeholderForCreatedAsset else { return }
            request.creationDate = date
            PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray)
        }
    }

    private func performChanges(_ changes: @escaping () -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges(changes) { success, error in
                if let error { continuation.resume(throwing: error) }
                else if success { continuation.resume(returning: ()) }
                else { continuation.resume(throwing: BridgeError.photoAccess) }
            }
        }
    }
}

