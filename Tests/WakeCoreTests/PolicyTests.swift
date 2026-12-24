import XCTest
@testable import WakeCore

final class PolicyTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    let cool = PowerReading(onAC: false, batteryPercent: 80, heat: .nominal)

    func state(isOn: Bool = true, endAt: Date? = nil, keep: Bool = true, closed: Bool = true,
               paused: Bool = false, power: PowerReading? = nil, drop: Int = 0) -> WakeState {
        WakeState(isOn: isOn, endAt: endAt, keepWithLidClosed: keep, lidClosed: closed,
                  paused: paused, power: power ?? cool, drop: drop)
    }

    func decide(_ s: WakeState, _ now: Date? = nil) -> WakeDecision {
        WakePolicy.decide(s, now: now ?? t0)
    }

    func testOffは何もしない() {
        let hot = PowerReading(onAC: false, batteryPercent: 5, heat: .critical)
        XCTAssertEqual(decide(state(isOn: false, endAt: t0, power: hot)), .keep)
    }

    func testフタを閉じて何もなければずっと続ける() {
        XCTAssertEqual(decide(state(), t0 + 999_999), .keep)
    }

    func test期限の前は続け期限で止める() {
        let s = state(endAt: t0 + 3600, closed: false)
        XCTAssertEqual(decide(s, t0 + 3599), .keep)
        XCTAssertEqual(decide(s, t0 + 3600), .stopByTimer)
    }

    func testフタを閉じたまま期限が来たら眠らせる() {
        XCTAssertEqual(decide(state(endAt: t0), t0), .stopAndSleepByLid)
    }

    func test熱が高いと眠らせる() {
        XCTAssertEqual(decide(state(power: .init(onAC: false, batteryPercent: 80, heat: .fair))), .keep)
        XCTAssertEqual(decide(state(power: .init(onAC: false, batteryPercent: 80, heat: .serious))),
                       .pauseAndSleep(.hot))
        XCTAssertEqual(decide(state(power: .init(onAC: true, batteryPercent: 80, heat: .critical))),
                       .pauseAndSleep(.hot))
    }

    func test電池の残りが20未満で眠らせる() {
        XCTAssertEqual(decide(state(power: .init(onAC: false, batteryPercent: 20, heat: .nominal))), .keep)
        XCTAssertEqual(decide(state(power: .init(onAC: false, batteryPercent: 19, heat: .nominal))),
                       .pauseAndSleep(.lowBattery))
    }

    func test減りが速いと眠らせる() {
        XCTAssertEqual(decide(state(drop: 9)), .keep)
        XCTAssertEqual(decide(state(drop: 10)), .pauseAndSleep(.fastDrain))
    }

    func testAC電源では熱だけを見る() {
        let ac = PowerReading(onAC: true, batteryPercent: 10, heat: .fair)
        XCTAssertEqual(decide(state(power: ac, drop: 20)), .keep)
    }

    func testフタが開いていれば見張らない() {
        let hot = PowerReading(onAC: false, batteryPercent: 5, heat: .critical)
        XCTAssertEqual(decide(state(closed: false, power: hot)), .keep)
    }

    func testフタの設定が切なら見張らない() {
        let hot = PowerReading(onAC: false, batteryPercent: 5, heat: .critical)
        XCTAssertEqual(decide(state(keep: false, power: hot)), .keep)
    }

    func test眠らせたあとフタを開けると戻す() {
        XCTAssertEqual(decide(state(closed: false, paused: true)), .resume)
    }

    func test眠らせたあと閉じたまま電池なら待つ() {
        XCTAssertEqual(decide(state(paused: true)), .keep)
    }

    func test眠らせたあとAC電源につなぐと戻す() {
        let ac = PowerReading(onAC: true, batteryPercent: 15, heat: .nominal)
        XCTAssertEqual(decide(state(paused: true, power: ac)), .resume)
        let acHot = PowerReading(onAC: true, batteryPercent: 15, heat: .serious)
        XCTAssertEqual(decide(state(paused: true, power: acHot)), .keep)
    }

    func test眠らせたあとでも期限が来れば止める() {
        XCTAssertEqual(decide(state(endAt: t0, paused: true), t0), .stopAndSleepByLid)
    }

    func test減りの記録() {
        var d = DrainTracker()
        let bat = { (p: Int) in PowerReading(onAC: false, batteryPercent: p, heat: .nominal) }
        d.add(bat(80), at: t0, window: 600)
        d.add(bat(78), at: t0 + 300, window: 600)
        XCTAssertEqual(d.dropInWindow, 2)
        d.add(bat(75), at: t0 + 600, window: 600)
        XCTAssertEqual(d.dropInWindow, 5)
        // 10分より古い記録は捨てる（80%・78% が消え、75% からの減りだけになる）
        d.add(bat(74), at: t0 + 901, window: 600)
        XCTAssertEqual(d.dropInWindow, 1)
        // AC 電源になったら捨てる
        d.add(PowerReading(onAC: true, batteryPercent: 74, heat: .nominal), at: t0 + 960, window: 600)
        XCTAssertEqual(d.dropInWindow, 0)
        XCTAssertTrue(d.samples.isEmpty)
    }

    func testログの電源の書き方() {
        XCTAssertEqual(EventLog.describe(.init(onAC: false, batteryPercent: 63, heat: .nominal)),
                       "電池 63%・熱 ふつう")
        XCTAssertEqual(EventLog.describe(.init(onAC: true, batteryPercent: nil, heat: .serious)),
                       "AC・熱 高い")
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
