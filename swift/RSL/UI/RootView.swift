import Combine
import SwiftUI
import UIKit

struct RootView: View {
    @StateObject private var model = ChatModel()
    @State private var overlay: ConversationOverlay?
    @State private var helpParent: ConversationOverlay = .menu
    @State private var targets: [Mark: CGRect] = [:]
    @State private var nudgeStart: Date?
    @GestureState private var openDrag: CGFloat = 0
    @GestureState private var closeDrag: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var scene

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let landscape = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .first { $0.windows.contains(where: \.isKeyWindow) }?.interfaceOrientation.isLandscape
                ?? (size.width > size.height)
            let split = UIDevice.current.userInterfaceIdiom == .pad && landscape && size.width >= 700
            let markOpacity = model.splashDone || Launch.noSplash ? 1.0 : 0.0
            ZStack(alignment: .bottom) {
                main(size, top: geo.safeAreaInsets.top, bottom: geo.safeAreaInsets.bottom,
                     split: split, markOpacity: markOpacity)
                    .blur(radius: menuVisible ? 10 : 0)
                    .allowsHitTesting(overlay == nil && model.splashDone)
                    .accessibilityHidden(overlay != nil || !model.splashDone)

                if let overlay {
                    if case .message(let text) = overlay {
                        LargeMessageScreen(model: model, text: text) { show(nil) }
                            .transition(.opacity)
                    } else {
                        Color.black.opacity(0.33)
                            .ignoresSafeArea()
                            .onTapGesture { show(nil) }
                            .accessibilityHidden(true)
                            .transition(.opacity)
                        ConversationSheet(model: model, overlay: overlay, height: size.height, navigate: navigate,
                                          newChat: createChat, selectChat: selectChat)
                            .transition(reduce ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }

                if !model.splashDone {
                    SplashScreen(skip: Launch.noSplash, frozenAt: Launch.splashAt, size: size,
                                 top: geo.safeAreaInsets.top, bottom: geo.safeAreaInsets.bottom,
                                 targets: targets, onDone: model.splashFinished)
                        .zIndex(2)
                }

                if model.debugShown && model.splashDone && overlay == nil {
                    DebugBox(model: model).frame(width: 270)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(.top, 70)
                        .padding(.leading, 8)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: size.width, height: size.height)
            .coordinateSpace(name: Mark.space)
            .onPreferenceChange(MarkTargets.self) { value in
                if !model.splashDone { targets = value }
            }
            .background(Palette.paper.ignoresSafeArea())
            .preferredColorScheme(!model.splashDone || model.mode == .voice ||
                                  (model.mode == .gesture && overlay == nil && !split) ? .dark : .light)
        }
        .onAppear {
            model.reduceMotion = reduce
            model.prepare()
            if Launch.initialHistory { show(.history) }
        }
        .onChange(of: reduce) { _, value in
            model.reduceMotion = value
            if value { stopNudge() }
        }
        .onChange(of: scene) { _, value in
            if value == .background {
                stopNudge()
                model.enterBackground()
            } else if value == .active {
                model.enterForeground()
            }
        }
        .onChange(of: model.gestureEntry) { _, _ in
            if !reduce && overlay == nil && scene != .background { nudgeStart = Date() }
        }
        .task(id: nudgeStart) {
            guard let start = nudgeStart else { return }
            do { try await Task.sleep(for: .milliseconds(1080)) } catch { return }
            if nudgeStart == start { stopNudge() }
        }
        .alert("Сообщение", isPresented: Binding(
            get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
                Button("Понятно", role: .cancel) { model.problem = nil }
            } message: { Text(model.problem ?? "") }
    }

    private var menuVisible: Bool {
        guard let overlay else { return false }
        if case .message = overlay { return false }
        return true
    }

    @ViewBuilder
    private func main(_ size: CGSize, top: CGFloat, bottom: CGFloat, split: Bool, markOpacity: Double) -> some View {
        let dockBottom = max(8, 32 - bottom)
        switch model.mode {
        case .gesture:
            if split {
                let left = (size.width - 44) * 0.54
                HStack(spacing: 20) {
                    camera(width: left, height: max(1, size.height - 16), top: 0, split: true, marks: markOpacity)
                    VStack(spacing: 0) {
                        previewMessages
                        dock(markOpacity)
                    }
                    .padding(.bottom, dockBottom)
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
            } else {
                let cameraHeight = max(120, min(size.height * 0.66, size.height - 210))
                VStack(spacing: 0) {
                    camera(width: size.width, height: cameraHeight + top, top: top, split: false, marks: markOpacity)
                        .padding(.top, -top)
                    previewMessages
                    dock(markOpacity)
                        .padding(.top, 6)
                        .padding(.bottom, dockBottom)
                }
            }
        case .idle, .keys:
            dialog(dockBottom: dockBottom, marks: markOpacity)
        case .voice:
            VoiceScreen(model: model, bottomPadding: dockBottom)
        }
    }

    private func camera(width: CGFloat, height: CGFloat, top: CGFloat, split: Bool, marks: Double) -> some View {
        GestureCamera(model: model, size: CGSize(width: width, height: height), safeTop: top, split: split,
                      markOpacity: marks, menu: { show(.menu) }, flip: {
                          stopNudge()
                          model.flipCamera()
                      })
            .simultaneousGesture(openGesture)
    }

    private var previewMessages: some View {
        TimelineView(.animation(paused: nudgeStart == nil || reduce)) { context in
            let rise = nudgeStart.map { Motion.panelRise(at: context.date.timeIntervalSince($0) * 1000) } ?? 0
            VStack(spacing: 5) {
                DialogGrip(open: false) { choose(.idle) }
                if model.messages.isEmpty {
                    Text("Держите лицо и руки в кадре")
                        .font(Typeface.font(18))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 22)
                        .frame(maxHeight: .infinity)
                } else {
                    ForEach(Array(model.messages.suffix(2))) { message in
                        BubbleRow(message: message, size: model.messageSize, compact: true, open: openMessage)
                            .padding(.horizontal, 21)
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Palette.paper)
            .contentShape(Rectangle())
            .offset(y: reduce ? 0 : rise + openDrag)
        }
        .animation(Motion.pick(Motion.soft, reduce: reduce), value: openDrag)
        .simultaneousGesture(openGesture)
    }

    private func dialog(dockBottom: CGFloat, marks: Double) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                if model.mode == .idle {
                    DialogGrip(open: true) { choose(.gesture) }
                }
                HStack(alignment: .center) {
                    Text("Диалог")
                        .font(Typeface.font(40, relativeTo: .largeTitle, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("dialog-title")
                    Spacer(minLength: 10)
                    CircleAction(icon: "Ellipsis", label: "Меню") { show(.menu) }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, model.mode == .keys ? 8 : 0)
            }
            .offset(y: reduce ? 0 : closeDrag)
            .animation(Motion.pick(Motion.soft, reduce: reduce), value: closeDrag)
            .simultaneousGesture(closeGesture, including: model.mode == .idle ? .all : .none)

            ConversationFeed(model: model, open: openMessage).id(model.chatID)
                .padding(.top, 8)
                .padding(.bottom, 10)

            if model.mode == .keys {
                TextComposer(model: model, wantsKeyboard: overlay == nil) { choose(.idle) }
                    .padding(.bottom, 7)
            } else {
                dock(marks)
                    .padding(.bottom, dockBottom)
            }
        }
        .foregroundStyle(Palette.ink)
    }

    private func dock(_ markOpacity: Double) -> some View {
        ModeDock(active: model.mode, choose: { mode in
            choose(model.mode == mode ? .idle : mode)
        }, markOpacity: markOpacity)
    }

    private var openGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($openDrag) { value, state, _ in
                state = -min(32, Motion.verticalDistance(value.translation, opening: true) * 0.26)
            }
            .onChanged { _ in stopNudge() }
            .onEnded { if Motion.verticalDistance($0.translation, opening: true) >= 48 { choose(.idle) } }
    }

    private var closeGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($closeDrag) { value, state, _ in
                state = min(32, Motion.verticalDistance(value.translation, opening: false) * 0.26)
            }
            .onEnded { if Motion.verticalDistance($0.translation, opening: false) >= 48 { choose(.gesture) } }
    }

    private func stopNudge() {
        guard nudgeStart != nil else { return }
        if reduce || scene == .background {
            nudgeStart = nil
        } else {
            withAnimation(.easeOut(duration: 0.12)) { nudgeStart = nil }
        }
    }

    private func choose(_ mode: Mode) {
        stopNudge()
        withAnimation(Motion.pick(Motion.soft, reduce: reduce)) { model.setMode(mode) }
    }

    private func openMessage(_ text: String) {
        guard !text.isEmpty else { return }
        show(.message(text))
    }

    private func navigate(_ next: ConversationOverlay?) {
        if next == .help { helpParent = overlay ?? .menu }
        if overlay == .help && next == .menu { show(helpParent) } else { show(next) }
    }

    private func show(_ next: ConversationOverlay?) {
        guard overlay != next else { return }
        stopNudge()
        if case .message = overlay { model.speaker.stop() }
        if next == .history { model.keep() }
        model.setOverlayOpen(next != nil)
        withAnimation(Motion.pick(Motion.soft, reduce: reduce)) { overlay = next }
    }

    private func createChat() {
        withAnimation(Motion.pick(Motion.soft, reduce: reduce)) { model.newChat() }
        show(nil)
    }

    private func selectChat(_ id: UUID) {
        withAnimation(Motion.pick(Motion.soft, reduce: reduce)) { model.openChat(id) }
        show(nil)
    }
}

private struct DebugBox: View {
    @ObservedObject var model: ChatModel
    @State private var info = Capture.Debug()
    private let clock = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(info.top.prefix(3).enumerated()), id: \.offset) { _, guess in
                Text(String(format: "%3.0f%%  %@", guess.p * 100, guess.label))
            }
            Text(info.online ? "сервер" : "устройство")
            Text(String(format: "%.0f к/с · %.0f мс", info.fps, info.ms))
            if !model.audioNote.isEmpty { Text(model.audioNote) }
        }
        .font(.system(size: 11, design: .monospaced))
        .foregroundStyle(.white)
        .padding(9)
        .background(.black.opacity(0.74), in: RoundedRectangle(cornerRadius: 10))
        .onReceive(clock) { _ in model.capture.debug { info = $0 } }
    }
}

enum Launch {
    #if DEBUG
    static var noSplash: Bool { UserDefaults.standard.bool(forKey: "nosplash") }
    static var noStore: Bool { UserDefaults.standard.bool(forKey: "nostore") }
    static var noAudio: Bool { UserDefaults.standard.bool(forKey: "noaudio") }
    static var splashAt: Double? {
        UserDefaults.standard.object(forKey: "splashAt") == nil ? nil : UserDefaults.standard.double(forKey: "splashAt")
    }
    static var initialHistory: Bool { UserDefaults.standard.string(forKey: "screen") == "history" }

    static func configure(_ model: ChatModel) {
        let defaults = UserDefaults.standard
        model.debugShown = defaults.bool(forKey: "debug")
        if let picture = defaults.string(forKey: "picture") { model.pretendPicture(light: picture == "light") }
        if noStore && defaults.bool(forKey: "seed") { model.seed() }
        switch defaults.string(forKey: "screen") {
        case "voice":
            model.setMode(.voice)
            if noStore && noAudio && defaults.bool(forKey: "seed") { model.heard("А кто ещё на фото?", complete: false) }
        case "keys": model.setMode(.keys)
        case "chat": model.setMode(.idle)
        default: break
        }
    }
    #else
    static let noSplash = false
    static let noStore = false
    static let noAudio = false
    static let initialHistory = false
    static let splashAt: Double? = nil
    static func configure(_ model: ChatModel) {}
    #endif
}
