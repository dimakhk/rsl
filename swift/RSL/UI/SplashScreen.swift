import SwiftUI

struct SplashScreen: View {
    let skip: Bool
    var frozenAt: Double?
    let size: CGSize
    let top: CGFloat
    let bottom: CGFloat
    let targets: [Mark: CGRect]
    let onDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var started = Date()
    @State private var completed = false

    private var centre: CGPoint { CGPoint(x: size.width / 2, y: (size.height + bottom - top) / 2) }
    private var designScale: CGFloat { min(size.width / 393, 1.24) }

    var body: some View {
        Group {
            if !skip {
                TimelineView(.animation(paused: frozenAt != nil)) { context in
                    let time = frozenAt ?? context.date.timeIntervalSince(started) * 1000
                    frame(time)
                }
                .contentShape(Rectangle())
                .onTapGesture(perform: finish)
                .accessibilityHidden(true)
            }
        }
        .task(id: reduce) {
            started = Date()
            guard frozenAt == nil else { return }
            if !skip {
                do { try await Task.sleep(for: .milliseconds(reduce ? 276 : 1840)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            finish()
        }
    }

    private func finish() {
        guard !completed else { return }
        completed = true
        onDone()
    }

    private func frame(_ time: Double) -> some View {
        let scale = designScale
        let handAt = CGPoint(x: centre.x, y: centre.y - 51 * scale)
        let textAt = CGPoint(x: centre.x, y: centre.y + 73 * scale)
        let handWidth = 144 * scale
        let wordWidth = 188 * scale
        let handTarget = targets[.hand] ?? CGRect(x: size.width / 2 - 107, y: size.height - 70, width: 31, height: 31)
        let brandTarget = targets[.wordmark] ?? CGRect(x: 22, y: 22, width: 88, height: 24)
        let flight = Motion.settle(Motion.progress(time, from: 1340, to: 1840))
        let fade = reduce ? Motion.settle(Motion.progress(time, from: 115, to: 276)) :
            Motion.settle(Motion.progress(time, from: 1450, to: 1790))
        return ZStack {
            RadialGradient(colors: [Color(red: 0.81, green: 0.10, blue: 0.20), Palette.accent,
                                    Color(red: 0.64, green: 0.06, blue: 0.14)],
                           center: .center, startRadius: 15, endRadius: max(size.width, size.height) * 0.72)
                .ignoresSafeArea()
                .opacity(reduce ? 1 : 1 - fade)

            if reduce {
                art("Hand", width: handWidth, ratio: 350 / 355).position(handAt)
                art("Wordmark", width: wordWidth, ratio: 146 / 553).position(textAt)
            } else {
                corners(time, width: handWidth, home: handAt, flight: flight)
                ForEach([140.0, 70.0], id: \.self) { delay in
                    let trail = (delay == 70 ? 0.36 : 0.16) * (1 - Motion.progress(time, from: 680, to: 830))
                    if time < 830 {
                        hand(time - delay, width: handWidth, home: handAt, target: handTarget, flight: 0)
                            .opacity(trail)
                    }
                }
                hand(time, width: handWidth, home: handAt, target: handTarget, flight: flight)

                if time < 1340 {
                    ForEach(0..<4) { letter in
                        let start = 580 + Double(letter) * 72
                        let arrival = Motion.easeOut(Motion.progress(time, from: start, to: start + 319))
                        art("Letter\(letter + 1)", width: wordWidth, ratio: 146 / 553)
                            .opacity(arrival)
                            .position(x: textAt.x, y: textAt.y + 23 * scale * (1 - arrival))
                    }
                } else {
                    art("Wordmark", width: mix(wordWidth, brandTarget.width, flight), ratio: 146 / 553)
                        .position(route(from: textAt, to: CGPoint(x: brandTarget.midX, y: brandTarget.midY),
                                        progress: flight, arc: -25))
                }
            }
        }
        .opacity(reduce ? 1 - fade : 1)
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }

    private func corners(_ time: Double, width: CGFloat, home: CGPoint, flight: Double) -> some View {
        let entrance = Motion.easeOut(Motion.progress(time, from: 0, to: 410))
        let lock = sin(.pi * Motion.progress(time, from: 570, to: 820))
        let scale = 1 + 0.55 * (1 - entrance) - 0.08 * lock
        let spread = Motion.easeOut(flight)
        return ZStack {
            art("CornerLeading", width: width, ratio: 350 / 355)
                .offset(x: -72 * spread, y: -56 * spread)
            art("CornerTrailing", width: width, ratio: 350 / 355)
                .offset(x: 72 * spread, y: 56 * spread)
        }
        .scaleEffect(scale)
        .opacity(entrance * (1 - min(1, flight * 1.8)))
        .position(home)
    }

    private func hand(_ time: Double, width: CGFloat, home: CGPoint, target: CGRect, flight: Double) -> some View {
        let arrival = Motion.easeOut(Motion.progress(time, from: 90, to: 730))
        let entry = route(from: CGPoint(x: home.x - 96 * designScale, y: home.y + 95 * designScale),
                          to: home, progress: arrival, arc: 17)
        let destination = CGPoint(x: target.midX, y: target.midY)
        return art("Palm", width: mix(width * (0.68 + 0.32 * arrival), target.width, flight), ratio: 350 / 355)
            .rotationEffect(.degrees(-34 * (1 - arrival)))
            .opacity(Motion.progress(time, from: 90, to: 235))
            .position(route(from: entry, to: destination, progress: flight, arc: 42))
    }

    private func art(_ name: String, width: CGFloat, ratio: CGFloat) -> some View {
        Image("Tolo" + name).renderingMode(.template).resizable()
            .scaledToFit()
            .frame(width: width, height: width * ratio)
            .foregroundStyle(.white)
    }

    private func route(from: CGPoint, to: CGPoint, progress: Double, arc: CGFloat) -> CGPoint {
        CGPoint(x: mix(from.x, to.x, progress), y: mix(from.y, to.y, progress) + arc * sin(.pi * progress))
    }

    private func mix(_ a: CGFloat, _ b: CGFloat, _ p: Double) -> CGFloat { a + (b - a) * p }
}
