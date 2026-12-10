import SwiftUI

/// Closes the page a flow is shown on: export, sneak peeks, masks or import.
struct ClosePageAction: Sendable {
    let action: @MainActor @Sendable () -> Void
    @MainActor func callAsFunction() { action() }
}

private struct ClosePageKey: EnvironmentKey {
    static let defaultValue = ClosePageAction {}
}

extension EnvironmentValues {
    var closePage: ClosePageAction {
        get { self[ClosePageKey.self] }
        set { self[ClosePageKey.self] = newValue }
    }
}

/// The flows that take over the whole window, instead of floating in a
/// sheet over it.
enum Page: Equatable {
    case importCards, export, sneakPeeks, masks
}

extension CullSession {
    /// The page on screen, if any.
    var page: Page? {
        if isImportPresented { return .importCards }
        if isExportPresented { return .export }
        if isSneakPeekPresented { return .sneakPeeks }
        if isMaskExportPresented { return .masks }
        return nil
    }

    func closePage() {
        isImportPresented = false
        isExportPresented = false
        isSneakPeekPresented = false
        isMaskExportPresented = false
    }
}

/// A flow laid out across the whole window, centred on the logo's black.
struct PageView: View {
    @Environment(CullSession.self) private var session
    let page: Page

    var body: some View {
        ZStack {
            Theme.ink.ignoresSafeArea()
            Group {
                switch page {
                case .importCards: ImportSheet()
                case .export: ExportSheet()
                case .sneakPeeks: SneakPeekSheet()
                case .masks: MaskSheet()
                }
            }
            .padding(.vertical, 24)
            .padding(.horizontal, 32)
        }
        .environment(\.closePage, ClosePageAction {
            withAnimation(Theme.smooth) { session.closePage() }
        })
    }
}
