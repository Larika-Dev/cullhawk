import SwiftUI

struct RootView: View {
    @Environment(CullSession.self) private var session
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        @Bindable var session = session
        ZStack {
            switch session.phase {
            case .welcome:
                WelcomeView()
                    .transition(.asymmetric(insertion: .opacity, removal: .opacity.combined(with: .scale(scale: 1.04))))
            case .analyzing:
                AnalyzingView()
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            case .culling:
                CullView()
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
            }
            if let page = session.page {
                PageView(page: page)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .zIndex(10)
            }
        }
        .animation(Theme.smooth, value: session.page)
        .animation(Theme.smooth, value: session.phase)
        .font(.brand(.body))
        .preferredColorScheme(.dark)
        .overlay(alignment: .bottom) { UpdateBanner() }
        .onAppear { session.undoManager = undoManager }
        .onChange(of: undoManager) { session.undoManager = undoManager }
        .alert("Can’t open that", isPresented: Binding(
            get: { session.errorMessage != nil },
            set: { if !$0 { session.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(session.errorMessage ?? "")
        }
    }
}

/// Cullhawk's mark: a hawk's head in profile, white on black, with an
/// orange beak. Drawn from the same 1024-point artwork as the app icon.
struct HawkMark: View {
    var body: some View {
        GeometryReader { proxy in
            let s = min(proxy.size.width, proxy.size.height)
            ZStack {
                HawkLogo.Head().fill(.white)
                HawkLogo.Beak().fill(Theme.accent)
                HawkLogo.Notch().fill(.black)
            }
            .frame(width: s, height: s)
            .background(.black)
            .clipShape(RoundedRectangle(cornerRadius: s * 228 / 1024, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: s * 228 / 1024, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: s * 0.06, y: s * 0.03)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// The logo's three shapes, in a 1024 × 1024 artboard scaled to the frame.
enum HawkLogo {
    private static func scaled(_ rect: CGRect, _ build: (inout Path) -> Void) -> Path {
        var path = Path()
        build(&path)
        let k = min(rect.width, rect.height) / 1024
        return path.applying(CGAffineTransform(scaleX: k, y: k).translatedBy(x: rect.minX / k, y: rect.minY / k))
    }

    struct Head: Shape {
        func path(in rect: CGRect) -> Path {
            scaled(rect) { p in
                p.move(to: CGPoint(x: 955, y: 446))
                p.addCurve(to: CGPoint(x: 330, y: 382), control1: CGPoint(x: 760, y: 378), control2: CGPoint(x: 520, y: 356))
                p.addCurve(to: CGPoint(x: 98, y: 582), control1: CGPoint(x: 198, y: 400), control2: CGPoint(x: 108, y: 470))
                p.addCurve(to: CGPoint(x: 152, y: 800), control1: CGPoint(x: 92, y: 662), control2: CGPoint(x: 112, y: 732))
                p.addCurve(to: CGPoint(x: 262, y: 612), control1: CGPoint(x: 160, y: 720), control2: CGPoint(x: 196, y: 652))
                p.addCurve(to: CGPoint(x: 318, y: 570), control1: CGPoint(x: 292, y: 594), control2: CGPoint(x: 308, y: 580))
                p.addLine(to: CGPoint(x: 862, y: 490))
                p.closeSubpath()
            }
        }
    }

    struct Beak: Shape {
        func path(in rect: CGRect) -> Path {
            scaled(rect) { p in
                p.move(to: CGPoint(x: 332, y: 580))
                p.addLine(to: CGPoint(x: 844, y: 508))
                p.addCurve(to: CGPoint(x: 332, y: 580), control1: CGPoint(x: 730, y: 700), control2: CGPoint(x: 480, y: 770))
                p.closeSubpath()
            }
        }
    }

    struct Notch: Shape {
        func path(in rect: CGRect) -> Path {
            scaled(rect) { p in
                p.move(to: CGPoint(x: 488, y: 556))
                p.addLine(to: CGPoint(x: 548, y: 548))
                p.addLine(to: CGPoint(x: 516, y: 690))
                p.closeSubpath()
            }
        }
    }
}
