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
                        .foregroundStyle(Theme.redText)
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
        .font(Theme.label)
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, Theme.Space.s3)
        .padding(.top, Theme.Space.s2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sticker(Theme.card, radius: Theme.Radius.md, stroke: Theme.Stroke.thin)
    }
}
