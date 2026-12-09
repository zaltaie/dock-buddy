// Records one display to a .mov with ScreenCaptureKit, optionally only one app's windows.
//   record <displayID> <out.mov> [--pid N] [--fps 60] [--cursor] [--bg RRGGBB] [--seconds N]
// With --pid, only that app's windows are drawn (on the --bg color). Stops on SIGINT/SIGTERM,
// after --seconds, or when "<out.mov>.stop" appears. Prints the wall-clock time of the first frame.
import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit

var args = Array(CommandLine.arguments.dropFirst())
func flag(_ name: String) -> Bool {
    if let i = args.firstIndex(of: name) { args.remove(at: i); return true }
    return false
}
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let value = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return value
}
let pid = option("--pid").flatMap { pid_t($0) }
let fps = option("--fps").flatMap { Int32($0) } ?? 60
let seconds = option("--seconds").flatMap { Double($0) }
let bgHex = option("--bg") ?? "000000"
let cursor = flag("--cursor")
let hideOthers = flag("--hide-others")
let keep = Set((option("--keep") ?? "").split(separator: ",").map(String.init))
guard args.count == 2, let displayID = UInt32(args[0]) else {
    FileHandle.standardError.write("record <displayID> <out.mov> [--pid N] [--fps 60] [--cursor] [--bg RRGGBB] [--seconds N]\n".data(using: .utf8)!)
    exit(1)
}
let outURL = URL(fileURLWithPath: args[1])
let stopURL = URL(fileURLWithPath: args[1] + ".stop")
try? FileManager.default.removeItem(at: outURL)
try? FileManager.default.removeItem(at: stopURL)

func color(_ hex: String) -> CGColor {
    let v = UInt32(hex, radix: 16) ?? 0
    return CGColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255,
                   blue: CGFloat(v & 255) / 255, alpha: 1)
}

final class Recorder: NSObject, SCStreamOutput, SCStreamDelegate {
    let writer: AVAssetWriter
    let input: AVAssetWriterInput
    var started = false
    var frames = 0
    var stream: SCStream?
    let lock = NSLock()

    init(url: URL, width: Int, height: Int) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 80_000_000,
                AVVideoExpectedSourceFrameRateKey: 60,
                AVVideoMaxKeyFrameIntervalKey: 30,
            ],
        ])
        input.expectsMediaDataInRealTime = true
        writer.add(input)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sb.isValid,
              let info = (CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
        lock.lock(); defer { lock.unlock() }
        if !started {
            guard writer.startWriting() else { return }
            writer.startSession(atSourceTime: sb.presentationTimeStamp)
            started = true
            // The frame's time is on the host clock; say what wall-clock moment that was.
            let host = CMClockGetTime(CMClockGetHostTimeClock())
            let age = CMTimeGetSeconds(CMTimeSubtract(host, sb.presentationTimeStamp))
            print(String(format: "first_frame_unix %.4f", Date().timeIntervalSince1970 - age))
            fflush(stdout)
        }
        if input.isReadyForMoreMediaData, input.append(sb) { frames += 1 }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        FileHandle.standardError.write("stream stopped: \(error)\n".data(using: .utf8)!)
        finish()
    }

    func finish() {
        lock.lock()
        let wasStarted = started
        started = false
        lock.unlock()
        guard wasStarted else { exit(2) }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        print("frames \(frames) status \(writer.status.rawValue)")
        exit(writer.status == .completed ? 0 : 3)
    }
}

var recorder: Recorder?
// SCStreamConfiguration doesn't retain its background color, so keep it alive here.
let background = color(bgHex)

Task {
    do {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            FileHandle.standardError.write("no display \(displayID)\n".data(using: .utf8)!); exit(1)
        }
        let filter: SCContentFilter
        if let pid, hideOthers {
            // The whole display, with every other app's windows left out (their menu bar icons too).
            // Unlike a filter that names the app, this doesn't put the purple sharing pill on its windows.
            let others = content.applications.filter { $0.processID != pid && !keep.contains($0.bundleIdentifier) }
            filter = SCContentFilter(display: display, excludingApplications: others, exceptingWindows: [])
        } else if let pid {
            guard let app = content.applications.first(where: { $0.processID == pid }) else {
                FileHandle.standardError.write("no app with pid \(pid)\n".data(using: .utf8)!); exit(1)
            }
            filter = SCContentFilter(display: display, including: [app], exceptingWindows: [])
        } else {
            filter = SCContentFilter(display: display, excludingWindows: [])
        }
        let mode = CGDisplayCopyDisplayMode(displayID)
        let width = mode?.pixelWidth ?? display.width
        let height = mode?.pixelHeight ?? display.height
        let config = SCStreamConfiguration()
        config.width = width
        config.height = height
        config.minimumFrameInterval = CMTime(value: 1, timescale: fps)
        config.showsCursor = cursor
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB
        config.backgroundColor = background
        config.queueDepth = 8
        config.capturesAudio = false
        let r = try Recorder(url: outURL, width: width, height: height)
        recorder = r
        let stream = SCStream(filter: filter, configuration: config, delegate: r)
        try stream.addStreamOutput(r, type: .screen, sampleHandlerQueue: DispatchQueue(label: "frames"))
        r.stream = stream
        try await stream.startCapture()
        print("recording \(width)x\(height) at \(fps) fps"); fflush(stdout)
    } catch {
        FileHandle.standardError.write("failed: \(error)\n".data(using: .utf8)!); exit(1)
    }
}

func stop() {
    Task {
        try? await recorder?.stream?.stopCapture()
        recorder?.finish()
        exit(2)
    }
}
signal(SIGINT, SIG_IGN); signal(SIGTERM, SIG_IGN)
let sigint = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
sigint.setEventHandler { stop() }; sigint.resume()
let sigterm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
sigterm.setEventHandler { stop() }; sigterm.resume()
let poll = DispatchSource.makeTimerSource(queue: .main)
poll.schedule(deadline: .now() + 0.2, repeating: 0.1)
poll.setEventHandler { if FileManager.default.fileExists(atPath: stopURL.path) { try? FileManager.default.removeItem(at: stopURL); stop() } }
poll.resume()
if let seconds { DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { stop() } }
dispatchMain()
