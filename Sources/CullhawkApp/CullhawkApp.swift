import AppKit
import CullhawkCore
import SwiftUI

@main
struct CullhawkApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @State private var session = CullSession()
    @State private var updates = Updates()

    init() {
        Fonts.register()
    }

    var body: some Scene {
        Window("Cullhawk", id: "main") {
            RootView()
                .environment(session)
                .environment(updates)
                .frame(minWidth: 980, minHeight: 680)
                .tint(Theme.accent)
                .onAppear {
                    appDelegate.open = { session.open($0) }
                    #if DEBUG
                    DebugDriver.run(session: session)
                    if ProcessInfo.processInfo.environment["CULLHAWK_SCRIPT"] != nil { return }
                    #endif
                    updates.checkOnLaunch()
                }
        }
        .defaultSize(width: 1360, height: 860)
        .windowToolbarStyle(.unified)
        .commands { CullhawkCommands(session: session, updates: updates) }

        Settings {
            SettingsView()
                .environment(session)
                .environment(updates)
                .tint(Theme.accent)
                .font(.brand(.body))
                .preferredColorScheme(.dark)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Opens a shoot. Folders that arrive before the window is up wait for it.
    var open: ((URL) -> Void)? {
        didSet {
            guard let open else { return }
            pending.forEach(open)
            pending = []
        }
    }
    private var pending: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Run from `swift run` there's no bundle to say this is a regular app.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    /// A folder dropped on the Dock icon or opened with `open -a Cullhawk`.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let folder = urls.first(where: \.hasDirectoryPath) else { return }
        if let open { open(folder) } else { pending.append(folder) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct CullhawkCommands: Commands {
    let session: CullSession
    let updates: Updates

    private var culling: Bool { session.phase == .culling && session.page == nil }
    private var hasSelection: Bool { culling && session.selection != nil }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open Shoot…") { session.chooseFolder() }
                .keyboardShortcut("o")
            Button("Import from Cards…") { session.isImportPresented = true }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Menu("Open Recent") {
                ForEach(session.recentFolders, id: \.self) { folder in
                    Button(folder.lastPathComponent) { session.open(folder) }
                }
            }
            .disabled(session.recentFolders.isEmpty)
            Divider()
            Button("Close Shoot") { session.closeShoot() }
                .keyboardShortcut("w", modifiers: [.command, .shift])
                .disabled(session.phase == .welcome)
        }

        CommandGroup(after: .saveItem) {
            Button("Export Ratings…") { session.isExportPresented = true }
                .keyboardShortcut("e")
                .disabled(!culling)
            Button("Export Sneak Peeks…") { session.isSneakPeekPresented = true }
                .keyboardShortcut("e", modifiers: [.command, .option])
                .disabled(!culling)
            Button("Copy Picks to Folder…") { session.copyPicks() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(!culling)
            Button("Save Subject Masks of Picks…") { session.isMaskExportPresented = true }
                .disabled(!culling)
            Button("Install Cullhawk Styles in Lightroom") { session.installStyles() }
            Divider()
            Button("Analyse Again") { session.reanalyze() }
                .disabled(!culling)
        }

        CommandMenu("Cull") {
            ForEach([Decision.pick, .alternate, .reject], id: \.self) { decision in
                Button("Mark as \(decision.title)") { session.decide(decision) }
                    .keyboardShortcut(decision.key, modifiers: [])
                    .disabled(!hasSelection)
            }
            Button("Use Cullhawk’s Suggestion") { session.resetDecision() }
                .keyboardShortcut("r", modifiers: [])
                .disabled(!hasSelection)
            Divider()
            Button("Next Photo") { session.selectNext() }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .disabled(!culling)
            Button("Previous Photo") { session.selectPrevious() }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .disabled(!culling)
            Button("Next Moment") { session.selectNextMoment() }
                .keyboardShortcut(.downArrow, modifiers: [])
                .disabled(!culling)
            Button("Previous Moment") { session.selectPreviousMoment() }
                .keyboardShortcut(.upArrow, modifiers: [])
                .disabled(!culling)
            Divider()
            Button(session.isLoupePresented ? "Close Loupe" : "Open in Loupe") {
                withAnimation(Theme.bouncy) { session.isLoupePresented.toggle() }
            }
            .keyboardShortcut(.space, modifiers: [])
            .disabled(!hasSelection)
            Button(session.isComparePresented && !session.comparesFaces ? "Close Compare" : "Compare Moment") {
                withAnimation(Theme.bouncy) {
                    let open = !(session.isComparePresented && !session.comparesFaces)
                    session.comparesFaces = false
                    session.isComparePresented = open
                    if open { session.isLoupePresented = false }
                }
            }
            .keyboardShortcut("k", modifiers: [])
            .disabled(!hasSelection)
            Button(session.isComparePresented && session.comparesFaces ? "Close Compare" : "Compare Faces") {
                withAnimation(Theme.bouncy) {
                    let open = !(session.isComparePresented && session.comparesFaces)
                    session.comparesFaces = true
                    session.isComparePresented = open
                    if open { session.isLoupePresented = false }
                }
            }
            .keyboardShortcut("k", modifiers: [.shift])
            .disabled(!hasSelection)
            Button(session.zoomsToFaces ? "Show Whole Frame" : "Zoom to Faces") {
                withAnimation(Theme.bouncy) {
                    session.zoomsToFaces.toggle()
                    if session.zoomsToFaces && !session.isComparePresented { session.isLoupePresented = true }
                }
            }
            .keyboardShortcut("z", modifiers: [])
            .disabled(!hasSelection)
            Button(session.showsFaceBoxes ? "Hide Face Boxes" : "Show Face Boxes") {
                withAnimation(Theme.snappy) { session.showsFaceBoxes.toggle() }
            }
            .keyboardShortcut("f", modifiers: [])
            .disabled(!culling)
            Button(session.showsCropGuide ? "Hide Suggested Crop" : "Show Suggested Crop") {
                withAnimation(Theme.bouncy) {
                    session.showsCropGuide.toggle()
                    if session.showsCropGuide { session.isLoupePresented = true }
                }
            }
            .keyboardShortcut("c", modifiers: [])
            .disabled(!hasSelection || session.selectedPhoto?.assessment.framing == nil)
        }

        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { updates.checkNow() }
                .disabled(updates.isChecking)
        }

        CommandGroup(before: .sidebar) {
            ForEach(Array(BrowserLayout.allCases.enumerated()), id: \.element) { index, layout in
                Button("View as \(layout.title)") {
                    withAnimation(Theme.smooth) { session.layout = layout }
                }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                .disabled(!culling)
            }
            Button(session.isSidebarPresented ? "Hide Sidebar" : "Show Sidebar") {
                withAnimation(Theme.smooth) { session.isSidebarPresented.toggle() }
            }
            .keyboardShortcut("s", modifiers: [.command, .control])
            .disabled(!culling)
                        Button(session.isInspectorPresented ? "Hide Inspector" : "Show Inspector") {
                withAnimation(Theme.smooth) { session.isInspectorPresented.toggle() }
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
            .disabled(!culling)
            Divider()
            Button("Show All Photos") { session.filter = .all }
                .keyboardShortcut("0")
                .disabled(!culling)
            Divider()
        }
    }
}
