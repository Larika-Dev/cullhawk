import AppKit
import CullhawkCore
import Observation
import SwiftUI

/// Checks GitHub for a newer public release on launch (at most once a day)
/// and on request, and offers it. It never downloads or installs anything:
/// it points to the release page.
@MainActor @Observable
final class Updates {
    /// A newer release, once found and not dismissed.
    private(set) var available: Release?
    private(set) var isChecking = false

    private static let lastCheckKey = "lastUpdateCheck"
    private static let skippedKey = "skippedUpdate"

    static var isAutomatic: Bool {
        UserDefaults.standard.object(forKey: "checkForUpdates") as? Bool ?? true
    }

    func checkOnLaunch() {
        guard Self.isAutomatic else { return }
        if let last = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date,
           Date().timeIntervalSince(last) < 24 * 60 * 60 { return }
        Task { await check(userInitiated: false) }
    }

    /// From the menu: always checks, and always says what it found.
    func checkNow() {
        Task { await check(userInitiated: true) }
    }

    private func check(userInitiated: Bool) async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            let release = try await UpdateCheck.newerRelease(than: CullhawkVersion.current)
            UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey)
            let skipped = UserDefaults.standard.string(forKey: Self.skippedKey)
            if let release, userInitiated || release.version.description != skipped {
                withAnimation(Theme.bouncy) { available = release }
            } else if userInitiated {
                inform("You’re up to date", "Cullhawk \(CullhawkVersion.displayName) is the newest version.")
            }
        } catch {
            if userInitiated {
                inform("Couldn’t check for updates", "Cullhawk couldn’t reach GitHub. Check your connection and try again.")
            }
        }
    }

    func openReleasePage() {
        guard let available else { return }
        NSWorkspace.shared.open(available.page)
        withAnimation(Theme.smooth) { self.available = nil }
    }

    /// Stops offering this version; a later one will still be offered.
    func skip() {
        guard let available else { return }
        UserDefaults.standard.set(available.version.description, forKey: Self.skippedKey)
        withAnimation(Theme.smooth) { self.available = nil }
    }

    func later() {
        withAnimation(Theme.smooth) { available = nil }
    }

    private func inform(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }
}

/// A card at the bottom of the window offering the newer version.
struct UpdateBanner: View {
    @Environment(Updates.self) private var updates
    @State private var showsNotes = false

    var body: some View {
        if let release = updates.available {
            HStack(spacing: 14) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.brand(size: 26))
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cullhawk \(release.version.description) is available")
                        .font(.brand(.headline))
                    Text("\(release.name). You have \(CullhawkVersion.current.description).")
                        .font(.brand(.caption))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                if !release.notes.isEmpty {
                    Button("What’s New") { showsNotes = true }
                        .popover(isPresented: $showsNotes, arrowEdge: .top) {
                            ScrollView {
                                Text(release.notes)
                                    .textSelection(.enabled)
                                    .padding(16)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(width: 360, height: 260)
                        }
                }
                Menu("Later") {
                    Button("Remind Me Later") { updates.later() }
                    Button("Skip This Version") { updates.skip() }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                Button("Download") { updates.openReleasePage() }
                    .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
            .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
            .frame(maxWidth: 620)
            .padding(16)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
