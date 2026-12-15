import SwiftUI
import WamuCore

/// Circular initials avatar tinted with the person's colour.
struct AvatarView: View {
    var name: String
    var color: Color
    var size: CGFloat = 36

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.38, weight: .heavy, design: .rounded))
            .foregroundStyle(Color(hex: 0xF3F3F4))
            .frame(width: size, height: size)
            .background(color, in: Circle())
            .overlay(Circle().stroke(Color.wamuCream, lineWidth: size > 30 ? 2 : 1))
            .accessibilityLabel(name)
    }

    private var initials: String {
        let parts = name.split(separator: " ")
        let letters = parts.prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
}

/// A person's profile photo ringed in their color, or their initials when there is no photo.
struct PersonAvatar: View {
    var name: String
    var photo: Data?
    var color: Color
    var softColor: Color
    var size: CGFloat = 36

    var body: some View {
        let ring = max(2, size * 0.07)
        ZStack {
            if let photo, let image = UIImage(data: photo) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                softColor
                Text(initials)
                    .font(.system(size: size * 0.36, weight: .heavy, design: .rounded))
                    .foregroundStyle(color)
            }
        }
        .frame(width: size - ring * 2, height: size - ring * 2)
        .clipShape(Circle())
        .padding(ring)
        .overlay(Circle().stroke(Color.white, lineWidth: ring))
        .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
        .frame(width: size, height: size)
        .accessibilityLabel(name)
    }

    private var initials: String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
}

/// A category's flat illustration on its soft tile. `ownerColor` is accepted for older call
/// sites but not drawn: who paid is written out in words.
struct CategoryIcon: View {
    var category: String
    var ownerColor: Color?
    var size: CGFloat = 40

    var body: some View {
        FlatIconTile(kind: FlatIcon.kind(for: category), size: size)
    }
}

/// Category colours for charts and tags, matching the icons.
enum CategoryPalette {
    static func color(for category: String) -> Color {
        EmberPalette.color(for: category)
    }
}

struct SectionHeader: View {
    var title: String
    var trailing: String?

    var body: some View {
        HStack {
            Text(title.uppercased())
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .tracking(0.9)
                .foregroundStyle(Color.wamuMuted)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.wamuMuted)
            }
        }
        .padding(.horizontal, 4)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A selectable capsule chip used for filters.
struct FilterChip: View {
    var title: String
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(isSelected ? Color.white : Color.wamuInk)
                .padding(.horizontal, 16)
                .frame(minHeight: Metrics.minTouch)
                .background(isSelected ? Color.wamuNavy : Color.wamuCard, in: Capsule())
                .overlay(Capsule().strokeBorder(isSelected ? Color.wamuNavy : Color.wamuEdge, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Segmented control: a silver track with a raised white selection.
struct WamuSegmented<Value: Hashable>: View {
    var options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let isOn = selection == option.0
                Button {
                    withAnimation(.snappy) { selection = option.0 }
                } label: {
                    Text(option.1)
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(isOn ? Color.white : Color.wamuInk)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(isOn ? Color.wamuNavy : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(5)
        .frame(minHeight: Metrics.minTouch)
        .background(Color.wamuSection, in: Capsule())
    }
}

struct AmountText: View {
    var amount: Double
    var size: CGFloat = 17

    var body: some View {
        Text(Money.formatSigned(transactionAmount: amount))
            .font(WamuFont.number(size))
            .foregroundStyle(amount < 0 ? Color.wamuGreen : Color.wamuInk)
    }
}

struct EmptyStateView: View {
    var symbol: String
    var title: String
    var message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Color.wamuPink)
                .frame(width: 72, height: 72)
                .background(Color.wamuPinkSoft, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            Text(title)
                .font(WamuFont.display(22))
                .foregroundStyle(Color.wamuInk)
            Text(message)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.wamuMuted)
                .multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}

/// A soft wavy rule, drawn as a repeating curve across the available width.
struct WavyLine: Shape {
    var wavelength: CGFloat = 14
    var amplitude: CGFloat = 1.6

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let midY = rect.midY
        let half = wavelength / 2
        path.move(to: CGPoint(x: rect.minX, y: midY))
        var x = rect.minX
        var up = true
        while x < rect.maxX {
            let end = min(x + half, rect.maxX)
            let control = CGPoint(x: (x + end) / 2, y: midY + (up ? -amplitude : amplitude) * 2)
            path.addQuadCurve(to: CGPoint(x: end, y: midY), control: control)
            x = end
            up.toggle()
        }
        return path
    }
}

/// Day header for transaction lists: a small uppercase label on the left.
/// Today is in ink; other days are muted.
struct DayDivider: View {
    var title: String
    var emphasized = false

    var body: some View {
        HStack {
            Text(title.uppercased())
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .tracking(0.9)
                .foregroundStyle(emphasized ? Color.wamuInk : Color.wamuMuted)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .padding(.top, 10)
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A list row's background when consecutive rows form one chunky card: the first row has the
/// rounded top, the last the rounded bottom and the raised edge, and each border between rows
/// doubles as the divider.
struct CardRowBackground: View {
    var isFirst: Bool
    var isLast: Bool
    var inset: CGFloat = 20

    var body: some View {
        let radius = Metrics.cardRadius
        let shape = UnevenRoundedRectangle(topLeadingRadius: isFirst ? radius : 0,
                                           bottomLeadingRadius: isLast ? radius : 0,
                                           bottomTrailingRadius: isLast ? radius : 0,
                                           topTrailingRadius: isFirst ? radius : 0,
                                           style: .continuous)
        ZStack {
            if isLast {
                shape.fill(Color.wamuEdge).offset(y: Metrics.edgeDepth)
            }
            shape.fill(Color.wamuCard)
            shape.stroke(Color.wamuEdge, lineWidth: 2)
        }
        // Rows after the first tuck under the one above, so the borders between them stay 2pt.
        .padding(.top, isFirst ? 0 : -2)
        .padding(.bottom, isLast ? Metrics.edgeDepth + 6 : 0)
        .padding(.horizontal, inset)
    }
}
