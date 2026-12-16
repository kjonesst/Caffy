import SwiftUI

/// A line under Home's heading for when the last sync failed, so eras that
/// are out of date don't pass for current ones.
struct SyncFailedNotice: View {
    let retry: () async -> Void

    @State private var isRetrying = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label("Caffy couldn't update your eras.", systemImage: "exclamationmark.triangle")
            Button {
                Task {
                    isRetrying = true
                    await retry()
                    isRetrying = false
                }
            } label: {
                Text(isRetrying ? "Trying again…" : "Try again")
                    .foregroundStyle(Theme.redText)
                    .underline(!isRetrying)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(isRetrying)
        }
        .font(Theme.label)
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, Theme.Space.s3)
        .padding(.top, Theme.Space.s2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sticker(Theme.card, radius: Theme.Radius.md, stroke: Theme.Stroke.thin)
    }
}

#Preview {
    SyncFailedNotice { try? await Task.sleep(for: .seconds(1)) }
        .padding()
        .background(Theme.paper)
}
