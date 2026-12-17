import SwiftUI

/// The round glass button in the top corner of every screen. Opens the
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
        .buttonStyle(.plain)
        .glassEffect(.regular, in: .circle)
        .accessibilityLabel("Profile")
        .sheet(isPresented: $showsProfile) {
            ProfileSheet()
        }
    }

    private var avatar: some View {
        PhotoPlaceholder(seed: "Profile", showsIcon: false)
            .overlay {
                Image(systemName: "person.fill")
                    .font(.title3)
                    .foregroundStyle(Theme.cream)
            }
            .clipShape(.circle)
            .frame(width: 44, height: 44)
            .padding(6)
            .contentShape(.circle)
    }
}
