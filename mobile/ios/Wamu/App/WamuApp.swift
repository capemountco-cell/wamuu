import SwiftUI

@main
struct WamuApp: App {
    private let session: Session
    private let model: AppModel

    init() {
        let session = Session()
        self.session = session
        self.model = AppModel(session: session)
        NotificationService.shared.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(session)
                .modelContainer(model.container)
                .tint(.wamuRed)
        }
        .backgroundTask(.appRefresh(AppModel.refreshTaskId)) { [model] in
            await model.backgroundRefresh()
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if session.mode == .onboarding {
                OnboardingFlow()
            } else {
                MainTabView()
            }
        }
        .animation(.easeInOut, value: session.mode)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, session.mode != .onboarding {
                Task { await model.refresh() }
            }
        }
        .alert("Something needs attention", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

enum AppTab: Hashable {
    case home
    case activity
    case bills
    case accounts
    case insights
}

struct TransactionLink: Identifiable, Hashable {
    var id: String
}

struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @State private var tab: AppTab = .home
    @State private var deepLink: TransactionLink?
    @AppStorage("wamu.askedNotifications") private var askedNotifications = false

    var body: some View {
        TabView(selection: $tab) {
            HomeView(selectTab: { tab = $0 })
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag(AppTab.home)
            ActivityView()
                .tabItem { Label("Activity", systemImage: "list.bullet.rectangle.fill") }
                .tag(AppTab.activity)
            BillsView()
                .tabItem { Label("Bills", systemImage: "calendar") }
                .tag(AppTab.bills)
            AccountsView()
                .tabItem { Label("Accounts", systemImage: "building.columns.fill") }
                .tag(AppTab.accounts)
            InsightsView()
                .tabItem { Label("Insights", systemImage: "chart.pie.fill") }
                .tag(AppTab.insights)
        }
        .tint(.wamuRed)
        .sheet(item: $deepLink) { link in
            NavigationStack {
                ThreadView(transactionId: link.id)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { deepLink = nil }
                        }
                    }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .wamuOpenTransaction)) { note in
            if let id = note.object as? String {
                deepLink = TransactionLink(id: id)
            }
        }
        .task {
            if !askedNotifications {
                askedNotifications = true
                _ = await NotificationService.shared.requestAuthorization()
            }
            await model.refresh()
        }
    }
}
