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

    private let quickReplies = ["Looks right", "What was this for?", "Can we cancel this?"]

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
                                              color: message.authorId == session.myId ? Color.wamuPink : household.color(.partner),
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
            CategoryIcon(category: txn.category, ownerColor: household.color(owner), size: 80)
            Text(txn.merchant)
                .font(WamuFont.hero(30))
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
            .font(.system(size: 14, weight: .bold, design: .rounded))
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
                .background(alert.urgent ? Color.wamuRedSoft : Color.wamuGoldSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                            .font(.system(size: 15, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color.wamuInk)
                            .padding(.horizontal, 16)
                            .frame(minHeight: Metrics.minTouch)
                            .background(Color.wamuCard, in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.wamuEdge, lineWidth: 2))
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Add a note…", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($composerFocused)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 13)
                    .background(Color.wamuCard, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.wamuEdge, lineWidth: 2))
                Button {
                    let text = draft
                    draft = ""
                    Task { await model.send(message: text, on: txn) }
                } label: {
                    let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    Image(systemName: "arrow.up")
                        .font(.system(size: 19, weight: .black))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(empty ? Color.wamuSilver : Color.wamuPink))
                        .background(Circle().fill(empty ? Color.wamuEdge : Color.wamuPinkEdge).offset(y: 4))
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Send")
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(Color.wamuCream)
    }
}

private struct Tag: View {
    var text: String
    var color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .heavy, design: .rounded))
            .foregroundStyle(Color.wamuInk)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(color.opacity(0.16), in: Capsule())
    }
}

struct MessageBubble: View {
    var message: ThreadMessage
    var isMine: Bool
    var authorName: String
    var photo: Data?
    var color: Color
    var softColor: Color

    private var bubble: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: isMine ? 22 : 8,
                               bottomTrailingRadius: isMine ? 8 : 22, topTrailingRadius: 22, style: .continuous)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if isMine { Spacer(minLength: 48) }
            if !isMine {
                PersonAvatar(name: authorName, photo: photo, color: color, softColor: softColor, size: 32)
            }
            VStack(alignment: isMine ? .trailing : .leading, spacing: 3) {
                Text(message.body)
                    .font(.system(size: 16, weight: isMine ? .heavy : .bold, design: .rounded))
                    .foregroundStyle(isMine ? .white : Color.wamuInk)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(isMine ? color : Color.wamuCard, in: bubble)
                    .overlay(bubble.stroke(isMine ? Color.clear : Color.wamuEdge, lineWidth: 2))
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
