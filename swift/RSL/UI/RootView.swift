import Combine
import SwiftUI
import UIKit

struct RootView: View {
    @StateObject private var model = ChatModel()
    @State private var overlay: ConversationOverlay?
    @State private var helpParent: ConversationOverlay = .menu

    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var scene

    var body: some View {
        ZStack(alignment: .bottom) {
            GeometryReader { geo in
                main(geo.size, top: geo.safeAreaInsets.top)
            }
            .environment(\.colorScheme, .light)
            .ignoresSafeArea(.keyboard, edges: model.mode == .keys && overlay == nil ? [] : .bottom)
            .allowsHitTesting(overlay == nil && model.splashDone)
            .accessibilityHidden(overlay != nil || !model.splashDone)

            if let overlay {
                if case .message(let text) = overlay {
                    LargeMessageScreen(model: model, text: text) { show(nil) }
                        .transition(.opacity)
                } else {
                    Color.black.opacity(0.42)
                        .ignoresSafeArea()
                        .onTapGesture { show(nil) }
                        .accessibilityHidden(true)
                    GeometryReader { geo in
                        ConversationSheet(model: model, overlay: overlay, height: geo.size.height,
                                          navigate: navigate, newChat: createChat, selectChat: selectChat)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    }
                    .transition(.opacity)
                }
            }

            if !model.splashDone && !Launch.noSplash {
                SplashScreen(frozenAt: Launch.splashAt, onDone: model.splashFinished)
                    .transition(.opacity)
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
        .background(Palette.paper.ignoresSafeArea())
        .preferredColorScheme(model.mode == .voice || (model.mode == .gesture && overlay == nil) ? .dark : .light)
        .onAppear {
            model.prepare()
            if Launch.initialHistory { show(.history) }
        }
        .onChange(of: scene) { _, value in
            if value == .background { model.enterBackground() }
            if value == .active { model.enterForeground() }
        }
        .alert("Сообщение", isPresented: Binding(
            get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
                Button("Понятно", role: .cancel) { model.problem = nil }
            } message: { Text(model.problem ?? "") }
    }


    @ViewBuilder
    private func main(_ size: CGSize, top: CGFloat) -> some View {
        switch model.mode {
        case .gesture:
            let split = size.width >= 700 && size.width > size.height
            if split {
                HStack(spacing: 0) {
                    camera(width: (size.width - 24) * 0.53, height: max(1, size.height - 24), split: true)
                    VStack(spacing: 0) {
                        previewMessages
                        dock
                    }
                }
                .padding(12)
                .background(alignment: .top) { Palette.ink.frame(height: top).offset(y: -top) }
            } else {
                VStack(spacing: 0) {
                    camera(width: size.width, height: Motion.cameraHeight(size.height) + top, split: false, top: top)
                        .padding(.top, -top)
                    previewMessages
                    dock
                }
            }
        case .idle, .keys:
            dialog
        case .voice:
            VoiceScreen(model: model, bottomPadding: 8)
        }
    }

    private func camera(width: CGFloat, height: CGFloat, split: Bool, top: CGFloat = 0) -> some View {
        GestureCamera(model: model, size: CGSize(width: width, height: height), safeTop: top, split: split,
                      history: { show(.history) }, menu: { show(.menu) }, flip: model.flipCamera)
            .simultaneousGesture(swipe(opening: true))
    }

    private var previewMessages: some View {
        VStack(spacing: 0) {
            DialogGrip(open: false) { choose(.idle) }
            if model.messages.isEmpty {
                Text(model.cameraProblem == nil ? "Покажите жест" : "Можно ответить голосом или текстом")
                    .font(Typeface.font(18, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 18)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 7) {
                        ForEach(Array(model.messages.suffix(2))) { message in
                            BubbleRow(message: message, size: model.messageSize, compact: true, open: openMessage)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .defaultScrollAnchor(.bottom)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .contentShape(Rectangle())
        .simultaneousGesture(swipe(opening: true))
    }

    private var dialog: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Диалог")
                    .font(Typeface.font(28, relativeTo: .title, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.68)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("dialog-title")
                Spacer(minLength: 0)
                if model.mode == .idle {
                    DialogGrip(open: true) { choose(.gesture) }
                }
                CircleAction(icon: "Ellipsis", label: "Меню") { show(.menu) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .simultaneousGesture(swipe(opening: false), including: model.mode == .idle ? .all : .subviews)

            if model.messages.isEmpty {
                VStack(spacing: 8) {
                    ToloIcon(name: "MessageCircle", size: 34)
                    Text(model.mode == .keys ? "Напишите сообщение" : "Начните диалог")
                        .font(Typeface.font(20, weight: .semibold))
                    if model.mode == .idle {
                        Text("Выберите способ общения внизу").font(Typeface.font(16))
                    }
                }
                .multilineTextAlignment(.center)
                .foregroundStyle(Palette.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ConversationFeed(model: model, open: openMessage).id(model.chatID)
                    .padding(.bottom, 8)
            }

            if model.mode == .keys {
                TextComposer(model: model, wantsKeyboard: overlay == nil) { choose(.idle) }
                    .padding(.vertical, 7)
            } else {
                dock
            }
        }
        .foregroundStyle(Palette.ink)
    }

    private var dock: some View {
        ModeDock(active: model.mode, choose: { choose(model.mode == $0 ? .idle : $0) })
    }

    private func swipe(opening: Bool) -> some Gesture {
        DragGesture(minimumDistance: 16).onEnded { value in
            guard Motion.verticalDistance(value.translation, opening: opening) >= 48 else { return }
            choose(opening ? .idle : .gesture)
        }
    }

    private func choose(_ mode: Mode) {
        model.setMode(mode)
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
        if case .message = overlay { model.speaker.stop() }
        if next == .history { model.keep() }
        model.setOverlayOpen(next != nil)
        withAnimation(reduce ? nil : Motion.fade) { overlay = next }
    }

    private func createChat() {
        model.newChat()
        show(nil)
    }

    private func selectChat(_ id: UUID) {
        model.openChat(id)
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
