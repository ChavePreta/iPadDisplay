import XCTest
import CoreGraphics
@testable import IPadDisplay

final class GeometryTests: XCTestCase {
    let ipad = CGRect(x: -1024, y: 156, width: 1024, height: 768)

    func testNormalizedToGlobalMapsCornersAndCenter() {
        XCTAssertEqual(Geometry.normalizedToGlobal(x: 0, y: 0, in: ipad), CGPoint(x: -1024, y: 156))
        XCTAssertEqual(Geometry.normalizedToGlobal(x: 1, y: 1, in: ipad), CGPoint(x: -1, y: 923))
        XCTAssertEqual(Geometry.normalizedToGlobal(x: 0.5, y: 0.5, in: ipad), CGPoint(x: -512.5, y: 539.5))
    }

    func testNormalizedToGlobalClampsOutOfRangeTouches() {
        XCTAssertEqual(Geometry.normalizedToGlobal(x: -0.2, y: 1.7, in: ipad), CGPoint(x: -1024, y: 923))
    }

    func testClampKeepsCursorOnLastPixelOfHomeScreen() {
        let main = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        XCTAssertEqual(Geometry.clamp(CGPoint(x: -300, y: -50), into: main), CGPoint(x: 0, y: 0))
        XCTAssertEqual(Geometry.clamp(CGPoint(x: 5000, y: 5000), into: main), CGPoint(x: 1919, y: 1079))
        XCTAssertEqual(Geometry.clamp(CGPoint(x: 100, y: 200), into: main), CGPoint(x: 100, y: 200))
    }

    func testPlacementLeftAndVerticallyCenteredLeavesBothLeftCornersFree() {
        let main = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let size = CGSize(width: 1024, height: 768)
        let origin = Geometry.originAwayFromCorners(main: main, size: size)
        XCTAssertEqual(origin, CGPoint(x: -1024, y: 156))
        let placed = CGRect(origin: origin, size: size)
        XCTAssertGreaterThan(placed.minY, main.minY)
        XCTAssertLessThan(placed.maxY, main.maxY)
    }

    func testPortraitFitsLeftOfFullHDScreen() {
        let main = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let origin = Geometry.originAwayFromCorners(main: main, size: CGSize(width: 768, height: 1024))
        XCTAssertEqual(origin, CGPoint(x: -768, y: 28))
    }

    func testPlacementGoesBelowWhenTallerThanMainScreen() {
        // Portrait (768x1024) on a laptop panel 982 pt tall.
        let main = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let size = CGSize(width: 768, height: 1024)
        let origin = Geometry.originAwayFromCorners(main: main, size: size)
        XCTAssertEqual(origin, CGPoint(x: 372, y: 982))
        let placed = CGRect(origin: origin, size: size)
        XCTAssertGreaterThan(placed.minX, main.minX)
        XCTAssertLessThan(placed.maxX, main.maxX)
    }

    func testPlacementFallsBackToLeftTopWhenNothingFits() {
        let main = CGRect(x: 0, y: 0, width: 800, height: 600)
        let origin = Geometry.originAwayFromCorners(main: main, size: CGSize(width: 1024, height: 768))
        XCTAssertEqual(origin, CGPoint(x: -1024, y: 0))
    }

    func testPlacementRespectsMainScreenOffset() {
        let main = CGRect(x: 200, y: -100, width: 1920, height: 1080)
        let origin = Geometry.originAwayFromCorners(main: main, size: CGSize(width: 1024, height: 768))
        XCTAssertEqual(origin, CGPoint(x: -824, y: 56))
    }
}

final class ClickCounterTests: XCTestCase {
    func testSingleThenDoubleThenTripleClick() {
        var c = ClickCounter()
        let p = CGPoint(x: 10, y: 10)
        XCTAssertEqual(c.register(p, at: 1.0), 1)
        XCTAssertEqual(c.register(p, at: 1.2), 2)
        XCTAssertEqual(c.register(p, at: 1.4), 3)
        XCTAssertEqual(c.register(p, at: 1.6), 3, "caps at a triple click")
    }

    func testSlowSecondTapIsNewSingleClick() {
        var c = ClickCounter()
        let p = CGPoint(x: 10, y: 10)
        _ = c.register(p, at: 1.0)
        XCTAssertEqual(c.register(p, at: 1.5), 1)
    }

    func testDistantSecondTapIsNewSingleClick() {
        var c = ClickCounter()
        _ = c.register(CGPoint(x: 10, y: 10), at: 1.0)
        XCTAssertEqual(c.register(CGPoint(x: 40, y: 10), at: 1.1), 1)
    }

    func testFirstTapAtTimeZeroIsSingle() {
        var c = ClickCounter()
        XCTAssertEqual(c.register(.zero, at: 0), 1)
    }
}

final class OptionsTests: XCTestCase {
    func testDefaults() throws {
        XCTAssertEqual(try Options.parse([]), Options())
        XCTAssertEqual(Options().port, 7459)
    }

    func testAllFlags() throws {
        let o = try Options.parse(["--port", "9000", "--retina", "--quality", "0.8", "--fps", "20",
                                   "--portrait", "--token", "abc"])
        XCTAssertEqual(o.port, 9000)
        XCTAssertEqual(o.scale, 2)
        XCTAssertEqual(o.quality, 0.8)
        XCTAssertEqual(o.fps, 20)
        XCTAssertTrue(o.portrait)
        XCTAssertEqual(o.token, "abc")
    }

    func testIgnoresProcessSerialNumberFromLaunchServices() throws {
        XCTAssertEqual(try Options.parse(["-psn_0_123456"]), Options())
    }

    func testRejectsUnknownAndInvalidValues() {
        XCTAssertThrowsError(try Options.parse(["--bogus"]))
        XCTAssertThrowsError(try Options.parse(["--port"]))
        XCTAssertThrowsError(try Options.parse(["--port", "65535"]), "the WebSocket would need port 65536")
        XCTAssertThrowsError(try Options.parse(["--quality", "3"]))
        XCTAssertThrowsError(try Options.parse(["--fps", "0"]))
    }
}

final class AuthTests: XCTestCase {
    func testHelloWithRightToken() {
        XCTAssertTrue(isAuthorizedHello(["t": "hello", "k": "jreh8m"], token: "jreh8m"))
    }

    func testRejectsWrongMissingOrEmptyToken() {
        XCTAssertFalse(isAuthorizedHello(["t": "hello", "k": "xxxxxx"], token: "jreh8m"))
        XCTAssertFalse(isAuthorizedHello(["t": "hello"], token: "jreh8m"))
        XCTAssertFalse(isAuthorizedHello(["t": "hello", "k": ""], token: ""))
        XCTAssertFalse(isAuthorizedHello(["t": "ack", "k": "jreh8m"], token: "jreh8m"))
    }
}
