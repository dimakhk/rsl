import AVFoundation
import Combine
import SwiftUI
import UIKit

enum Mode: Equatable {
    case idle, gesture, voice, keys
}

struct Message: Identifiable, Equatable {
    enum Side { case left, right }

    struct Word: Identifiable, Equatable {
        var id = UUID()
        var text: String
    }

    let id = UUID()
    var side: Side
    var words: [Word] = []
    var dots = false
    var text: String { words.map(\.text).joined(separator: " ") }

    init(side: Side, dots: Bool = false) {
        self.side = side
        self.dots = dots
    }

    init(_ line: StoredChat.Line) {
        side = line.right ? .right : .left
        words = Message.split(line.text).map { Word(text: $0) }
    }

    static func split(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }
}

final class ChatModel: ObservableObject {
    @Published var problem: String?
    @Published private(set) var cameraProblem: String?
    @Published private(set) var mode: Mode = .gesture
    @Published private(set) var sound: Bool
    @Published private(set) var voice: Speaker.Voice
    @Published private(set) var localOnly: Bool
    @Published private(set) var messageSize: MessageSize
    @Published private(set) var chats: [StoredChat]
    @Published private(set) var current: Int
    @Published private(set) var messages: [Message] = []
    @Published private(set) var cameraReady = false
    @Published private(set) var cameraSide = Camera.Side.front
    @Published private(set) var cameraTurns = 0
    @Published private(set) var splashDone = false
    @Published private(set) var gestureEntry = 0
    @Published private(set) var typedDraft = ""
    @Published private(set) var voiceDraft = ""
    @Published private(set) var voicePaused = false
    @Published private(set) var voiceProblem: String?
    @Published private(set) var audioLevel = 0.0
    @Published var debugShown = false

    let capture = Capture()
    let speaker = Speaker()
    let listener = Listener()
    var reduceMotion = false

    private struct Draft {
        var typed: String
        var spoken: String
    }

    private let store: ChatStore
    private var saving: AnyCancellable?
    private var drafts: [UUID: Draft] = [:]
    private var openID: UUID?
    private var phraseTimer: DispatchWorkItem?
    private var ghostTimer: DispatchWorkItem?
    private var spoken = ""
    private var partial = ""
    private var prepared = false
    private var backgrounded = false
    private var overlayOpen = false
    private var cameraRequested = false
    @Published private(set) var pretendedPicture: Bool?

    var chatDate: Date { chats[current].started }
    var chatID: UUID { chats[current].id }
    var audioNote: String { listener.note }
    var speechAvailable: Bool { Speaker.systemVoice(voice) != nil }

    init() {
        let store = ChatStore(persistent: !Launch.noStore)
        self.store = store
        var all = store.load()
        all.append(StoredChat())
        chats = all
        current = all.count - 1
        problem = store.warning
        let defaults = UserDefaults.standard
        sound = defaults.object(forKey: "sound") == nil || defaults.bool(forKey: "sound")
        voice = Speaker.Voice(rawValue: defaults.string(forKey: "voice") ?? "") ?? .milena
        localOnly = defaults.bool(forKey: "localOnly")
        messageSize = MessageSize(rawValue: defaults.integer(forKey: "messageSize")) ?? .standard
        speaker.enabled = sound
        capture.setLocalOnly(localOnly)
        listener.localOnly = localOnly

        capture.onWord = { [weak self] word in
            guard let self, self.acceptsGestures else { return }
            self.gestureWord(word)
        }
        capture.onListening = { [weak self] on in
            guard let self, self.acceptsGestures else { return }
            self.listening(on)
        }
        capture.onMessage = { [weak self] message in
            let visible = ["Нет доступа к камере", "Камера недоступна", "Камера отключилась",
                           "Не удалось загрузить распознавание", "Загрузка распознавания…"]
            self?.cameraProblem = message.flatMap { visible.contains($0) ? $0 : nil }
        }
        capture.onCamera = { [weak self] ready in self?.cameraReady = ready }

        listener.onText = { [weak self] text in self?.heard(text, complete: false) }
        listener.onRemark = { [weak self] text in self?.heard(text, complete: true) }
        listener.onLevel = { [weak self] level in
            guard let self, self.mode == .voice, !self.voicePaused else { return }
            self.audioLevel = level
        }
        listener.onStopped = { [weak self] failure in
            guard let self, self.mode == .voice else { return }
            self.pauseVoice()
            switch failure {
            case .denied:
                self.voiceProblem = "Разрешите микрофон и распознавание речи в Настройках."
            case .localUnavailable:
                self.voiceProblem = "На устройстве недоступно локальное распознавание русской речи."
            case .unavailable, .none:
                self.voiceProblem = "Распознавание речи недоступно. Проверьте микрофон или попробуйте ещё раз."
            }
        }

        saving = $messages.debounce(for: .milliseconds(500), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.keep() }
    }

    private var acceptsGestures: Bool { mode == .gesture && !overlayOpen && !backgrounded }

    func prepare() {
        guard !prepared else { return }
        prepared = true
        Launch.configure(self)
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            capture.prepare()
        }
        startCamera()
    }

    func splashFinished() {
        guard !splashDone else { return }
        splashDone = true
        if mode == .gesture { gestureEntry += 1 }
        startCamera()
        if mode != .voice && !Launch.noAudio { speaker.warmUp() }
    }

    func setMode(_ next: Mode) {
        guard mode != next else { return }
        if mode == .gesture {
            if pretendedPicture == nil { capture.stop() }
            cameraRequested = false
            closePhrase()
        }
        if mode == .voice { pauseVoice() }
        mode = next
        speaker.muted = next == .voice
        if next == .gesture {
            if splashDone { gestureEntry += 1 }
            startCamera()
        }
        if next == .voice {
            voiceProblem = nil
            resumeVoice()
        }
    }

    private func startCamera() {
        guard prepared, acceptsGestures, !cameraRequested, pretendedPicture == nil else { return }
        guard splashDone || AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return }
        cameraRequested = true
        capture.start()
    }

    func setOverlayOpen(_ next: Bool) {
        guard overlayOpen != next else { return }
        overlayOpen = next
        if next && mode == .gesture {
            if cameraRequested { capture.pause() }
            cameraRequested = false
            closePhrase()
        } else if !next {
            startCamera()
        }
    }

    func enterBackground() {
        backgrounded = true
        cameraRequested = false
        capture.stop()
        closePhrase()
        if mode == .voice { pauseVoice() }
        speaker.stop()
        keep()
    }

    func enterForeground() {
        guard backgrounded else { return }
        backgrounded = false
        startCamera()
    }

    func retryCamera() {
        guard acceptsGestures, pretendedPicture == nil else { return }
        cameraProblem = nil
        cameraRequested = false
        capture.stop()
        startCamera()
    }

    func flipCamera() {
        cameraSide = cameraSide.other
        cameraTurns += 1
        if pretendedPicture == nil { capture.useCamera(cameraSide) }
        closePhrase()
    }

    func toggleSound() {
        sound.toggle()
        speaker.enabled = sound
        UserDefaults.standard.set(sound, forKey: "sound")
    }

    func chooseVoice(_ next: Speaker.Voice) {
        speaker.choose(next)
        voice = speaker.voice
    }

    func setLocalOnly(_ enabled: Bool) {
        guard localOnly != enabled else { return }
        if mode == .voice { pauseVoice() }
        localOnly = enabled
        UserDefaults.standard.set(enabled, forKey: "localOnly")
        capture.setLocalOnly(enabled)
        listener.localOnly = enabled
    }

    func chooseMessageSize(_ size: MessageSize) {
        messageSize = size
        UserDefaults.standard.set(size.rawValue, forKey: "messageSize")
    }

    private func index(_ id: UUID?) -> Int? {
        guard let id else { return nil }
        return messages.firstIndex { $0.id == id }
    }

    private func add(_ message: Message) {
        withAnimation(Motion.pick(Motion.soft, reduce: reduceMotion)) {
            messages.append(message)
        }
    }

    private func addLeft(_ text: String, speak: Bool) {
        let parts = Message.split(text)
        guard !parts.isEmpty else { return }
        var message = Message(side: .left)
        message.words = parts.map { Message.Word(text: $0) }
        add(message)
        if speak && !Launch.noAudio { speaker.say(message.text) }
        keep()
    }

    func gestureWord(_ text: String) {
        ghostTimer?.cancel()
        if index(openID) == nil {
            let message = Message(side: .right, dots: true)
            add(message)
            openID = message.id
        }
        if let i = index(openID) { messages[i].words.append(Message.Word(text: text)) }
        if !Launch.noAudio { speaker.say(text) }
        phraseTimer?.cancel()
        let timer = DispatchWorkItem { [weak self] in self?.closePhrase() }
        phraseTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: timer)
    }

    private func listening(_ on: Bool) {
        ghostTimer?.cancel()
        if on && index(openID) == nil {
            let timer = DispatchWorkItem { [weak self] in
                guard let self, self.acceptsGestures, self.index(self.openID) == nil else { return }
                let message = Message(side: .right, dots: true)
                self.add(message)
                self.openID = message.id
            }
            ghostTimer = timer
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: timer)
        } else if !on, let i = index(openID), messages[i].words.isEmpty {
            let timer = DispatchWorkItem { [weak self] in
                guard let self, let i = self.index(self.openID), self.messages[i].words.isEmpty else { return }
                self.closePhrase()
            }
            ghostTimer = timer
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: timer)
        }
    }

    func closePhrase() {
        phraseTimer?.cancel()
        ghostTimer?.cancel()
        guard let i = index(openID) else { openID = nil; return }
        if messages[i].words.isEmpty { messages.remove(at: i) } else { messages[i].dots = false }
        openID = nil
    }

    func keyboardWrote(_ text: String) {
        typedDraft = String(text.prefix(4000))
    }

    func sendTyped() {
        let text = typedDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        typedDraft = ""
        addLeft(text, speak: true)
    }

    func heard(_ text: String, complete: Bool) {
        guard mode == .voice, !voicePaused else { return }
        partial = text
        if complete { finishPartial() }
        updateVoiceDraft()
    }

    private func updateVoiceDraft() {
        voiceDraft = String([spoken, partial].filter { !$0.isEmpty }.joined(separator: " ").prefix(4000))
    }

    private func finishPartial() {
        spoken = String([spoken, partial].filter { !$0.isEmpty }.joined(separator: " ").prefix(4000))
        partial = ""
    }

    func pauseVoice() {
        guard !voicePaused else { return }
        voicePaused = true
        listener.stop()
        audioLevel = 0
        finishPartial()
        updateVoiceDraft()
    }

    func resumeVoice() {
        voicePaused = false
        voiceProblem = nil
        if !Launch.noAudio && !backgrounded { listener.start() }
    }

    func cancelVoice() {
        setMode(.idle)
        resetVoice()
    }

    func sendVoice() {
        let text = voiceDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard mode == .voice, !text.isEmpty else { return }
        cancelVoice()
        addLeft(text, speak: false)
    }

    private func resetVoice() {
        spoken = ""
        partial = ""
        voiceDraft = ""
        voiceProblem = nil
    }

    func keep() {
        guard chats.indices.contains(current) else { return }
        let lines = messages.filter { !$0.words.isEmpty }.map {
            StoredChat.Line(right: $0.side == .right, text: $0.text)
        }
        guard chats[current].lines != lines else { return }
        chats[current].lines = lines
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask {
            if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid }
        }
        store.save(chats) { [weak self] error in
            if let error { self?.problem = error }
            if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid }
        }
    }

    private func stashDrafts() {
        if typedDraft.isEmpty && voiceDraft.isEmpty {
            drafts.removeValue(forKey: chatID)
        } else {
            drafts[chatID] = Draft(typed: typedDraft, spoken: voiceDraft)
        }
    }

    func openChat(_ id: UUID) {
        guard chats.contains(where: { $0.id == id }) else { return }
        setMode(.idle)
        speaker.stop()
        keep()
        guard chatID != id else { return }
        let previous = chatID
        stashDrafts()
        chats.removeAll { $0.id == previous && $0.isEmpty && drafts[previous] == nil }
        guard let found = chats.firstIndex(where: { $0.id == id }) else { return }
        current = found
        openID = nil
        typedDraft = drafts[id]?.typed ?? ""
        resetVoice()
        spoken = drafts[id]?.spoken ?? ""
        updateVoiceDraft()
        messages = chats[current].lines.map(Message.init)
    }

    func newChat() {
        keep()
        if !chats[current].isEmpty || !typedDraft.isEmpty || !voiceDraft.isEmpty {
            let fresh = StoredChat()
            chats.append(fresh)
            openChat(fresh.id)
        }
        setMode(.gesture)
    }

    func hasDraft(in id: UUID) -> Bool { drafts[id] != nil }

    #if DEBUG
    func pretendPicture(light: Bool) {
        pretendedPicture = light
        cameraReady = true
    }

    func seed() {
        let earlier = [["Где находится аптека?", "За углом, направо."], ["Здравствуйте!", "Сколько стоит билет?"]]
        chats.insert(contentsOf: earlier.map { remarks in
            StoredChat(lines: remarks.enumerated().map { StoredChat.Line(right: $0.offset == 0, text: $0.element) })
        }, at: 0)
        current += earlier.count
        addLeft("Кто на фото?", speak: false)
        gestureWord("Моя семья")
        closePhrase()
    }
    #endif
}
