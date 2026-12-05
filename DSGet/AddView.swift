import SwiftUI
import UniformTypeIdentifiers

struct AddView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var files: [URL] = []
    @State private var pickFile = false
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Liens HTTP, FTP ou magnet (un par ligne)") {
                    TextEditor(text: $text)
                        .frame(minHeight: 120)
                        .font(.callout)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Coller depuis le presse-papiers") {
                        if let s = UIPasteboard.general.string {
                            text += (text.isEmpty ? "" : "\n") + s
                        }
                    }
                }
                Section("Fichiers .torrent") {
                    Button("Choisir un fichier…") { pickFile = true }
                    ForEach(files, id: \.self) { f in
                        Text(f.lastPathComponent).font(.footnote)
                    }
                }
            }
            .navigationTitle("Ajouter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if busy {
                        ProgressView()
                    } else {
                        Button("Ajouter") {
                            busy = true
                            Task {
                                let ok = await store.add(text: text, files: files)
                                busy = false
                                if ok { dismiss() }
                            }
                        }
                        .bold()
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && files.isEmpty)
                    }
                }
            }
            .fileImporter(
                isPresented: $pickFile,
                allowedContentTypes: [UTType(filenameExtension: "torrent") ?? .data, .data],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result { files += urls }
            }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Connexion") {
                    LabeledContent("Serveur", value: store.server)
                    LabeledContent("Compte", value: store.username)
                }
                Section("À propos") {
                    LabeledContent("Version", value: BuildInfo.label)
                }
                Section {
                    Button("Se déconnecter", role: .destructive) {
                        dismiss()
                        store.logout()
                    }
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } }
            }
        }
    }
}
