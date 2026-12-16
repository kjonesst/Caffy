import SwiftUI

/// The round sticker button in the top corner of every screen. Opens the
/// profile (`ProfileSheet`), which in DEBUG builds also holds the
/// developer tools.
struct ProfileButton: View {
    @State private var showsProfile = false

    var body: some View {
        Button {
            showsProfile = true
        } label: {
            avatar
        }
        .buttonStyle(.sticker(fill: Theme.sleeveTeal))
        .padding(6)
        .accessibilityLabel("Profile")
        .sheet(isPresented: $showsProfile) {
            ProfileSheet()
        }
    }

    private var avatar: some View {
        Image(systemName: "person.fill")
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(Theme.ink)
            .frame(width: 44, height: 44)
            .contentShape(.circle)
    }
}
