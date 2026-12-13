import AVFoundation
import SwiftUI
import UIKit

private struct CameraPreview: UIViewRepresentable {
    let camera: Camera

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = Palette.uiInk
        view.isUserInteractionEnabled = false
        view.previewLayer.session = camera.session
        view.previewLayer.videoGravity = .resizeAspectFill
        camera.attach(preview: view.previewLayer)
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}
}

struct GestureCamera: View {
    @ObservedObject var model: ChatModel
    let size: CGSize
    let safeTop: CGFloat
    let split: Bool
    let history: () -> Void
    let menu: () -> Void
    let flip: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        let radius: CGFloat = split ? 32 : 38
        ZStack(alignment: .top) {
            Palette.ink
            if let light = model.pretendedPicture {
                LinearGradient(colors: light ? [Color(white: 0.9), Color(white: 0.57)] :
                    [Color(white: 0.29), Palette.ink], startPoint: .top, endPoint: .bottom)
            } else {
                CameraPreview(camera: model.capture.camera)
                    .opacity(model.cameraReady ? 1 : 0)
                    .animation(.easeInOut(duration: 0.22), value: model.cameraReady)
                    .allowsHitTesting(false)
            }
            // A short, fixed scrim protects the white wordmark over a bright preview.
            LinearGradient(stops: [.init(color: .black.opacity(0.76), location: 0),
                                   .init(color: .black.opacity(0.74), location: 0.67),
                                   .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: safeTop + 112)
                .allowsHitTesting(false)

            if let problem = model.cameraProblem {
                VStack(spacing: 12) {
                    Text(problem).font(Typeface.font(17, weight: .semibold))
                    if problem == "Нет доступа к камере" {
                        Button("Открыть настройки") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Palette.accent)
                    } else if problem == "Камера недоступна" || problem == "Камера отключилась" {
                        Button("Повторить", action: model.retryCamera)
                            .buttonStyle(.borderedProminent)
                            .tint(Palette.accent)
                    }
                }
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .padding(14)
                .background(.black.opacity(0.79), in: RoundedRectangle(cornerRadius: 18))
                .padding(.horizontal, 22)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, safeTop + 54)
                .padding(.bottom, 62)
            } else if !model.cameraReady && model.pretendedPicture == nil {
                ProgressView().tint(.white)
                    .accessibilityLabel("Подключаем камеру")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            HStack {
                ToloWordmark().foregroundStyle(.white)
                Spacer()
                CircleAction(icon: "History", label: "История диалогов", onCamera: true, diameter: 46, action: history)
                CircleAction(icon: "Ellipsis", label: "Меню", onCamera: true, diameter: 46, action: menu)
            }
            .padding(.horizontal, 22)
            .padding(.top, safeTop + 8)
            .frame(maxWidth: .infinity, alignment: .leading)

            CircleAction(icon: "SwitchCamera", label: "Сменить камеру", onCamera: true,
                         angle: Double(model.cameraTurns) * 180, action: flip)
                .accessibilityValue(model.cameraSide == .front ? "передняя" : "задняя")
                .padding(.trailing, 20)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: split ? radius : 0, bottomLeadingRadius: radius,
                                          bottomTrailingRadius: radius, topTrailingRadius: split ? radius : 0))
        .contentShape(Rectangle())
        .clipped()
        .onChange(of: size, initial: true) { _, value in
            model.capture.setView(aspect: value.width / max(1, value.height), bar: (safeTop + 60) / max(1, value.height))
        }
    }
}

struct BubbleRow: View {
    let message: Message
    let size: MessageSize
    var compact = false
    let open: (String) -> Void

    var body: some View {
        let right = message.side == .right
        let text = message.text
        let shape = UnevenRoundedRectangle(topLeadingRadius: 26, bottomLeadingRadius: right ? 26 : 7,
                                            bottomTrailingRadius: right ? 7 : 26, topTrailingRadius: 26)
        HStack(spacing: 0) {
            if right { Spacer(minLength: 26) }
            Button { open(text) } label: {
                HStack(alignment: .center, spacing: 6) {
                    if !text.isEmpty {
                        Text(text).font(Typeface.font(CGFloat(size.rawValue), weight: right ? .semibold : .regular))
                            .multilineTextAlignment(.leading)
                            .lineLimit(compact ? 2 : nil)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if message.dots { ToloDots() }
                }
                .foregroundStyle(right ? .white : Palette.ink)
                .padding(.horizontal, 17)
                .padding(.vertical, compact ? 9 : 11)
                .frame(minHeight: 44)
                .background(right ? Palette.accent : Palette.incoming, in: shape)
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            .disabled(text.isEmpty)
            .accessibilityIdentifier("message")
            .accessibilityLabel(text.isEmpty ? "Распознавание жеста" : text)
            if !right { Spacer(minLength: 26) }
        }
        .frame(maxWidth: 650)
    }
}

struct ConversationFeed: View {
    @ObservedObject var model: ChatModel
    let open: (String) -> Void

    var body: some View {
        ScrollViewReader { reader in
            GeometryReader { geo in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if !model.messages.isEmpty {
                            Text(Calendar.current.isDateInToday(model.chatDate) ? "Сегодня" :
                                model.chatDate.formatted(.dateTime.day().month().locale(Locale(identifier: "ru_RU"))))
                                .font(Typeface.font(16))
                                .foregroundStyle(Palette.muted)
                                .padding(.bottom, 10)
                        }
                        ForEach(model.messages) { message in
                            BubbleRow(message: message, size: model.messageSize, open: open)
                        }
                        Color.clear.frame(height: 1).id("feed-end").accessibilityHidden(true)
                    }
                    .frame(minHeight: max(0, geo.size.height - 4), alignment: .bottom)
                    .padding(.horizontal, 21)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .defaultScrollAnchor(.bottom)
                .onChange(of: model.messages.last?.id, initial: true) { _, _ in
                    reader.scrollTo("feed-end", anchor: .bottom)
                }
            }
        }

    }
}

struct TextComposer: View {
    @ObservedObject var model: ChatModel
    let wantsKeyboard: Bool
    let dismiss: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            CircleAction(icon: "ChevronDown", label: "Свернуть ввод", action: dismiss)
            TextField("Ответить", text: Binding(get: { model.typedDraft }, set: model.keyboardWrote),
                      prompt: Text("Ответить").foregroundColor(Palette.muted))
                .font(Typeface.font(19))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .background(Palette.incoming, in: Capsule())
                .overlay { Capsule().strokeBorder(focused ? Palette.ink : .clear, lineWidth: 2) }
                .focused($focused)
                .submitLabel(.send)
                .onSubmit(model.sendTyped)
                .accessibilityLabel("Ваше сообщение")
                .accessibilityIdentifier("message-input")
            Button(action: model.sendTyped) {
                ToloIcon(name: "ArrowUp")
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Palette.accent, in: Circle())
            }
            .buttonStyle(PressStyle())
            .disabled(model.typedDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(model.typedDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.53 : 1)
            .accessibilityLabel("Отправить")
            .accessibilityIdentifier("send-text")
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: 680)
        .task(id: wantsKeyboard) {
            if wantsKeyboard {
                await Task.yield()
                guard !Task.isCancelled else { return }
            }
            focused = wantsKeyboard
        }
    }
}

struct VoiceScreen: View {
    @ObservedObject var model: ChatModel
    let bottomPadding: CGFloat
    @Environment(\.openURL) private var openURL

    var body: some View {
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    Text(model.voiceProblem != nil ? "Микрофон" : (model.voicePaused ? "Пауза" : "Слушаю"))
                        .lineLimit(1).minimumScaleFactor(0.55)
                        .font(Typeface.font(48, relativeTo: .largeTitle, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    CircleAction(icon: "X", label: "Отменить запись", filled: true, action: model.cancelVoice)
                }
                VoiceWave(meter: model.meter, paused: model.voicePaused)
                    .frame(height: min(138, max(36, geo.size.height * 0.18)))
                    .padding(.vertical, 8)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let failure = model.voiceProblem {
                            Text(failure).font(Typeface.font(18))
                            if failure.hasPrefix("Разрешите") {
                                Button("Открыть настройки") {
                                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                                }.buttonStyle(.bordered)
                            }
                        } else if model.voiceDraft.isEmpty {
                            Text(model.voicePaused ? "Нажмите «Продолжить» для записи" : "Говорите, здесь появится текст")
                                .font(Typeface.font(21))
                        }
                        if !model.voiceDraft.isEmpty {
                            Text(model.voiceDraft)
                                .font(Typeface.font(32, relativeTo: .title, weight: .semibold))
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("voice-draft")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                .defaultScrollAnchor(.bottom)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { pause; send }.fixedSize(horizontal: true, vertical: false)
                    VStack(spacing: 6) { pause; send }
                }
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .padding(5)
                .background(.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 42))
                .overlay { RoundedRectangle(cornerRadius: 42).strokeBorder(.white.opacity(0.22)) }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 21)
            .padding(.top, 8)
            .padding(.bottom, bottomPadding)
            .frame(maxWidth: 670)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(.white)
        .background(Palette.accent.ignoresSafeArea())
    }

    private var pause: some View {
        Button {
            if model.voicePaused { model.resumeVoice() } else { model.pauseVoice() }
        } label: {
            Label {
                Text(model.voicePaused ? "Продолжить" : "Пауза")
            } icon: { ToloIcon(name: model.voicePaused ? "Play" : "Pause", size: 20) }
            .font(Typeface.font(17, weight: .semibold))
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 55)
        }
        .buttonStyle(PressStyle())
    }

    private var send: some View {
        Button(action: model.sendVoice) {
            HStack(spacing: 8) {
                ToloIcon(name: "ArrowUp", size: 20)
                Text("Отправить").font(Typeface.font(19, weight: .semibold))
            }
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 22)
                .frame(maxWidth: .infinity, minHeight: 58)
                .foregroundStyle(Palette.ink)
                .background(.white, in: Capsule())
        }
        .buttonStyle(PressStyle())
        .disabled(model.voiceDraft.isEmpty)
        .opacity(model.voiceDraft.isEmpty ? 0.55 : 1)
        .accessibilityIdentifier("send-voice")
    }
}

struct LargeMessageScreen: View {
    @ObservedObject var model: ChatModel
    let text: String
    let close: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                ToloWordmark()
                Spacer()
                CircleAction(icon: "X", label: "Закрыть реплику", action: close)
            }
            .padding(.horizontal, 22)
            GeometryReader { geo in
                ScrollView {
                    Text(text)
                        .font(Typeface.font(52, relativeTo: .largeTitle, weight: .bold))
                        .textSelection(.enabled)
                        .frame(maxWidth: 690, minHeight: geo.size.height, alignment: .center)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 22)
                        .accessibilityIdentifier("large-message")
                }
            }
            Button {
                model.speaker.stop()
                if !Launch.noAudio { model.speaker.say(text, force: true) }
            } label: {
                HStack(spacing: 10) {
                    ToloIcon(name: "Volume2", size: 22)
                    Text("Озвучить").font(Typeface.font(21, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: 630, minHeight: 64)
                .background(Palette.accent, in: Capsule())
            }
            .buttonStyle(PressStyle())
            .disabled(!model.speechAvailable)
            .opacity(model.speechAvailable ? 1 : 0.55)
            .accessibilityHint(model.speechAvailable ? "" : "На устройстве нет русского голоса")
            .padding(.horizontal, 20)
            .padding(.bottom, 6)
        }
        .padding(.top, 8)
        .foregroundStyle(Palette.ink)
        .background(Palette.paper.ignoresSafeArea())
        .accessibilityAddTraits(.isModal)
    }
}
