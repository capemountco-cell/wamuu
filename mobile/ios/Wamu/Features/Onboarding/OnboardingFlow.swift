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
                    ProgressView().tint(.white)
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
            LinearGradient(colors: [Color.wamuRed, Color.wamuRedDeep], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 24) {
                Text("WAMU")
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .tracking(4)
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Text("Money talk,\nmade easy.")
                    .font(WamuFont.display(46, weight: .bold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 14) {
                    FeatureLine(symbol: "building.columns.fill", text: "Both of your banks in one shared view")
                    FeatureLine(symbol: "bell.badge.fill", text: "Warnings before an account goes overdrawn")
                    FeatureLine(symbol: "magnifyingglass", text: "Subscriptions and strange charges spotted for you")
                    FeatureLine(symbol: "bubble.left.and.bubble.right.fill", text: "Swipe any transaction to talk it through")
                }
                Spacer()
                Button("Get started", action: onStart)
                    .buttonStyle(PrimaryButtonStyle(background: .white, foreground: .wamuRed))
                Button("Explore a sample household", action: onDemo)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: Metrics.minTouch)
            }
            .padding(28)
        }
    }
}

private struct FeatureLine: View {
    var symbol: String
    var text: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 36, height: 36)
                .background(.white.opacity(0.18), in: Circle())
            Text(text)
                .font(.body.weight(.medium))
        }
        .foregroundStyle(.white)
    }
}

struct OnboardingPage<Content: View>: View {
    var title: String
    var subtitle: String
    var onBack: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.wamuInk)
                    .frame(width: Metrics.minTouch, height: Metrics.minTouch)
            }
            .accessibilityLabel("Back")
            Text(title)
                .font(WamuFont.display(34, weight: .bold))
                .foregroundStyle(Color.wamuInk)
            Text(subtitle)
                .font(.body)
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
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.wamuMuted)
            TextField(prompt, text: $text)
                .font(.title3)
                .padding(.horizontal, 16)
                .frame(minHeight: 54)
                .background(Color.wamuCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.wamuLine, lineWidth: 1))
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
                    .foregroundStyle(isSelected ? .white : Color.wamuRed)
                    .frame(width: 44, height: 44)
                    .background(isSelected ? Color.wamuRed : Color.wamuRedSoft, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(Color.wamuInk)
                    Text(detail).font(.subheadline).foregroundStyle(Color.wamuMuted)
                }
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.wamuRed : Color.wamuLine)
            }
            .padding(16)
            .background(Color.wamuCard, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).stroke(isSelected ? Color.wamuRed : Color.wamuLine, lineWidth: isSelected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
