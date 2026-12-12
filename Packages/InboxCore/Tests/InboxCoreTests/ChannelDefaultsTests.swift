import Testing
@testable import InboxCore

@Suite struct ChannelDefaultsTests {
    @Test func knownTopicsGetTheirFriendlyLook() {
        let look = ChannelDefaults.look(topic: "beastnas-server")
        #expect(look.name == "BeastNAS" && look.symbol == "server.rack")
        #expect(ChannelDefaults.name(topic: "cody-alerts") == "Cody")
        #expect(ChannelDefaults.look(topic: "nitin-share").symbol == "iphone.and.arrow.forward")
        #expect(ChannelInfo.standard(topic: "beastnas-backup-ok").icon == "symbol:archivebox")
    }

    @Test func unknownTopicsAreTitleCasedWithASymbolFromWordsOrTags() {
        #expect(ChannelDefaults.name(topic: "disk-space_low") == "Disk Space Low")
        #expect(ChannelDefaults.symbol(topic: "disk-space_low") == "internaldrive")
        #expect(ChannelDefaults.symbol(topic: "nightly", tags: ["backup"]) == "archivebox")
        #expect(ChannelDefaults.symbol(topic: "xyz", tags: ["warning", "skull"]) == "exclamationmark.triangle")
        #expect(ChannelDefaults.symbol(topic: "random") == "bell.fill")
        // A short keyword only matches as a whole word.
        #expect(ChannelDefaults.symbol(topic: "groups") == "bell.fill")
        #expect(ChannelDefaults.look(topic: "random").hue == Hue.index(forTopic: "random"))
    }

    @Test func previewsLoseArtefactsMarksAndWhitespace() {
        #expect(MessageText.clean("... hello") == "hello")
        #expect(MessageText.clean("…  … world") == "world")
        #expect(MessageText.preview("# Title\n\n- one   two\n> quoted") == "Title one two quoted")
        #expect(MessageText.plainPreview("**Disk** at `90%` see [docs](http://x) and *this*") == "Disk at 90% see docs and this")
        #expect(MessageText.preview("2 * 3 * 4") == "2 * 3 * 4")
    }

    @Test func ntfysAutomaticFileLineIsHiddenOnlyNextToAFile() {
        #expect(MessageText.autoFileName("You received a file: cat.jpg") == "cat.jpg")
        #expect(MessageText.body("You received a file: cat.jpg", hasFile: true) == nil)
        #expect(MessageText.body("You received a file: cat.jpg", hasFile: false) == "You received a file: cat.jpg")
        #expect(MessageText.body("Look at this", hasFile: true) == "Look at this")
    }

    @Test func scrollRunsReadAsOneLine() {
        let smooth = ScrollSummary(
            surface: "Inbox", seconds: 3.4, fps: 119.6, p95: 8.3, p99: 8.4, worst: 28.8, hitchFrames: 0, hitchPercent: 0.4, severe: 0, hz: 120)
        #expect(smooth.headline == "Smooth · 120 fps · 0 stutters")
        #expect(smooth.details == "Inbox · 3.4 s · p95 8.3 ms · p99 8.4 ms · worst 28.8 ms · hitches 0.4 % · severe 0")
        var rough = smooth
        rough.hitchFrames = 1; rough.p95 = 12
        #expect(rough.headline == "Mostly smooth · 120 fps · 1 stutter")
        rough.severe = 2
        #expect(rough.headline.hasPrefix("Choppy"))
        var sixty = smooth
        sixty.hz = 60; sixty.fps = 59.8; sixty.p95 = 16.7
        #expect(sixty.headline.hasPrefix("Smooth"))
    }
}
