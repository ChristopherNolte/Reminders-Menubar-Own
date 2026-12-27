import SwiftUI

/// The part of Settings that shows the version and updates the app.
struct UpdateSettings: View {
    let updater: Updater

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text("Version \(updater.version)").fontWeight(.medium).foregroundStyle(theme.palette.ink.color)
                if updater.state == .upToDate {
                    Text("up to date")
                }
                Spacer(minLength: 8)
                if updater.isBusy {
                    ProgressView().controlSize(.small)
                }
                button
            }
            .font(.system(size: 12.5))
            .frame(minHeight: 28)

            if case .failed(let message) = updater.state {
                Text(message).fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(theme.palette.inkMuted.color)
        .onAppear {
            // Settings may be reopened while an update is waiting to be installed.
            if case .available = updater.state { return }
            // Not `.task`, which would cancel the check when Settings closes and show that as an error.
            Task { await updater.check() }
        }
    }

    @ViewBuilder
    private var button: some View {
        switch updater.state {
        case .available(let release):
            Button("Update to \(release.version)") { Task { await updater.installUpdate() } }
        case .installing:
            Button("Updating…") {}.disabled(true)
        case .idle, .checking, .upToDate, .failed:
            Button("Check for Updates") { Task { await updater.check() } }.disabled(updater.isBusy)
        }
    }
}
