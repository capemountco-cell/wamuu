import SwiftData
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

    /// Flat silver bars: the page color behind them, no hairline shadow, graphite titles.
    private static func styleSystemBars() {
        let ink = UIColor(red: 0x16 / 255, green: 0x17 / 255, blue: 0x1A / 255, alpha: 1)
        let page = UIColor(red: 0xF3 / 255, green: 0xF3 / 255, blue: 0xF4 / 255, alpha: 1)
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = page
        nav.shadowColor = .clear
        nav.titleTextAttributes = [.foregroundColor: ink, .font: UIFont.systemFont(ofSize: 17, weight: .semibold)]
        let serif = UIFont.systemFont(ofSize: 34, weight: .regular).fontDescriptor.withDesign(.serif)
            .map { UIFont(descriptor: $0, size: 34) } ?? UIFont.systemFont(ofSize: 34)
        nav.largeTitleTextAttributes = [.foregroundColor: ink, .font: serif]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(session)
                .modelContainer(model.container)
                .tint(.wamuInk)
                .preferredColorScheme(.light)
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

/// The three tabs. Alerts, accounts, insights and settings open from Home.
enum AppTab: Hashable {
    case home
    case activity
    case plan
    // Older screens still name these; each maps onto one of the three tabs.
    case overview
    case accounts
    case alerts
    case me
    case together
    case bills
    case insights

    /// Where an older destination lives now.
    var resolved: AppTab {
        switch self {
        case .home, .overview, .accounts, .alerts, .me, .together, .insights: return .home
        case .activity: return .activity
        case .plan, .bills: return .plan
        }
    }
}

struct TransactionLink: Identifiable, Hashable {
    var id: String
}

struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @State private var tab: AppTab = .home
    /// Tabs that have pushed a screen (a transaction, say); the bar steps aside for them.
    @State private var pushedTabs: Set<AppTab> = []
    @State private var deepLink: TransactionLink?
    @AppStorage("wamu.askedNotifications") private var askedNotifications = false
    @Query(filter: #Predicate<StoredAlert> { $0.isDismissed == false }) private var openAlerts: [StoredAlert]

    var body: some View {
        TabView(selection: $tab) {
            HomeView(selectTab: { tab = $0.resolved })
                .tag(AppTab.home)
                .toolbar(.hidden, for: .tabBar)
                .environment(\.reportPushed, report(.home))
            ActivityView()
                .tag(AppTab.activity)
                .toolbar(.hidden, for: .tabBar)
                .environment(\.reportPushed, report(.activity))
            BillsView()
                .tag(AppTab.plan)
                .toolbar(.hidden, for: .tabBar)
                .environment(\.reportPushed, report(.plan))
        }
        .overlay(alignment: .bottom) {
            if !pushedTabs.contains(tab) {
                FloatingTabBar(selection: $tab, alertCount: openAlerts.count)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: pushedTabs)
        .tint(.wamuInk)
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

extension MainTabView {
    fileprivate func report(_ which: AppTab) -> (Bool) -> Void {
        { isPushed in
            if isPushed { pushedTabs.insert(which) } else { pushedTabs.remove(which) }
        }
    }
}

/// Lets a tab's screen tell the tab bar that it has pushed something (so the bar hides).
private struct ReportPushedKey: EnvironmentKey {
    static let defaultValue: (Bool) -> Void = { _ in }
}

extension EnvironmentValues {
    var reportPushed: (Bool) -> Void {
        get { self[ReportPushedKey.self] }
        set { self[ReportPushedKey.self] = newValue }
    }
}

extension View {
    /// Call from a tab's root with its navigation path's depth.
    func reportsNavigationDepth(_ depth: Int) -> some View {
        modifier(NavigationDepthReporter(depth: depth))
    }
}

private struct NavigationDepthReporter: ViewModifier {
    var depth: Int
    @Environment(\.reportPushed) private var reportPushed

    func body(content: Content) -> some View {
        content
            .onChange(of: depth) { _, value in reportPushed(value > 0) }
    }
}

/// The dark floating capsule at the bottom: Home, Activity, Plan. The selected tab is polished silver.
struct FloatingTabBar: View {
    @Binding var selection: AppTab
    var alertCount: Int

    /// Space screens leave at the bottom so their last row clears the bar.
    static let reservedHeight: CGFloat = 84

    private struct Item {
        var tab: AppTab
        var title: String
        var symbol: String
    }

    private let items: [Item] = [
        Item(tab: .home, title: "Home", symbol: "house"),
        Item(tab: .activity, title: "Activity", symbol: "list.bullet"),
        Item(tab: .plan, title: "Plan", symbol: "calendar"),
    ]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items, id: \.title) { item in
                let isOn = selection == item.tab
                Button {
                    withAnimation(.snappy) { selection = item.tab }
                } label: {
                    Image(systemName: item.symbol)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(isOn ? Color(hex: 0x16171A) : Color(hex: 0xB4B5BA))
                        .frame(width: 64, height: 48)
                        .background {
                            if isOn {
                                Capsule().fill(WamuGradient.silver)
                            }
                        }
                        .overlay(alignment: .topTrailing) {
                            if item.tab == .home, alertCount > 0, !isOn {
                                Circle().fill(Color.wamuGoldDot).frame(width: 7, height: 7).offset(x: -16, y: 10)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(6)
        .background(Color(hex: 0x16171A).opacity(0.94), in: Capsule())
        .shadow(color: .black.opacity(0.22), radius: 15, y: 12)
        .padding(.bottom, 8)
    }
}
