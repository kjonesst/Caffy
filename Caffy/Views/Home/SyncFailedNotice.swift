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
                    .underline(!isRetrying)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(isRetrying)
        }
        .font(Theme.mono(12, medium: true))
        .foregroundStyle(Theme.ink)
    }
}

#Preview {
    SyncFailedNotice { try? await Task.sleep(for: .seconds(1)) }
        .padding()
        .background(Theme.cream)
}
