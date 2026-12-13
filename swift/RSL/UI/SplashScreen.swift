import SwiftUI

// The frame blinks twice while the letters rise through one shared baseline.
// The palm, both corners and all four glyphs use their original SVG viewBoxes.
struct SplashScreen: View {
    let skip: Bool
    var frozenAt: Double? = nil
    let onDone: () -> Void

    @Environment(\.metrics) private var m
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var start = Date()
    @State private var gone = false
    @State private var completed = false

    var body: some View {
        if !gone {
            ZStack {
                if !skip {
                    background
                    TimelineView(.animation(paused: frozenAt != nil || reduce || completed)) { clock in
                        let ms = frozenAt ?? clock.date.timeIntervalSince(start) * 1000
                        logo(reduce || completed ? 1100 : ms)
                    }
                }
            }
            .frame(width: m.width, height: m.height)
            .clipped()
            .compositingGroup()
            .opacity(completed ? 0 : 1)
            .animation(.easeInOut(duration: reduce ? 0.15 : 0.30), value: completed)
            .allowsHitTesting(!skip && !completed)
            .contentShape(Rectangle())
            .onTapGesture { finish() }
            .accessibilityHidden(true)
            .task {
                guard frozenAt == nil else { return }
                if skip { finish(); return }
                start = Date()
                do { try await Task.sleep(for: .milliseconds(reduce ? 180 : 1330)) }
                catch { return }
                finish()
            }
            .task(id: completed) {
                guard completed else { return }
                do { try await Task.sleep(for: .milliseconds(320)) }
                catch { return }
                gone = true
            }
        }
    }

    private func finish() {
        guard !completed else { return }
        completed = true
        onDone()
    }

    // CSS ellipse at 42% 42%, farthest-corner. Start on a square and stretch
    // only the background, so the logo never distorts when the iPad rotates.
    private var background: some View {
        let side = max(1, m.width)
        return RadialGradient(stops: [
            .init(color: Color(.sRGB, red: 210 / 255, green: 34 / 255, blue: 58 / 255), location: 0),
            .init(color: Palette.carmine, location: 0.56),
            .init(color: Color(.sRGB, red: 159 / 255, green: 14 / 255, blue: 36 / 255), location: 1)
        ], center: UnitPoint(x: 0.42, y: 0.42), startRadius: 0, endRadius: side * 0.58 * CGFloat(2).squareRoot())
        .frame(width: side, height: side)
        .scaleEffect(x: 1, y: m.height / side)
        .frame(width: m.width, height: m.height)
    }

    private func logo(_ ms: Double) -> some View {
        let unit = min(m.width * 0.62, 300 * m.u) / 553
        let blink = ToloMotion.blink(ms)
        let shift = 10 * unit * blink
        return ZStack {
            ZStack {
                if reduce || ms >= 562 {
                    image("ToloHand")
                } else {
                    image("ToloPalm")
                    image("ToloCornerLeading").opacity(1 - 0.91 * blink).offset(x: -shift, y: -shift)
                    image("ToloCornerTrailing").opacity(1 - 0.91 * blink).offset(x: shift, y: shift)
                }
            }
            .frame(width: 286 * unit, height: 282 * unit)
            .offset(y: -101 * unit)

            ZStack {
                if reduce || ms >= 1005 {
                    image("ToloWordmark")
                } else {
                    ForEach(0..<4) { i in
                        image("ToloLetter\(i + 1)")
                            .offset(y: 148 * unit * ToloMotion.remaining(ms, letter: i))
                    }
                }
            }
            .frame(width: 553 * unit, height: 146 * unit)
            .clipped()
            .offset(y: 169 * unit)
        }
        .foregroundStyle(Palette.paper)
    }

    private func image(_ name: String) -> some View {
        Image(name).renderingMode(.template).resizable().scaledToFit()
    }
}

enum ToloMotion {
    static func blink(_ ms: Double) -> CGFloat {
        func ease(_ from: Double, _ to: Double) -> CGFloat {
            let t = clamp01(CGFloat((ms - from) / (to - from)))
            return t * t * (3 - 2 * t)
        }
        func pulse(_ start: Double) -> CGFloat {
            ease(start, start + 86) - ease(start + 112, start + 225)
        }
        return pulse(60) + pulse(337)
    }

    static func remaining(_ ms: Double, letter: Int) -> CGFloat {
        let t = clamp01(CGFloat((ms - 275 - Double(letter) * 108) / 406))
        let square = (1 - t) * (1 - t)
        return square * square * (1 + 4 * t)
    }
}
