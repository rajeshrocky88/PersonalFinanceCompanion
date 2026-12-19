import AVFoundation
import Foundation
import Observation
import Speech

nonisolated private final class SpeechAudioWorker: @unchecked Sendable {
    private let workerQueue = DispatchQueue(
        label: "com.rajesh.PersonalFinanceCompanion.speech-worker",
        qos: .userInitiated
    )
    private let audioEngine = AVAudioEngine()
    private let speechRecognizer = SFSpeechRecognizer(locale: .current)

    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    static func requestPermissions() async -> Bool {
        let speechGranted = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        guard speechGranted else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    func start(
        onEvent: @escaping @Sendable (_ transcript: String?, _ isFinal: Bool, _ errorMessage: String?) -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            workerQueue.async { [self] in
                do {
                    guard let speechRecognizer, speechRecognizer.isAvailable else {
                        throw NSError(
                            domain: "SpeechTranscriberService",
                            code: -2,
                            userInfo: [NSLocalizedDescriptionKey: "Speech recognition is currently unavailable on this device."]
                        )
                    }

                    self.stopLocked()

                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
                    try session.setActive(true, options: [.notifyOthersOnDeactivation])

                    let request = SFSpeechAudioBufferRecognitionRequest()
                    request.shouldReportPartialResults = true
                    if speechRecognizer.supportsOnDeviceRecognition {
                        request.requiresOnDeviceRecognition = true
                    }
                    self.recognitionRequest = request

                    let inputNode = self.audioEngine.inputNode
                    let inputFormat = inputNode.outputFormat(forBus: 0)
                    guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
                        throw NSError(
                            domain: "SpeechTranscriberService",
                            code: -1,
                            userInfo: [NSLocalizedDescriptionKey: "No active microphone input was found."]
                        )
                    }

                    inputNode.removeTap(onBus: 0)
                    inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak request] buffer, _ in
                        request?.append(buffer)
                    }

                    self.audioEngine.prepare()
                    try self.audioEngine.start()

                    self.recognitionTask = speechRecognizer.recognitionTask(with: request) { result, error in
                        if let result {
                            onEvent(
                                result.bestTranscription.formattedString,
                                result.isFinal,
                                nil
                            )
                        }
                        if let error {
                            onEvent(nil, true, error.localizedDescription)
                        }
                    }

                    continuation.resume(returning: ())
                } catch {
                    self.stopLocked()
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        workerQueue.async { [self] in
            self.stopLocked()
        }
    }

    private func stopLocked() {
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)

        recognitionRequest?.endAudio()
        recognitionRequest = nil

        recognitionTask?.cancel()
        recognitionTask = nil

        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }
}

@MainActor
@Observable
final class SpeechTranscriberService {
    var transcript: String = ""
    var isRecording: Bool = false
    var errorMessage: String?

    private let worker = SpeechAudioWorker()
    private var activeGeneration: UInt64 = 0

    func toggleRecording() async {
        if isRecording {
            stopRecording()
        } else {
            await startRecording()
        }
    }

    func startRecording() async {
        guard !isRecording else { return }
        errorMessage = nil

        let authorized = await SpeechAudioWorker.requestPermissions()
        guard authorized else {
            errorMessage = "Microphone and Speech Recognition permissions are required for voice entry."
            return
        }

        activeGeneration &+= 1
        let generation = activeGeneration

        do {
            try await worker.start { [weak self] recognizedText, isFinal, errorText in
                Task { @MainActor [weak self] in
                    guard let self, self.activeGeneration == generation else { return }
                    if let recognizedText {
                        self.transcript = recognizedText
                    }
                    if let errorText {
                        if self.isRecording {
                            self.errorMessage = errorText
                            self.stopRecording()
                        }
                    } else if isFinal {
                        self.stopRecording()
                    }
                }
            }
            isRecording = true
        } catch {
            stopRecording()
            errorMessage = error.localizedDescription
        }
    }

    func stopRecording() {
        activeGeneration &+= 1
        isRecording = false
        worker.stop()
    }
}
