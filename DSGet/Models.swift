import SwiftUI

struct Resp<T: Decodable>: Decodable {
    let success: Bool
    let data: T?
    let error: ErrBody?
}
struct ErrBody: Decodable { let code: Int }
struct LoginData: Decodable { let sid: String }
struct TaskList: Decodable { let tasks: [DSTask] }

struct DSTask: Identifiable, Equatable, Decodable {
    let id: String
    let title: String
    let size: Int64?
    let status: String
    let additional: Additional?

    struct Additional: Equatable, Decodable { let transfer: Transfer? }
    struct Transfer: Equatable, Decodable {
        let size_downloaded: Int64?
        let size_uploaded: Int64?
        let speed_download: Int64?
        let speed_upload: Int64?
    }

    var downloaded: Int64 { additional?.transfer?.size_downloaded ?? 0 }
    var total: Int64 { size ?? 0 }
    var speedDown: Int64 { additional?.transfer?.speed_download ?? 0 }
    var speedUp: Int64 { additional?.transfer?.speed_upload ?? 0 }

    var progress: Double {
        if total > 0 { return min(1, Double(downloaded) / Double(total)) }
        return status == "finished" || status == "seeding" ? 1 : 0
    }

    var label: String {
        switch status {
        case "waiting", "filehosting_waiting": return "En attente"
        case "downloading": return "Téléchargement"
        case "paused": return "En pause"
        case "finishing": return "Finalisation"
        case "finished": return "Terminé"
        case "hash_checking": return "Vérification"
        case "seeding": return "Partage"
        case "extracting": return "Extraction"
        case "error": return "Erreur"
        default: return status
        }
    }

    var color: Color {
        switch status {
        case "downloading": return Color(red: 0.0, green: 0.48, blue: 1.0)
        case "finished", "seeding": return Color(red: 0.13, green: 0.62, blue: 0.38)
        case "error": return .red
        case "hash_checking", "extracting", "finishing": return .orange
        default: return .gray
        }
    }

    var symbol: String {
        switch status {
        case "downloading": return "arrow.down"
        case "finished": return "checkmark"
        case "seeding": return "arrow.up"
        case "paused": return "pause.fill"
        case "error": return "exclamationmark"
        case "hash_checking", "extracting", "finishing": return "gearshape.fill"
        default: return "clock"
        }
    }

    var isPausable: Bool {
        ["downloading", "waiting", "seeding", "hash_checking", "filehosting_waiting"].contains(status)
    }
    var isResumable: Bool { status == "paused" || status == "error" }

    var statusLine: String {
        if status == "finished" { return "Terminé · \(Fmt.bytes(total))" }
        return "\(label) · \(Int(progress * 100)) % · \(Fmt.bytes(downloaded)) / \(Fmt.bytes(total))"
    }

    var rightLine: String {
        switch status {
        case "downloading":
            var s = "\(Fmt.bytes(speedDown))/s"
            if speedDown > 0, total > downloaded {
                s += " · " + Fmt.eta(Double(total - downloaded) / Double(speedDown))
            }
            return s
        case "seeding":
            return "↑ \(Fmt.bytes(speedUp))/s"
        default:
            return ""
        }
    }
}

enum Fmt {
    static func bytes(_ b: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: b, countStyle: .file)
    }
    static func eta(_ s: Double) -> String {
        if !s.isFinite || s <= 0 { return "" }
        if s < 60 { return "\(Int(s)) s" }
        if s < 3600 { return "\(Int(s / 60)) min" }
        if s < 86400 { return "\(Int(s / 3600)) h \(String(format: "%02d", Int(s.truncatingRemainder(dividingBy: 3600) / 60)))" }
        return "\(Int(s / 86400)) j"
    }
}

enum TaskFilter: String, CaseIterable, Identifiable {
    case all = "Tous"
    case active = "En cours"
    case paused = "En pause"
    case done = "Terminés"
    case seeding = "Partage"
    case error = "Erreurs"

    var id: String { rawValue }

    func matches(_ t: DSTask) -> Bool {
        switch self {
        case .all: return true
        case .active: return ["downloading", "hash_checking", "extracting", "finishing"].contains(t.status)
        case .paused: return ["paused", "waiting", "filehosting_waiting"].contains(t.status)
        case .done: return t.status == "finished"
        case .seeding: return t.status == "seeding"
        case .error: return t.status == "error"
        }
    }
}
