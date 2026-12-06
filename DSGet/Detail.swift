import Foundation

/// Entier tolérant : DSM renvoie parfois les nombres sous forme de chaînes.
struct FlexInt64: Decodable, Equatable {
    let value: Int64
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let i = try? c.decode(Int64.self) {
            value = i
        } else if let s = try? c.decode(String.self), let i = Int64(s) {
            value = i
        } else if let d = try? c.decode(Double.self) {
            value = Int64(d)
        } else {
            value = 0
        }
    }
}

struct DSFile: Decodable, Equatable {
    let filename: String
    let size: FlexInt64?
    let size_downloaded: FlexInt64?
    let priority: String?
    let wanted: Bool?
    let index: Int?
}

struct DetailResp: Decodable { let tasks: [DetailTask] }

struct DetailTask: Decodable {
    let id: String
    let title: String
    let status: String
    let size: FlexInt64?
    let type: String?
    let additional: Additional?

    struct Additional: Decodable {
        let detail: Detail?
        let file: [DSFile]?
        let transfer: DSTask.Transfer?
    }

    struct Detail: Decodable {
        let destination: String?
        let uri: String?
        let create_time: FlexInt64?
        let connected_seeders: FlexInt64?
        let connected_leechers: FlexInt64?
    }

    var destination: String? { additional?.detail?.destination }
    var files: [DSFile] { additional?.file ?? [] }
}

struct FSItem: Decodable, Identifiable, Equatable {
    let name: String
    let path: String
    var id: String { path }
}
struct SharesData: Decodable { let shares: [FSItem] }
struct FilesData: Decodable { let files: [FSItem] }
