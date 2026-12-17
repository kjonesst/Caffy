import SwiftUI

/// A note under Home's heading on a new install, when iCloud Drive holds
/// listening history from an earlier one: restore it, or not now. The
/// profile still offers it after "Not now".
struct RestoreHistoryNotice: View {
    let backups: HistoryBackupStore
    let offer: HistoryBackupStore.Offer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label {
                Text("Your listening history is in iCloud Drive: \(offer.observedPlays.formatted()) plays\(ProfileSheet.span(offer.span)).")
            } icon: {
                Image(systemName: "icloud.and.arrow.down")
            }
            .padding(.top, 4)
            HStack(spacing: 20) {
                Button {
                    Task { await backups.restore() }
                } label: {
                    Text(backups.isWorking ? "Restoring…" : "Restore")
                        .underline(!backups.isWorking)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .disabled(backups.isWorking)
                Button {
                    withAnimation { backups.offerDismissed = true }
                } label: {
                    Text("Not now")
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
            }
            .buttonStyle(.plain)
        }
        .font(Theme.mono(12, medium: true))
        .foregroundStyle(Theme.ink)
    }
}
