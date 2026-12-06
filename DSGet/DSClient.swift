import Foundation

enum DSErr: Error {
    case api(Int)
    case http(Int)
    case badURL
    case notConnected
}

final class DSClient {
    let base: URL
    var sid: String?
    private let session: URLSession

    init(base: URL, sid: String?) {
        self.base = base
        self.sid = sid
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        cfg.waitsForConnectivity = false
        self.session = URLSession(configuration: cfg)
    }

    static func normalize(_ s: String) -> URL? {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        if !t.contains("://") { t = "https://" + t }
        while t.hasSuffix("/") { t.removeLast() }
        return URL(string: t)
    }

    // MARK: - Bas niveau

    private func enc(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    private func encode(_ p: [String: String]) -> String {
        p.map { "\(enc($0.key))=\(enc($0.value))" }.joined(separator: "&")
    }

    private func send(path: String,
                      query: [String: String] = [:],
                      form: [String: String]? = nil,
                      multipart: (body: Data, boundary: String)? = nil) async throws -> Data {
        var q = query
        if let sid = sid { q["_sid"] = sid }
        var s = base.absoluteString + "/webapi/" + path
        if !q.isEmpty { s += "?" + encode(q) }
        guard let url = URL(string: s) else { throw DSErr.badURL }

        var req = URLRequest(url: url)
        if let form = form {
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = Data(encode(form).utf8)
        } else if let mp = multipart {
            req.httpMethod = "POST"
            req.setValue("multipart/form-data; boundary=\(mp.boundary)", forHTTPHeaderField: "Content-Type")
            req.httpBody = mp.body
        }

        let (data, resp) = try await session.data(for: req)
        if let h = resp as? HTTPURLResponse, h.statusCode != 200 { throw DSErr.http(h.statusCode) }
        return data
    }

    private func check(_ data: Data) throws {
        struct Basic: Decodable {
            let success: Bool
            let error: ErrBody?
        }
        let b = try JSONDecoder().decode(Basic.self, from: data)
        if !b.success { throw DSErr.api(b.error?.code ?? -1) }
    }

    // MARK: - Authentification

    func login(user: String, pass: String, otp: String?) async throws {
        var f = ["api": "SYNO.API.Auth", "version": "6", "method": "login",
                 "account": user, "passwd": pass, "session": "DownloadStation", "format": "sid"]
        if let otp = otp, !otp.isEmpty { f["otp_code"] = otp }
        sid = nil
        let d = try await send(path: "auth.cgi", form: f)
        let r = try JSONDecoder().decode(Resp<LoginData>.self, from: d)
        guard r.success, let newSid = r.data?.sid else { throw DSErr.api(r.error?.code ?? -1) }
        sid = newSid
    }

    func logout() async {
        _ = try? await send(path: "auth.cgi",
                            query: ["api": "SYNO.API.Auth", "version": "6",
                                    "method": "logout", "session": "DownloadStation"])
        sid = nil
    }

    // MARK: - Download Station

    private let taskPath = "DownloadStation/task.cgi"
    private let taskApi = "SYNO.DownloadStation.Task"

    func list() async throws -> [DSTask] {
        let d = try await send(path: taskPath,
                               query: ["api": taskApi, "version": "1", "method": "list",
                                       "additional": "transfer", "limit": "-1"])
        let r = try JSONDecoder().decode(Resp<TaskList>.self, from: d)
        guard r.success, let t = r.data else { throw DSErr.api(r.error?.code ?? -1) }
        return t.tasks
    }

    func action(_ method: String, ids: [String]) async throws {
        var q = ["api": taskApi, "version": "1", "method": method, "id": ids.joined(separator: ",")]
        if method == "delete" { q["force_complete"] = "false" }
        let d = try await send(path: taskPath, query: q)
        try check(d)
    }

    func addURI(_ uri: String) async throws {
        do {
            let d = try await send(path: taskPath,
                                   form: ["api": taskApi, "version": "1", "method": "create", "uri": uri])
            try check(d)
        } catch DSErr.api(_) {
            // DSM 7 : l'interface web utilise DownloadStation2
            let arr = (try? JSONSerialization.data(withJSONObject: [uri]))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
            let d = try await send(path: "entry.cgi",
                                   form: ["api": "SYNO.DownloadStation2.Task", "version": "2", "method": "create",
                                          "type": "\"url\"", "url": arr,
                                          "destination": "\"\"", "create_list": "false"])
            try check(d)
        }
    }

    func addTorrent(name: String, data: Data) async throws {
        let boundary = "Boundary-" + UUID().uuidString
        var body = Data()
        func field(_ n: String, _ v: String) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(n)\"\r\n\r\n\(v)\r\n".utf8))
        }
        // Mêmes paramètres que l'interface web de DSM 7 (destination vide = dossier par défaut)
        field("api", "SYNO.DownloadStation2.Task")
        field("method", "create")
        field("version", "2")
        field("type", "\"file\"")
        field("destination", "\"\"")
        field("create_list", "false")
        field("mtime", String(Int(Date().timeIntervalSince1970)))
        field("size", String(data.count))
        field("file", "[\"torrent\"]")
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"torrent\"; filename=\"\(name)\"\r\nContent-Type: application/x-bittorrent\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let d = try await send(path: "entry.cgi", multipart: (body: body, boundary: boundary))
        try check(d)
    }

    // MARK: - Détails d'une tâche

    func info(id: String) async throws -> DetailTask {
        let d = try await send(path: taskPath,
                               query: ["api": taskApi, "version": "1", "method": "getinfo",
                                       "id": id, "additional": "detail,file,transfer"])
        let r = try JSONDecoder().decode(Resp<DetailResp>.self, from: d)
        guard r.success, let t = r.data?.tasks.first else { throw DSErr.api(r.error?.code ?? -1) }
        return t
    }

    /// Certaines réponses DSM sont « success: true » avec une erreur par élément.
    private func checkItems(_ data: Data) throws {
        guard let o = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw DSErr.api(-1) }
        if (o["success"] as? Bool) != true {
            let code = ((o["error"] as? [String: Any])?["code"] as? Int) ?? -1
            throw DSErr.api(code)
        }
        if let arr = o["data"] as? [[String: Any]],
           let bad = arr.first(where: { (($0["error"] as? Int) ?? 0) != 0 }) {
            throw DSErr.api((bad["error"] as? Int) ?? -1)
        }
    }

    func setDestination(id: String, destination: String) async throws {
        let d = try await send(path: taskPath,
                               form: ["api": taskApi, "version": "2", "method": "edit",
                                      "id": id, "destination": destination])
        try checkItems(d)
    }

    private var infoCache: [String: (path: String, version: Int)] = [:]

    private func apiInfo(_ name: String) async throws -> (path: String, version: Int) {
        if let c = infoCache[name] { return c }
        let d = try await send(path: "auth.cgi",
                               query: ["api": "SYNO.API.Info", "version": "1",
                                       "method": "query", "query": name])
        guard let o = try JSONSerialization.jsonObject(with: d) as? [String: Any],
              let data = o["data"] as? [String: Any],
              let e = data[name] as? [String: Any],
              let path = e["path"] as? String,
              let v = e["maxVersion"] as? Int else { throw DSErr.api(102) }
        infoCache[name] = (path, v)
        return (path, v)
    }

    /// priority : "skip" (ne pas télécharger), "low", "normal", "high"
    func setFilePriority(taskId: String, indexes: [Int], priority: String) async throws {
        let api = "SYNO.DownloadStation2.Task.BT.File"
        let info = try await apiInfo(api)
        let idx = "[" + indexes.map(String.init).joined(separator: ",") + "]"
        let d = try await send(path: info.path,
                               form: ["api": api, "version": String(info.version), "method": "set_priority",
                                      "task_id": "\"\(taskId)\"", "index": idx,
                                      "priority": "\"\(priority)\""])
        try checkItems(d)
    }

    // MARK: - File Station (choix du dossier)

    func listShares() async throws -> [FSItem] {
        let d = try await send(path: "entry.cgi",
                               query: ["api": "SYNO.FileStation.List", "version": "2",
                                       "method": "list_share", "onlywritable": "true"])
        let r = try JSONDecoder().decode(Resp<SharesData>.self, from: d)
        guard r.success, let s = r.data else { throw DSErr.api(r.error?.code ?? -1) }
        return s.shares
    }

    func listFolders(_ path: String) async throws -> [FSItem] {
        let d = try await send(path: "entry.cgi",
                               query: ["api": "SYNO.FileStation.List", "version": "2", "method": "list",
                                       "folder_path": path, "filetype": "dir",
                                       "limit": "1000", "sort_by": "name"])
        let r = try JSONDecoder().decode(Resp<FilesData>.self, from: d)
        guard r.success, let f = r.data else { throw DSErr.api(r.error?.code ?? -1) }
        return f.files
    }
}
