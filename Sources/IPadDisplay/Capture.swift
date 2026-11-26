import Foundation
import ScreenCaptureKit
import CoreMedia
import CoreVideo

enum CaptureError: Error, CustomStringConvertible {
    case displayNotFound
    var description: String { "ScreenCaptureKit cannot see the virtual display." }
}

/// Captures the virtual display. ScreenCaptureKit only delivers complete frames when something changed.
final class Capture: NSObject, SCStreamOutput, SCStreamDelegate {
    private let displayID: CGDirectDisplayID
    private var pointsWide: Int
    private var pointsHigh: Int
    private var stream: SCStream?
    private let outputQueue = DispatchQueue(label: "capture.output")
    private let onFrame: (CVPixelBuffer) -> Void

    init(displayID: CGDirectDisplayID, pointsWide: Int, pointsHigh: Int, onFrame: @escaping (CVPixelBuffer) -> Void) {
        self.displayID = displayID
        self.pointsWide = pointsWide
        self.pointsHigh = pointsHigh
        self.onFrame = onFrame
    }

    private func configuration(scale: Int, fps: Int) -> SCStreamConfiguration {
        let c = SCStreamConfiguration()
        c.width = pointsWide * scale
        c.height = pointsHigh * scale
        c.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
        c.pixelFormat = kCVPixelFormatType_32BGRA
        c.colorSpaceName = CGColorSpace.sRGB
        c.showsCursor = true
        c.queueDepth = 6
        return c
    }

    private func filter() async throws -> SCContentFilter {
        // A freshly created or resized display can take a moment to show up.
        for _ in 0..<40 {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            if let d = content.displays.first(where: { $0.displayID == displayID }) {
                return SCContentFilter(display: d, excludingWindows: [])
            }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        throw CaptureError.displayNotFound
    }

    func start(scale: Int, fps: Int) async throws {
        let filter = try await filter()
        let stream = SCStream(filter: filter, configuration: configuration(scale: scale, fps: fps), delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: outputQueue)
        try await stream.startCapture()
        self.stream = stream
    }

    func update(scale: Int, fps: Int) async throws {
        try await stream?.updateConfiguration(configuration(scale: scale, fps: fps))
    }

    func resize(pointsWide: Int, pointsHigh: Int, scale: Int, fps: Int) async throws {
        self.pointsWide = pointsWide
        self.pointsHigh = pointsHigh
        guard let stream else { return }
        try await stream.updateContentFilter(try await filter())
        try await stream.updateConfiguration(configuration(scale: scale, fps: fps))
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let rawStatus = attachments.first?[.status] as? Int,
              SCFrameStatus(rawValue: rawStatus) == .complete,
              let pixelBuffer = sampleBuffer.imageBuffer
        else { return }
        onFrame(pixelBuffer)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        log("Capture stopped: \(error.localizedDescription)")
    }
}
