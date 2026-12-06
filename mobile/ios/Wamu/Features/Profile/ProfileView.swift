import PhotosUI
import SwiftData
import SwiftUI
import WamuCore

/// Your photo, shown next to every note you leave.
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
                    Text("Your own accounts stay private. \(partnerFirst) sees the accounts you share and your notes on transactions.")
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
                PersonAvatar(name: session.myName, photo: me?.avatarData, color: Household.palette(session: session).mine,
                             softColor: Household.palette(session: session).mineSoft, size: 112)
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
                .font(WamuFont.serif(28))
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
}
