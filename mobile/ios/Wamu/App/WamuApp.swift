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
        Self.styleSystemBars()
    }

    /// Flat bars: the page color behind them, no hairline shadow, light spaced titles.
    private static func styleSystemBars() {
        let ink = UIColor(red: 0xF4 / 255, green: 0xF4 / 255, blue: 0xF5 / 255, alpha: 1)
        let page = UIColor(red: 0x0E / 255, green: 0x0E / 255, blue: 0x10 / 255, alpha: 1)
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = page
        nav.shadowColor = .clear
        nav.titleTextAttributes = [.foregroundColor: ink, .font: UIFont.systemFont(ofSize: 17, weight: .semibold)]
        nav.largeTitleTextAttributes = [.foregroundColor: ink, .font: UIFont.systemFont(ofSize: 34, weight: .medium)]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav

        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = page
        tab.shadowColor = UIColor(red: 0x23 / 255, green: 0x23 / 255, blue: 0x27 / 255, alpha: 1)
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(session)
                .modelContainer(model.container)
                .tint(.wamuInk)
                .preferredColorScheme(.dark)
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
    case me
    case together
    case activity
    case bills
    case insights
}

struct TransactionLink: Identifiable, Hashable {
    var id: String
}

struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @State private var tab: AppTab = .me
    @State private var deepLink: TransactionLink?
    @AppStorage("wamu.askedNotifications") private var askedNotifications = false

    var body: some View {
        TabView(selection: $tab) {
            MeView(selectTab: { tab = $0 })
                .tabItem { Label("Me", systemImage: "person.crop.circle") }
                .tag(AppTab.me)
            if session.jointEnabled {
                TogetherView()
                    .tabItem { Label("Together", systemImage: "person.2") }
                    .tag(AppTab.together)
            }
            ActivityView()
                .tabItem { Label("Activity", systemImage: "list.bullet.rectangle") }
                .tag(AppTab.activity)
            BillsView()
                .tabItem { Label("Bills", systemImage: "calendar") }
                .tag(AppTab.bills)
            InsightsView()
                .tabItem { Label("Insights", systemImage: "chart.pie") }
                .tag(AppTab.insights)
        }
        .tint(.wamuInk)
        .onChange(of: session.jointEnabled) { _, on in
            if !on, tab == .together { tab = .me }
        }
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
