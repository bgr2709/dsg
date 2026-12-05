import SwiftUI

@MainActor
final class Store: ObservableObject {
    @Published var tasks: [DSTask] = []
    @Published var filter: TaskFilter = .all
    @Published var isLoggedIn = false
    @Published var isBusy = false
    @Published var needsOTP = false
    @Published var loginError: String?
    @Published var connectionError: String?
    @Published var banner: String?
    @Published var server: String
    @Published var username: String

    private var client: DSClient?
    private var pendingURI: String?
    private var bannerID = UUID()
    private let defaults = UserDefaults.standard

    init() {
        server = defaults.string(forKey: "server") ?? ""
        username = defaults.string(forKey: "user") ?? ""
        if let sid = defaults.string(forKey: "sid"),
           let url = DSClient.normalize(server) {
            client = DSClient(base: url, sid: sid)
            isLoggedIn = true
        }
    }

    // MARK: - Connexion

    func login(server: String, user: String, pass: String, otp: String) async {
        loginError = nil
        guard let url = DSClient.normalize(server) else {
            loginError = "Adresse invalide."
            return
        }
        isBusy = true
        defer { isBusy = false }
        let c = DSClient(base: url, sid: nil)
        do {
            try await c.login(user: user, pass: pass, otp: otp.isEmpty ? nil : otp)
            client = c
            self.server = server
            self.username = user
            defaults.set(server, forKey: "server")
            defaults.set(user, forKey: "user")
            defaults.set(c.sid, forKey: "sid")
            Keychain.set(pass, key: "password")
            needsOTP = false
            isLoggedIn = true
            if let p = pendingURI {
                pendingURI = nil
                _ = await add(text: p, files: [])
            }
        } catch DSErr.api(let code) {
            if code == 403 { needsOTP = true }
            loginError = Self.describe(code)
        } catch {
            loginError = Self.message(error)
        }
    }

    func logout() {
        let c = client
        Task { await c?.logout() }
        dropSession()
        Keychain.delete(key: "password")
        loginError = nil
    }

    private func dropSession() {
        client = nil
        defaults.removeObject(forKey: "sid")
        tasks = []
        isLoggedIn = false
    }

    private func relogin() async throws {
        guard let c = client, let p = Keychain.get(key: "password"), !username.isEmpty else {
            throw DSErr.api(106)
        }
        try await c.login(user: username, pass: p, otp: nil)
        defaults.set(c.sid, forKey: "sid")
    }

    private func perform<T>(_ op: (DSClient) async throws -> T) async throws -> T {
        guard let c = client else { throw DSErr.notConnected }
        do {
            return try await op(c)
        } catch DSErr.api(let code) where [105, 106, 107].contains(code) {
            try await relogin()
            return try await op(c)
        }
    }

    // MARK: - Liste

    func poll() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }

    func refresh() async {
        do {
            let t = try await perform { try await $0.list() }
            if t != tasks { tasks = t }
            connectionError = nil
        } catch DSErr.api(let code) where [105, 106, 107, 403].contains(code) {
            dropSession()
            loginError = "Session expirée : reconnecte-toi."
        } catch {
            if !(error is CancellationError) { connectionError = Self.message(error) }
        }
    }

    // MARK: - Actions

    func act(_ method: String, _ t: DSTask) async {
        do {
            try await perform { try await $0.action(method, ids: [t.id]) }
            await refresh()
        } catch {
            toast("Échec : " + Self.message(error))
        }
    }

    func add(text: String, files: [URL]) async -> Bool {
        let uris = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var ok = 0
        var last: String?

        for u in uris {
            do {
                try await perform { try await $0.addURI(u) }
                ok += 1
            } catch {
                last = Self.message(error)
            }
        }
        for f in files {
            do {
                let got = f.startAccessingSecurityScopedResource()
                defer { if got { f.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: f)
                let name = f.lastPathComponent
                try await perform { try await $0.addTorrent(name: name, data: data) }
                ok += 1
            } catch {
                last = Self.message(error)
            }
        }

        if let last = last {
            toast("Échec : " + last)
            if ok > 0 { await refresh() }
            return false
        }
        toast(ok > 1 ? "\(ok) téléchargements ajoutés" : "Téléchargement ajouté")
        await refresh()
        return true
    }

    // MARK: - Détails d'une tâche

    func detail(_ id: String) async throws -> DetailTask {
        try await perform { try await $0.info(id: id) }
    }

    func setDestination(_ id: String, _ path: String) async -> Bool {
        let dest = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        do {
            try await perform { try await $0.setDestination(id: id, destination: dest) }
            toast("Destination modifiée")
            await refresh()
            return true
        } catch {
            toast("Échec : " + Self.message(error) + " (essaie en pause)")
            return false
        }
    }

    func setFiles(_ id: String, indexes: [Int], priority: String) async -> Bool {
        do {
            try await perform { try await $0.setFilePriority(taskId: id, indexes: indexes, priority: priority) }
            return true
        } catch {
            toast("Échec : " + Self.message(error))
            return false
        }
    }

    func shares() async throws -> [FSItem] {
        try await perform { try await $0.listShares() }
    }

    func folders(_ path: String) async throws -> [FSItem] {
        try await perform { try await $0.listFolders(path) }
    }

    func handleIncoming(_ url: URL) {
        guard url.scheme == "magnet" else { return }
        if isLoggedIn {
            Task { _ = await add(text: url.absoluteString, files: []) }
        } else {
            pendingURI = url.absoluteString
            toast("Connecte-toi pour ajouter le lien")
        }
    }

    func toast(_ s: String) {
        banner = s
        let id = UUID()
        bannerID = id
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if bannerID == id { banner = nil }
        }
    }

    // MARK: - Messages d'erreur

    static func describe(_ code: Int) -> String {
        switch code {
        case 400: return "Identifiant ou mot de passe incorrect."
        case 401: return "Compte désactivé."
        case 402: return "Permission refusée."
        case 403: return "Code de validation en deux étapes requis."
        case 404: return "Code de validation incorrect."
        case 105, 106, 107: return "Session expirée."
        default: return "Erreur DSM (code \(code))."
        }
    }

    static func message(_ error: Error) -> String {
        if let e = error as? DSErr {
            switch e {
            case .api(let c): return describe(c)
            case .http(let c): return "Réponse HTTP \(c) du NAS."
            case .badURL: return "Adresse invalide."
            case .notConnected: return "Non connecté."
            }
        }
        if error is DecodingError { return "Réponse inattendue du NAS (Download Station installé et activé ?)." }
        return (error as NSError).localizedDescription
    }
}
