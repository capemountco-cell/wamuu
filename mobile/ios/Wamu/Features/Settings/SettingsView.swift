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
                    .listRowBackground(SilverGradient())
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
                    Toggle("Smart alert notifications", isOn: $session.notifyAlerts)
                    Toggle("Partner message notifications", isOn: $session.notifyMessages)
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
                    Text("Alerts")
                } footer: {
                    Text("WAMU checks your balances, upcoming bills, new charges and deposits after every refresh, including in the background. Money moved between your own accounts doesn't count as a deposit.")
                }
                .tint(.wamuNavy)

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
