import SwiftUI

private let synoBlue = Color(red: 0.0, green: 0.31, blue: 0.58)

struct TaskRow: View {
    let task: DSTask

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(task.color.opacity(0.15))
                Image(systemName: task.symbol)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(task.color)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 6) {
                Text(task.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                ProgressView(value: task.progress)
                    .tint(task.color)
                HStack {
                    Text(task.statusLine)
                    Spacer()
                    Text(task.rightLine)
                }
                .font(.caption.monospacedDigit())
                .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct TaskListView: View {
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) private var scenePhase
    @State private var showAdd = false
    @State private var showSettings = false
    @State private var selected: DSTask?

    private var shown: [DSTask] { store.tasks.filter { store.filter.matches($0) } }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                List {
                    if let e = store.connectionError {
                        Label(e, systemImage: "wifi.exclamationmark")
                            .font(.footnote)
                            .foregroundColor(.orange)
                    }
                    ForEach(shown) { t in
                        Button { selected = t } label: { TaskRow(task: t) }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    Task { await store.act("delete", t) }
                                } label: { Label("Supprimer", systemImage: "trash") }
                            }
                            .swipeActions(edge: .leading) {
                                if t.isPausable {
                                    Button { Task { await store.act("pause", t) } } label: {
                                        Label("Pause", systemImage: "pause.fill")
                                    }.tint(.orange)
                                } else if t.isResumable {
                                    Button { Task { await store.act("resume", t) } } label: {
                                        Label("Reprendre", systemImage: "play.fill")
                                    }.tint(.green)
                                }
                            }
                    }
                }
                .listStyle(.plain)
                .refreshable { await store.refresh() }
                .overlay {
                    if shown.isEmpty && store.connectionError == nil {
                        VStack(spacing: 8) {
                            Image(systemName: "tray").font(.largeTitle)
                            Text(store.tasks.isEmpty ? "Aucun téléchargement" : "Rien dans cette vue")
                        }
                        .foregroundColor(.secondary)
                    }
                }

                Button { showAdd = true } label: {
                    Image(systemName: "plus")
                        .font(.title2.bold())
                        .foregroundColor(.white)
                        .frame(width: 58, height: 58)
                        .background(Circle().fill(synoBlue))
                        .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
                }
                .padding(.trailing, 18)
                .padding(.bottom, 18)
                .accessibilityLabel("Ajouter un téléchargement")
            }
            .navigationTitle(store.filter == .all ? "DS get" : store.filter.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Menu {
                        Picker("Filtre", selection: $store.filter) {
                            ForEach(TaskFilter.allCases) { f in Text(f.rawValue).tag(f) }
                        }
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .toolbarBackground(synoBlue, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .safeAreaInset(edge: .bottom, spacing: 0) { speedBar }
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await store.poll() }
        }
        .sheet(isPresented: $showAdd) { AddView().environmentObject(store) }
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(store) }
        .confirmationDialog(
            selected?.title ?? "",
            isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }),
            titleVisibility: .visible,
            presenting: selected
        ) { t in
            if t.isPausable {
                Button("Mettre en pause") { Task { await store.act("pause", t) } }
            }
            if t.isResumable {
                Button("Reprendre") { Task { await store.act("resume", t) } }
            }
            Button("Supprimer de la liste", role: .destructive) { Task { await store.act("delete", t) } }
            Button("Annuler", role: .cancel) {}
        }
    }

    private var speedBar: some View {
        let down = store.tasks.reduce(Int64(0)) { $0 + $1.speedDown }
        let up = store.tasks.reduce(Int64(0)) { $0 + $1.speedUp }
        return HStack {
            Label("\(Fmt.bytes(down))/s", systemImage: "arrow.down")
            Spacer()
            Text("\(store.tasks.count) tâche\(store.tasks.count > 1 ? "s" : "")")
                .foregroundColor(.secondary)
            Spacer()
            Label("\(Fmt.bytes(up))/s", systemImage: "arrow.up")
        }
        .font(.footnote.monospacedDigit())
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }
}
