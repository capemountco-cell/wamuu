import SwiftData
import SwiftUI
import WamuCore

/// The conversation attached to a single transaction.
struct ThreadView: View {
    let transactionId: String

    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Query private var messages: [ThreadMessage]
    @Query private var matches: [Txn]
    @Query(sort: \BankAccount.name) private var accounts: [BankAccount]
    @Query(filter: #Predicate<StoredAlert> { $0.isDismissed == false }) private var alerts: [StoredAlert]
    @Query private var people: [Person]
    @State private var draft = ""
    @FocusState private var composerFocused: Bool

    init(transactionId: String) {
        self.transactionId = transactionId
        _messages = Query(filter: #Predicate<ThreadMessage> { $0.transactionId == transactionId }, sort: \ThreadMessage.createdAt)
        _matches = Query(filter: #Predicate<Txn> { $0.id == transactionId })
    }

    private var quickReplies: [String] {
        let base = ["Looks right", "What was this for?", "Can we cancel this?"]
        return session.splittingEnabled ? base + ["Let's split it"] : base
    }

    var body: some View {
        let household = Household(accounts: accounts, session: session)
        Group {
            if let txn = matches.first {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 16) {
                            summary(txn: txn, household: household)
                            if messages.isEmpty {
                                VStack(spacing: 6) {
                                    Image(systemName: "bubble.left.and.bubble.right")
                                        .font(.title)
                                        .foregroundStyle(Color.wamuMuted)
                                    Text("Add a note")
                                        .font(.headline)
                                        .foregroundStyle(Color.wamuInk)
                                    Text("Ask about this charge, agree to cancel it, or leave a reminder for later.")
                                        .font(.subheadline)
                                        .foregroundStyle(Color.wamuMuted)
                                        .multilineTextAlignment(.center)
                                }
                                .padding(.vertical, 24)
                            }
                            ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                                let previous = index > 0 ? messages[index - 1] : nil
                                if previous == nil || message.createdAt.timeIntervalSince(previous!.createdAt) > 3600 {
                                    Text(message.createdAt.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(Color.wamuMuted)
                                        .padding(.top, 4)
                                }
                                MessageBubble(message: message,
                                              isMine: message.authorId == session.myId,
                                              authorName: model.name(forPerson: message.authorId),
                                              photo: people.first { $0.id == message.authorId }?.avatarData,
                                              color: message.authorId == session.myId ? Color.wamuBlue : household.color(.partner),
                                              softColor: household.softColor(message.authorId == session.myId ? .mine : .partner))
                                    .id(message.id)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: messages.count) { _, _ in
                        if let last = messages.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                    .onAppear {
                        if let last = messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
                .safeAreaInset(edge: .bottom) { composer(txn: txn) }
                .toolbar {
                    if session.splittingEnabled, session.jointEnabled, household.ownership(txn) != .joint {
                        ToolbarItem(placement: .primaryAction) {
                            SplitMenu(txn: txn, tint: household.color(household.ownership(txn)))
                        }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            Task { await model.setReviewed(!txn.reviewed, txn: txn) }
                        } label: {
                            Label(txn.reviewed ? "Reviewed" : "Mark reviewed", systemImage: txn.reviewed ? "checkmark.circle.fill" : "checkmark.circle")
                                .labelStyle(.titleAndIcon)
                        }
                        .tint(.wamuNavy)
                    }
                }
                .onAppear {
                    model.openThreadId = txn.id
                    model.markThreadRead(txn)
                }
                .onDisappear {
                    if model.openThreadId == txn.id { model.openThreadId = nil }
                }
                .onChange(of: messages.count) { _, _ in model.markThreadRead(txn) }
            } else {
                EmptyStateView(symbol: "questionmark.folder", title: "Transaction not found", message: "It may have been removed by your bank.")
            }
        }
        .background(Color.wamuCream.ignoresSafeArea())
        .navigationTitle(matches.first?.merchant ?? "Thread")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: transactionId) {
            while !Task.isCancelled {
                await model.pollMessages()
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    private func summary(txn: Txn, household: Household) -> some View {
        let owner = household.ownership(txn)
        let alert = alerts.first { $0.transactionId == txn.id }
        return VStack(spacing: 12) {
            CategoryIcon(category: txn.category, ownerColor: household.color(owner), size: 56)
            Text(txn.merchant)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.wamuInk)
                .multilineTextAlignment(.center)
            Text(Money.formatSigned(transactionAmount: txn.amount))
                .font(WamuFont.hero(44))
                .foregroundStyle(txn.amount < 0 ? Color.wamuGreen : Color.wamuInk)
            HStack(spacing: 8) {
                Tag(text: txn.category, color: CategoryPalette.color(for: txn.category))
                Tag(text: household.label(owner), color: household.color(owner))
                if txn.pending { Tag(text: "Pending", color: .wamuMuted) }
            }
            VStack(spacing: 4) {
                Text(txn.date.formatted(.dateTime.weekday(.wide).month(.wide).day().year()))
                Text(household.accountLine(txn))
                if txn.rawName != txn.merchant {
                    Text(txn.rawName).font(.caption.monospaced())
                }
            }
            .font(.footnote)
            .foregroundStyle(Color.wamuMuted)
            .multilineTextAlignment(.center)
            if let alert {
                HStack(alignment: .top, spacing: 10) {
                    SignalDot(color: alert.urgent ? Color.wamuRed : Color.wamuGoldDot, size: 8)
                        .padding(.top, 5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(alert.title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.wamuInk)
                        Text(alert.body).font(.footnote).foregroundStyle(Color.wamuMuted)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(Color(hex: 0xF6F6F7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity)
        .wamuCard(padding: 20)
        .padding(.top, 8)
    }

    private func composer(txn: Txn) -> some View {
        VStack(spacing: 8) {
            if messages.count < 2 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(quickReplies, id: \.self) { reply in
                            Button(reply) {
                                Task { await model.send(message: reply, on: txn) }
                            }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.wamuInk)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .background(Color.wamuCard, in: Capsule())
                            .overlay(Capsule().stroke(Color.wamuLine, lineWidth: 1))
                            .frame(minHeight: Metrics.minTouch)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Add a note…", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($composerFocused)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color.wamuCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.wamuLine, lineWidth: 1))
                Button {
                    let text = draft
                    draft = ""
                    Task { await model.send(message: text, on: txn) }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.wamuMuted.opacity(0.4) : Color.wamuNavy, in: Circle())
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Send")
            }
            .padding(.horizontal, 16)
        }
        .padding(.vertical, 10)
        .background(.bar)
    }
}

private struct Tag: View {
    var text: String
    var color: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(color.opacity(0.12), in: Capsule())
    }
}

/// Split a transaction with your partner, change the split, or stop splitting it.
struct SplitMenu: View {
    var txn: Txn
    var tint: Color

    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            ForEach([50, 60, 40, 100], id: \.self) { percent in
                Button {
                    Task { await model.setSplit(percent, txn: txn) }
                } label: {
                    if txn.splitPercent == percent {
                        Label(SplitMenu.label(percent), systemImage: "checkmark")
                    } else {
                        Text(SplitMenu.label(percent))
                    }
                }
            }
            if txn.splitPercent != nil {
                Button("Stop splitting", role: .destructive) {
                    Task { await model.setSplit(nil, txn: txn) }
                }
            }
        } label: {
            Label(txn.splitPercent.map { "Split \($0)%" } ?? "Split", systemImage: "person.2.fill")
                .labelStyle(.titleAndIcon)
        }
        .tint(tint)
    }

    /// The other person's share, said plainly.
    static func label(_ percent: Int) -> String {
        switch percent {
        case 100: return "They owe all of it"
        case 50: return "Split 50/50"
        default: return "They owe \(percent)%"
        }
    }
}

struct MessageBubble: View {
    var message: ThreadMessage
    var isMine: Bool
    var authorName: String
    var photo: Data?
    var color: Color
    var softColor: Color

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if isMine { Spacer(minLength: 48) }
            if !isMine {
                PersonAvatar(name: authorName, photo: photo, color: color, softColor: softColor, size: 32)
            }
            VStack(alignment: isMine ? .trailing : .leading, spacing: 3) {
                Text(message.body)
                    .font(.body)
                    .foregroundStyle(isMine ? .white : Color.wamuInk)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(isMine ? color : Color(hex: 0xF2F3F6),
                                in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: isMine ? 18 : 4,
                                                           bottomTrailingRadius: isMine ? 4 : 18, topTrailingRadius: 18, style: .continuous))
                if message.isPendingUpload {
                    Label("Sending…", systemImage: "clock")
                        .font(.caption2)
                        .foregroundStyle(Color.wamuMuted)
                }
            }
            if isMine {
                PersonAvatar(name: authorName, photo: photo, color: color, softColor: softColor, size: 32)
            }
            if !isMine { Spacer(minLength: 48) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(authorName): \(message.body)")
    }
}
