@main struct ModelTest {
    static func main() {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("kalam-test-\(UUID().uuidString)/listening.json")
        defer { try? FileManager.default.removeItem(at:url.deletingLastPathComponent()) }
        let s = Store(file:url,start:false)
        func event(_ id:String,_ title:String,_ source:String,_ vid:String?=nil)->Incoming {
            Incoming(id:id,title:title,source:source,youtubeID:vid,token:nil)
        }
        precondition(s.record(event("1","Test Kalam (Official Audio)","YouTube","abc")))
        precondition(s.record(event("2","test-kalam.mp3","Local file")))
        precondition(s.record(event("2","test-kalam.mp3","Local file")))
        precondition(s.tracks.count == 1 && s.tracks[0].events.count == 2)
        precondition(s.record(event("3","Different spelling","YouTube","abc")))
        precondition(s.tracks.count == 1 && s.tracks[0].events.count == 3)
        precondition(s.record(event("4","Alternate rendition","Local file")))
        let alternate=s.tracks[1].id
        s.merge(alternate,into:s.tracks[0].id)
        precondition(s.tracks.count == 1 && s.tracks[0].events.count == 4)
        let reopened=Store(file:url,start:false)
        precondition(reopened.tracks.count == 1 && reopened.tracks[0].events.count == 4)
        precondition(key("Example Reciter - Example Kalam 2026 (1).mp3") == key("Example Reciter - Example Kalam 2026"))
        precondition(threshold(10) == 5 && threshold(400) == 30)
        let preservedToken = reopened.token
        let preservedIDs = reopened.tracks[0].youtubeIDs
        precondition(reopened.browserStatus(token: "invalid") == nil)
        precondition(reopened.browserStatus(token: preservedToken)?.lastRecorded == "Different spelling")
        precondition(reopened.clearStats())
        precondition(reopened.browserStatus(token: preservedToken)?.lastRecorded == nil)
        let reset = Store(file:url,start:false)
        precondition(reset.tracks.count == 1 && reset.tracks[0].events.isEmpty)
        precondition(reset.token == preservedToken && reset.tracks[0].youtubeIDs == preservedIDs)
        precondition(reset.record(event("after","Test Kalam","YouTube","abc")))
        precondition(reset.tracks[0].events.count == 1)
        precondition(reset.record(event("second","Another entry","Local file")))
        reset.selected = reset.tracks[0].id
        reset.target = reset.tracks[1].id
        reset.newName = "Pending title"
        precondition(reset.clearLibrary())
        precondition(reset.tracks.isEmpty && reset.selected == nil && reset.target == nil && reset.newName.isEmpty)
        let empty = Store(file:url,start:false)
        precondition(empty.tracks.isEmpty && empty.token == preservedToken)
        precondition(empty.browserStatus(token: preservedToken)?.lastRecorded == nil)
        precondition(empty.record(event("fresh","Fresh entry","YouTube","abc")))
        precondition(empty.browserStatus(token: preservedToken)?.lastRecorded == "Fresh entry")
        print("PASS: browser last-recorded status reflects new plays and both resets; rejects invalid pairing")
        precondition(empty.tracks.count == 1 && empty.tracks[0].events.count == 1)
        print("PASS: library clear removes all history and matching data, persists, and preserves pairing")
        print("PASS: reset persists and preserves identity, pairing and mapping")
        print("PASS: title and video-ID matching, deduplication, manual merge, persistence, counting thresholds")
    }
}
