import Foundation
import CoreGraphics
import CGVirtualDisplayPrivate

/// A virtual monitor that macOS treats as a real extended display.
final class VirtualDisplay {
    private let display: CGVirtualDisplay
    private(set) var pointsWide: Int
    private(set) var pointsHigh: Int

    var displayID: CGDirectDisplayID { display.displayID }

    init?(pointsWide: Int, pointsHigh: Int) {
        self.pointsWide = pointsWide
        self.pointsHigh = pointsHigh

        let descriptor = CGVirtualDisplayDescriptor()
        descriptor.name = "iPad A1459"
        // Square maximum so the same display can switch between landscape and portrait.
        let maxPixels = UInt32(max(pointsWide, pointsHigh) * 2)
        descriptor.maxPixelsWide = maxPixels
        descriptor.maxPixelsHigh = maxPixels
        // Physical size of the iPad 4 panel (9.7", 197 x 148 mm), so macOS picks a sane scale.
        descriptor.sizeInMillimeters = pointsWide >= pointsHigh
            ? CGSize(width: 197, height: 148) : CGSize(width: 148, height: 197)
        descriptor.vendorID = 0x1234
        descriptor.productID = 0x1459
        descriptor.serialNum = 0x0001
        descriptor.queue = DispatchQueue.main

        guard let display = CGVirtualDisplay(descriptor: descriptor) else { return nil }
        self.display = display

        guard resize(pointsWide: pointsWide, pointsHigh: pointsHigh) else { return nil }
    }

    /// Changes the mode in place; windows on the display stay on it.
    func resize(pointsWide: Int, pointsHigh: Int) -> Bool {
        let settings = CGVirtualDisplaySettings()
        settings.hiDPI = 1
        settings.modes = [CGVirtualDisplayMode(width: UInt(pointsWide), height: UInt(pointsHigh), refreshRate: 60)]
        guard display.apply(settings) else { return false }
        self.pointsWide = pointsWide
        self.pointsHigh = pointsHigh
        return true
    }
}
