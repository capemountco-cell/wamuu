import SwiftData
import SwiftUI
import WamuCore

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Query private var accounts: [BankAccount]
    @State private var serverStatus: String?
    @State private var confirmSignOut = false
    @State private var showProfile = false
    @State private var pushStatus: String?
    @State private var ntfyBusy = false
    @State private var copiedTopic = false

    var body: some View {
        @Bindable var session = session
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        AvatarView(name: session.myName, color: Household.palette(session: session).mine, size: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.myName).font(.headline)
                            Text(session.mode == .demo ? "Sample household" : "Connected household")
                                .font(.subheadline)
                                .foregroundStyle(Color.wamuMuted)
                        }
                    }
                    .padding(.vertical, 10)
                    Button {
                        showProfile = true
                    } label: {
                        Label("Your photo", systemImage: "person.crop.circle")
                    }
                }

                Section {
                    Toggle(isOn: Binding(get: { session.jointEnabled }, set: { value in Task { await model.setJointView(value) } })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Joint view with \(session.partnerName ?? "your partner")")
                            Text(session.jointEnabled ? "On: accounts you share appear for both of you" : "Off: WAMU works as your private banking app")
                                .font(.footnote)
                                .foregroundStyle(Color.wamuMuted)
                        }
                    }
                    .tint(.wamuInk)
                    LabeledContent("Shared accounts", value: sharedCount == 0 ? "None" : "\(sharedCount)")
                } header: {
                    Text("Sharing")
                } footer: {
                    Text("Every account starts private. With the joint view on, open one of your accounts to share it. Your partner sees an account only after you share it and both of you turn on the joint view; private accounts never leave the WAMU server.")
                }

                Section("Household") {
                    LabeledContent("Partner", value: session.partnerName ?? "Not joined yet")
                    if let code = session.inviteCode {
                        LabeledContent("Invite code") {
                            Text(code).font(.body.monospaced().weight(.bold)).foregroundStyle(Color.wamuInk).textSelection(.enabled)
                        }
                        ShareLink(item: "Join me on WAMU so we can manage money together. Our household code is \(code).") {
                            Label("Share invite code", systemImage: "square.and.arrow.up")
                        }
                    }
                }

                Section {
                    LabeledContent("Your linked accounts", value: "\(accounts.filter { $0.ownerId == session.myId }.count)")
                    if session.mode == .live {
                        Button {
                            dismiss()
                            Task { await model.linkBank() }
                        } label: {
                            Label("Connect another bank", systemImage: "plus.circle.fill")
                        }
                    }
                    if let last = session.lastSyncAt {
                        LabeledContent("Last updated", value: last.formatted(.relative(presentation: .named)))
                    }
                } header: {
                    Text("Banks")
                } footer: {
                    Text("Bank connections run through Plaid. Your bank login and Plaid's keys never touch this phone; the WAMU server holds the bank connection.")
                }

                Section {
                    Toggle(isOn: $session.notifyMyActivity) {
                        settingLabel("My activity", "A push each time you spend or get paid", icon: .personYellow)
                    }
                    Toggle(isOn: $session.notifyPartnerActivity) {
                        settingLabel("\(partnerFirst)'s activity",
                                     session.jointEnabled ? "A push each time \(partnerFirst) spends or gets paid on an account you share"
                                                          : "Turn on the joint view to see \(partnerFirst)'s activity",
                                     icon: .personBlue)
                    }
                    .disabled(!session.jointEnabled)
                    Toggle(isOn: $session.notifyAlerts) {
                        settingLabel("Money alerts", "Tight days, odd charges and bills due", icon: .bell)
                    }
                    Toggle(isOn: $session.notifyMessages) {
                        settingLabel("Notes", "When \(partnerFirst) writes on a transaction", icon: .chat)
                    }
                } header: {
                    Text("Notifications")
                }
                .tint(FlatIcon.Ink.mint)

                if session.mode == .live {
                    instantAlertsSection
                }

                Section {
                    Toggle(isOn: $session.splittingEnabled) {
                        settingLabel("Splitting", session.splittingEnabled
                                     ? "On: split charges and track who owes whom"
                                     : "Off: everything you share is joint",
                                     icon: .split)
                    }
                    .disabled(!session.jointEnabled)
                } header: {
                    Text("Shared money")
                } footer: {
                    Text("Most couples share everything, so splitting starts off. Turn it on only if you keep a running tab of who owes whom.")
                }
                .tint(FlatIcon.Ink.mint)

                Section {
                    Toggle("Deposit notifications", isOn: $session.notifyDeposits)
                        .onChange(of: session.notifyDeposits) { _, _ in model.evaluateAlerts(notify: false) }
                    if session.notifyDeposits {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(session.depositMinimum > 0
                                 ? "Only deposits of \(Money.format(session.depositMinimum, showCents: false)) or more"
                                 : "Every deposit, refund and payment in")
                            Slider(value: $session.depositMinimum, in: 0...2000, step: 50) {
                                Text("Smallest deposit to notify")
                            }
                            .onChange(of: session.depositMinimum) { _, _ in model.evaluateAlerts(notify: false) }
                        }
                        .padding(.vertical, 4)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Warn me when checking may drop below \(Money.format(session.lowBalanceThreshold, showCents: false))")
                        Slider(value: $session.lowBalanceThreshold, in: 0...1000, step: 25) {
                            Text("Low balance threshold")
                        }
                        .onChange(of: session.lowBalanceThreshold) { _, _ in model.evaluateAlerts(notify: false) }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Alert details")
                } footer: {
                    Text("WAMU checks your balances, upcoming bills, new charges and deposits after every refresh. Money moved between your own accounts doesn't count as a deposit.")
                }
                .tint(FlatIcon.Ink.mint)

                if session.mode == .live {
                    Section {
                        TextField("Server address", text: $session.serverURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .font(.footnote.monospaced())
                        Button("Test connection") { Task { await testServer() } }
                        if let serverStatus {
                            Text(serverStatus).font(.footnote).foregroundStyle(Color.wamuMuted)
                        }
                    } header: {
                        Text("Server")
                    }
                }

                Section {
                    Button(session.mode == .demo ? "Leave sample household" : "Sign out of WAMU", role: .destructive) {
                        confirmSignOut = true
                    }
                } footer: {
                    Text("WAMU \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.wamuPanel.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $showProfile) { ProfileView() }
            .onChange(of: model.pushPrefs) { _, _ in Task { await model.syncPushPrefs() } }
            .confirmationDialog("Are you sure?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button(session.mode == .demo ? "Leave sample household" : "Sign out and remove my bank connections", role: .destructive) {
                    Task {
                        await model.signOut()
                        dismiss()
                    }
                }
            } message: {
                Text(session.mode == .demo ? "Sample data will be cleared from this phone." : "This removes your bank connections and data from this phone and from the WAMU server.")
            }
        }
    }

    /// How alerts reach this phone with WAMU closed: Apple push (paid-account build) or the ntfy app.
    private var instantAlertsSection: some View {
        Section {
            LabeledContent("WAMU notifications") {
                Text(apnsState)
                    .foregroundStyle(session.apnsToken != nil && session.apnsServerReady ? FlatIcon.Ink.mint : Color.wamuMuted)
            }
            Toggle(isOn: Binding(get: { session.ntfyTopic != nil }, set: { on in
                ntfyBusy = true
                Task {
                    pushStatus = await model.setNtfy(on)
                    ntfyBusy = false
                }
            })) {
                settingLabel("Alerts through ntfy", "Free: the ntfy app delivers WAMU alerts instantly", icon: .bell)
            }
            .disabled(ntfyBusy)
            if let topic = session.ntfyTopic {
                VStack(alignment: .leading, spacing: 8) {
                    Text("In the ntfy app, tap + and subscribe to this topic\(serverNote):")
                        .font(.footnote)
                        .foregroundStyle(Color.wamuMuted)
                    Text(topic)
                        .font(.body.monospaced().weight(.semibold))
                        .textSelection(.enabled)
                    HStack {
                        Button(copiedTopic ? "Copied" : "Copy topic") {
                            UIPasteboard.general.string = topic
                            copiedTopic = true
                        }
                        .buttonStyle(.bordered)
                        Link("Get ntfy", destination: URL(string: "https://apps.apple.com/app/ntfy/id1625396347")!)
                            .buttonStyle(.bordered)
                    }
                }
                .padding(.vertical, 4)
            }
            if session.ntfyTopic != nil || session.apnsToken != nil {
                Button("Send a test alert") {
                    pushStatus = "Sending…"
                    Task { pushStatus = await model.sendTestPush() }
                }
            }
            if let pushStatus {
                Text(pushStatus).font(.footnote).foregroundStyle(Color.wamuMuted)
            }
        } header: {
            Text("Instant alerts")
        } footer: {
            Text("The WAMU server hears from your bank the moment Plaid does and sends new charges, deposits, notes and low balances straight away, even with WAMU closed. The ntfy topic is private to you; anyone who knew it could read your alerts, so don't share it.")
        }
        .tint(FlatIcon.Ink.mint)
    }

    private var apnsState: String {
        if session.apnsToken != nil {
            return session.apnsServerReady ? "On" : "Waiting for server keys"
        }
        return "Needs the push build"
    }

    private var serverNote: String {
        guard let server = session.ntfyServer, server != "https://ntfy.sh" else { return "" }
        return " (server \(server))"
    }

    private var partnerFirst: String {
        session.partnerName?.split(separator: " ").first.map(String.init) ?? "Partner"
    }

    private func settingLabel(_ title: String, _ detail: String, icon: FlatIcon.Kind? = nil) -> some View {
        HStack(spacing: 12) {
            if let icon {
                FlatIconTile(kind: icon, size: 38)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Color.wamuMuted)
            }
        }
    }

    private var sharedCount: Int {
        accounts.filter { $0.ownerId == session.myId && $0.isJoint }.count
    }

    private func testServer() async {
        serverStatus = "Checking…"
        guard let url = URL(string: session.serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")) + "/health") else {
            serverStatus = "That address is not valid."
            return
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            struct Health: Decodable { var ok: Bool; var plaidConfigured: Bool; var plaidEnv: String }
            let health = try JSONDecoder().decode(Health.self, from: data)
            serverStatus = health.plaidConfigured ? "Connected. Plaid is ready (\(health.plaidEnv))." : "Connected, but Plaid keys are not set on the server yet."
        } catch {
            serverStatus = "Could not reach the server: \(error.localizedDescription)"
        }
    }
}
