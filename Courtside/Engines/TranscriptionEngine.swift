import AVFoundation

enum EngineEvent {
    case connected
    case update(SegmentUpdate)
    case closed(UUID)
    case status(String)
    case error(String)
}

enum EngineError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let m): return m }
    }
}

/// Wspólny interfejs silników: Soniox (PRO) i Apple (offline).
protocol TranscriptionEngine: AnyObject {
    /// Zdarzenia dostarczane w kolejności, na głównym wątku.
    var onEvent: (@MainActor (EngineEvent) -> Void)? { get set }
    var displayName: String { get }
    /// Czy silnik sam tłumaczy (Soniox), czy trzeba tłumaczyć na urządzeniu (Apple).
    var providesTranslation: Bool { get }
    func start() async throws
    func stop() async
    /// Wywoływane z wątku audio.
    func handle(buffer: AVAudioPCMBuffer)
}

extension TranscriptionEngine {
    func deliver(_ event: EngineEvent) {
        let handler = onEvent
        DispatchQueue.main.async {
            MainActor.assumeIsolated { handler?(event) }
        }
    }
}

/// Bezpieczne przekazywanie buforów audio do aktualnego silnika (silnik może się zmienić przy reconnect).
final class AudioRouter: @unchecked Sendable {
    private let lock = NSLock()
    private var _engine: TranscriptionEngine?

    var engine: TranscriptionEngine? {
        get { lock.lock(); defer { lock.unlock() }; return _engine }
        set { lock.lock(); _engine = newValue; lock.unlock() }
    }

    func route(_ buffer: AVAudioPCMBuffer) {
        engine?.handle(buffer: buffer)
    }
}
