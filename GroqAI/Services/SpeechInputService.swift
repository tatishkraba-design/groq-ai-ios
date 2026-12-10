import AVFoundation
import Foundation
import Speech

/// Голосовой ввод через системное распознавание речи iOS.
/// Разрешения на микрофон и распознавание запрашиваются только при первом нажатии на кнопку микрофона.
@MainActor
final class SpeechInputService: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var transcript = ""
    @Published var errorMessage: String?

    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?

    func start(languageCode: String) async {
        guard !isRecording else { return }
        errorMessage = nil

        let speechStatus = await withCheckedContinuation { (continuation: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard speechStatus == .authorized else {
            errorMessage = L("Нет доступа к распознаванию речи. Разрешите его в Настройках iOS → GROQ AI.",
                             "Speech recognition access denied. Allow it in iOS Settings → GROQ AI.")
            return
        }
        let micGranted = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            AVAudioSession.sharedInstance().requestRecordPermission { continuation.resume(returning: $0) }
        }
        guard micGranted else {
            errorMessage = L("Нет доступа к микрофону. Разрешите его в Настройках iOS → GROQ AI.",
                             "Microphone access denied. Allow it in iOS Settings → GROQ AI.")
            return
        }

        let locale = Locale(identifier: languageCode == "ru" ? "ru-RU" : "en-US")
        guard let recognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer(), recognizer.isAvailable else {
            errorMessage = L("Распознавание речи сейчас недоступно.", "Speech recognition is currently unavailable.")
            return
        }
        self.recognizer = recognizer

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            // По возможности распознавание выполняется на устройстве.
            if recognizer.supportsOnDeviceRecognition {
                request.requiresOnDeviceRecognition = true
            }
            self.request = request

            let input = audioEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                throw NSError(domain: "GroqAI.Speech", code: 1)
            }
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak request] buffer, _ in
                request?.append(buffer)
            }
            audioEngine.prepare()
            try audioEngine.start()

            transcript = ""
            isRecording = true

            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let text = result?.bestTranscription.formattedString
                let isFinal = result?.isFinal ?? false
                let failed = error != nil
                Task { @MainActor in
                    guard let self else { return }
                    if let text { self.transcript = text }
                    if failed && self.transcript.isEmpty && self.isRecording {
                        self.errorMessage = L("Не удалось распознать речь.", "Couldn't recognize speech.")
                    }
                    if failed || isFinal { self.stop() }
                }
            }
        } catch {
            errorMessage = L("Не удалось запустить запись.", "Couldn't start recording.")
            stop()
        }
    }

    func stop() {
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        request = nil
        task = nil
        if isRecording {
            isRecording = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
