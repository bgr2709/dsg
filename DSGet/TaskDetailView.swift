import SwiftUI

private struct FileRow: Identifiable {
    let index: Int
    let file: DSFile
    var id: Int { index }
    var wanted: Bool { file.wanted ?? (file.priority != "skip") }
}

private func priorityLabel(_ p: String?) -> String {
    switch p {
    case "skip": return "Ignoré"
    case "low": return "Priorité basse"
    case "high": return "Priorité haute"
    default: return "Priorité normale"
    }
}

struct TaskDetailView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let taskID: String

    @State private var detail: DetailTask?
    @State private var loadError: String?
    @State private var showFolders = false
    @State private var confirmDelete = false

    private var current: DSTask? { store.tasks.first { $0.id == taskID } }

    private var rows: [FileRow] {
        (detail?.files ?? []).enumerated().map { FileRow(index: $0.element.index ?? $0.offset, file: $0.element) }
    }

    var body: some View {
        NavigationStack {
            List {
                if let t = current {
                    Section { TaskRow(task: t) }
                }
                infoSection
                filesSection
                actionsSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Détails")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } }
            }
            .task { await poll() }
            .onChange(of: store.tasks) { _ in
                if current == nil { dismiss() }
            }
            .sheet(isPresented: $showFolders) {
                FolderPicker { path in
                    Task { await changeDestination(path) }
                }
                .environmentObject(store)
            }
            .confirmationDialog("Supprimer ce téléchargement de la liste ?",
                                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    if let t = current { Task { await store.act("delete", t) } }
                }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Les fichiers déjà téléchargés restent sur le NAS.")
            }
        }
    }

    // MARK: - Sections

    private var infoSection: some View {
        Section("Informations") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Destination").font(.caption).foregroundColor(.secondary)
                Text(detail?.destination ?? "—").font(.callout)
                Button("Changer le dossier…") { showFolders = true }
                    .font(.callout)
                    .disabled(detail == nil)
            }
            if let s = detail?.additional?.transfer?.size_uploaded ?? current?.additional?.transfer?.size_uploaded {
                LabeledContent("Envoyé", value: Fmt.bytes(s))
            }
            if let c = current {
                LabeledContent("Taille", value: Fmt.bytes(c.total))
            }
            if let d = detail?.additional?.detail {
                if let s = d.connected_seeders?.value, let l = d.connected_leechers?.value {
                    LabeledContent("Sources / pairs", value: "\(s) / \(l)")
                }
                if let ct = d.create_time?.value, ct > 0 {
                    LabeledContent("Ajouté le",
                                   value: Date(timeIntervalSince1970: TimeInterval(ct))
                                    .formatted(date: .abbreviated, time: .shortened))
                }
            }
            if let e = loadError {
                Text(e).font(.footnote).foregroundColor(.orange)
            }
        }
    }

    @ViewBuilder
    private var filesSection: some View {
        if !rows.isEmpty {
            Section {
                ForEach(rows) { r in
                    Button {
                        Task { await apply([r.index], r.wanted ? "skip" : "normal") }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: r.wanted ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundColor(r.wanted ? .accentColor : .secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(r.file.filename)
                                    .font(.subheadline)
                                    .lineLimit(2)
                                    .strikethrough(!r.wanted)
                                    .foregroundColor(r.wanted ? .primary : .secondary)
                                Text("\(Fmt.bytes(r.file.size_downloaded?.value ?? 0)) / \(Fmt.bytes(r.file.size?.value ?? 0)) · \(priorityLabel(r.file.priority))")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Priorité haute") { Task { await apply([r.index], "high") } }
                        Button("Priorité normale") { Task { await apply([r.index], "normal") } }
                        Button("Priorité basse") { Task { await apply([r.index], "low") } }
                        Button("Ne pas télécharger", role: .destructive) { Task { await apply([r.index], "skip") } }
                    }
                }
            } header: {
                HStack {
                    Text("Fichiers (\(rows.count))")
                    Spacer()
                    Menu {
                        Button("Tout cocher") { Task { await apply(rows.map { $0.index }, "normal") } }
                        Button("Tout décocher") { Task { await apply(rows.map { $0.index }, "skip") } }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                .textCase(nil)
            } footer: {
                Text("Touche un fichier pour l'inclure ou l'ignorer. Appui long : priorité.")
            }
        }
    }

    private var actionsSection: some View {
        Section {
            if let t = current {
                if t.isPausable {
                    Button("Mettre en pause") { Task { await store.act("pause", t) } }
                }
                if t.isResumable {
                    Button("Reprendre") { Task { await store.act("resume", t) } }
                }
            }
            Button("Supprimer de la liste", role: .destructive) { confirmDelete = true }
        }
    }

    // MARK: - Logique

    private func poll() async {
        while !Task.isCancelled {
            await load()
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }

    private func load() async {
        do {
            detail = try await store.detail(taskID)
            loadError = nil
        } catch {
            if !(error is CancellationError) { loadError = Store.message(error) }
        }
    }

    private func apply(_ indexes: [Int], _ priority: String) async {
        if await store.setFiles(taskID, indexes: indexes, priority: priority) {
            await load()
        }
    }

    private func changeDestination(_ path: String) async {
        if await store.setDestination(taskID, path) {
            await load()
        }
    }
}

struct FolderPicker: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let onPick: (String) -> Void

    @State private var path = ""          // "" = liste des dossiers partagés
    @State private var items: [FSItem] = []
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                if !path.isEmpty {
                    Button { goUp() } label: {
                        Label("Dossier parent", systemImage: "arrow.turn.up.left")
                    }
                }
                if let e = error {
                    Text(e).font(.footnote).foregroundColor(.red)
                }
                ForEach(items) { it in
                    Button { path = it.path } label: {
                        Label(it.name, systemImage: "folder")
                    }
                }
                if !loading && items.isEmpty && error == nil {
                    Text("Aucun sous-dossier").foregroundColor(.secondary)
                }
            }
            .overlay { if loading { ProgressView() } }
            .navigationTitle(path.isEmpty ? "Dossiers partagés" : (path as NSString).lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Choisir") {
                        onPick(path)
                        dismiss()
                    }
                    .bold()
                    .disabled(path.isEmpty)
                }
            }
            .task(id: path) { await load() }
        }
    }

    private func goUp() {
        let parent = (path as NSString).deletingLastPathComponent
        path = (parent == "/" || parent.isEmpty) ? "" : parent
    }

    private func load() async {
        loading = true
        error = nil
        defer { loading = false }
        do {
            if path.isEmpty {
                items = try await store.shares()
            } else {
                items = try await store.folders(path)
            }
        } catch {
            items = []
            self.error = Store.message(error)
        }
    }
}
