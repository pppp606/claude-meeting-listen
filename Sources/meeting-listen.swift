// Mac 内で鳴っている音声（会議アプリの相手の声など）を取り込み、Apple の音声認識でリアルタイムに文字起こしする。
// 既定では音声を保存しない。確定した文字起こしだけを、時刻つきでファイルに追記する。
// --save-audio <ファイル.caf> を付けたときだけ、取り込んだ音声（認識用に変換したもの）を保存する。
// 使い方: meeting-listen [--out <出力ファイル>] [--seconds <秒数>] [--volatile] [--volatile-log] [--save-audio <ファイル.caf>]
// --volatile: 暫定の結果を画面に表示する。--volatile-log: 暫定の結果も出力ファイルに記録する（"final": false）。
// 終了は Ctrl+C。初回は「システムオーディオの録音」の許可を求められる。
import AVFAudio
import CoreAudio
import CoreMedia
import Foundation
import Speech

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func check(_ status: OSStatus, _ what: String) {
    if status != noErr { fail("\(what) に失敗しました（OSStatus \(status)）") }
}

/// 音声の取り込み口（タップ）と、それを読むための集約デバイス。
final class SystemAudioTap {
    private(set) var tapID = AudioObjectID(kAudioObjectUnknown)
    private(set) var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private(set) var format: AVAudioFormat!

    func start(handler: @escaping (AVAudioPCMBuffer) -> Void) {
        // Mac 全体の出力をモノラルにまとめて取り込む。元の音はそのまま鳴らす。
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        description.name = "meeting-listen"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        check(AudioHardwareCreateProcessTap(description, &tapID), "音声の取り込み口の作成")

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var streamDescription = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        check(AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &streamDescription), "音声の形式の取得")
        guard let format = AVAudioFormat(streamDescription: &streamDescription) else { fail("音声の形式を解釈できません") }
        self.format = format

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "meeting-listen-tap",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &deviceID), "集約デバイスの作成")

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
        }, "音声の読み取りの登録")
        check(AudioDeviceStart(deviceID, procID), "音声の取り込みの開始")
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
            } else { fail("不明な引数: \(argument)") }
        }
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        let outPath = options["out"] ?? "transcripts/\(stamp.string(from: Date())).jsonl"
        let seconds = options["seconds"].flatMap(Double.init)

        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "ja-JP")) else {
            fail("日本語は SpeechTranscriber の対応言語にありません")
        }
        let transcriber = SpeechTranscriber(
            locale: locale, transcriptionOptions: [],
            reportingOptions: [.volatileResults, .fastResults],
            attributeOptions: [.audioTimeRange, .transcriptionConfidence]
        )
        do {
            if try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) != nil {
                fail("日本語の音声認識モデルのダウンロードが必要です。")
            }
            guard let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
                fail("音声認識が受け付ける音声の形式を取得できません")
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
                print("音声を保存します: \(audioPath)")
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
            print("取り込み中: \(tap.format.sampleRate)Hz \(tap.format.channelCount)ch → 認識用 \(analyzerFormat.sampleRate)Hz")
            print("出力: \(outPath)（Ctrl+C で終了）")

            try? FileManager.default.createDirectory(
                atPath: (outPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true
            )
            FileManager.default.createFile(atPath: outPath, contents: nil)
            guard let handle = FileHandle(forWritingAtPath: outPath) else { fail("書き込めません: \(outPath)") }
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
                    print(String(format: "[%.1f-%.1f 受信%.1fs] %@", result.range.start.seconds, result.range.end.seconds,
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
            audioFile = nil  // ファイルを閉じる
            if receivedBuffers == 0 {
                // 音が一度も鳴らないと音声は届かない。そのまま認識の終了処理を呼ぶと返ってこないので、ここで終える
                print("終了。音声は一度も届きませんでした（音が鳴っていないか、「システムオーディオの録音」の許可がありません）")
                exit(0)
            }
            continuation.finish()
            try await analyzer.finalizeAndFinishThroughEndOfInput()
            _ = try await reader.value
            try? handle.close()
            print(String(format: "終了。入力の最大振幅: %.3f%@", peak, peak == 0 ? "（無音。許可がないか、音が鳴っていません）" : ""))
        } catch {
            fail("失敗: \(type(of: error)): \(error)")
        }
    }
}
