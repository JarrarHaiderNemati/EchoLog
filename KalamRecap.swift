import SwiftUI
import AVFoundation
import Network
import AppKit
import UniformTypeIdentifiers

struct PlayEvent: Codable, Identifiable {
    var id: String
    var title: String
    var source: String
    var youtubeID: String?
    var date: Date
}
struct Incoming: Codable {
    var id: String
    var title: String
    var source: String
    var youtubeID: String?
    var token: String?
}
struct BridgeStatusRequest: Codable { var token: String }
struct BridgeStatus: Codable { var lastRecorded: String? }
struct Track: Codable, Identifiable {
    var id = UUID()
    var title: String
    var aliases: [String] = []
    var youtubeIDs: [String] = []
    var events: [PlayEvent] = []
}
struct Saved: Codable {
    var token: String
    var tracks: [Track]
}
enum Period: String, CaseIterable { case month = "This month", year = "This year", all = "All time" }

func key(_ s: String) -> String {
    var value = s.lowercased().folding(options: [.diacriticInsensitive, .widthInsensitive], locale: .current)
    value = value.replacingOccurrences(of: #"\.(mp3|m4a|wav|aac|flac|aiff|ogg)$"#, with: "", options: .regularExpression)
    value = value.replacingOccurrences(of: #"[\(\[]\s*(official (audio|video)|lyric(s)?|hd|4k|audio|video)\s*[\)\]]"#, with: "", options: .regularExpression)
    value = value.replacingOccurrences(of: #"\b(official audio|official video|lyrics|lyric video)\b"#, with: "", options: .regularExpression)
    value = value.replacingOccurrences(of: #"\s*\([0-9]{1,2}\)\s*$"#, with: "", options: .regularExpression)
    return value.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
}
func threshold(_ length: Double) -> Double { length.isFinite && length > 0 ? min(30, length * 0.5) : 30 }

final class LocalServer {
    var listener: NWListener?
    let queue = DispatchQueue(label: "kalam.http")
    let receive: (Incoming, @escaping (Bool)->Void) -> Void
    let readStatus: (String, @escaping (BridgeStatus?)->Void) -> Void
    let status: (String)->Void
    init(receive: @escaping (Incoming,@escaping (Bool)->Void)->Void, readStatus: @escaping (String,@escaping (BridgeStatus?)->Void)->Void, status: @escaping (String)->Void) {
        self.receive = receive; self.readStatus = readStatus; self.status = status
    }
    func start() {
        do {
            let p = NWParameters.tcp
            p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: 17381)
            let l = try NWListener(using: p)
            listener = l
            l.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready: self?.status("Ready • localhost:17381")
                case .failed(let e): self?.status("Bridge unavailable: \(e.localizedDescription)")
                default: break
                }
            }
            l.newConnectionHandler = { [weak self] conn in
                guard let self else { return }
                conn.start(queue: self.queue)
                self.read(conn, Data())
            }
            l.start(queue: queue)
        } catch { status("Bridge unavailable: \(error.localizedDescription)") }
    }
    func respond(_ c: NWConnection, _ code: String, _ body: String) {
        let bytes = Data(body.utf8)
        let header = "HTTP/1.1 \(code)\r\nContent-Type: application/json\r\nContent-Length: \(bytes.count)\r\nConnection: close\r\n\r\n"
        c.send(content: Data(header.utf8) + bytes, completion: .contentProcessed { _ in c.cancel() })
    }
    func read(_ c: NWConnection, _ buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] d, _, done, error in
            guard let self else { c.cancel(); return }
            let all = buffer + (d ?? Data())
            if all.count > 65536 { self.respond(c, "413 Payload Too Large", "{}"); return }
            if let split = all.range(of: Data("\r\n\r\n".utf8)),
               let head = String(data: all[..<split.lowerBound], encoding: .utf8) {
                let lines = head.components(separatedBy: "\r\n")
                if lines.first?.hasPrefix("GET /health ") == true { self.respond(c, "200 OK", "{\"ready\":true}"); return }
                let statusRequest = lines.first?.hasPrefix("POST /status ") == true
                guard statusRequest || lines.first?.hasPrefix("POST /play ") == true else { self.respond(c, "404 Not Found", "{}"); return }
                let len = lines.first(where: { $0.lowercased().hasPrefix("content-length:") }).flatMap { Int($0.split(separator: ":", maxSplits: 1)[1].trimmingCharacters(in: .whitespaces)) } ?? 0
                guard len > 0 && len <= 50000 else { self.respond(c, "400 Bad Request", "{}"); return }
                if all.count >= split.upperBound + len {
                    let body = all[split.upperBound..<(split.upperBound + len)]
                    if statusRequest {
                        guard let query = try? JSONDecoder().decode(BridgeStatusRequest.self, from: Data(body)) else { self.respond(c, "400 Bad Request", "{}"); return }
                        self.readStatus(query.token) { result in
                            guard let result else { self.respond(c, "403 Forbidden", "{}"); return }
                            guard let data = try? JSONEncoder().encode(result), let json = String(data: data, encoding: .utf8) else { self.respond(c, "500 Internal Server Error", "{}"); return }
                            self.respond(c, "200 OK", json)
                        }
                        return
                    }
                    guard let incoming = try? JSONDecoder().decode(Incoming.self, from: Data(body)) else { self.respond(c, "400 Bad Request", "{}"); return }
                    self.receive(incoming) { ok in self.respond(c, ok ? "200 OK" : "403 Forbidden", ok ? "{\"saved\":true}" : "{\"saved\":false}") }
                    return
                }
            }
            if done || error != nil { c.cancel() } else { self.read(c, all) }
        }
    }
}

final class Store: ObservableObject {
    @Published var tracks: [Track] = []
    @Published var token = UUID().uuidString
    @Published var bridge = "Starting bridge…"
    @Published var monitorMusic = false { didSet { UserDefaults.standard.set(monitorMusic, forKey: "monitorMusic"); musicSession = nil } }
    @Published var playerTitle = "No local file selected"
    @Published var playing = false
    @Published var progress = 0.0
    @Published var duration = 0.0
    @Published var notice = ""
    @Published var period: Period = .month
    @Published var tab = "Recap"
    @Published var selected: UUID?
    @Published var target: UUID?
    @Published var newName = ""
    @Published var copied = false
    private var server: LocalServer?
    private var player: AVAudioPlayer?
    private var playerElapsed: Double = 0
    private var playerLast: Double = 0
    private var playerCounted = false
    private var tick: Timer?
    private var musicTick: Timer?
    private var musicBusy = false
    private struct Session {
        var identity: String
        var title: String
        var position: Double
        var elapsed: Double
        var counted: Bool
        var time: Date
        var active: Bool
    }
    private var musicSession: Session?
    let file: URL
    init(file: URL? = nil, start: Bool = true) {
        self.file = file ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("KalamRecap/listening.json")
        if let data = try? Data(contentsOf: self.file), let saved = try? JSONDecoder().decode(Saved.self, from: data) { token = saved.token; tracks = saved.tracks }
        monitorMusic = UserDefaults.standard.bool(forKey: "monitorMusic")
        if start {
            save()
            server = LocalServer(receive: { [weak self] event, reply in
                DispatchQueue.main.async { [weak self] in
                    guard let self, event.token == self.token, event.source == "YouTube" || event.source == "YouTube Music" else { reply(false); return }
                    reply(self.record(event))
                }
            }, readStatus: { [weak self] suppliedToken, reply in
                DispatchQueue.main.async { [weak self] in reply(self?.browserStatus(token: suppliedToken)) }
            }, status: { [weak self] value in DispatchQueue.main.async { self?.bridge = value } })
            server?.start()
            tick = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.updatePlayer() }
            musicTick = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.pollMusic() }
        }
    }
    func browserStatus(token suppliedToken: String) -> BridgeStatus? {
        guard suppliedToken == token else { return nil }
        let latest = tracks.lazy.flatMap(\.events).filter { $0.source.hasPrefix("YouTube") }.max { $0.date < $1.date }
        return BridgeStatus(lastRecorded: latest?.title)
    }
    func save() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(Saved(token: token, tracks: tracks)).write(to: file, options: .atomic)
        } catch { notice = "Could not save history: \(error.localizedDescription)" }
    }
    func confirmClearStats() {
        let count = tracks.reduce(0) { $0 + $1.events.count }
        guard count > 0 else { return }
        let alert = NSAlert()
        alert.messageText = "Clear all stats?"
        alert.informativeText = "This will reset every recorded play across all time periods. Your entry matches, paired browser and settings will remain. This cannot be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Clear stats")
        alert.buttons.last?.hasDestructiveAction = true
        alert.buttons.last?.keyEquivalent = ""
        if alert.runModal() == .alertSecondButtonReturn { clearStats() }
    }
    @discardableResult func clearStats() -> Bool {
        var cleared = tracks
        for i in cleared.indices { cleared[i].events = [] }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(Saved(token: token, tracks: cleared)).write(to: file, options: .atomic)
            tracks = cleared
            notice = ""
            return true
        } catch {
            notice = "Could not clear stats: \(error.localizedDescription)"
            return false
        }
    }
    func confirmClearLibrary() {
        guard !tracks.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Clear the entire library?"
        alert.informativeText = "This removes all entries, recorded plays, aliases and YouTube matches. Your audio files, browser pairing and settings will stay unchanged. Pending browser plays may still arrive. This cannot be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Clear library")
        alert.buttons.last?.hasDestructiveAction = true
        alert.buttons.last?.keyEquivalent = ""
        if alert.runModal() == .alertSecondButtonReturn { clearLibrary() }
    }
    @discardableResult func clearLibrary() -> Bool {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(Saved(token: token, tracks: [])).write(to: file, options: .atomic)
            tracks = []
            selected = nil
            target = nil
            newName = ""
            notice = ""
            return true
        } catch {
            notice = "Could not clear library: \(error.localizedDescription)"
            return false
        }
    }
    @discardableResult func record(_ item: Incoming) -> Bool {
        let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 500, !item.id.isEmpty else { return false }
        if tracks.contains(where: { $0.events.contains(where: { $0.id == item.id }) }) { return true }
        var index: Int?
        if let yt = item.youtubeID, !yt.isEmpty { index = tracks.firstIndex { $0.youtubeIDs.contains(yt) } }
        if index == nil, !key(title).isEmpty {
            index = tracks.firstIndex { ([ $0.title ] + $0.aliases).contains { key($0) == key(title) } }
        }
        if index == nil { tracks.append(Track(title: title)); index = tracks.count - 1 }
        let i = index!
        if !tracks[i].aliases.contains(title) && tracks[i].title != title { tracks[i].aliases.append(title) }
        if item.youtubeID != nil, tracks[i].youtubeIDs.isEmpty,
           tracks[i].title.range(of: #"\s*\([0-9]{1,2}\)\s*$"#, options: .regularExpression) != nil {
            tracks[i].aliases.append(tracks[i].title)
            tracks[i].title = title
        }
        if let yt = item.youtubeID, !yt.isEmpty, !tracks[i].youtubeIDs.contains(yt) { tracks[i].youtubeIDs.append(yt) }
        tracks[i].events.append(PlayEvent(id: item.id, title: title, source: item.source, youtubeID: item.youtubeID, date: Date()))
        save()
        return true
    }
    func merge(_ from: UUID, into: UUID) {
        guard from != into, let a = tracks.firstIndex(where: {$0.id == from}), let b = tracks.firstIndex(where: {$0.id == into}) else { return }
        tracks[b].aliases = Array(Set(tracks[b].aliases + tracks[a].aliases + [tracks[a].title])).sorted()
        tracks[b].youtubeIDs = Array(Set(tracks[b].youtubeIDs + tracks[a].youtubeIDs))
        tracks[b].events += tracks[a].events
        tracks.remove(at: a)
        save()
    }
    func rename(_ id: UUID, _ name: String) {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let i = tracks.firstIndex(where: {$0.id == id}) else { return }
        tracks[i].aliases.append(tracks[i].title); tracks[i].title = t; save()
    }
    func events(_ track: Track, period: Period) -> [PlayEvent] {
        track.events.filter { e in
            switch period {
            case .all: return true
            case .month: return Calendar.current.isDate(e.date, equalTo: Date(), toGranularity: .month)
            case .year: return Calendar.current.isDate(e.date, equalTo: Date(), toGranularity: .year)
            }
        }
    }
    func openFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let new = try AVAudioPlayer(contentsOf: url)
            player?.stop()
            player = new
            playerTitle = url.deletingPathExtension().lastPathComponent
            duration = new.duration; progress = 0; playerLast = 0; playerElapsed = 0; playerCounted = false
            new.prepareToPlay(); playing = new.play()
            notice = playing ? "" : "Unable to start playback."
        } catch { notice = "Unable to play this file: \(error.localizedDescription)" }
    }
    func togglePlayer() {
        guard let p = player else { openFile(); return }
        if p.isPlaying { p.pause(); playing = false }
        else {
            if progress >= duration - 0.5 { p.currentTime = 0; progress = 0; playerElapsed = 0; playerLast = 0; playerCounted = false }
            playing = p.play()
        }
    }
    func seek(_ pos: Double) {
        guard let p = player else { return }
        if pos < 2 && playerLast > 5 { playerElapsed = 0; playerCounted = false }
        p.currentTime = pos; playerLast = pos; progress = pos
    }
    func updatePlayer() {
        guard let p = player else { return }
        let now = p.currentTime
        if p.isPlaying {
            let delta = now - playerLast
            if delta > 0 && delta < 2 { playerElapsed += delta }
            progress = now
        } else if playing { progress = duration }
        if !playerCounted && playerElapsed >= threshold(p.duration) {
            playerCounted = record(Incoming(id: UUID().uuidString, title: playerTitle, source: "Local file", youtubeID: nil, token: nil))
        }
        playerLast = now
        playing = p.isPlaying
    }
    func pollMusic() {
        guard monitorMusic, !musicBusy else { return }
        guard NSWorkspace.shared.runningApplications.contains(where: {$0.bundleIdentifier == "com.apple.Music"}) else { musicSession = nil; return }
        musicBusy = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            task.arguments = ["-e", """
                tell application "Music"
                    if player state is stopped then return "stopped"
                    set t to current track
                    return (player state as text) & tab & (persistent ID of t) & tab & (name of t) & tab & (player position as text) & tab & (duration of t as text)
                end tell
                """]
            let out = Pipe(); task.standardOutput = out; task.standardError = FileHandle.nullDevice
            do { try task.run(); task.waitUntilExit() } catch {}
            let raw = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }; self.musicBusy = false
                guard self.monitorMusic else { return }
                self.ingestMusic(raw)
            }
        }
    }
    func ingestMusic(_ raw: String) {
        let parts = raw.trimmingCharacters(in: .newlines).components(separatedBy: "\t")
        guard parts.count == 5, let pos = Double(parts[3]), let length = Double(parts[4]) else { musicSession = nil; return }
        let active = parts[0] == "playing"
        let now = Date()
        if var s = musicSession, s.identity == parts[1], !(pos < 3 && s.position > 8) {
            let delta = pos - s.position
            if active && s.active && delta > 0 && delta <= min(12, now.timeIntervalSince(s.time) + 1.5) { s.elapsed += delta }
            s.position = pos; s.time = now; s.active = active
            if !s.counted && s.elapsed >= threshold(length) {
                s.counted = record(Incoming(id: UUID().uuidString, title: s.title, source: "Apple Music", youtubeID: nil, token: nil))
            }
            musicSession = s
        } else { musicSession = Session(identity: parts[1], title: parts[2], position: pos, elapsed: 0, counted: false, time: now, active: active) }
    }
}

let appBackground = Color(red: 0.07, green: 0.10, blue: 0.13)
let panel = Color(red: 0.115, green: 0.153, blue: 0.19)
let mint = Color(red: 0.53, green: 0.92, blue: 0.75)
let muted = Color(red: 0.62, green: 0.70, blue: 0.74)
struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { content.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(panel, in: RoundedRectangle(cornerRadius: 16)) }
}
struct Stats: View {
    var title: String
    var value: String
    var icon: String
    var body: some View { Card { VStack(alignment: .leading, spacing: 10) {
        Image(systemName: icon).foregroundStyle(mint).font(.system(size: 20))
        Text(value).font(.system(size: 31, weight: .semibold, design: .rounded)).lineLimit(1)
        Text(title).font(.system(size: 12)).foregroundStyle(muted)
    } } }
}
struct Dashboard: View {
    @ObservedObject var store: Store
    var ranked: [(Track,[PlayEvent])] { store.tracks.map { ($0, store.events($0, period: store.period)) }.filter { !$0.1.isEmpty }.sorted { $0.1.count > $1.1.count } }
    var allEvents: [PlayEvent] { ranked.flatMap { $0.1 } }
    var online: Int { allEvents.filter { $0.source.hasPrefix("YouTube") }.count }
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 10) {
                    Image(systemName: "waveform").font(.system(size: 25, weight: .semibold)).foregroundStyle(mint)
                    VStack(alignment: .leading, spacing: 3) { Text("EchoLog").font(.system(size: 17,weight: .bold)); Text("Your activity, together.").font(.system(size: 10)).foregroundStyle(muted) }
                }
                ForEach([("Recap","chart.bar.xaxis"),("Library","list.bullet"),("Connect","link")], id: \.0) { entry in
                    Button { store.tab = entry.0 } label: {
                        HStack(spacing: 11) { Image(systemName: entry.1).frame(width: 21); Text(entry.0); Spacer() }
                            .padding(11).foregroundStyle(store.tab == entry.0 ? mint : muted)
                            .background(store.tab == entry.0 ? mint.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                    }.buttonStyle(.plain)
                }
                Spacer()
                HStack(spacing: 7) { Circle().fill(store.bridge.hasPrefix("Ready") ? mint : .orange).frame(width: 8,height: 8); Text(store.bridge.hasPrefix("Ready") ? "Local bridge running" : "Bridge inactive").font(.system(size: 11)).foregroundStyle(muted) }
                Text("Private • Stored on this Mac").font(.system(size: 10)).foregroundStyle(muted)
            }.padding(20).frame(width: 214).background(Color.black.opacity(0.18))
            VStack(spacing: 0) {
                ScrollView { VStack(alignment: .leading, spacing: 20) {
                    if store.tab == "Recap" { recap }
                    else if store.tab == "Library" { library }
                    else { connect }
                    if !store.notice.isEmpty { Text(store.notice).font(.caption).foregroundStyle(.orange) }
                }.padding(30).frame(maxWidth: 980, alignment: .leading).frame(maxWidth: .infinity) }
                Divider().overlay(muted.opacity(0.1))
                player
            }
        }.background(appBackground).foregroundStyle(.white).preferredColorScheme(.dark).frame(minWidth: 860,minHeight: 620)
    }
    var recap: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center) {
                VStack(alignment: .leading,spacing: 6) { Text("Activity recap").font(.system(size: 31,weight: .bold)); Text("Activity across your devices and sources.").foregroundStyle(muted) }
                Spacer()
                Button { store.confirmClearStats() } label: {
                    Label("Clear stats", systemImage: "trash")
                }.disabled(!store.tracks.contains { !$0.events.isEmpty }).tint(.orange)
                Picker("Period", selection: $store.period) { ForEach(Period.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.labelsHidden().frame(width: 136)
            }
            HStack(spacing: 12) {
                Stats(title: "Total plays", value: "\(allEvents.count)", icon: "waveform")
                Stats(title: "Online plays", value: "\(online)", icon: "play.rectangle")
                Stats(title: "Local file plays", value: "\(allEvents.filter{$0.source == "Local file"}.count)", icon: "folder")
                Stats(title: "Unique entries", value: "\(ranked.count)", icon: "waveform")
            }
            Card {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Top entries").font(.system(size: 19,weight: .semibold))
                    if ranked.isEmpty {
                        VStack(spacing: 9) { Image(systemName: "headphones").font(.system(size: 35)).foregroundStyle(mint); Text("Your recap starts here").font(.headline); Text("Open a local file or connect YouTube to record your first activity.").foregroundStyle(muted).multilineTextAlignment(.center); Button("Connect YouTube") { store.tab = "Connect" }.tint(mint) }.frame(maxWidth: .infinity).padding(.vertical,28)
                    }
                    ForEach(Array(ranked.prefix(8).enumerated()), id: \.element.0.id) { n, item in
                        let yt = item.1.filter{$0.source.hasPrefix("YouTube")}.count
                        HStack(spacing: 12) {
                            Text(String(format:"%02d",n+1)).foregroundStyle(muted).font(.system(.caption,design:.monospaced))
                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.0.title).lineLimit(1).font(.system(size: 14,weight: .medium))
                                GeometryReader { geo in
                                    HStack(spacing: 0) { Rectangle().fill(mint).frame(width: geo.size.width * CGFloat(yt)/CGFloat(max(1,ranked.first?.1.count ?? 1))); Rectangle().fill(Color(red:0.40,green:0.63,blue:0.95)).frame(width: geo.size.width * CGFloat(item.1.count-yt)/CGFloat(max(1,ranked.first?.1.count ?? 1))); Spacer(minLength:0) }.background(.white.opacity(0.06)).clipShape(Capsule())
                                }.frame(height: 6)
                            }
                            Text("\(item.1.count)").font(.system(size: 16, weight: .semibold, design: .rounded)).frame(width: 35, alignment: .trailing)
                        }
                    }
                    if !ranked.isEmpty { HStack(spacing: 12) { Label("YouTube",systemImage:"circle.fill").foregroundStyle(mint); Label("Local / Apple Music",systemImage:"circle.fill").foregroundStyle(Color(red:0.40,green:0.63,blue:0.95)) }.font(.caption) }
                }
            }
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Recent activity").font(.system(size: 19,weight:.semibold))
                    if allEvents.isEmpty { Text("No plays recorded yet.").foregroundStyle(muted) }
                    ForEach(Array(allEvents.sorted { $0.date > $1.date }.prefix(7))) { e in
                        HStack { Image(systemName: e.source.hasPrefix("YouTube") ? "play.rectangle" : "waveform").foregroundStyle(mint).frame(width: 24); VStack(alignment: .leading,spacing: 3) { Text(e.title).lineLimit(1); Text(e.source).font(.caption).foregroundStyle(muted) }; Spacer(); Text(e.date, style: .relative).font(.caption).foregroundStyle(muted) }
                    }
                }
            }
        }
    }
    var library: some View {
        VStack(alignment:.leading,spacing: 18) {
            HStack {
                Text("Entry library").font(.system(size:31,weight:.bold))
                Spacer()
                Button { store.confirmClearLibrary() } label: {
                    Label("Clear library", systemImage: "trash")
                }.disabled(store.tracks.isEmpty).tint(.orange)
            }
            Text("Combine different versions of the same entry into one total.").foregroundStyle(muted)
            Card {
                VStack(alignment:.leading,spacing:12) {
                    if store.tracks.isEmpty { Text("Play an item to start your library.").foregroundStyle(muted) }
                    ForEach(store.tracks.sorted { $0.title < $1.title }) { t in
                        Button { store.selected = t.id; store.newName = t.title; store.target = nil } label: {
                            HStack { Image(systemName:"waveform").foregroundStyle(mint).frame(width:24); VStack(alignment:.leading,spacing:4) { Text(t.title).foregroundStyle(.white); Text("\(t.events.count) plays · \(t.youtubeIDs.count) YouTube link(s)").font(.caption).foregroundStyle(muted) }; Spacer(); Image(systemName:"chevron.right").foregroundStyle(muted) }.padding(8).background(store.selected == t.id ? mint.opacity(0.10) : .clear,in:RoundedRectangle(cornerRadius:8))
                        }.buttonStyle(.plain)
                    }
                }
            }
            if let selected = store.selected, let track = store.tracks.first(where:{$0.id == selected}) {
                Card { VStack(alignment:.leading,spacing:13) {
                    Text("Manage entry").font(.headline)
                    HStack { TextField("Entry title",text:$store.newName); Button("Rename") { store.rename(selected,store.newName) } }
                    if !track.youtubeIDs.isEmpty { ForEach(track.youtubeIDs,id:\.self) { vid in
                        if let url = URL(string:"https://www.youtube.com/watch?v="+vid) { Link("YouTube · "+vid,destination:url).foregroundStyle(mint) }
                    } }
                    if !track.aliases.isEmpty { Text("Also matched: "+track.aliases.joined(separator:", ")).font(.caption).foregroundStyle(muted) }
                    Picker("Merge into",selection:$store.target) { Text("Select another entry").tag(UUID?.none); ForEach(store.tracks.filter{$0.id != selected}) { t in Text(t.title).tag(Optional(t.id)) } }
                    Button("Merge listening history") { if let target = store.target { store.merge(selected,into:target); store.selected = nil; store.target = nil } }.disabled(store.target == nil)
                } }
            }
        }
    }
    var connect: some View {
        VStack(alignment:.leading,spacing:18) {
            Text("Connect sources").font(.system(size:31,weight:.bold))
            Text("Nothing is sent to a cloud service. Listening counts stay on this Mac.").foregroundStyle(muted)
            Card { VStack(alignment:.leading,spacing:12) {
                Label("YouTube & YouTube Music",systemImage:"play.rectangle").font(.headline).foregroundStyle(mint)
                Text("Install the included Chrome / Edge extension using Developer mode → Load unpacked. Open the extension and paste your pairing code. Keep EchoLog running while listening.").foregroundStyle(muted)
                HStack { Text(store.token).font(.system(.caption,design:.monospaced)).textSelection(.enabled); Spacer(); Button(store.copied ? "Copied" : "Copy code") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(store.token,forType:.string); store.copied = true } }
                Button("Show browser extension") {
                    if let url = Bundle.main.resourceURL?.appendingPathComponent("BrowserExtension") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }.tint(mint)
                Text(store.bridge).font(.caption).foregroundStyle(muted)
            } }
            Card { VStack(alignment:.leading,spacing:12) {
                Label("Local audio files",systemImage:"folder").font(.headline).foregroundStyle(mint)
                Text("Use the built-in player for MP3, M4A and other formats supported by macOS. Your filename is matched against YouTube titles. Different names can be merged in Library.").foregroundStyle(muted)
                Button("Choose a local audio file") { store.openFile() }.tint(mint)
            } }
            Card { VStack(alignment:.leading,spacing:12) {
                Label("Apple Music",systemImage:"waveform").font(.headline).foregroundStyle(mint)
                Toggle("Track playback in the Music app",isOn:$store.monitorMusic)
                Text("Optional. macOS may ask for permission to control Music. Streaming and local tracks played in Music are grouped under Apple Music.").font(.caption).foregroundStyle(muted)
            } }
            Text("A play is counted after 30 seconds of actual playback, or half the track if shorter. Replaying from the start can create another count. This is a personal tracker, not a modification to official YouTube statistics.").font(.caption).foregroundStyle(muted)
        }
    }
    var player: some View {
        HStack(spacing:14) {
            Button { store.togglePlayer() } label: { Image(systemName:store.playing ? "pause.fill" : "play.fill").foregroundStyle(.black).font(.system(size:16,weight:.semibold)).frame(width:40,height:40).background(mint,in:Circle()) }.buttonStyle(.plain)
            VStack(alignment:.leading,spacing:6) { Text(store.playerTitle).font(.system(size:13,weight:.semibold)).lineLimit(1); Slider(value:Binding(get:{store.progress},set:{store.seek($0)}),in:0...max(store.duration,1)).tint(mint).disabled(store.duration == 0) }
            Text("\(Int(store.progress)/60):"+String(format:"%02d",Int(store.progress)%60)).font(.caption.monospacedDigit()).foregroundStyle(muted)
            Button { store.openFile() } label: { Label("Open audio",systemImage:"folder") }.tint(mint)
        }.padding(18).background(panel)
    }
}
@main struct KalamRecapApp: App {
    @StateObject var store = Store()
    var body: some Scene { WindowGroup("EchoLog") { Dashboard(store:store) }.defaultSize(width: 1080,height: 760) }
}
