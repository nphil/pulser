import Foundation
import Testing
@testable import InboxCore

@Suite struct ChannelColourTests {
    /// Golden values from `tools/check_themes.py` (`channel_rgb`): the app and the gate must draw the same 12 colours.
    @Test func matchesTheGate() {
        let dark = ["#FFA18F", "#FEA668", "#E9B452", "#B6C963", "#80D58D", "#40D9C1", "#2CD5E8", "#76C7FF", "#A2BCFF", "#C7ADFF", "#F19DDF", "#FF9CB3"]
        let light = ["#933525", "#874300", "#745100", "#535F00", "#076B29", "#00675A", "#00646E", "#005E8D", "#3951A0", "#624496", "#823774", "#90314E"]
        for i in 0..<12 {
            #expect(ChannelColour.hex(index: i, dark: true) == dark[i])
            #expect(ChannelColour.hex(index: i, dark: false) == light[i])
        }
    }

    @Test func glyphReadsOnItsTile() {
        func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        func lum(_ c: [Double]) -> Double { 0.2126 * lin(c[0]) + 0.7152 * lin(c[1]) + 0.0722 * lin(c[2]) }
        func ratio(_ a: [Double], _ b: [Double]) -> Double { let x = lum(a), y = lum(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
        for dark in [true, false] {
            let ground: [Double] = dark ? [0.13, 0.12, 0.17] : [0.98, 0.96, 0.93]
            for i in 0..<12 {
                let c = ChannelColour.rgb(index: i, dark: dark)
                let colour = [c.r, c.g, c.b]
                let a = dark ? 0.19 : 0.16
                let tile = zip(colour, ground).map { $0 * a + $1 * (1 - a) }
                #expect(ratio(colour, tile) >= 3.0)
            }
        }
    }
}

@Suite struct RelativeTimeTests {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    let now = 1_800_000_000 // a fixed instant

    @Test func buckets() {
        #expect(RelativeTime.bucket(time: now - 30, now: now, calendar: cal) == .now)
        #expect(RelativeTime.bucket(time: now - 12 * 60, now: now, calendar: cal) == .minutes(12))
        #expect(RelativeTime.bucket(time: now - 3 * 3600, now: now, calendar: cal) == .hours(3))
        #expect(RelativeTime.bucket(time: now - 3 * 86400, now: now, calendar: cal) == .weekday)
        #expect(RelativeTime.bucket(time: now - 30 * 86400, now: now, calendar: cal) == .date)
        #expect(RelativeTime.bucket(time: now + 100, now: now, calendar: cal) == .now)
    }
}

@Suite struct DisplayTests {
    @Test func summary() {
        #expect(InboxSummary.line(unread: 0, attention: 0) == "All caught up")
        #expect(InboxSummary.line(unread: 4, attention: 0) == "4 unread")
        #expect(InboxSummary.line(unread: 4, attention: 2) == "4 unread · 2 need attention")
    }

    @Test func badges() {
        #expect(PriorityBadge(priority: 5) == .urgent)
        #expect(PriorityBadge(priority: 4) == .high)
        #expect(PriorityBadge(priority: 3) == nil)
        #expect(PriorityBadge(priority: 1) == .low)
    }

    @Test func mute() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let now = 1_800_000_000 + 13 * 3600
        let morning = MuteChoice.untilTomorrow.until(now: now, calendar: cal)!
        let date = Date(timeIntervalSince1970: TimeInterval(morning))
        #expect(cal.component(.hour, from: date) == 8)
        #expect(morning > now && morning - now <= 2 * 86400)
        #expect(MuteChoice.oneHour.until(now: now, calendar: cal) == now + 3600)
        #expect(MuteChoice.off.until(now: now, calendar: cal) == nil)
        #expect(MuteChoice.isIndefinite(until: MuteChoice.untilTurnedOn.until(now: now, calendar: cal)!, now: now))
    }

    @Test func sizes() {
        #expect(SizeText.format(999) == "999 B")
        #expect(SizeText.format(1_200_000) == "1.2 MB")
        #expect(SizeText.format(200_000_000) == "200 MB")
    }
}

@Suite struct LayoutTests {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }

    @Test func runsOfThreeFoldAndOpenUnfolds() {
        let now = 1_800_000_000
        let channels: [Int64] = [1, 2, 3, 3, 3, 3, 1]
        let times = (0..<7).map { now - $0 * 60 }
        let ids: [Int64] = Array(10..<17)
        let closed = InboxLayout.days(times: times, channels: channels, ids: ids, open: [], now: now, calendar: cal)
        #expect(closed.count == 1)
        #expect(closed[0].entries == [
            .card(index: 0, stacked: false), .card(index: 1, stacked: false), .card(index: 2, stacked: true),
            .more(anchor: 2, count: 3, expanded: false), .card(index: 6, stacked: false),
        ])
        let open = InboxLayout.days(times: times, channels: channels, ids: ids, open: [12], now: now, calendar: cal)
        #expect(open[0].entries.count == 2 + 4 + 1 + 1)
        #expect(open[0].entries.contains(.more(anchor: 2, count: 3, expanded: true)))
        let single = InboxLayout.days(times: times, channels: channels, ids: ids, open: [], now: now, calendar: cal, bundling: false)
        #expect(single[0].entries.count == 7)
    }

    @Test func aRunNeverCrossesMidnight() {
        let now = 1_800_000_000
        let day = Int(cal.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(now))).timeIntervalSince1970)
        let times = [day + 100, day + 50, day - 50, day - 100]
        let out = InboxLayout.days(times: times, channels: [1, 1, 1, 1], ids: [1, 2, 3, 4], open: [], now: day + 200, calendar: cal)
        #expect(out.count == 2)
        #expect(out[0].entries == [.card(index: 0, stacked: false), .card(index: 1, stacked: false)])
    }
}

@Suite struct AlertRulesTests {
    @Test func standardHasNoOverrides() {
        #expect(ChannelAlertRules.standard.overrides.isEmpty)
        #expect(ChannelAlertRules.detect([:]) == .standard)
    }

    @Test func everyChoiceRoundTrips() {
        for threshold in AlertThreshold.allCases {
            for quiet in QuietMode.allCases {
                let rules = ChannelAlertRules(threshold: threshold, quiet: quiet, breaksThroughFocus: false, playsSound: false)
                let found = ChannelAlertRules.detect(rules.overrides)
                #expect(found?.overrides == rules.overrides)
            }
        }
    }

    @Test func overridesOnlyQuieten() {
        let rules = ChannelAlertRules(threshold: .urgentOnly, quiet: .appOnly, breaksThroughFocus: true, playsSound: true)
        #expect(rules.overrides[3]?.level == RuleLevel.none)
        #expect(rules.overrides[4]?.level == RuleLevel.none)
        #expect(rules.overrides[5] == nil)
        let focus = ChannelAlertRules(threshold: .everything, quiet: .silently, breaksThroughFocus: false, playsSound: true)
        #expect(focus.overrides[4]?.level == .active && focus.overrides[5]?.level == .active)
        #expect(ChannelAlertRules.detect([3: RuleEntry(level: .none, sound: nil), 1: RuleEntry(level: .none, sound: "x")]) == nil)
    }
}

@Suite struct MarkdownBlockTests {
    @Test func blocks() {
        let text = "# Title\nSome *text*\nmore\n\n- one\n- two\n1. first\n> quoted\n```\nlet a = 1\n```"
        #expect(MarkdownBlocks.parse(text) == [
            .heading(level: 1, text: "Title"), .paragraph("Some *text*\nmore"), .bullet("one"), .bullet("two"),
            .numbered(number: 1, text: "first"), .quote("quoted"), .code("let a = 1"),
        ])
    }
}
