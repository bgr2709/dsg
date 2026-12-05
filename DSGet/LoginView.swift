import SwiftUI

struct LoginView: View {
    @EnvironmentObject var store: Store
    @State private var server = ""
    @State private var user = ""
    @State private var pass = ""
    @State private var otp = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("mon-nas.synology.me:5001", text: $server)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Identifiant", text: $user)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Mot de passe", text: $pass)
                    if store.needsOTP {
                        TextField("Code à 6 chiffres", text: $otp)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                    }
                } header: {
                    Text("Serveur DSM")
                } footer: {
                    Text("Adresse de ton NAS avec le port HTTPS de DSM (5001 par défaut).")
                }

                if let e = store.loginError {
                    Section { Text(e).foregroundColor(.red) }
                }

                Section {
                    Button {
                        Task { await store.login(server: server, user: user, pass: pass, otp: otp) }
                    } label: {
                        HStack {
                            Spacer()
                            if store.isBusy { ProgressView() } else { Text("Se connecter").bold() }
                            Spacer()
                        }
                    }
                    .disabled(store.isBusy || server.isEmpty || user.isEmpty || pass.isEmpty)
                } footer: {
                    Text("Version " + BuildInfo.label)
                }
            }
            .navigationTitle("DS get")
            .onAppear {
                if server.isEmpty { server = store.server }
                if user.isEmpty { user = store.username }
            }
        }
    }
}
