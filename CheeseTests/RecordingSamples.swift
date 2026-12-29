import AVFoundation
import CoreMedia
import ScreenCaptureKit
import Testing

/// Made-up frames and sound for the recording tests.
enum MadeUp {
    /// A detailed pattern that moves 4 px a frame: a whole number of pixels at half size too, so both
    /// sizes are equally easy to predict from the frame before.
    static func frame(_ index: Int) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary
        CVPixelBufferCreate(nil, 1280, 720, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attributes, &buffer)
        guard let buffer else { return nil }
        CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_P3_D65, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        for plane in 0..<2 {
            guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, plane) else { return nil }
            let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
            let bytes = base.assumingMemoryBound(to: UInt8.self)
            for y in 0..<CVPixelBufferGetHeightOfPlane(buffer, plane) {
                for x in 0..<stride {
                    bytes[y * stride + x] = plane == 0 ? UInt8(16 + ((x + index * 4) &* 31 ^ y &* 17) % 200) : 128
                }
            }
        }
        return buffer
    }

    /// 20 ms of a 440 Hz tone, only in the last channel, so a mix that ignores one channel is silent.
    static func sound(at time: CMTime, rate: Double, channels: Int) throws -> CMSampleBuffer {
        let count = Int(rate / 50)
        var samples = [Float](repeating: 0, count: count * channels)
        for index in 0..<count {
            samples[index * channels + channels - 1] = Float(sin(2 * .pi * 440 * (time.seconds + Double(index) / rate)) * 0.5)
        }
        let bytesPerFrame = UInt32(4 * channels)
        let description = AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: bytesPerFrame, mFramesPerPacket: 1, mBytesPerFrame: bytesPerFrame,
            mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 32, mReserved: 0
        )
        let data = samples.withUnsafeBytes { Data($0) }
        let block = try CMBlockBuffer(length: data.count)
        try data.withUnsafeBytes { try block.replaceDataBytes(with: $0) }
        return try CMSampleBuffer(
            dataBuffer: block, formatDescription: CMFormatDescription(audioStreamBasicDescription: description),
            numSamples: count, presentationTimeStamp: time, packetDescriptions: []
        )
    }

    /// The loudest sample of a track, 0…1.
    static func loudness(of track: AVAssetTrack, in asset: AVAsset) throws -> Float {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false,
        ])
        reader.add(output)
        reader.startReading()
        var peak: Float = 0
        while let sample = output.copyNextSampleBuffer() {
            guard let data = try sample.dataBuffer?.dataBytes() else { continue }
            data.withUnsafeBytes { peak = max(peak, $0.bindMemory(to: Float.self).map(abs).max() ?? 0) }
        }
        return peak
    }
    /// A plain grey picture, so a test can tell which frame a movie shows.
    static func plain(_ luma: UInt8) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary
        CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attributes, &buffer)
        guard let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        for plane in 0..<2 {
            let size = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane) * CVPixelBufferGetHeightOfPlane(buffer, plane)
            memset(CVPixelBufferGetBaseAddressOfPlane(buffer, plane), plane == 0 ? Int32(luma) : 128, size)
        }
        return buffer
    }

    /// A frame the way the stream delivers it.
    static func screenSample(_ frame: CVPixelBuffer, at time: CMTime, status: SCFrameStatus = .complete) throws -> CMSampleBuffer {
        let sample = try CMSampleBuffer(
            imageBuffer: frame, formatDescription: CMVideoFormatDescription(imageBuffer: frame),
            sampleTiming: CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: time, decodeTimeStamp: .invalid)
        )
        let attachments = try #require(CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [NSMutableDictionary])
        attachments.first?[SCStreamFrameInfo.status.rawValue] = status.rawValue
        return sample
    }
}
