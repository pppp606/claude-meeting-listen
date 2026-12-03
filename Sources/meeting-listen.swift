// Captures the audio playing on this Mac (for example, the other participants in a meeting app)
// and transcribes it in real time with Apple's on-device speech recognition.
// Audio is not saved by default. Only finalized utterances are appended to a file, with timestamps.
// Usage: meeting-listen [--out <file>] [--locale <id>] [--seconds <n>] [--volatile] [--volatile-log] [--save-audio <file.caf>]
// --locale: language to transcribe, as a locale identifier (default: ja-JP).
// --volatile: print in-progress results. --volatile-log: also record them in the output file ("final": false).
// --save-audio: also save the captured audio (as converted for recognition).
// Stop with Ctrl+C. The first run asks for the "System Audio Recording" permission.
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
        description.name = "meeting-listen"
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
            kAudioAggregateDeviceNameKey: "meeting-listen-tap",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &deviceID), "create the aggregate device")

        let queue = DispatchQueue(label: "meeting-listen.tap")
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

@main
struct TranscribeSystemAudio {
    static func main() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        var options: [String: String] = [:]
        var flags: Set<String> = []
        var iterator = CommandLine.arguments.dropFirst().makeIterator()
        while let argument = iterator.next() {
            if argument == "--volatile" || argument == "--volatile-log" { flags.insert(String(argument.dropFirst(2))) } else if argument.hasPrefix("--"), let value = iterator.next() {
                options[String(argument.dropFirst(2))] = value
            } else { fail("unknown argument: \(argument)") }
        }
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        let outPath = options["out"] ?? "transcripts/\(stamp.string(from: Date())).jsonl"
        let seconds = options["seconds"].flatMap(Double.init)
        let localeID = options["locale"] ?? "ja-JP"

        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: localeID)) else {
            fail("SpeechTranscriber does not support the locale \(localeID)")
        }
        let transcriber = SpeechTranscriber(
            locale: locale, transcriptionOptions: [],
            reportingOptions: [.volatileResults, .fastResults],
            attributeOptions: [.audioTimeRange, .transcriptionConfidence]
        )
        do {
            if try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) != nil {
                fail("the speech recognition model for \(localeID) is not installed; download it first")
            }
            guard let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
                fail("cannot determine the audio format the recognizer accepts")
            }

            let (inputs, continuation) = AsyncStream<AnalyzerInput>.makeStream()
            nonisolated(unsafe) var audioFile: AVAudioFile?
            if let audioPath = options["save-audio"] {
                try? FileManager.default.createDirectory(
                    atPath: (audioPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true
                )
                audioFile = try AVAudioFile(
                    forWriting: URL(fileURLWithPath: audioPath), settings: analyzerFormat.settings,
                    commonFormat: analyzerFormat.commonFormat, interleaved: analyzerFormat.isInterleaved
                )
                print("Saving audio: \(audioPath)")
            }
            let tap = SystemAudioTap()
            nonisolated(unsafe) var converter: AVAudioConverter?
            nonisolated(unsafe) var peak: Float = 0
            nonisolated(unsafe) var receivedBuffers = 0
            tap.start { buffer in
                receivedBuffers += 1
                if converter == nil { converter = AVAudioConverter(from: buffer.format, to: analyzerFormat) }
                guard let converter else { return }
                if let samples = buffer.floatChannelData?[0] {
                    for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(samples[i])) }
                }
                let ratio = analyzerFormat.sampleRate / buffer.format.sampleRate
                let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
                guard let output = AVAudioPCMBuffer(pcmFormat: analyzerFormat, frameCapacity: capacity) else { return }
                nonisolated(unsafe) var consumed = false
                var error: NSError?
                converter.convert(to: output, error: &error) { _, status in
                    if consumed { status.pointee = .noDataNow; return nil }
                    consumed = true
                    status.pointee = .haveData
                    return buffer
                }
                if error == nil, output.frameLength > 0 {
                    try? audioFile?.write(from: output)
                    continuation.yield(AnalyzerInput(buffer: output))
                }
            }
            print("Capturing: \(tap.format.sampleRate) Hz, \(tap.format.channelCount) ch -> \(analyzerFormat.sampleRate) Hz for recognition (\(localeID))")
            print("Output: \(outPath) (Ctrl+C to stop)")

            try? FileManager.default.createDirectory(
                atPath: (outPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true
            )
            FileManager.default.createFile(atPath: outPath, contents: nil)
            guard let handle = FileHandle(forWritingAtPath: outPath) else { fail("cannot write to \(outPath)") }
            let showVolatile = flags.contains("volatile")
            let logVolatile = flags.contains("volatile-log")
            let started = Date()

            let reader = Task {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    guard result.isFinal else {
                        if showVolatile { print("  … \(text)") }
                        if logVolatile {
                            let record: [String: Any] = [
                                "final": false, "receivedAt": Date().timeIntervalSince(started),
                                "audioStart": result.range.start.seconds, "audioEnd": result.range.end.seconds, "text": text,
                            ]
                            if let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) {
                                handle.write(data + Data("\n".utf8))
                            }
                        }
                        continue
                    }
                    var lowConfidence: [[String: Any]] = []
                    for run in result.text.runs {
                        if let confidence = run.transcriptionConfidence, confidence < 0.8 {
                            lowConfidence.append(["text": String(result.text[run.range].characters), "confidence": confidence])
                        }
                    }
                    let record: [String: Any] = [
                        "final": true, "receivedAt": Date().timeIntervalSince(started),
                        "audioStart": result.range.start.seconds, "audioEnd": result.range.end.seconds,
                        "text": text, "lowConfidence": lowConfidence,
                    ]
                    if let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) {
                        handle.write(data + Data("\n".utf8))
                    }
                    print(String(format: "[%.1f-%.1f recv %.1fs] %@", result.range.start.seconds, result.range.end.seconds,
                                 Date().timeIntervalSince(started), text))
                }
            }

            let analyzer = SpeechAnalyzer(modules: [transcriber])
            try await analyzer.start(inputSequence: inputs)

            signal(SIGINT, SIG_IGN)
            let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
            let (stops, stopContinuation) = AsyncStream<Void>.makeStream()
            interrupt.setEventHandler { stopContinuation.yield() }
            interrupt.resume()
            if let seconds {
                Task { try? await Task.sleep(for: .seconds(seconds)); stopContinuation.yield() }
            }
            for await _ in stops { break }

            tap.stop()
            audioFile = nil  // closes the file
            if receivedBuffers == 0 {
                // No buffers arrive if nothing ever played. Finalizing the analyzer then never returns, so stop here.
                print("Stopped. No audio was received (nothing was playing, or the System Audio Recording permission is missing).")
                exit(0)
            }
            continuation.finish()
            try await analyzer.finalizeAndFinishThroughEndOfInput()
            _ = try await reader.value
            try? handle.close()
            print(String(format: "Stopped. Peak input level: %.3f%@", peak, peak == 0 ? " (silence: nothing was playing, or the permission is missing)" : ""))
        } catch {
            fail("\(type(of: error)): \(error)")
        }
    }
}
