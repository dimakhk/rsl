import SwiftUI

struct SplashScreen: View {
    let frozenAt: Double?
    let onDone: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var entered = false

    var body: some View {
        ZStack {
            Palette.accent.ignoresSafeArea()
            VStack(spacing: 24) {
                ToloIcon(name: "Hand", size: 112)
                    .rotationEffect(.degrees(entered || reduce ? 0 : -14))
                    .scaleEffect(entered || reduce ? 1 : 0.84)
                ToloWordmark(width: 166)
                Text("От жеста к слову").font(Typeface.font(19))
            }
            .foregroundStyle(.white)
            .opacity(entered || reduce ? 1 : 0)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onDone)
        .accessibilityHidden(true)
        .task {
            withAnimation(reduce ? nil : Motion.soft) { entered = true }
            guard frozenAt == nil else { return }
            do { try await Task.sleep(for: .milliseconds(reduce ? 180 : 850)) } catch { return }
            onDone()
        }
    }
}
