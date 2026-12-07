import SwiftUI

@main
struct DSGetApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(Brand.orange)
                .onOpenURL { url in store.handleIncoming(url) }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Group {
            if store.isLoggedIn {
                TaskListView()
            } else {
                LoginView()
            }
        }
        .overlay(alignment: .bottom) {
            if let b = store.banner {
                Text(b)
                    .font(.subheadline)
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color.black.opacity(0.85)))
                    .padding(.bottom, 90)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.banner)
    }
}
