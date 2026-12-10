#if DEBUG
import AppKit
import CullhawkCore
import SwiftUI

/// Developer aid, compiled out of release builds: steps the app through a
/// script and snapshots its windows, so the UI can be reviewed without
/// screen-recording permission.
///
///     CULLHAWK_SCRIPT="open:/path/to/shoot;wait:4;snap:browser;loupe;wait:1;snap:loupe" \
///     CULLHAWK_SNAPSHOTS=/tmp/snaps .build/debug/CullhawkApp
@MainActor
enum DebugDriver {
    static func run(session: CullSession) {
        let env = ProcessInfo.processInfo.environment
        guard let script = env["CULLHAWK_SCRIPT"] else { return }
        let output = URL(fileURLWithPath: env["CULLHAWK_SNAPSHOTS"] ?? NSTemporaryDirectory(), isDirectory: true)
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        Task {
            try? await Task.sleep(for: .seconds(1))
            for step in script.split(separator: ";").map(String.init) {
                let parts = step.split(separator: ":", maxSplits: 1).map(String.init)
                let argument = parts.count > 1 ? parts[1] : ""
                switch parts[0] {
                case "open": session.open(URL(fileURLWithPath: argument, isDirectory: true))
                case "wait": try? await Task.sleep(for: .seconds(Double(argument) ?? 1))
                case "snap": snapshot(name: argument, to: output)
                case "next": session.selectNext()
                case "moment": session.selectNextMoment()
                case "pick": session.decide(.pick, advance: false)
                case "reject": session.decide(.reject, advance: false)
                case "loupe": session.isLoupePresented.toggle()
                case "faces": session.zoomsToFaces.toggle()
                case "boxes": session.showsFaceBoxes.toggle()
                case "crop": session.showsCropGuide.toggle()
                case "sneak": session.isSneakPeekPresented.toggle()
                case "compare": session.comparesFaces = false; session.isComparePresented.toggle()
                case "compareFaces": session.comparesFaces = true; session.isComparePresented.toggle()
                case "import": session.isImportPresented.toggle()
                case "masks": session.isMaskExportPresented.toggle()
                case "person": session.filter = .person(Int(argument) ?? 0)
                case "grid": session.layout = .grid
                case "moments": session.layout = .moments
                case "filter": session.filter = argument == "all" ? .all : .decision(Decision(rawValue: argument) ?? .pick)
                case "export": session.isExportPresented.toggle()
                case "inspector": session.isInspectorPresented.toggle()
                case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
                case "light": NSApp.appearance = NSAppearance(named: .aqua)
                case "norecents": session.recentFolders.forEach(session.forgetRecent)
                case "quit": NSApp.terminate(nil)
                default: FileHandle.standardError.write(Data("DebugDriver: unknown step \(step)\n".utf8))
                }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
    }

    private static func snapshot(name: String, to directory: URL) {
        for (index, window) in NSApp.windows.enumerated() where window.isVisible {
            guard let view = window.contentView?.superview ?? window.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            let url = directory.appendingPathComponent("\(name)-\(index).png")
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
            FileHandle.standardError.write(Data("DebugDriver: wrote \(url.path)\n".utf8))
        }
    }
}
#endif
