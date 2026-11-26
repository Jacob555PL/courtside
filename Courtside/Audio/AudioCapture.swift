import AVFoundation

/// Przechwytywanie mikrofonu (wbudowany lub zewnętrzny USB-C / Lightning) + nagranie zapasowe .m4a.
final class AudioCapture: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private var recordFile: AVAudioFile?
    private var lastLevelEmit = Date.distantPast

    /// Wywoływane na wątku audio.
    var onBuffer: ((AVAudioPCMBuffer) -> Void)?
    /// Poziom 0...1, ~12 razy na sekundę, na wątku audio.
    var onLevel: ((Float) -> Void)?

    private(set) var recordingURL: URL?

    func start(record: Bool) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: [])
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw EngineError.message("Mikrofon niedostępny.")
        }

        recordFile = nil
        recordingURL = nil
        if record {
            let url = try Self.recordingsDirectory().appendingPathComponent("\(Self.stamp()).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: format.channelCount,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ]
            recordFile = try? AVAudioFile(forWriting: url, settings: settings,
                                          commonFormat: format.commonFormat,
                                          interleaved: format.isInterleaved)
            if recordFile != nil { recordingURL = url }
        }

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            if let file = self.recordFile { try? file.write(from: buffer) }
            self.onBuffer?(buffer)
            self.emitLevel(buffer)
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        recordFile = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func emitLevel(_ buffer: AVAudioPCMBuffer) {
        let now = Date()
        guard now.timeIntervalSince(lastLevelEmit) > 0.08,
              let data = buffer.floatChannelData else { return }
        lastLevelEmit = now
        let n = Int(buffer.frameLength)
        guard n > 0 else { return }
        var sum: Float = 0
        for i in 0..<n { let s = data[0][i]; sum += s * s }
        let rms = sqrt(sum / Float(n))
        let db = 20 * log10(max(rms, 0.000_01))           // -100...0
        onLevel?(max(0, min(1, (db + 55) / 50)))
    }

    static func recordingsDirectory() throws -> URL {
        let docs = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let dir = docs.appendingPathComponent("Nagrania", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func stamp(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return f.string(from: date)
    }
}

/// Konwersja dowolnego formatu mikrofonu do 16 kHz / mono / Int16 (wymagane przez Soniox).
final class PCM16Converter {
    private var converter: AVAudioConverter?
    private var inputFormat: AVAudioFormat?
    private let outFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!

    func convert(_ buffer: AVAudioPCMBuffer) -> Data? {
        if converter == nil || inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: outFormat)
            inputFormat = buffer.format
        }
        guard let converter else { return nil }

        let ratio = outFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 64)
        guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return nil }

        var consumed = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, inputStatus in
            if consumed {
                inputStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, out.frameLength > 0, let ch = out.int16ChannelData else { return nil }
        return Data(bytes: ch[0], count: Int(out.frameLength) * MemoryLayout<Int16>.size)
    }
}
