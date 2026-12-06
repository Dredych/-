import Foundation

struct BridgeManifest: Codable {
    let schema: Int
    let jobId: String
    let name: String
    let album: String
    let createdAt: String
    let autoImport: Bool?
    let items: [BridgeItem]
    let photos: [BridgePhoto]?

    enum CodingKeys: String, CodingKey {
        case schema, name, album, items, photos
        case jobId = "job_id"
        case createdAt = "created_at"
        case autoImport = "auto_import"
    }
}

struct BridgePhoto: Codable {
    let id: String
    let order: Int
    let file: String
    let sha256: String
    let creationDate: String

    enum CodingKeys: String, CodingKey {
        case id, order, file, sha256
        case creationDate = "creation_date"
    }
}

struct BridgeItem: Codable {
    let id: String
    let order: Int
    let video: String
    let videoSha256: String
    let cover: String?
    let coverSha256: String?
    let creationDate: String

    enum CodingKeys: String, CodingKey {
        case id, order, video, cover
        case videoSha256 = "video_sha256"
        case coverSha256 = "cover_sha256"
        case creationDate = "creation_date"
    }
}

struct BridgeResult: Codable {
    let schema: Int
    let jobId: String
    let status: String
    let importedVideos: Int
    let importedCovers: Int
    let importedPhotos: Int?
    let completedAt: String
    let error: String?
    let assetIds: [String]?

    enum CodingKeys: String, CodingKey {
        case schema, status, error
        case jobId = "job_id"
        case importedVideos = "imported_videos"
        case importedCovers = "imported_covers"
        case importedPhotos = "imported_photos"
        case completedAt = "completed_at"
        case assetIds = "asset_ids"
    }
}

struct PendingJob: Identifiable {
    let id: String
    let name: String
    let itemCount: Int
    let directory: URL
    let autoImport: Bool
}

