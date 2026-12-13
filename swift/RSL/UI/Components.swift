import SwiftUI

enum Mark: Hashable {
    case hand, wordmark
    static let space = "tolo-conversation"
}

struct MarkTargets: PreferenceKey {
    static let defaultValue: [Mark: CGRect] = [:]
    static func reduce(value: inout [Mark: CGRect], nextValue: () -> [Mark: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    func launchTarget(_ mark: Mark) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(key: MarkTargets.self, value: [mark: proxy.frame(in: .named(Mark.space))])
            }
        }
    }
}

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
    let markOpacity: Double

    var body: some View {
        HStack(spacing: 0) {
            slot("Жесты", "Hand", .gesture)
            slot("Голос", "Mic", .voice)
            slot("Клавиатура", "Keyboard", .keys)
        }
        .padding(.horizontal, 10)
        .frame(width: 274, height: 76)
        .background {
            Capsule()
                .fill(LinearGradient(colors: [Color(white: 0.22), Palette.ink], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay { Capsule().strokeBorder(Color.white.opacity(0.27)) }
                .shadow(color: Palette.ink.opacity(0.20), radius: 16, y: 9)
        }
        .accessibilityElement(children: .contain)
    }

    private func slot(_ label: String, _ symbol: String, _ mode: Mode) -> some View {
        Button { choose(mode) } label: {
            ZStack {
                Circle().fill(active == mode ? Palette.accent : .clear)
                    .overlay { Circle().strokeBorder(.white.opacity(active == mode ? 0.18 : 0)) }
                    .frame(width: 64, height: 64)
                if mode == .gesture {
                    ToloIcon(name: symbol, size: 31)
                        .opacity(markOpacity)
                        .launchTarget(.hand)
                } else {
                    ToloIcon(name: symbol, size: 27)
                }
            }
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity, minHeight: 68)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(active == mode ? .isSelected : [])
    }
}

struct DialogGrip: View {
    let open: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Capsule().fill(Palette.grip)
                .frame(width: 46, height: 5)
                .frame(width: 142, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(open ? "Вернуться к камере" : "Открыть диалог")
        .accessibilityIdentifier(open ? "close-dialog" : "open-dialog")
    }
}

struct ToloDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        TimelineView(.animation(paused: reduce)) { context in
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

struct VoiceWave: View {
    let level: Double
    let paused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var heights = Array(repeating: 0.0, count: 15)

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 4) {
                ForEach(0..<29) { index in
                    let distance = abs(14 - index)
                    let envelope = 1 - Double(distance) / 18
                    let amplitude = paused || reduce ? 0 : heights[distance]
                    Capsule().fill(.white)
                        .frame(maxWidth: 7)
                        .frame(height: 6 + amplitude * envelope * min(152, geo.size.height - 6))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: level) { _, value in
            guard !paused && !reduce else { return }
            withAnimation(.easeOut(duration: 0.08)) {
                heights.insert(value, at: 0)
                heights.removeLast()
            }
        }
        .onChange(of: paused) { _, value in
            if value { heights = Array(repeating: 0, count: 15) }
        }
        .accessibilityHidden(true)
    }
}
