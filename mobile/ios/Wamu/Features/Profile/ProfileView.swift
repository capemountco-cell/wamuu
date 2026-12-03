import PhotosUI
import SwiftData
import SwiftUI
import WamuCore

/// Your photo and color. The photo appears next to every comment you leave; the color marks what you paid in Together.
struct ProfileView: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Query private var people: [Person]
    @State private var pickedItem: PhotosPickerItem?
    @State private var isSaving = false

    var body: some View {
        let colors = PersonPalette.resolve(mine: session.myColorHex, partner: session.partnerColorHex)
        let me = people.first(where: \.isMe)
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    photoSection(me: me, swatch: colors.mine)
                    colorSection(mine: colors.mine, partner: colors.partner)
                    Text("Your bank accounts stay on Me. \(partnerFirst) sees joint accounts, anything you split, and your comments.")
                        .font(.footnote)
                        .foregroundStyle(Color.wamuMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(Metrics.pagePadding)
            }
            .background(Color.wamuCream.ignoresSafeArea())
            .navigationTitle("Your profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
            .onChange(of: pickedItem) { _, item in
                guard let item else { return }
                Task {
                    isSaving = true
                    defer { isSaving = false; pickedItem = nil }
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        await model.updateProfile(photo: data)
                    } else {
                        model.errorMessage = "That photo couldn't be loaded. Try another one."
                    }
                }
            }
        }
        .tint(.wamuNavy)
    }

    private var partnerFirst: String {
        session.partnerName?.split(separator: " ").first.map(String.init) ?? "Your partner"
    }

    private func photoSection(me: Person?, swatch: PersonPalette.Swatch) -> some View {
        VStack(spacing: 12) {
            PhotosPicker(selection: $pickedItem, matching: .images, photoLibrary: .shared()) {
                PersonAvatar(name: session.myName, photo: me?.avatarData, color: Color(hexString: swatch.hex),
                             softColor: Color(hexString: swatch.softHex), size: 112)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: isSaving ? "hourglass" : "camera.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: Metrics.minTouch, height: Metrics.minTouch)
                            .background(Color.wamuNavy, in: Circle())
                            .overlay(Circle().stroke(Color.wamuCream, lineWidth: 3))
                            .offset(x: 4, y: 4)
                    }
            }
            .accessibilityLabel(me?.avatarData == nil ? "Add a photo" : "Change photo")
            Text(session.myName)
                .font(.title2.weight(.heavy))
                .foregroundStyle(Color.wamuInk)
            Text("Your photo shows next to every comment you leave")
                .font(.footnote)
                .foregroundStyle(Color.wamuMuted)
                .multilineTextAlignment(.center)
            if me?.avatarData != nil {
                Button("Remove photo", role: .destructive) {
                    Task { await model.updateProfile(clearPhoto: true) }
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: Metrics.minTouch)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func colorSection(mine: PersonPalette.Swatch, partner: PersonPalette.Swatch) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Your color").font(.headline).foregroundStyle(Color.wamuInk)
                Text("Marks what you paid in Together").font(.footnote).foregroundStyle(Color.wamuMuted)
            }
            HStack(spacing: 10) {
                ForEach(PersonPalette.all, id: \.hex) { swatch in
                    let taken = swatch == partner
                    let selected = swatch == mine
                    Button {
                        Task { await model.updateProfile(color: swatch.hex) }
                    } label: {
                        Circle()
                            .fill(Color(hexString: swatch.hex))
                            .padding(4)
                            .frame(width: Metrics.minTouch, height: Metrics.minTouch)
                            .overlay(Circle().stroke(selected ? Color.wamuNavy : Color.wamuLine, lineWidth: selected ? 3 : 1))
                            .opacity(taken ? 0.3 : 1)
                    }
                    .buttonStyle(.plain)
                    .disabled(taken)
                    .accessibilityLabel(taken ? "\(swatch.name), \(partnerFirst)'s color" : swatch.name)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            HStack(spacing: 8) {
                PersonAvatar(name: session.partnerName ?? "Partner", photo: people.first { !$0.isMe }?.avatarData,
                             color: Color(hexString: partner.hex), softColor: Color(hexString: partner.softHex), size: 24)
                Text("\(partner.name) is \(partnerFirst)'s, so it's taken")
                    .font(.footnote)
                    .foregroundStyle(Color.wamuInk)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .wamuCard(padding: 16)
    }
}
