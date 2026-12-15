import SwiftUI

struct OnboardingFlow: View {
    enum Step {
        case welcome
        case name
        case household
        case demo
    }

    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @State private var step: Step = .welcome
    @State private var name = ""
    @State private var partnerName = ""
    @State private var inviteCode = ""
    @State private var isJoining = false
    @State private var isWorking = false
    @State private var error: String?

    var body: some View {
        ZStack {
            switch step {
            case .welcome:
                WelcomeView(onStart: { step = .name }, onDemo: { step = .demo })
                    .transition(.opacity)
            case .name:
                nameStep.transition(.move(edge: .trailing))
            case .household:
                householdStep.transition(.move(edge: .trailing))
            case .demo:
                demoStep.transition(.move(edge: .trailing))
            }
        }
        .animation(.snappy, value: step)
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var nameStep: some View {
        OnboardingPage(title: "What should we call you?", subtitle: "Your partner will see this name next to your accounts and messages.", onBack: { step = .welcome }) {
            LabeledField(label: "Your first name", text: $name, prompt: "e.g. Jordan")
                .textContentType(.givenName)
            Spacer()
            Button("Continue") { step = .household }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(trimmedName.isEmpty)
                .opacity(trimmedName.isEmpty ? 0.5 : 1)
        }
    }

    private var householdStep: some View {
        OnboardingPage(title: "Set up your household", subtitle: "One of you starts it, the other joins with a six-letter code.", onBack: { step = .name }) {
            VStack(spacing: 12) {
                ChoiceCard(symbol: "house.fill", title: "Start a new household", detail: "You'll get a code to send your partner.", isSelected: !isJoining) {
                    isJoining = false
                }
                ChoiceCard(symbol: "person.2.fill", title: "Join my partner", detail: "Enter the code they shared with you.", isSelected: isJoining) {
                    isJoining = true
                }
                if isJoining {
                    LabeledField(label: "Invite code", text: $inviteCode, prompt: "ABC234")
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .transition(.opacity)
                }
            }
            if let error {
                Text(error)
                    .font(.subheadline)
                    .foregroundStyle(Color.wamuRed)
            }
            Spacer()
            Button {
                Task { await startLive() }
            } label: {
                if isWorking {
                    ProgressView().tint(Color(hex: 0xF3F3F4))
                } else {
                    Text(isJoining ? "Join household" : "Create household")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isWorking || (isJoining && inviteCode.trimmingCharacters(in: .whitespaces).count < 6))
            Button("Explore a sample household instead") { step = .demo }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.wamuMuted)
                .frame(maxWidth: .infinity, minHeight: Metrics.minTouch)
        }
    }

    private var demoStep: some View {
        OnboardingPage(title: "Try it with sample data", subtitle: "We'll fill WAMU with four months of realistic activity for two people. Nothing connects to a bank.", onBack: { step = .welcome }) {
            LabeledField(label: "Your first name", text: $name, prompt: "e.g. Jordan")
            LabeledField(label: "Your partner's first name", text: $partnerName, prompt: "e.g. Sam")
            Spacer()
            Button("Open sample household") {
                let partner = partnerName.trimmingCharacters(in: .whitespacesAndNewlines)
                model.startDemo(name: trimmedName.isEmpty ? "Jordan" : trimmedName, partnerName: partner.isEmpty ? "Sam" : partner)
            }
            .buttonStyle(PrimaryButtonStyle())
        }
    }

    private func startLive() async {
        isWorking = true
        error = nil
        defer { isWorking = false }
        do {
            try await model.startLive(name: trimmedName, inviteCode: isJoining ? inviteCode.trimmingCharacters(in: .whitespaces).uppercased() : nil)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct WelcomeView: View {
    var onStart: () -> Void
    var onDemo: () -> Void

    var body: some View {
        ZStack {
            Color.wamuCream
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 24) {
                Text("wamu")
                    .font(.system(size: 24, weight: .black, design: .rounded))
                    .foregroundStyle(Color.wamuPink)
                Spacer()
                (Text("Your money,\n").foregroundStyle(Color.wamuInk)
                    + Text("together").foregroundStyle(WamuGradient.words))
                    .font(.system(size: 44, weight: .black, design: .rounded))
                    .tracking(-0.8)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 14) {
                    FeatureLine(kind: .bank, text: "Every account, both of you, in one place")
                    FeatureLine(kind: .bell, text: "Warnings before an account goes overdrawn")
                    FeatureLine(kind: .starburst, text: "Subscriptions and strange charges spotted for you")
                    FeatureLine(kind: .chat, text: "Leave each other notes on any transaction")
                }
                Spacer()
                Button("Get started", action: onStart)
                    .buttonStyle(PrimaryButtonStyle())
                Button("Explore a sample household", action: onDemo)
                    .buttonStyle(SecondaryButtonStyle())
            }
            .padding(28)
        }
    }
}

private struct FeatureLine: View {
    enum Kind { case bank, bell, starburst, chat }
    var kind: Kind
    var text: String

    var body: some View {
        HStack(spacing: 14) {
            FlatIconTile(kind: icon, size: 46)
            Text(text)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color.wamuInk)
    }

    private var icon: FlatIcon.Kind {
        switch kind {
        case .bank: return .wallet
        case .bell: return .bell
        case .starburst: return .starburst
        case .chat: return .chat
        }
    }
}

struct OnboardingPage<Content: View>: View {
    var title: String
    var subtitle: String
    var onBack: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            RoundIconButton(symbol: "chevron.left", label: "Back", action: onBack)
            Text(title)
                .font(WamuFont.hero(34))
                .tracking(-0.6)
                .foregroundStyle(Color.wamuInk)
            Text(subtitle)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(Color.wamuMuted)
            content
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.wamuCream.ignoresSafeArea())
    }
}

struct LabeledField: View {
    var label: String
    @Binding var text: String
    var prompt: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .tracking(0.9)
                .textCase(.uppercase)
                .foregroundStyle(Color.wamuMuted)
            TextField(prompt, text: $text)
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .padding(.horizontal, 18)
                .frame(minHeight: 58)
                .background(ChunkySurface(radius: 18))
                .padding(.bottom, Metrics.edgeDepth)
        }
    }
}

private struct ChoiceCard: View {
    var symbol: String
    var title: String
    var detail: String
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.wamuRed : Color.wamuInk)
                    .frame(width: 46, height: 46)
                    .background(isSelected ? Color.wamuPinkSoft : Color.wamuSection, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 17, weight: .heavy, design: .rounded)).foregroundStyle(Color.wamuInk)
                    Text(detail).font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(Color.wamuMuted)
                }
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(isSelected ? Color.wamuPink : Color.wamuSilver)
            }
            .padding(18)
            .background(ChunkySurface(fill: isSelected ? Color(hex: 0xFFF7F9) : .wamuCard,
                                      edge: isSelected ? Color(hex: 0xE9A3B6) : .wamuEdge))
            .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                .strokeBorder(isSelected ? Color.wamuPink : Color.clear, lineWidth: 2))
            .padding(.bottom, Metrics.edgeDepth)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
