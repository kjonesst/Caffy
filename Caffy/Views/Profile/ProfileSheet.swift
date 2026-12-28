import SwiftData
import SwiftUI

/// The profile: what Caffy has kept for the user, printed like a ticket
/// stub, the playlists it has made, why it matters, and its iCloud Drive
/// backup. Opened by the round
/// button in the top corner.
struct ProfileSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    /// `nil` in previews.
    @Environment(HistoryBackupStore.self) private var backups: HistoryBackupStore?
    @Environment(PermissionsManager.self) private var permissions: PermissionsManager?

    @State private var stats: ProfileStats?
    @State private var restoredMessage: String?

    #if DEBUG
    @AppStorage("hasOnboarded") private var hasOnboarded = true
    @State private var showsCoverage = false
    @State private var showsSpike = false
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                ProfileTicket(stats: stats ?? ProfileStats(), isLoading: stats == nil)
                PublishedPlaylists()
                if permissions?.notifications == .denied { notificationsOff }
                why
                backup
                #if DEBUG
                developer
                #endif
            }
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 40)
            .foregroundStyle(Theme.ink)
        }
        .scrollIndicators(.hidden)
        .background(PaperBackground().ignoresSafeArea())
        .background(Theme.paper.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .task { await permissions?.refresh() }
        .task {
            stats = await ProfileStats.load(container: modelContext.container)
            await backups?.lookForOffer()
        }
        #if DEBUG
        .sheet(isPresented: $showsCoverage) { ListeningCoverageView() }
        .sheet(isPresented: $showsSpike) { MusicKitSpikeView() }
        #endif
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("you")
                .font(Theme.displayXL)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Done") { dismiss() }
                .font(Theme.label)
                .foregroundStyle(Theme.redText)
                .buttonStyle(.plain)
                .frame(minWidth: 44, minHeight: 44)
        }
    }

    private var why: some View {
        VStack(alignment: .leading, spacing: 8) {
            ProfileSectionTitle("Why this matters")
            Text("Apple Music only remembers the last time you played each song. Since you installed Caffy, it has kept every play, so your eras show what you were really listening to. That history isn't kept anywhere else.")
                .font(Theme.text(16))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// iOS only asks once, so after a "no" Settings is the only way back.
    private var notificationsOff: some View {
        VStack(alignment: .leading, spacing: 8) {
            ProfileSectionTitle("Notifications")
            Text("Notifications are off, so Caffy can't tell you when a new playlist is ready.")
                .font(Theme.text(16))
                .fixedSize(horizontal: false, vertical: true)
            ProfileTextButton("Turn on in Settings") {
                openURL(PermissionsManager.notificationSettingsURL)
            }
        }
    }

    // MARK: - Backup

    @ViewBuilder
    private var backup: some View {
        VStack(alignment: .leading, spacing: 10) {
            ProfileSectionTitle("Backup")
            Text(backupStatus)
                .font(Theme.text(16))
                .fixedSize(horizontal: false, vertical: true)
            if let backups {
                HStack(spacing: 18) {
                    ProfileTextButton(backups.isWorking ? "Backing up…" : "Back up now") {
                        await backups.backUpIfDue(force: true)
                    }
                    .disabled(backups.isWorking || backups.status == .iCloudOff)
                }
                if let offer = backups.offer {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Another install backed up \(offer.observedPlays) plays\(Self.span(offer.span)).")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.inkSoft)
                        ProfileTextButton("Restore them") {
                            if let added = await backups.restore() {
                                restoredMessage = added == 1 ? "Restored 1 play." : "Restored \(added) plays."
                                stats = await ProfileStats.load(container: modelContext.container)
                            }
                        }
                        .disabled(backups.isWorking)
                    }
                }
                if let restoredMessage {
                    Text(restoredMessage)
                        .font(Theme.caption)
                }
            }
            Text("The copy is in your own iCloud Drive, where only you can see it.")
                .font(Theme.caption)
                .foregroundStyle(Theme.inkSoft)
        }
    }

    private var backupStatus: String {
        switch backups?.status ?? .unknown {
        case .unknown: "Checking iCloud Drive…"
        case .iCloudOff:
            "iCloud Drive is off, so your history isn't backed up. Turn it on in Settings › your name › iCloud › iCloud Drive."
        case .notYet: "Not backed up yet. Caffy backs up to iCloud Drive about once a day."
        case .backedUp(let at, let plays):
            "Backed up to iCloud Drive \(at.formatted(.relative(presentation: .named))), with \(plays == 1 ? "1 play" : "\(plays.formatted()) plays")."
        case .failed: "The last backup didn't work. Caffy will try again next time you leave the app."
        }
    }

    static func span(_ span: DateInterval?) -> String {
        guard let span else { return "" }
        let format = Date.FormatStyle.dateTime.month(.abbreviated).year()
        let from = span.start.formatted(format)
        let to = span.end.formatted(format)
        return from == to ? " from \(from)" : " from \(from) to \(to)"
    }

    // MARK: - Developer (DEBUG)

    #if DEBUG
    private var developer: some View {
        VStack(alignment: .leading, spacing: 4) {
            ProfileSectionTitle("Developer")
            developerButton("Replay onboarding", systemImage: "arrow.counterclockwise") {
                dismiss()
                // A fresh run, so the How it works entrance plays again.
                UserDefaults.standard.removeObject(forKey: HowItWorksStep.entrancePlayedKey)
                withAnimation(.easeInOut(duration: 0.4)) { hasOnboarded = false }
            }
            developerButton("Listening coverage", systemImage: "waveform") { showsCoverage = true }
            developerButton("MusicKit spike", systemImage: "music.note.list") { showsSpike = true }
            developerButton("Preview notifications", systemImage: "bell.badge") {
                Task { await EraNotifications.preview(context: modelContext) }
            }
        }
    }

    private func developerButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(Theme.label)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
    #endif
}

/// The small capitals over each of the profile's sections.
struct ProfileSectionTitle: View {
    private let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title.uppercased())
            .font(Theme.label)
            .tracking(Theme.labelTracking * 2)
            .foregroundStyle(Theme.inkSoft)
            .accessibilityAddTraits(.isHeader)
    }
}

/// An underlined text button, for the profile's quieter actions.
struct ProfileTextButton: View {
    private let title: String
    private let action: () async -> Void

    init(_ title: String, action: @escaping () async -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button {
            Task { await action() }
        } label: {
            Text(title)
                .font(Theme.label)
                .underline()
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// The stats as a ticket stub: ruled, with dotted leaders.
struct ProfileTicket: View {
    let stats: ProfileStats
    var isLoading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("CAFFY · YOUR HISTORY")
                Spacer()
                Text(Date.now.formatted(.dateTime.day().month(.abbreviated).year()).uppercased())
            }
            .font(Theme.caption)
            .tracking(0.8)
            .foregroundStyle(Theme.inkSoft)
            .padding(.bottom, 4)

            ForEach(rows, id: \.label) { row in
                TicketRow(label: row.label, value: isLoading ? "…" : row.value)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 18)
        // A ticket stub sticker, with a dashed perforation inside the outline.
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.md - 6)
                .strokeBorder(Theme.inkSoft.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                .padding(6)
        }
        .sticker(Theme.card, radius: Theme.Radius.md)
        .accessibilityElement(children: .contain)
    }

    private var rows: [(label: String, value: String)] {
        let dash = "—"
        return [
            ("PLAYS SAVED", stats.playsSaved.formatted()),
            ("SINCE", stats.recordingSince?.formatted(.dateTime.day().month(.abbreviated).year()).uppercased() ?? "NOT YET"),
            ("WITH A SOUNDTRACK", stats.soundtrackShare.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? dash),
            ("ERAS", stats.eras.formatted()),
            ("TRIPS", stats.trips.formatted()),
            ("PLACES", stats.places?.formatted() ?? dash),
            ("COUNTRIES", stats.countries?.formatted() ?? dash)
        ]
    }
}

/// One line of the ticket: label, dotted leader, value.
private struct TicketRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 6) {
            Text(label)
                .layoutPriority(1)
            DottedLeader()
                .stroke(Theme.inkSoft.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.1, 5]))
                .frame(height: 6)
            Text(value)
                .font(Theme.label)
                .layoutPriority(1)
        }
        .font(Theme.label)
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label.capitalized): \(value)")
    }
}

private struct DottedLeader: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return path
    }
}

#Preview {
    ProfileTicket(stats: ProfileStats(
        observedPlays: 1_240, recordingSince: .now.addingTimeInterval(-30 * 86_400),
        moments: [.init(date: .now, hasNearSongs: true)], eraKinds: [.home, .trip],
        placeNames: ["Hobart", "Lisbon"], countries: ["Australia", "Portugal"]
    ))
    .padding()
    .background(Theme.paper)
}
