import CoreGraphics
import Foundation

enum Geometry {
    /// Maps a normalized (0..1) touch to global display coordinates.
    static func normalizedToGlobal(x: Double, y: Double, in bounds: CGRect) -> CGPoint {
        let cx = min(max(x, 0), 1), cy = min(max(y, 0), 1)
        return CGPoint(x: bounds.minX + cx * (bounds.width - 1), y: bounds.minY + cy * (bounds.height - 1))
    }

    /// The last valid pixel is max - 1.
    static func clamp(_ p: CGPoint, into r: CGRect) -> CGPoint {
        CGPoint(x: min(max(p.x, r.minX), r.maxX - 1), y: min(max(p.y, r.minY), r.maxY - 1))
    }

    /// Places the iPad display so it touches no corner of the main screen (hot corners keep working):
    /// left and vertically centered; below and horizontally centered if it is taller than the main
    /// screen; left and top-aligned if neither fits.
    static func originAwayFromCorners(main: CGRect, size: CGSize) -> CGPoint {
        if size.height <= main.height - 2 {
            return CGPoint(x: main.minX - size.width, y: (main.minY + (main.height - size.height) / 2).rounded(.down))
        }
        if size.width <= main.width - 2 {
            return CGPoint(x: (main.minX + (main.width - size.width) / 2).rounded(.down), y: main.maxY)
        }
        return CGPoint(x: main.minX - size.width, y: main.minY)
    }
}

/// Counts consecutive taps as double and triple clicks.
struct ClickCounter {
    var interval: TimeInterval = 0.45
    var radius: CGFloat = 8
    private(set) var count: Int64 = 1
    private var lastTime: TimeInterval = -.infinity
    private var lastPoint = CGPoint(x: CGFloat.infinity, y: CGFloat.infinity)

    mutating func register(_ p: CGPoint, at time: TimeInterval) -> Int64 {
        let near = hypot(p.x - lastPoint.x, p.y - lastPoint.y) < radius
        count = (time - lastTime < interval && near) ? min(count + 1, 3) : 1
        lastTime = time
        lastPoint = p
        return count
    }
}

struct Options: Equatable {
    var port: UInt16 = 7459
    var scale = 1
    var quality = 0.6
    var fps = 30
    var portrait = false
    var token: String?
    var help = false

    enum ParseError: Error, Equatable { case unknown(String), invalid(String) }

    /// Skips the -psn_ argument older macOS versions pass when launching an .app.
    static func parse(_ args: [String]) throws -> Options {
        var o = Options()
        var it = args.makeIterator()
        func value(_ flag: String) throws -> String {
            guard let v = it.next() else { throw ParseError.invalid(flag) }
            return v
        }
        while let a = it.next() {
            switch a {
            case "--port":
                guard let p = UInt16(try value(a)), p > 0, p < UInt16.max else { throw ParseError.invalid(a) }
                o.port = p
            case "--retina": o.scale = 2
            case "--quality":
                guard let q = Double(try value(a)), q >= 0.1, q <= 1 else { throw ParseError.invalid(a) }
                o.quality = q
            case "--fps":
                guard let f = Int(try value(a)), f >= 1, f <= 60 else { throw ParseError.invalid(a) }
                o.fps = f
            case "--portrait": o.portrait = true
            case "--token": o.token = try value(a)
            case "-h", "--help": o.help = true
            default:
                if a.hasPrefix("-psn_") { continue }
                throw ParseError.unknown(a)
            }
        }
        return o
    }
}

/// The iPad only gets frames after sending the right access code.
func isAuthorizedHello(_ m: [String: Any], token: String) -> Bool {
    m["t"] as? String == "hello" && !token.isEmpty && m["k"] as? String == token
}
