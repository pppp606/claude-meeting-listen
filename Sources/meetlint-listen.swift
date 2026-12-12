// Captures the audio playing on this Mac (for example, the other participants in a meeting app) and the microphone,
// and transcribes both in real time with Apple's on-device speech recognition.
// The two are recognized separately: lines are labeled "others" (what plays on the Mac) and "me" (the microphone).
// Audio is not saved by default. Only finalized utterances are appended to a file, with timestamps.
// Usage: meetlint-listen [--out <file>] [--locale <id>] [--seconds <n>] [--no-mic] [--no-echo-cancellation]
//                       [--volatile] [--volatile-log] [--save-audio <file.caf>]
//        meetlint-listen --install-model [--locale <id>]
//        meetlint-listen --release-models
// --locale: language to transcribe, as a locale identifier (default: ja-JP if the Mac's language is Japanese, en-US otherwise).
// --no-mic: transcribe only what plays on the Mac.
// --no-echo-cancellation: read the microphone without voice processing. With speakers, the microphone then also
//   picks up the other participants.
// --volatile: print in-progress results. --volatile-log: also record them in the output file ("final": false).
// --save-audio: also save the captured audio (as converted for recognition). The microphone goes to <file>-mic.caf.
// --install-model: only get the speech model for the language ready (downloading it if it is not on this Mac), and end.
//   Prints nothing when it is ready already. Meetlint runs this at launch, so that the first meeting starts at once.
// --release-models: give back every speech model this tool has reserved, and end. macOS removes a model nobody
//   reserves when it needs the space; the next start reserves its language again (and downloads it if it is gone).
// MEETLINT_FAKE_MODEL_DOWNLOAD=1 (or =fail): before the real check, print the lines of a model download that takes
//   about ten seconds (or fails halfway), to see how the panel shows it. Nothing is downloaded.
// Stop with Ctrl+C. The first run asks for the "System Audio Recording" and "Microphone" permissions.
import AVFoundation
import AVFAudio
import CoreAudio
import CoreMedia
import Foundation
import Speech

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("Error: " + message + "\n").utf8))
    exit(1)
}

func check(_ status: OSStatus, _ what: String) {
    if status != noErr { fail("failed to \(what) (OSStatus \(status))") }
}

/// The audio tap and the aggregate device used to read from it.
final class SystemAudioTap {
    private(set) var tapID = AudioObjectID(kAudioObjectUnknown)
    private(set) var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private(set) var format: AVAudioFormat!

    func start(handler: @escaping (AVAudioPCMBuffer) -> Void) {
        // Capture the whole system output mixed down to mono. Playback is left untouched.
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        description.name = "meetlint-listen"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        check(AudioHardwareCreateProcessTap(description, &tapID), "create the audio tap")

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var streamDescription = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        check(AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &streamDescription), "read the tap format")
        guard let format = AVAudioFormat(streamDescription: &streamDescription) else { fail("cannot interpret the tap format") }
        self.format = format

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "meetlint-listen-tap",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &deviceID), "create the aggregate device")

        let queue = DispatchQueue(label: "meetlint-listen.tap")
        check(AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, queue) { _, input, _, _, _ in
            guard let source = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: input, deallocator: nil),
                  source.frameLength > 0,
                  let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: source.frameLength)
            else { return }
            copy.frameLength = source.frameLength
            let from = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: source.audioBufferList))
            let to = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
            for (a, b) in zip(from, to) {
                if let src = a.mData, let dst = b.mData { memcpy(dst, src, Int(min(a.mDataByteSize, b.mDataByteSize))) }
            }
            handler(copy)
        }, "register the audio reader")
        check(AudioDeviceStart(deviceID, procID), "start capturing audio")
    }

    func stop() {
        if let procID {
            AudioDeviceStop(deviceID, procID)
            AudioDeviceDestroyIOProcID(deviceID, procID)
        }
        if deviceID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(deviceID) }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
    }
}

/// The microphone, read through AVAudioEngine. With echo cancellation, the input goes through Apple's voice processing,
/// which removes what the Mac itself is playing from the microphone signal.
final class MicrophoneCapture {
    private let engine = AVAudioEngine()

    func start(echoCancellation: Bool, handler: @escaping (AVAudioPCMBuffer) -> Void) throws {
        let input = engine.inputNode
        if echoCancellation {
            try input.setVoiceProcessingEnabled(true)
            // Voice processing lowers the volume of other audio by default. Keep that to the minimum.
            input.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
        }
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              let mono = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1)
        else { throw NSError(domain: "meetlint-listen", code: 1, userInfo: [NSLocalizedDescriptionKey: "no input device"]) }
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate * 0.1), format: format) { buffer, _ in
            // Voice processing can deliver several channels. The first one carries the voice.
            guard let source = buffer.floatChannelData?[0], buffer.frameLength > 0,
                  let copy = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: buffer.frameLength),
                  let destination = copy.floatChannelData?[0]
            else { return }
            copy.frameLength = buffer.frameLength
            memcpy(destination, source, Int(buffer.frameLength) * MemoryLayout<Float>.size)
            handler(copy)
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
}

/// Where results go: the JSONL file and the screen. Two recognizers write here, so writes are serialized.
final class Output: @unchecked Sendable {
    private let handle: FileHandle
    private let lock = NSLock()
    let started = Date()

    init(handle: FileHandle) { self.handle = handle }

    func write(record: [String: Any], line: String?) {
        lock.lock()
        defer { lock.unlock() }
        if let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) {
            handle.write(data + Data("\n".utf8))
        }
        if let line { print(line) }
    }

    func close() { try? handle.close() }
}

/// One recognition pipeline: audio buffers from one source in, transcribed utterances out.
/// `feed` is called from that source's audio thread only.
final class Recognizer: @unchecked Sendable {
    let speaker: String
    private let transcriber: SpeechTranscriber
    private let analyzer: SpeechAnalyzer
    private let format: AVAudioFormat
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private let inputs: AsyncStream<AnalyzerInput>
    private var converter: AVAudioConverter?
    private var audioFile: AVAudioFile?
    private var reader: Task<Void, Error>?
    private(set) var receivedBuffers = 0
    private(set) var peak: Float = 0

    init(speaker: String, locale: Locale, format: AVAudioFormat, audioPath: String?) throws {
        self.speaker = speaker
        self.format = format
        transcriber = SpeechTranscriber(
            locale: locale, transcriptionOptions: [],
            reportingOptions: [.volatileResults, .fastResults],
            attributeOptions: [.audioTimeRange, .transcriptionConfidence]
        )
        analyzer = SpeechAnalyzer(modules: [transcriber])
        (inputs, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        if let audioPath {
            try? FileManager.default.createDirectory(
                atPath: (audioPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true
            )
            // Like --out, never overwrites a file already there.
            guard !FileManager.default.fileExists(atPath: audioPath) else { fail("\(audioPath) exists already") }
            audioFile = try AVAudioFile(
                forWriting: URL(fileURLWithPath: audioPath), settings: format.settings,
                commonFormat: format.commonFormat, interleaved: format.isInterleaved
            )
            print("Saving audio (\(speaker)): \(audioPath)")
        }
    }

    func start(output: Output, showVolatile: Bool, logVolatile: Bool) async throws {
        let transcriber = self.transcriber
        let speaker = self.speaker
        reader = Task {
            for try await result in transcriber.results {
                let text = String(result.text.characters)
                let received = Date().timeIntervalSince(output.started)
                var record: [String: Any] = [
                    "speaker": speaker, "final": result.isFinal, "receivedAt": received,
                    "audioStart": result.range.start.seconds, "audioEnd": result.range.end.seconds, "text": text,
                ]
                guard result.isFinal else {
                    if showVolatile { print("  … \(speaker): \(text)") }
                    if logVolatile { output.write(record: record, line: nil) }
                    continue
                }
                var lowConfidence: [[String: Any]] = []
                for run in result.text.runs {
                    if let confidence = run.transcriptionConfidence, confidence < 0.8 {
                        lowConfidence.append(["text": String(result.text[run.range].characters), "confidence": confidence])
                    }
                }
                record["lowConfidence"] = lowConfidence
                output.write(record: record, line: String(
                    format: "[%@ %.1f-%.1f recv %.1fs] %@", speaker, result.range.start.seconds, result.range.end.seconds, received, text
                ))
            }
        }
        try await analyzer.start(inputSequence: inputs)
    }

    func feed(_ buffer: AVAudioPCMBuffer) {
        receivedBuffers += 1
        if converter == nil { converter = AVAudioConverter(from: buffer.format, to: format) }
        guard let converter else { return }
        if let samples = buffer.floatChannelData?[0] {
            for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(samples[i])) }
        }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
        var consumed = false
        var error: NSError?
        converter.convert(to: converted, error: &error) { _, status in
            if consumed { status.pointee = .noDataNow; return nil }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        if error == nil, converted.frameLength > 0 {
            try? audioFile?.write(from: converted)
            continuation.yield(AnalyzerInput(buffer: converted))
        }
    }

    /// Call after the audio source has stopped.
    func finish() async throws {
        audioFile = nil  // closes the file
        continuation.finish()
        guard receivedBuffers > 0 else {
            // An analyzer that never received audio does not return from finishing, so leave it and stop reading.
            reader?.cancel()
            return
        }
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        try await reader?.value
    }
}

/// What Ctrl+C does. Until capture starts it ends the process; after that it finalizes the utterances in progress first.
final class StopSignal: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: () -> Void = {
        print("Stopped before capturing anything.")
        exit(0)
    }

    func onStop(_ handler: @escaping () -> Void) {
        lock.lock(); self.handler = handler; lock.unlock()
    }

    func fire() {
        lock.lock(); let handler = self.handler; lock.unlock()
        handler()
    }
}

func sameLocale(_ a: Locale, _ b: Locale) -> Bool {
    a.identifier(.bcp47) == b.identifier(.bcp47)
}

let stoppedDownloading = "Stopped while downloading the speech recognition model. macOS may finish the download on its own; if not, it continues on the next start."

/// MEETLINT_FAKE_MODEL_DOWNLOAD: the lines of a download, without one.
func fakeDownload(localeID: String, failing: Bool, stop: StopSignal) async {
    stop.onStop {
        print(stoppedDownloading)
        exit(0)
    }
    print("Downloading the speech recognition model for \(localeID) (first run only) …")
    for percent in stride(from: 0, through: 100, by: 10) {
        if failing && percent == 50 {
            fail("could not download the speech recognition model for \(localeID): a made-up failure (MEETLINT_FAKE_MODEL_DOWNLOAD=fail)")
        }
        print("Downloading: \(percent)%")
        try? await Task.sleep(for: .seconds(1))
    }
    print("Installed the speech recognition model for \(localeID)")
    stop.onStop {
        print("Stopped before capturing anything.")
        exit(0)
    }
}

/// --release-models: give back every reservation, so that macOS may remove the models.
func releaseModels() async -> Never {
    let reserved = await AssetInventory.reservedLocales
    if reserved.isEmpty {
        print("No speech models are reserved by this tool.")
        exit(0)
    }
    for locale in reserved {
        let released = await AssetInventory.release(reservedLocale: locale)
        print("\(released ? "Released" : "Could not release") the speech model for \(locale.identifier(.bcp47))")
    }
    print("macOS removes them when it needs the space. The next start reserves its language again.")
    exit(0)
}

/// The transcription model is not the one System Settings installs for dictation.
/// It can only be installed through AssetInventory, so download it here on first use.
/// Decide only from the status: SpeechTranscriber.installedLocales can list a locale whose model is gone.
func installModel(for module: SpeechTranscriber, locale: Locale, localeID: String, stop: StopSignal) async throws {
    if let fake = ProcessInfo.processInfo.environment["MEETLINT_FAKE_MODEL_DOWNLOAD"], !fake.isEmpty {
        await fakeDownload(localeID: localeID, failing: fake == "fail", stop: stop)
    }
    if await AssetInventory.status(forModules: [module]) == .installed { return }
    var request = try await AssetInventory.assetInstallationRequest(supporting: [module])
    if request == nil, await AssetInventory.status(forModules: [module]) != .installed {
        // No request although the model is missing: the locale is reserved but its model is gone,
        // or every reservation is taken. Release this locale's reservation and ask again.
        for reserved in await AssetInventory.reservedLocales where sameLocale(reserved, locale) {
            await AssetInventory.release(reservedLocale: reserved)
        }
        request = try await AssetInventory.assetInstallationRequest(supporting: [module])
    }
    guard let request else {
        if await AssetInventory.status(forModules: [module]) == .installed { return }
        let reserved = await AssetInventory.reservedLocales
        var message = "could not download the speech recognition model for \(localeID): macOS did not offer a download."
        if reserved.count >= AssetInventory.maximumReservedLocales {
            let names = reserved.map { $0.identifier(.bcp47) }.joined(separator: ", ")
            message += " This tool already holds the most speech models it can (\(names)); use one of those with --locale."
        } else {
            message += " Try again later, or restart the Mac."
        }
        fail(message)
    }

    print("Downloading the speech recognition model for \(localeID) (first run only) …")
    let progress = request.progress
    let download = Task { try await request.downloadAndInstall() }
    stop.onStop {
        // Ctrl+C during the download: cancel it and end.
        progress.cancel()
        download.cancel()
        print(stoppedDownloading)
        exit(0)
    }
    let report = Task {
        var last = -10   // so that 0% is printed too
        while !Task.isCancelled {
            let percent = Int(progress.fractionCompleted * 100)
            if percent / 10 != last / 10 { print("Downloading: \(percent)%"); last = percent }
            try? await Task.sleep(for: .seconds(1))
        }
    }
    defer { report.cancel() }
    do {
        try await download.value
    } catch {
        fail("could not download the speech recognition model for \(localeID): \(error)")
    }
    stop.onStop {
        print("Stopped before capturing anything.")
        exit(0)
    }
    print("Installed the speech recognition model for \(localeID)")
}

@main
struct MeetingListen {
    static func main() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        umask(0o077)   // transcripts and saved audio are for this user only
        let knownFlags: Set<String> = ["--volatile", "--volatile-log", "--no-mic", "--no-echo-cancellation", "--release-models", "--install-model"]
        var options: [String: String] = [:]
        var flags: Set<String> = []
        var iterator = CommandLine.arguments.dropFirst().makeIterator()
        while let argument = iterator.next() {
            if knownFlags.contains(argument) { flags.insert(String(argument.dropFirst(2))) } else if argument.hasPrefix("--"), let value = iterator.next() {
                options[String(argument.dropFirst(2))] = value
            } else { fail("unknown argument: \(argument)") }
        }
        if flags.contains("release-models") { await releaseModels() }
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        let outPath = options["out"] ?? "transcripts/\(stamp.string(from: Date())).jsonl"
        let seconds = options["seconds"].flatMap(Double.init)
        // Default: the Mac's language if it is Japanese, English otherwise.
        let localeID = options["locale"] ?? ((Locale.preferredLanguages.first ?? "").hasPrefix("ja") ? "ja-JP" : "en-US")

        // Handle Ctrl+C from the start: until capture begins (for example during the model download) it ends the process.
        signal(SIGINT, SIG_IGN)
        let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        let stop = StopSignal()
        interrupt.setEventHandler { stop.fire() }
        interrupt.resume()

        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: localeID)) else {
            fail("SpeechTranscriber does not support the locale \(localeID)")
        }
        do {
            let probe = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [])
            try await installModel(for: probe, locale: locale, localeID: localeID, stop: stop)
            if flags.contains("install-model") { exit(0) }
            guard let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [probe]) else {
                fail("cannot determine the audio format the recognizer accepts")
            }

            try? FileManager.default.createDirectory(
                atPath: (outPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true
            )
            // A new file only: --out never overwrites something already there.
            let created = open(outPath, O_WRONLY | O_CREAT | O_EXCL, 0o600)
            guard created >= 0 else { fail("cannot create \(outPath) (it may exist already)") }
            close(created)
            guard let handle = FileHandle(forWritingAtPath: outPath) else { fail("cannot write to \(outPath)") }
            let output = Output(handle: handle)
            let showVolatile = flags.contains("volatile")
            let logVolatile = flags.contains("volatile-log")

            // What plays on the Mac
            let audioPath = options["save-audio"]
            let others = try Recognizer(speaker: "others", locale: locale, format: analyzerFormat, audioPath: audioPath)
            try await others.start(output: output, showVolatile: showVolatile, logVolatile: logVolatile)
            let tap = SystemAudioTap()
            tap.start { others.feed($0) }
            print("Capturing: \(tap.format.sampleRate) Hz, \(tap.format.channelCount) ch -> \(analyzerFormat.sampleRate) Hz for recognition (\(localeID))")

            // The microphone
            var me: Recognizer?
            let microphone = MicrophoneCapture()
            if !flags.contains("no-mic") {
                if await AVCaptureDevice.requestAccess(for: .audio) {
                    let echoCancellation = !flags.contains("no-echo-cancellation")
                    let micPath = audioPath.map { ($0 as NSString).deletingPathExtension + "-mic." + ($0 as NSString).pathExtension }
                    let recognizer = try Recognizer(speaker: "me", locale: locale, format: analyzerFormat, audioPath: micPath)
                    do {
                        try microphone.start(echoCancellation: echoCancellation) { recognizer.feed($0) }
                        try await recognizer.start(output: output, showVolatile: showVolatile, logVolatile: logVolatile)
                        me = recognizer
                        print("Microphone: on, echo cancellation \(echoCancellation ? "on" : "off")")
                    } catch {
                        microphone.stop()
                        print("Warning: cannot read the microphone (\(error.localizedDescription)). Transcribing only what plays on the Mac.")
                    }
                } else {
                    print("Warning: no Microphone permission for this terminal. Transcribing only what plays on the Mac.")
                }
            } else {
                print("Microphone: off")
            }
            print("Output: \(outPath) (Ctrl+C to stop)")

            // Without the System Audio Recording permission the tap delivers nothing but zeros, and no error.
            // Say so early instead of only when stopping.
            Task {
                try? await Task.sleep(for: .seconds(30))
                if others.peak == 0 {
                    print("Warning: no sound from the Mac in the first 30 seconds. If something is playing, the System Audio Recording permission is probably missing.")
                }
            }

            let (stops, stopContinuation) = AsyncStream<Void>.makeStream()
            stop.onStop { stopContinuation.yield() }
            if let seconds {
                Task { try? await Task.sleep(for: .seconds(seconds)); stopContinuation.yield() }
            }
            for await _ in stops { break }

            tap.stop()
            if me != nil { microphone.stop() }
            try await others.finish()
            try await me?.finish()
            output.close()

            var levels = [String(format: "others %.3f", others.peak)]
            if let me { levels.append(String(format: "me %.3f", me.peak)) }
            var note = ""
            if others.receivedBuffers == 0 {
                note = " (nothing played on the Mac, or the System Audio Recording permission is missing)"
            }
            print("Stopped. Peak input level: " + levels.joined(separator: ", ") + note)
        } catch {
            fail("\(type(of: error)): \(error)")
        }
    }
}
