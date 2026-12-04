import SwiftUI
import WamuCore

/// Circular initials avatar tinted with the person's colour.
struct AvatarView: View {
    var name: String
    var color: Color
    var size: CGFloat = 36

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: Circle())
            .overlay(Circle().stroke(Color.white, lineWidth: size > 30 ? 2 : 1))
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
                    .font(.system(size: size * 0.34, weight: .heavy))
                    .foregroundStyle(color)
            }
        }
        .frame(width: size - ring * 2, height: size - ring * 2)
        .clipShape(Circle())
        .padding(ring)
        .overlay(Circle().stroke(color, lineWidth: ring))
        .frame(width: size, height: size)
        .accessibilityLabel(name)
    }

    private var initials: String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
}

/// Category glyph in a rounded tile, optionally badged with the owner's avatar like a shared feed.
struct CategoryIcon: View {
    var category: String
    var ownerColor: Color?
    var size: CGFloat = 40

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Image(systemName: Categories.symbol(for: category))
                .symbolVariant(.none)
                .font(.system(size: size * 0.4, weight: .regular))
                .foregroundStyle(CategoryPalette.color(for: category))
                .frame(width: size, height: size)
                .background(CategoryPalette.color(for: category).opacity(0.08), in: Circle())
                .overlay(Circle().stroke(CategoryPalette.color(for: category).opacity(0.18), lineWidth: 1))
            if let ownerColor {
                Circle()
                    .fill(ownerColor)
                    .frame(width: size * 0.36, height: size * 0.36)
                    .overlay(Circle().stroke(Color.white, lineWidth: 2))
                    .offset(x: 4, y: 4)
            }
        }
        .accessibilityHidden(true)
    }
}

enum CategoryPalette {
    static func color(for category: String) -> Color {
        switch category {
        case "Groceries": return Color(hex: 0x3E9B6B)
        case "Dining": return Color(hex: 0xE0763C)
        case "Shopping": return Color(hex: 0xA25BC9)
        case "Transport": return Color(hex: 0x3B82C4)
        case "Bills & Utilities": return Color(hex: 0x6A5AE0)
        case "Subscriptions": return Color(hex: 0xD9467A)
        case "Housing": return Color(hex: 0xC2553F)
        case "Health": return Color(hex: 0xE05A6B)
        case "Travel": return Color(hex: 0x2DA3A3)
        case "Entertainment": return Color(hex: 0xE5A23A)
        case "Income": return Color(hex: 0x2E7D55)
        case "Transfer": return Color(hex: 0x8A7F78)
        case "Loan Payments": return Color(hex: 0x5B6B7A)
        default: return Color(hex: 0x9A8C84)
        }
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
                .foregroundStyle(isSelected ? Color.white : Color.wamuInk)
                .padding(.horizontal, 16)
                .frame(minHeight: Metrics.minTouch)
                .background(isSelected ? Color.wamuInk : Color.wamuCard, in: Capsule())
                .overlay(Capsule().stroke(isSelected ? Color.clear : Color.wamuLine, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Segmented control styled like the reference balances screen: red outline, filled selection.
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
                        .font(.subheadline.weight(isOn ? .medium : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(isOn ? Color.wamuInk : Color.wamuMuted)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(isOn ? Color.wamuCard : Color.clear, in: Capsule())
                        .overlay(Capsule().stroke(isOn ? Color.wamuLine : Color.clear, lineWidth: 1))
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
