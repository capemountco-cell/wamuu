import Charts
import SwiftData
import SwiftUI
import WamuCore

struct InsightsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Query(sort: \BankAccount.name) private var accounts: [BankAccount]
    @Query(filter: #Predicate<Txn> { $0.isRemoved == false }, sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @State private var month = Date.now

    var body: some View {
        let household = Household(accounts: accounts, session: session)
        let ownership = Dictionary(accounts.map { ($0.id, $0.ownership(myId: session.myId)) }, uniquingKeysWith: { first, _ in first })
        let summary = SpendingSummary.month(containing: month, transactions: txns.map(\.snapshot), ownershipByAccount: ownership)
        let isCurrentMonth = Calendar.current.isDate(month, equalTo: .now, toGranularity: .month)

        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    HStack {
                        Button { shift(-1) } label: {
                            Image(systemName: "chevron.left").frame(width: Metrics.minTouch, height: Metrics.minTouch)
                        }
                        .accessibilityLabel("Previous month")
                        Spacer()
                        Text(month.formatted(.dateTime.month(.wide).year()))
                            .font(.headline)
                        Spacer()
                        Button { shift(1) } label: {
                            Image(systemName: "chevron.right").frame(width: Metrics.minTouch, height: Metrics.minTouch)
                        }
                        .disabled(isCurrentMonth)
                        .accessibilityLabel("Next month")
                    }
                    .foregroundStyle(Color.wamuInk)

                    donut(summary: summary)

                    HStack(spacing: 12) {
                        StatTile(title: "Money in", value: Money.format(summary.moneyIn, showCents: false), symbol: "arrow.down.circle.fill")
                        StatTile(title: "Money out", value: Money.format(summary.moneyOut, showCents: false), symbol: "arrow.up.circle.fill")
                    }

                    whoSpent(summary: summary, household: household)

                    if !summary.byCategory.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeader(title: "By category")
                            VStack(spacing: 0) {
                                ForEach(summary.byCategory) { item in
                                    HStack(spacing: 12) {
                                        CategoryIcon(category: item.category, ownerColor: nil, size: 36)
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack {
                                                Text(item.category).font(.body.weight(.semibold)).foregroundStyle(Color.wamuInk)
                                                Spacer()
                                                Text(Money.format(item.total)).font(WamuFont.number(15)).foregroundStyle(Color.wamuInk)
                                            }
                                            GeometryReader { proxy in
                                                ZStack(alignment: .leading) {
                                                    Capsule().fill(Color.wamuSection)
                                                    Capsule().fill(CategoryPalette.color(for: item.category))
                                                        .frame(width: proxy.size.width * CGFloat(item.total / max(summary.moneyOut, 1)))
                                                }
                                            }
                                            .frame(height: 6)
                                            Text("\(item.count) transaction\(item.count == 1 ? "" : "s") · \(Int((item.total / max(summary.moneyOut, 1) * 100).rounded()))%")
                                                .font(.caption)
                                                .foregroundStyle(Color.wamuMuted)
                                        }
                                    }
                                    .padding(.vertical, 8)
                                    .accessibilityElement(children: .combine)
                                }
                            }
                            .wamuCard(padding: 14)
                        }
                    }
                }
                .padding(Metrics.pagePadding)
            }
            .background(Color.wamuCream.ignoresSafeArea())
            .refreshable { await model.refresh(live: true) }
            .navigationTitle("Insights")
        }
    }

    private func donut(summary: MonthSummary) -> some View {
        ZStack {
            if summary.byCategory.isEmpty {
                Circle()
                    .stroke(Color.wamuSection, lineWidth: 26)
                    .padding(13)
            } else {
                Chart(summary.byCategory) { item in
                    SectorMark(angle: .value("Spent", item.total), innerRadius: .ratio(0.72), angularInset: 1.5)
                        .cornerRadius(4)
                        .foregroundStyle(CategoryPalette.color(for: item.category))
                }
                .chartLegend(.hidden)
            }
            VStack(spacing: 2) {
                Text("We spent")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.wamuSilverText)
                Text(Money.format(summary.moneyOut, showCents: false))
                    .font(WamuFont.display(32, weight: .bold))
                    .foregroundStyle(Color.wamuInk)
                Text(month.formatted(.dateTime.month(.wide)))
                    .font(.subheadline)
                    .foregroundStyle(Color.wamuMuted)
            }
        }
        .frame(height: 240)
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(SilverGradient.fill, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).stroke(Color.wamuGlowLine, lineWidth: 1.5))
        .accessibilityElement(children: .combine)
    }

    private func whoSpent(summary: MonthSummary, household: Household) -> some View {
        let owners: [Ownership] = [.mine, .partner, .joint]
        let total = max(summary.moneyOut, 1)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Who spent what")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Color.wamuInk)
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(owners, id: \.self) { owner in
                        let value = summary.byOwnership[owner] ?? 0
                        if value > 0 {
                            Rectangle()
                                .fill(household.color(owner))
                                .frame(width: max(proxy.size.width * CGFloat(value / total) - 2, 2))
                        }
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 14)
            ForEach(owners, id: \.self) { owner in
                HStack {
                    Circle().fill(household.color(owner)).frame(width: 10, height: 10)
                    Text(household.label(owner)).font(.subheadline.weight(.medium))
                    Spacer()
                    Text(Money.format(summary.byOwnership[owner] ?? 0)).font(WamuFont.number(15))
                }
                .foregroundStyle(Color.wamuInk)
            }
        }
        .wamuCard()
    }

    private func shift(_ value: Int) {
        if let next = Calendar.current.date(byAdding: .month, value: value, to: month) {
            withAnimation(.snappy) { month = next }
        }
    }
}
