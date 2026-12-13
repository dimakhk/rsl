import AVFoundation
import Foundation
import Speech

/* Turns speech into text with the recogniser built into iOS (Speech).

   Russian, with punctuation put in by the system. Where the device can
   recognise by itself it does, and then needs no connection; otherwise - or
   if recognising on the device does not get going - the sound goes to
   Apple's servers, as dictation on the keyboard does.

   The recogniser does not say where one remark ends, so that is decided
   here: when the text has not changed for a moment, the remark is closed and
   a new one is started. */

final class Listener {
    enum Failure: Error {
        case denied                              // no access to the microphone or to speech recognition
        case unavailable                         // no recogniser for Russian, or no microphone
        case localUnavailable
    }

    static let pause: TimeInterval = 1.6         // silence this long ends a remark

    /* All called on the main queue. */
    var onText: ((String) -> Void)?              // the remark so far; replaces what was sent before
    var onRemark: ((String) -> Void)?            // the remark is complete
    var onStopped: ((Failure?) -> Void)?         // listening ended by itself
    var onLevel: ((Double) -> Void)?
    var localOnly = false

    private(set) var note = ""                   // for the debug view

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ru-RU"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private let requestLock = NSLock()
    private var authorizationRound = 0
    private var observers: [NSObjectProtocol] = []
    private var task: SFSpeechRecognitionTask?
    private var wanted = false
    private var tapped = false
    private var sessionActive = false
    private var lastMeterTime = 0.0              // audio tap queue
    private var heard = ""
    private var quiet: DispatchWorkItem?
    private var round = 0                        // answers of an older request are dropped
    private var failures = 0                     // requests in a row that ended in an error with nothing heard
    private var onDevice = true                  // recognise on the device where it can
    private static let nothingSaid = 1110        // the recogniser's code for "no speech in the sound"

    init() {
        for name in [AVAudioSession.interruptionNotification, AVAudioSession.routeChangeNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                guard let self = self, self.wanted else { return }
                if name == AVAudioSession.interruptionNotification,
                   let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                   type != AVAudioSession.InterruptionType.began.rawValue { return }
                if name == AVAudioSession.routeChangeNotification,
                   let reason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                   reason != AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { return }
                self.fail(.unavailable)
            })
        }
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    /* Asks for access if it has not been asked yet, then listens. */
    func start() {
        authorizationRound += 1
        let authorization = authorizationRound
        wanted = true
        failures = 0
        onDevice = true
        Listener.authorize { [weak self] allowed in
            guard let self = self, self.wanted, self.authorizationRound == authorization else { return }
            guard allowed else { return self.fail(.denied) }
            self.listen()
        }
    }

    func stop() {
        authorizationRound += 1
        wanted = false
        quiet?.cancel()
        finish()
        if engine.isRunning { engine.stop() }
        if tapped {
            engine.inputNode.removeTap(onBus: 0)
            tapped = false
        }
        if sessionActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
            sessionActive = false
        }
        onLevel?(0)
    }

    private static func authorize(_ done: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else { return DispatchQueue.main.async { done(false) } }
            AVAudioApplication.requestRecordPermission { granted in
                DispatchQueue.main.async { done(granted) }
            }
        }
    }

    private func fail(_ why: Failure) {
        stop()
        note = why == .denied ? "речь: нет доступа" : "речь: недоступна"
        onStopped?(why)
    }

    private func listen() {
        guard let recognizer = recognizer, recognizer.isAvailable else { return fail(.unavailable) }
        if localOnly && !recognizer.supportsOnDeviceRecognition { return fail(.localUnavailable) }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth, .duckOthers])
            try session.setActive(true)
            sessionActive = true
        } catch {
            return fail(.unavailable)
        }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        // No microphone (the Simulator): a tap with such a format would stop the app.
        guard format.sampleRate > 0, format.channelCount > 0 else { return fail(.unavailable) }
        if !tapped {
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                guard let self = self else { return }
                self.requestLock.lock()
                self.request?.append(buffer)
                self.requestLock.unlock()
                self.meter(buffer)
            }
            tapped = true
        }
        begin(recognizer)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            return fail(.unavailable)
        }
    }

    private func meter(_ buffer: AVAudioPCMBuffer) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastMeterTime >= 1.0 / 24,
              let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        lastMeterTime = now
        let frameCount = Int(buffer.frameLength)
        let steps = stride(from: 0, to: frameCount, by: 4)
        let energy = steps.reduce(0.0) { $0 + Double(samples[$1] * samples[$1]) }
        let db = 10 * log10(max(1e-8, energy / Double((frameCount + 3) / 4)))
        let level = min(1, max(0, (db + 54) / 42))
        DispatchQueue.main.async { [weak self] in
            guard let self, self.wanted else { return }
            self.onLevel?(level)
        }
    }

    /* One remark = one request to the recogniser. */
    private func begin(_ recognizer: SFSpeechRecognizer) {
        round += 1
        let mine = round
        heard = ""
        let next = SFSpeechAudioBufferRecognitionRequest()
        next.shouldReportPartialResults = true
        next.addsPunctuation = true
        next.taskHint = .dictation
        let local = onDevice && recognizer.supportsOnDeviceRecognition
        next.requiresOnDeviceRecognition = local
        note = local ? "речь: на устройстве" : "речь: через сервер Apple"
        requestLock.lock()
        request = next
        requestLock.unlock()
        task = recognizer.recognitionTask(with: next) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self = self, mine == self.round else { return }
                if let result = result {
                    self.failures = 0
                    let text = result.bestTranscription.formattedString
                    if text != self.heard {
                        self.heard = text
                        if !text.isEmpty { self.onText?(text) }
                        self.waitForQuiet()
                    }
                    if result.isFinal { return self.close(failed: false) }
                }
                // Silence is not a failure: the next request simply waits on.
                if let error = error { self.close(failed: (error as NSError).code != Listener.nothingSaid) }
            }
        }
    }

    private func waitForQuiet() {
        quiet?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.endAudio() }     // the final text follows
        quiet = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Listener.pause, execute: item)
    }

    /* The remark is over (or the request ended without one): hand it on and
       start the next. After a request with nothing heard the next one waits
       a breath; requests that keep failing (a dropped connection, no
       recogniser) are given up on. */
    private func close(failed: Bool) {
        quiet?.cancel()
        let said = heard
        finish()
        if !said.isEmpty { onRemark?(said) }
        guard wanted, let recognizer = recognizer else { return }
        if failed && said.isEmpty { failures += 1 }
        if localOnly && failures >= 2 { return fail(.localUnavailable) }
        if onDevice && failures >= 2 {           // the device's own recogniser does not get going
            onDevice = false
            failures = 0
        }
        if failures >= 8 || !recognizer.isAvailable { return fail(.unavailable) }
        let again = round
        DispatchQueue.main.asyncAfter(deadline: .now() + (said.isEmpty ? 0.5 : 0)) { [weak self] in
            guard let self = self, self.wanted, again == self.round else { return }
            self.begin(recognizer)
        }
    }

    private func endAudio() {
        requestLock.lock()
        request?.endAudio()
        requestLock.unlock()
    }

    private func finish() {
        round += 1
        requestLock.lock()
        request?.endAudio()
        request = nil
        requestLock.unlock()
        task?.cancel()
        task = nil
        heard = ""
    }
}
