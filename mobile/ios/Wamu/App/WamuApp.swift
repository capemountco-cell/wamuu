import BackgroundTasks
import SwiftData
import SwiftUI

@main
struct WamuApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let session: Session
    private let model: AppModel

    init() {
        let session = Session()
        self.session = session
        self.model = AppModel(session: session)
        AppDelegate.model = model
        NotificationService.shared.configure()
        Self.styleSystemBars()
        Self.registerSyncTask(model: model)
    }

    /// The idle-time sync (BGProcessingTask). SwiftUI's .backgroundTask covers app refresh only.
    private static func registerSyncTask(model: AppModel) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: AppModel.syncTaskId, using: .main) { task in
            let work = Task { @MainActor in
                await model.backgroundRefresh()
                task.setTaskCompleted(success: !Task.isCancelled)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    /// Flat cream bars: the page color behind them, no hairline shadow, heavy rounded plum titles.
    private static func styleSystemBars() {
        let ink = UIColor(red: 0x2A / 255, green: 0x22 / 255, blue: 0x30 / 255, alpha: 1)
        let page = UIColor(red: 0xFA / 255, green: 0xF7 / 255, blue: 0xF2 / 255, alpha: 1)
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = page
        nav.shadowColor = .clear
        nav.titleTextAttributes = [.foregroundColor: ink, .font: rounded(18, .heavy)]
        nav.largeTitleTextAttributes = [.foregroundColor: ink, .font: rounded(34, .black), .kern: -0.6]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
    }

    private static func rounded(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: descriptor, size: size)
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

/// Apple push: registers this phone with the WAMU server and wakes the app when a push arrives.
/// Builds without the push entitlement (unsigned or free-account installs) simply never get a token.
final class AppDelegate: NSObject, UIApplicationDelegate {
    @MainActor static var model: AppModel?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        application.registerForRemoteNotifications()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        Task { @MainActor in
            await AppDelegate.model?.didReceivePushToken(token)
        }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // No push entitlement in this build: the app keeps its own notifications and background refresh.
    }

    /// The server sent news (a new charge, a note): bring the data and alerts up to date.
    @MainActor
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        guard let model = AppDelegate.model else { return .noData }
        await model.backgroundRefresh(fromPush: true)
        return .newData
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
        .fontDesign(.rounded)
        .fontWeight(.semibold)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, session.mode != .onboarding {
                Task { await model.refresh() }
            }
            if phase == .active || phase == .background {
                model.updateKeepAwake(appActive: phase == .active)
            }
            if phase == .background {
                model.scheduleBackgroundRefresh()
            }
        }
        .onChange(of: session.mode) { _, _ in
            // Start Stay awake as soon as someone finishes setting up (and stop it on sign out),
            // while the app is still in front.
            model.updateKeepAwake(appActive: scenePhase == .active)
        }
        .task(id: scenePhase == .active && session.mode == .live) {
            // While the app is open: pick up what the server has every 30 seconds, and ask the
            // banks for live balances every 5 minutes (refresh() goes live when the last check is old).
            guard scenePhase == .active, session.mode == .live else { return }
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                if Task.isCancelled { break }
                tick += 1
                if tick % 10 == 0 {
                    await model.refresh()
                } else {
                    await model.checkForUpdates()
                }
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
    case bills
    case insights

    /// Where an older destination lives now.
    var resolved: AppTab {
        switch self {
        case .home, .overview, .accounts, .alerts, .me, .insights: return .home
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
    @State private var tab: AppTab = .activity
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

/// The bottom bar: a floating white pill with Today on the left, Plan on the right, and
/// Activity as the raised raspberry button in the middle (the tab the app opens on).
struct FloatingTabBar: View {
    @Binding var selection: AppTab
    var alertCount: Int

    /// Space screens leave at the bottom so their last row clears the bar.
    static let reservedHeight: CGFloat = 104

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            sideButton(.home, title: "Today", symbol: "sun.max")
                .overlay(alignment: .topTrailing) {
                    if alertCount > 0, selection != .home {
                        Circle().fill(Color.wamuPink).frame(width: 9, height: 9)
                            .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                            .offset(x: -28, y: 6)
                            .accessibilityHidden(true)
                    }
                }
            centerButton
            sideButton(.plan, title: "Plan", symbol: "calendar")
        }
        .padding(.horizontal, 10)
        .frame(height: 72)
        .background(Capsule().fill(Color.white))
        .overlay(Capsule().strokeBorder(Color.wamuEdge, lineWidth: 2))
        .background(Capsule().fill(Color.wamuEdge).offset(y: 5))
        .shadow(color: Color(hex: 0x4A4049).opacity(0.12), radius: 16, y: 10)
        .padding(.horizontal, 20)
        .padding(.bottom, 6)
        .background(alignment: .bottom) {
            LinearGradient(colors: [Color.wamuCream.opacity(0), Color.wamuCream], startPoint: .top, endPoint: .center)
                .frame(height: 130)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }

    private var centerButton: some View {
        let isOn = selection == .activity
        return Button {
            withAnimation(.snappy) { selection = .activity }
        } label: {
            VStack(spacing: 1) {
                Image(systemName: "list.bullet")
                    .font(.system(size: 22, weight: .heavy))
                Text("Activity")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
            }
            .foregroundStyle(isOn ? Color.white : Color.wamuInk)
            .frame(width: 70, height: 70)
            .background(Circle().fill(isOn ? Color.wamuPink : Color.white))
            .overlay(Circle().strokeBorder(isOn ? Color.wamuPink : Color.wamuEdge, lineWidth: 2))
            .background(Circle().fill(isOn ? Color.wamuPinkEdge : Color.wamuEdge).offset(y: 5))
            .padding(5)
            .background(Circle().fill(Color.wamuCream))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .offset(y: -22)
        .accessibilityLabel("Activity")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func sideButton(_ tab: AppTab, title: String, symbol: String) -> some View {
        let isOn = selection == tab
        return Button {
            withAnimation(.snappy) { selection = tab }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 21, weight: .bold))
                Text(title)
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
            }
            .foregroundStyle(isOn ? Color.wamuRed : Color.wamuMuted)
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The wavy line on the Activity button.
struct ActivityGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            let w = rect.width
            let h = rect.height
            path.move(to: CGPoint(x: rect.minX, y: rect.minY + h * 0.75))
            path.addCurve(to: CGPoint(x: rect.minX + w * 0.5, y: rect.minY + h * 0.45),
                          control1: CGPoint(x: rect.minX + w * 0.2, y: rect.minY - h * 0.1),
                          control2: CGPoint(x: rect.minX + w * 0.3, y: rect.minY + h * 1.1))
            path.addCurve(to: CGPoint(x: rect.minX + w * 0.85, y: rect.minY + h * 0.45),
                          control1: CGPoint(x: rect.minX + w * 0.65, y: rect.minY - h * 0.1),
                          control2: CGPoint(x: rect.minX + w * 0.75, y: rect.minY + h * 0.2))
        }
    }
}
