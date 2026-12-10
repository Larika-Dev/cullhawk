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
        }
        .animation(Theme.smooth, value: session.phase)
        .overlay(alignment: .bottom) { UpdateBanner() }
        .sheet(isPresented: $session.isImportPresented) { ImportSheet() }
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

/// Cullhawk's mark: a hawk's eye under a hard brow.
struct HawkMark: View {
    var body: some View {
        GeometryReader { proxy in
            let s = min(proxy.size.width, proxy.size.height)
            ZStack {
                RoundedRectangle(cornerRadius: s * 0.23, style: .continuous)
                    .fill(LinearGradient(
                        colors: [Color(red: 0.16, green: 0.15, blue: 0.22), Color(red: 0.06, green: 0.06, blue: 0.09)],
                        startPoint: .top, endPoint: .bottom
                    ))
                EyeShape()
                    .fill(Color(red: 0.98, green: 0.95, blue: 0.88))
                    .frame(width: s * 0.66, height: s * 0.34)
                    .offset(y: s * 0.06)
                Circle()
                    .fill(RadialGradient(
                        colors: [Color(red: 1, green: 0.78, blue: 0.3), Theme.accent, Color(red: 0.7, green: 0.36, blue: 0.06)],
                        center: .center, startRadius: 0, endRadius: s * 0.15
                    ))
                    .frame(width: s * 0.3)
                    .offset(y: s * 0.06)
                Circle()
                    .fill(.black)
                    .frame(width: s * 0.13)
                    .offset(y: s * 0.06)
                Circle()
                    .fill(.white.opacity(0.9))
                    .frame(width: s * 0.045)
                    .offset(x: s * 0.035, y: s * 0.025)
                BrowShape()
                    .fill(Color(red: 0.06, green: 0.06, blue: 0.09))
                    .frame(width: s * 0.82, height: s * 0.3)
                    .offset(y: -s * 0.07)
            }
            .frame(width: s, height: s)
            .compositingGroup()
            .shadow(color: .black.opacity(0.25), radius: s * 0.06, y: s * 0.03)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// An almond eye, pointed at both ends.
struct EyeShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.midY), control: CGPoint(x: r.midX, y: r.minY - r.height * 0.5))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.midY), control: CGPoint(x: r.midX, y: r.maxY + r.height * 0.5))
        return p
    }
}

/// The brow: a wedge that drops towards the beak side and hoods the eye.
struct BrowShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.15))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.55))
        p.addQuadCurve(to: CGPoint(x: r.minX + r.width * 0.12, y: r.maxY), control: CGPoint(x: r.midX, y: r.maxY * 0.98))
        p.closeSubpath()
        return p
    }
}
