import SwiftData
import SwiftUI
import WamuCore

/// Alerts tab: overdraft risks, odd charges, bills and deposits, each with one clear action.
struct AlertsTab: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \StoredAlert.createdAt, order: .reverse) private var allAlerts: [StoredAlert]
    @State private var path = NavigationPath()

    var body: some View {
        let open = allAlerts.filter { !$0.isDismissed }
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        EmberScreenLabel(symbol: "bell", title: "Alerts")
                        Spacer()
                    }
                    .padding(.top, 8)

                    if open.isEmpty {
                        EmberHeading(primary: "All", secondary: "clear", size: 38)
                            .padding(.top, 6)
                    } else {
                        EmberHeading(primary: String(format: "%02d", open.count), secondary: "need a look", size: 38)
                            .padding(.top, 6)
                    }
                    weekComparison

                    if open.isEmpty {
                        Text("We'll tell you about overdraft risks, odd charges, bills coming up and deposits.")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Color.wamuMuted)
                            .emberCard(padding: 18)
                    }
                    ForEach(open) { alert in
                        card(alert)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color.wamuCream.ignoresSafeArea())
            .refreshable { await model.refresh(live: true) }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { id in
                ThreadView(transactionId: id)
            }
        }
    }

    @ViewBuilder
    private var weekComparison: some View {
        let now = Date.now
        let weekAgo = now.addingTimeInterval(-7 * 86_400)
        let twoWeeksAgo = now.addingTimeInterval(-14 * 86_400)
        let thisWeek = allAlerts.filter { $0.createdAt >= weekAgo }.count
        let lastWeek = allAlerts.filter { $0.createdAt >= twoWeeksAgo && $0.createdAt < weekAgo }.count
        let diff = thisWeek - lastWeek
        if diff < 0 {
            Text("\(-diff) fewer than last week")
                .font(WamuFont.mono(12, weight: .medium))
                .foregroundStyle(EmberPalette.green)
        } else if diff > 0 {
            Text("\(diff) more than last week")
                .font(WamuFont.mono(12, weight: .medium))
                .foregroundStyle(EmberPalette.yellow)
        } else {
            Text("same as last week")
                .font(WamuFont.mono(12))
                .foregroundStyle(Color.wamuDim)
        }
    }

    private func color(for alert: StoredAlert) -> Color {
        if alert.kind == .deposit { return EmberPalette.green }
        if alert.urgent { return EmberPalette.red }
        return EmberPalette.yellow
    }

    private func card(_ alert: StoredAlert) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                GlowDot(color: color(for: alert), size: 8)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                Text(alert.title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color.wamuInk)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Text(Self.relative(alert.createdAt))
                    .font(WamuFont.mono(11))
                    .foregroundStyle(Color.wamuDim)
            }
            Text(alert.body)
                .font(.system(size: 14))
                .foregroundStyle(Color.wamuMuted)
                .fixedSize(horizontal: false, vertical: true)
            if alert.isAIWritten {
                Text("explained by ai from your forecast")
                    .emberMonoLabel()
            }
            HStack(spacing: 8) {
                if let id = alert.transactionId {
                    EmberActionButton(title: "Discuss") { path.append(id) }
                }
                EmberActionButton(title: "Got it") {
                    withAnimation { model.dismiss(alert) }
                }
            }
            .padding(.top, 2)
        }
        .emberCard(padding: 18)
    }

    /// "2h", "3d", "now".
    static func relative(_ date: Date) -> String {
        let seconds = max(0, Date.now.timeIntervalSince(date))
        if seconds < 60 { return "now" }
        if seconds < 3_600 { return "\(Int(seconds / 60))m" }
        if seconds < 86_400 { return "\(Int(seconds / 3_600))h" }
        return "\(Int(seconds / 86_400))d"
    }
}
