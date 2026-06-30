import AVFoundation

final class MicrophoneCapture {
    private let engine = AVAudioEngine()
    private let downsampler = PCM16Downsampler()
    private let chunker: PCM16Chunker

    init(onAudioChunk: @escaping @Sendable (Data) -> Void) {
        chunker = PCM16Chunker(onChunk: onAudioChunk)
    }

    func start() async throws {
        try await requestPermissionIfNeeded()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2_048, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            let pcm = self.downsampler.convert(buffer: buffer)
            self.chunker.append(pcm)
        }
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        chunker.reset()
    }

    private func requestPermissionIfNeeded() async throws {
        if #available(iOS 17.0, *) {
            switch AVAudioApplication.shared.recordPermission {
            case .granted:
                return
            case .undetermined:
                let granted = await AVAudioApplication.requestRecordPermission()
                if !granted {
                    throw MicrophoneCaptureError.permissionDenied
                }
            case .denied:
                throw MicrophoneCaptureError.permissionDenied
            @unknown default:
                throw MicrophoneCaptureError.permissionDenied
            }
        } else {
            switch AVAudioSession.sharedInstance().recordPermission {
            case .granted:
                return
            case .undetermined:
                let granted = await withCheckedContinuation { continuation in
                    AVAudioSession.sharedInstance().requestRecordPermission { granted in
                        continuation.resume(returning: granted)
                    }
                }
                if !granted {
                    throw MicrophoneCaptureError.permissionDenied
                }
            case .denied:
                throw MicrophoneCaptureError.permissionDenied
            @unknown default:
                throw MicrophoneCaptureError.permissionDenied
            }
        }
    }
}

enum MicrophoneCaptureError: LocalizedError {
    case permissionDenied

    var errorDescription: String? {
        switch self {
        case .permissionDenied: "Microphone permission is required. Enable it in Settings > Privacy & Security > Microphone."
        }
    }
}
