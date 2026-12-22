import XCTest
@testable import WakeCore

final class PolicyTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func state(isOn: Bool = true, endAt: Date? = nil, keep: Bool = true,
               closed: Date? = nil, timeout: TimeInterval = 3600) -> WakeState {
        WakeState(isOn: isOn, endAt: endAt, keepWithLidClosed: keep,
                  lidClosedSince: closed, lidTimeout: timeout)
    }

    func testOffは何もしない() {
        XCTAssertEqual(WakePolicy.decide(state(isOn: false, endAt: t0, closed: t0), now: t0 + 9999), .keep)
    }

    func testずっとでフタが開いていれば続ける() {
        XCTAssertEqual(WakePolicy.decide(state(), now: t0 + 999_999), .keep)
    }

    func test期限の前は続け期限で止める() {
        let s = state(endAt: t0 + 3600)
        XCTAssertEqual(WakePolicy.decide(s, now: t0 + 3599), .keep)
        XCTAssertEqual(WakePolicy.decide(s, now: t0 + 3600), .stopByTimer)
    }

    func testフタを閉じて時間が過ぎたら眠らせる() {
        let s = state(closed: t0, timeout: 1800)
        XCTAssertEqual(WakePolicy.decide(s, now: t0 + 1799), .keep)
        XCTAssertEqual(WakePolicy.decide(s, now: t0 + 1800), .stopAndSleepByLid)
    }

    func testフタを閉じたまま期限が来たら眠らせる() {
        let s = state(endAt: t0 + 600, closed: t0, timeout: 3600)
        XCTAssertEqual(WakePolicy.decide(s, now: t0 + 600), .stopAndSleepByLid)
    }

    func testフタの設定が切なら時間切れを見ない() {
        let s = state(keep: false, closed: t0, timeout: 60)
        XCTAssertEqual(WakePolicy.decide(s, now: t0 + 9999), .keep)
    }

    func test起動時_前回が切なら切() {
        XCTAssertEqual(WakePolicy.resume(wasOn: false, endAt: nil, now: t0), .off)
    }

    func test起動時_ずっとなら続ける() {
        XCTAssertEqual(WakePolicy.resume(wasOn: true, endAt: nil, now: t0), .on(endAt: nil))
    }

    func test起動時_期限の前なら同じ期限で続け_過ぎていれば切() {
        XCTAssertEqual(WakePolicy.resume(wasOn: true, endAt: t0 + 60, now: t0), .on(endAt: t0 + 60))
        XCTAssertEqual(WakePolicy.resume(wasOn: true, endAt: t0, now: t0), .off)
    }

    func test分数を丸める() {
        XCTAssertEqual(WakePolicy.clampLidMinutes(0), 1)
        XCTAssertEqual(WakePolicy.clampLidMinutes(45), 45)
        XCTAssertEqual(WakePolicy.clampLidMinutes(99999), 1440)
    }

    func testPmsetの出力を読む() {
        XCTAssertTrue(SleepSwitch.parseSleepDisabled("System-wide power settings:\n SleepDisabled\t\t1\n"))
        XCTAssertFalse(SleepSwitch.parseSleepDisabled(" SleepDisabled\t\t0\n sleep 1\n"))
        XCTAssertFalse(SleepSwitch.parseSleepDisabled(" sleep 1\n"))
    }

    func testSudoersの行() {
        XCTAssertEqual(SleepSwitch.sudoersLine(user: "taro"),
            "taro ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1\n")
        XCTAssertNil(SleepSwitch.sudoersLine(user: "a b"))
        XCTAssertNil(SleepSwitch.sudoersLine(user: "x\nALL ALL=(ALL) NOPASSWD: ALL"))
        XCTAssertNil(SleepSwitch.sudoersLine(user: ""))
    }
}
