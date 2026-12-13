import SwiftUI

struct ToloIcon: View {
    let name: String
    var size: CGFloat = 24

    var body: some View {
        Image("Tolo" + name).renderingMode(.template).resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct ToloWordmark: View {
    var width: CGFloat = 88
    var body: some View {
        Image("ToloWordmark").renderingMode(.template).resizable().scaledToFit()
            .frame(width: width, height: width * 146 / 553)
            .accessibilityHidden(true)
    }
}

struct CircleAction: View {
    let icon: String
    let label: String
    var onCamera = false
    var diameter: CGFloat = 52
    var angle: Double = 0
    var filled = false
    let action: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        Button(action: action) {
            ToloIcon(name: icon, size: diameter * 0.46)
                .rotationEffect(.degrees(reduce ? 0 : angle))
                .animation(Motion.soft, value: angle)
                .foregroundStyle(onCamera || filled ? .white : Palette.ink)
                .frame(width: diameter, height: diameter)
                .background {
                    if onCamera {
                        Circle().fill(solid ? Palette.ink : Color.black.opacity(0.74))
                            .overlay { Circle().strokeBorder(.white.opacity(0.28)) }
                    } else {
                        Circle().fill(filled ? Palette.ink : Palette.incoming)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}


struct ModeDock: View {
    let active: Mode
    let choose: (Mode) -> Void

    var body: some View {
        HStack(spacing: 2) {
            slot("Жесты", "Hand", .gesture)
            slot("Голос", "Mic", .voice)
            slot("Текст", "Keyboard", .keys)
        }
        .padding(6)
        .frame(maxWidth: 360)
        .background(Palette.ink, in: Capsule())
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
    }

    private func slot(_ label: String, _ symbol: String, _ mode: Mode) -> some View {
        Button { choose(mode) } label: {
            VStack(spacing: 3) {
                ToloIcon(name: symbol, size: 25)
                Text(label).font(Typeface.font(13, weight: .semibold))
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(active == mode ? Palette.accent : .clear, in: Capsule())
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(mode == .keys ? "Клавиатура" : label)
        .accessibilityAddTraits(active == mode ? .isSelected : [])
    }
}

struct DialogGrip: View {
    let open: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var lift: CGFloat = 0

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                ToloIcon(name: open ? "Hand" : "MessageCircle", size: 19)
                Text(open ? "Камера" : "Весь диалог")
                    .font(Typeface.font(16, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.8)
                ToloIcon(name: "ChevronDown", size: 17)
                    .rotationEffect(.degrees(open ? 0 : 180))
                    .offset(y: lift)
            }
            .foregroundStyle(Palette.accent)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(open ? "Вернуться к камере" : "Открыть диалог")
        .accessibilityIdentifier(open ? "close-dialog" : "open-dialog")
        .task(id: reduce) {
            lift = 0
            guard !open, !reduce else { return }
            do {
                try await Task.sleep(for: .milliseconds(300))
                for distance in [CGFloat(4), CGFloat(2)] {
                    withAnimation(.easeOut(duration: 0.16)) { lift = -distance }
                    try await Task.sleep(for: .milliseconds(160))
                    withAnimation(.easeInOut(duration: 0.21)) { lift = 0 }
                    try await Task.sleep(for: .milliseconds(230))
                }
            } catch { return }
        }
    }
}

struct ToloDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduce)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<3) { index in
                    Circle().frame(width: 4, height: 4)
                        .opacity(reduce ? 0.7 : 0.65 + 0.35 * sin(time * 6 - Double(index)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}


// Only the meter repaints during a microphone callback.
final class VoiceMeter: ObservableObject {
    @Published var level = 0.0
}

struct VoiceWave: View {
    @ObservedObject var meter: VoiceMeter
    let paused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: paused || reduce)) { tick in
            let phase = reduce ? 0 : tick.date.timeIntervalSinceReferenceDate * 3.2
            let strength = paused ? 0 : min(1, max(0, meter.level))
            Canvas { context, size in
                let step = min(12, size.width / 29)
                for i in -14...14 {
                    let x = size.width / 2 + CGFloat(i) * step
                    let taper = 1 - abs(Double(i)) / 16
                    let wave = 0.62 + 0.38 * sin(Double(i) * 0.57 - phase)
                    let gain = paused ? 0 : (0.13 + strength * 0.87) * taper * wave
                    let h = 6 + CGFloat(gain) * max(0, size.height - 6)
                    let rect = CGRect(x: x - 3, y: (size.height - h) / 2, width: 6, height: h)
                    context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(.white))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
