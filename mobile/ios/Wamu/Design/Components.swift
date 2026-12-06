import SwiftUI
import WamuCore

/// Circular initials avatar tinted with the person's colour.
struct AvatarView: View {
    var name: String
    var color: Color
    var size: CGFloat = 36

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.38, weight: .medium))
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
                    .font(.system(size: size * 0.36, weight: .medium))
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
                .font(.system(size: 11, weight: .semibold))
                .tracking(1.5)
                .foregroundStyle(Color.wamuMuted)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.caption.weight(.semibold))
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
                .font(.subheadline)
                .foregroundStyle(isSelected ? Color(hex: 0xF3F3F4) : Color.wamuInk)
                .padding(.horizontal, 16)
                .frame(minHeight: Metrics.minTouch)
                .background(isSelected ? Color.wamuInk : Color.wamuCard, in: Capsule())
                .overlay(Capsule().stroke(isSelected ? Color.clear : Color.wamuLine, lineWidth: 1))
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
                        .font(.subheadline.weight(isOn ? .semibold : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(isOn ? Color.wamuInk : Color(hex: 0x55565C))
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(isOn ? Color.white : Color.clear, in: Capsule())
                        .shadow(color: .black.opacity(isOn ? 0.08 : 0), radius: 2, y: 1)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(4)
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
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(Color.wamuInk)
            Text(title)
                .font(WamuFont.display(22))
                .foregroundStyle(Color.wamuInk)
            Text(message)
                .font(.subheadline)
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

/// Day header for transaction lists: the date centred between two wavy rules.
/// Today is bold and dark; other days are a quieter grey.
struct DayDivider: View {
    var title: String
    var emphasized = false

    var body: some View {
        HStack(spacing: 14) {
            WavyLine()
                .stroke(Color.wamuSilver, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                .frame(height: 8)
            Text(title)
                .font(.system(size: 15, weight: emphasized ? .bold : .medium))
                .foregroundStyle(emphasized ? Color.wamuInk : Color.wamuMuted)
                .lineLimit(1)
                .fixedSize()
            WavyLine()
                .stroke(Color.wamuSilver, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                .frame(height: 8)
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isHeader)
    }
}
