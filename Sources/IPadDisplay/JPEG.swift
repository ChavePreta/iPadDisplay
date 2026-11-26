import Foundation
import CoreVideo
import VideoToolbox
import ImageIO
import UniformTypeIdentifiers

func encodeJPEG(_ pixelBuffer: CVPixelBuffer, quality: Double) -> Data? {
    var image: CGImage?
    VTCreateCGImageFromCVPixelBuffer(pixelBuffer, options: nil, imageOut: &image)
    guard let image else { return nil }
    let data = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { return nil }
    return data as Data
}
