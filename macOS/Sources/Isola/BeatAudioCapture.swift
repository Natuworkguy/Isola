import Foundation
import ScreenCaptureKit
import CoreMedia
import AVFoundation

/// Audio only. No screen output is registered, microphone capture is never enabled.
final class BeatAudioCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    var onBeat: ((Double, Double) -> Void)?
    var onStatus: ((String, Bool) -> Void)?
    private var stream: SCStream?
    private var task: Task<Void, Never>?
    private var cancelled = false
    private let queue = DispatchQueue(label: "isola.beat.audio")
    private var leftDetector = BeatDetector()
    private var rightDetector = BeatDetector()

    func start() {
        task = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard !cancelled, let display = content.displays.first else { return }
                let config = SCStreamConfiguration()
                config.width = 2
                config.height = 2
                config.minimumFrameInterval = CMTime(seconds: 1, preferredTimescale: 1)
                config.capturesAudio = true
                config.sampleRate = 48000
                config.channelCount = 2
                config.excludesCurrentProcessAudio = true
                let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
                let stream = SCStream(filter: filter, configuration: config, delegate: self)
                try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
                self.stream = stream
                try await stream.startCapture()
                if cancelled { try? await stream.stopCapture(); return }
                onStatus?("Listening for beats · audio stays on this Mac", false)
            } catch {
                if !cancelled { onStatus?("Audio unavailable: \(error.localizedDescription)", true) }
            }
        }
    }

    func stop() {
        cancelled = true
        task?.cancel()
        let old = stream
        stream = nil
        Task { try? await old?.stopCapture() }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.cancelled else { return }
            self.onStatus?("Audio stopped: \(error.localizedDescription)", true)
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid,
              let description = sampleBuffer.formatDescription,
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description),
              asbd.pointee.mFormatID == kAudioFormatLinearPCM,
              asbd.pointee.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              asbd.pointee.mBitsPerChannel == 32 else { return }
        var retained: CMBlockBuffer?
        let list = AudioBufferList.allocate(maximumBuffers: 2)
        defer { list.unsafeMutablePointer.deallocate() }
        let result = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(sampleBuffer,
            bufferListSizeNeededOut: nil, bufferListOut: list.unsafeMutablePointer,
            bufferListSize: MemoryLayout<AudioBufferList>.size + MemoryLayout<AudioBuffer>.size,
            blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
            flags: UInt32(kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment),
            blockBufferOut: &retained)
        guard result == noErr, let data = list[0].mData else { return }
        let planar = asbd.pointee.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
        let channels = Int(asbd.pointee.mChannelsPerFrame)
        guard channels > 0 else { return }
        let left = data.assumingMemoryBound(to: Float.self)
        let right = planar && list.count > 1 ? list[1].mData?.assumingMemoryBound(to: Float.self) : nil
        let count = Int(list[0].mDataByteSize) / 4 / (planar ? 1 : channels)
        var leftBeat = 0.0, rightBeat = 0.0
        for i in 0..<count {
            let l = Double(left[planar ? i : i * channels])
            let r = planar ? Double(right?[i] ?? Float(l)) : Double(left[i * channels + (channels > 1 ? 1 : 0)])
            leftBeat = max(leftBeat, leftDetector.add(l, sampleRate: asbd.pointee.mSampleRate) ?? 0)
            rightBeat = max(rightBeat, rightDetector.add(r, sampleRate: asbd.pointee.mSampleRate) ?? 0)
        }
        if leftBeat > 0 || rightBeat > 0 {
            let beat = (leftBeat, rightBeat)
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.cancelled else { return }
                self.onBeat?(beat.0, beat.1)
            }
        }
    }
}
