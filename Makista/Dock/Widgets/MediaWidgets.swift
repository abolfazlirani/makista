import AVFoundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// The level of the current output. macOS gives no notice of it to `SystemVolume`, so it looks once a second, only while on screen.
struct VolumeSlider: View {
    @State private var level: Double?
    @State private var muted = false
    @State private var dragging = false

    var body: some View {
        HStack(spacing: 8) {
            IconButton(symbol: muted || level == 0 ? "speaker.slash.fill" : "speaker.fill", label: muted ? t("Unmute", "پخش صدا") : t("Mute", "بی‌صدا")) { SystemVolume.isMuted.toggle(); read() }
            if let level {
                Slider(value: Binding(get: { level }, set: { self.level = $0; SystemVolume.level = $0; if muted, $0 > 0 { SystemVolume.isMuted = false; muted = false } }), in: 0...1) { dragging = $0 }
                    .controlSize(.small).accessibilityLabel(t("Volume", "صدا")).accessibilityValue(percent(level))
                Text(percent(level)).font(.caption).monospacedDigit().foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
            } else {
                Text(t("This output has no volume of its own.", "این خروجی تنظیم صدا ندارد.")).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task { while !Task.isCancelled { if !dragging { read() }; try? await Task.sleep(for: .seconds(1)) } }
    }
    private func read() { level = SystemVolume.level; muted = SystemVolume.isMuted }
}

/// Where sound comes out, as a menu.
struct OutputMenu: View {
    private let outputs = SystemOutputs.shared
    var body: some View {
        Menu {
            ForEach(outputs.outputs) { output in
                Button { Task { await outputs.select(output) } } label: { if output.id == outputs.currentID { Label(output.name, systemImage: "checkmark") } else { Text(output.name) } }
            }
        } label: { Label(outputs.current?.name ?? t("Output", "خروجی"), systemImage: outputs.current?.symbol ?? "hifispeaker") }
            .menuStyle(.borderlessButton).font(.callout).fixedSize().accessibilityLabel(t("Sound Output", "خروجی صدا"))
            .watching(outputs)
    }
}

// MARK: - Now Playing

enum NowPlayingWidget: DockWidget {
    static let id = "nowPlaying"
    static var title: String { t("Now Playing", "در حال پخش") }
    static let symbol = "music.note"
    static let group = DockWidgetGroup.media
    static var options: [WidgetOption] {
        [.choice("click", t("Click", "کلیک"), [("play", t("Play or pause", "پخش یا توقف")), ("next", t("Next track", "آهنگ بعدی")), ("open", t("Open the player", "باز کردن پخش‌کننده")), ("card", t("Open the card", "باز کردن کارت"))]),
         .toggle("artwork", t("Show the artwork", "نمایش جلد آهنگ"), true), .toggle("progress", t("Show the progress in a wide face", "نمایش پیشرفت در حالت پهن"), true)
        ] + words + [.toggle("sound", t("Output and volume in the card", "خروجی و صدا در کارت"), true)]
    }
    #if APPSTORE
    private static let words: [WidgetOption] = []
    #else
    private static var words: [WidgetOption] { [.toggle("lyrics", t("Lyrics in the card, when they are on in Makista", "متن آهنگ در کارت، اگر در مکیستا روشن باشد"), true)] }
    #endif
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { NowPlayingFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { NowPlayingCard(widget: widget) }
    static func click(_ widget: PlacedWidget) -> Bool {
        guard let track = NowPlayingData.shared.state.value else { return false }
        switch widget.value("click", "play") {
        case "play": NowPlayingData.shared.playPause()
        case "next": NowPlayingData.shared.next()
        case "open": open(track.player)
        default: return false
        }
        return true
    }
    static func open(_ player: MusicPlayer) {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.bundleID) { NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) }
    }
}

private struct NowPlayingFace: View {
    let widget: PlacedWidget, height: CGFloat
    private let data = NowPlayingData.shared

    var body: some View {
        let track = data.state.value, name = track.map { $0.title.isEmpty ? $0.player.title : $0.title }
        Group {
            if widget.size == .wide {
                WideFace(height: height, name: NowPlayingWidget.title, title: name ?? t("Nothing playing", "چیزی پخش نمی‌شود"), detail: track?.artist ?? (data.state.problem?.title == DataProblem.nothingPlaying.title ? "" : data.state.problem?.title ?? "")) { art(track, height * 0.66) }
                    .overlay(alignment: .bottom) {
                        if widget.flag("progress", true), let track, let length = track.duration, length > 0 {
                            Ticking(every: track.state == .playing ? 1 : nil) { now in
                                CardBar(share: track.position(at: now) / length, tint: .primary.opacity(0.6)).scaleEffect(y: height * 0.035 / 6, anchor: .bottom)
                                    .padding(.horizontal, height * 0.2).padding(.bottom, height * 0.05)
                            }
                        }
                    }
            } else {
                SmallFace(height: height, name: NowPlayingWidget.title, value: [name, track?.artist].compactMap { $0 }.joined(separator: ", ")) { art(track, height * 0.76) }
            }
        }
        .task { await data.watch() }
    }

    @ViewBuilder private func art(_ track: PlayingTrack?, _ size: CGFloat) -> some View {
        if widget.flag("artwork", true), let image = data.artwork, track != nil {
            Image(nsImage: image).resizable().scaledToFill().frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous))
                .overlay { if track?.state != .playing { ZStack { RoundedRectangle(cornerRadius: size * 0.2, style: .continuous).fill(.black.opacity(0.4)); Image(systemName: "pause.fill").font(.system(size: size * 0.36)).foregroundStyle(.white) } } }
        } else {
            FaceSymbol(height: height, name: track == nil ? "music.note" : track?.state == .playing ? "waveform" : "pause.fill", tint: track == nil ? nil : .pink)
        }
    }
}

private struct NowPlayingCard: View {
    #if APPSTORE
    private var explanation: String {
        t("Makista can show what Music plays, with buttons to pause and skip. macOS will ask you to allow it.",
          "مکیستا می‌تواند آهنگ Music را نشان دهد، با دکمه‌های مکث و آهنگ بعدی. مک از شما اجازه می‌گیرد.")
    }
    #else
    private var explanation: String {
        t("Makista can show and control Music and Spotify. macOS will ask you to allow it. Other players, such as a browser, keep their details to themselves.",
          "مکیستا می‌تواند Music و Spotify را نشان دهد و کنترل کند. مک از شما اجازه می‌گیرد. پخش‌کننده‌های دیگر، مثل مرورگر، اطلاعاتشان را در اختیار نمی‌گذارند.")
    }
    #endif
    let widget: PlacedWidget
    private let data = NowPlayingData.shared
    @State private var dragged: Double?

    var body: some View {
        WidgetCard(title: NowPlayingWidget.title, symbol: NowPlayingWidget.symbol, width: 320) {
            if let track = data.state.value { player(track) }
            else if let problem = data.state.problem { ProblemView(problem: problem, symbol: "music.note") { EmptyView() } }
            else { CardLoading() }
            connections
            if widget.flag("sound", true) { Divider(); VolumeSlider(); OutputMenu() }
        }
        .task { await data.watch() }
        #if !APPSTORE
        // Also once the Mac is online again; lyrics that are there already are not asked for twice.
        .task(id: [data.state.value?.trackID ?? "", String(OnlineWatch.shared.turns)]) {
            if let track = data.state.value, showsLyrics { LyricsData.shared.load(title: track.title, artist: track.artist, album: track.album, duration: track.duration) }
        }
        #endif
    }

    #if !APPSTORE
    private var showsLyrics: Bool { widget.flag("lyrics", true) && DataStore.shared.settings.lyrics.isOn }
    #endif

    @ViewBuilder private func player(_ track: PlayingTrack) -> some View {
        HStack(spacing: 12) {
            Group {
                if let art = data.artwork { Image(nsImage: art).resizable().scaledToFill() }
                else { ZStack { Rectangle().fill(.primary.opacity(0.08)); Image(systemName: "music.note").font(.title).foregroundStyle(.secondary) } }
            }
            .frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title.isEmpty ? t("Unknown title", "بدون نام") : track.title).font(.headline).lineLimit(2)
                Text([track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " — ")).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                Button(t("Open \(track.player.title)", "باز کردن \(track.player.title)")) { NowPlayingWidget.open(track.player) }.buttonStyle(.link).font(.caption)
            }
        }
        if let length = track.duration {
            Ticking(every: track.state == .playing ? 1 : nil) { now in
                let place = dragged ?? track.position(at: now)
                VStack(spacing: 0) {
                    Slider(value: Binding(get: { min(place, length) }, set: { dragged = $0 }), in: 0...length) { editing in if !editing, let to = dragged { data.seek(to: to); dragged = nil } }
                        .controlSize(.small).accessibilityLabel(t("Position", "جای پخش")).accessibilityValue(WidgetDates.countdown(place))
                    HStack { Text(WidgetDates.countdown(place)); Spacer(); Text(WidgetDates.countdown(length)) }.font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                .leftToRight()
            }
        }
        HStack(spacing: 26) {
            IconButton(symbol: "backward.fill", label: t("Previous", "قبلی")) { data.previous() }
            IconButton(symbol: track.state == .playing ? "pause.fill" : "play.fill", label: track.state == .playing ? t("Pause", "توقف") : t("Play", "پخش")) { data.playPause() }.font(.title)
            IconButton(symbol: "forward.fill", label: t("Next", "بعدی")) { data.next() }
        }
        .font(.title3).frame(maxWidth: .infinity).leftToRight()
        #if !APPSTORE
        if showsLyrics { lyrics(track) }
        #endif
    }

    #if !APPSTORE
    @ViewBuilder private func lyrics(_ track: PlayingTrack) -> some View {
        switch LyricsData.shared.state {
        case .ready(let lyrics) where !lyrics.lines.isEmpty:
            Ticking(every: track.state == .playing ? 0.5 : nil) { now in
                let at = lyrics.current(at: track.position(at: now) + DataStore.shared.settings.lyrics.lead) ?? -1
                VStack(spacing: 3) {
                    ForEach([at, at + 1], id: \.self) { i in
                        Text(lyrics.lines.indices.contains(i) && !lyrics.lines[i].text.isEmpty ? lyrics.lines[i].text : "♪").font(i == at ? .callout.weight(.semibold) : .callout)
                            .foregroundStyle(i == at ? .primary : .secondary).lineLimit(2).multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        case .problem(let problem) where problem != .off: Text(problem == .notFound ? t("No lyrics for this song", "متن این آهنگ پیدا نشد") : problem.title).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        default: EmptyView()
        }
    }
    #endif

    /// Shown until a player is connected, and when macOS said no.
    @ViewBuilder private var connections: some View {
        let connected = DataStore.shared.settings.players.connected
        let missing = MusicPlayer.allCases.filter { $0.isInstalled && (!connected.contains($0) || data.connections[$0] == .denied) }
        if data.state.value == nil, !missing.isEmpty {
            VStack(spacing: 8) {
                ForEach(missing) { player in
                    if data.connections[player] == .denied { SystemSettingsButton(page: "Automation") }
                    else if player.process == nil { Button(t("Open \(player.title)", "باز کردن \(player.title)")) { NowPlayingWidget.open(player) } }
                    else { Button(t("Connect \(player.title)", "اتصال \(player.title)")) { Task { await data.connect(player) } }.buttonStyle(.borderedProminent) }
                }
                if connected.isEmpty {
                    Text(explanation)
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Photo Frame

enum PhotoFrameWidget: DockWidget {
    static let id = "photoFrame"
    static var title: String { t("Photo Frame", "قاب عکس") }
    static let symbol = "photo"
    static let group = DockWidgetGroup.media
    static var options: [WidgetOption] {
        [.init(id: "folder", title: t("Folder", "پوشه"), control: .folder, initial: ""),
         .number("every", t("A new photo every (seconds)", "عکس تازه هر (ثانیه)"), 5...86_400, step: 5, 60),
         .choice("order", t("Order", "ترتیب"), [("random", t("Random", "تصادفی")), ("name", t("By name", "بر اساس نام")), ("newest", t("Newest first", "تازه‌ترین اول"))]),
         .choice("fit", t("Photo", "عکس"), [("fill", t("Fills the frame", "قاب را پر کند")), ("whole", t("Shown whole", "کامل دیده شود"))]),
         .choice("click", t("Click", "کلیک"), [("next", t("Next photo", "عکس بعدی")), ("open", t("Open the photo", "باز کردن عکس")), ("card", t("Open the card", "باز کردن کارت"))])]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { PhotoFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { PhotoCard(widget: widget) }
    static func click(_ widget: PlacedWidget) -> Bool {
        let reel = PhotoReel.of(widget)
        guard let photo = reel.photo else { return false }
        switch widget.value("click", "next") {
        case "next": reel.move(1)
        case "open": NSWorkspace.shared.open(photo)
        default: return false
        }
        return true
    }
}

/// The photos of one copy's folder. Its face and its card share it.
@MainActor @Observable final class PhotoReel {
    enum State: Equatable { case noFolder, loading, missing, empty, ready }
    private(set) var state = State.noFolder
    private(set) var photo: URL?
    private(set) var image: NSImage?
    private(set) var count = 0
    private var files: [URL] = []
    private var index = 0
    private var source = ""
    private var changed = Date.now
    private var loading: Task<Void, Never>?
    private static var reels: [UUID: PhotoReel] = [:]

    static func of(_ widget: PlacedWidget) -> PhotoReel {
        if let known = reels[widget.id] { return known }
        let made = PhotoReel()
        reels[widget.id] = made
        return made
    }

    /// Runs while a view shows the photos.
    func run(_ widget: PlacedWidget) async {
        let folder = (widget.folder("folder") as NSString).expandingTildeInPath, order = widget.value("order", "random")
        guard !folder.isEmpty else { state = .noFolder; photo = nil; image = nil; files = []; count = 0; source = ""; return }
        if source != folder + order {
            state = .loading
            let found = try? await offMain { try Self.list(URL(filePath: folder, directoryHint: .isDirectory), order) }
            guard !Task.isCancelled else { return }
            guard let found else { state = .missing; photo = nil; image = nil; source = ""; return }
            source = folder + order
            files = found; count = found.count; index = 0
            if found.isEmpty { state = .empty; photo = nil; image = nil } else { state = .ready; show() }
        }
        while !Task.isCancelled {
            let wait = max(5, widget.number("every", 60)) - Date.now.timeIntervalSince(changed)
            if wait > 0 { try? await Task.sleep(for: .seconds(wait), tolerance: .seconds(1)); continue }
            move(1)
        }
    }

    func move(_ step: Int) {
        changed = .now
        guard files.count > 1 else { return }
        index = (index + step + files.count) % files.count
        show()
    }

    private func show() {
        guard files.indices.contains(index) else { return }
        changed = .now
        let url = files[index]
        photo = url
        loading?.cancel()
        loading = Task {
            // A small copy is decoded, never the full photo.
            let small = try? await offMain { () -> CGImage? in
                let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 900] as CFDictionary
                return CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options) }
            }
            guard !Task.isCancelled, photo == url else { return }
            image = small.flatMap { $0 }.map { NSImage(cgImage: $0, size: .zero) }
        }
    }

    nonisolated private static func list(_ folder: URL, _ order: String) throws -> [URL] {
        let keys: [URLResourceKey] = [.contentTypeKey, .contentModificationDateKey]
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: .skipsHiddenFiles)
        let photos = files.compactMap { url -> (URL, Date)? in
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.contentType?.conforms(to: .image) == true else { return nil }
            return (url, v.contentModificationDate ?? .distantPast)
        }
        switch order {
        case "name": return photos.map(\.0).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        case "newest": return photos.sorted { $0.1 > $1.1 }.map(\.0)
        default: return photos.map(\.0).shuffled()
        }
    }
}

private struct PhotoFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let reel = PhotoReel.of(widget), width = widget.size == .wide ? height * FaceSize.wide : height, edge = height * 0.07
        Group {
            if let image = reel.image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: widget.value("fit", "fill") == "fill" ? .fill : .fit)
                    .frame(width: width - edge * 2, height: height - edge * 2).clipShape(RoundedRectangle(cornerRadius: height * 0.17, style: .continuous))
                    .frame(width: width, height: height).contentShape(Rectangle())
                    .accessibilityElement().accessibilityLabel(PhotoFrameWidget.title).accessibilityValue(reel.photo?.lastPathComponent ?? "")
            } else if widget.size == .wide {
                WideFace(height: height, name: PhotoFrameWidget.title, title: reel.state == .loading ? t("Loading…", "در حال بارگذاری…") : reel.state == .empty ? t("No photos", "عکسی نیست") : t("No folder", "پوشه‌ای نیست"),
                         detail: reel.state == .loading ? "" : t("Click to choose", "برای انتخاب کلیک کنید")) { FaceSymbol(height: height, name: "photo") }
            } else { SmallFace(height: height, name: PhotoFrameWidget.title, value: "") { FaceSymbol(height: height, name: "photo") } }
        }
        .task(id: widget) { await reel.run(widget) }
    }
}

private struct PhotoCard: View {
    let widget: PlacedWidget
    @Environment(\.setWidgetOption) private var setOption
    var body: some View {
        let reel = PhotoReel.of(widget)
        WidgetCard(title: PhotoFrameWidget.title, symbol: PhotoFrameWidget.symbol, width: 340) {
            switch reel.state {
            case .loading: CardLoading()
            case .noFolder: empty(t("No folder chosen", "پوشه‌ای انتخاب نشده"), t("Choose the folder whose photos you want to see.", "پوشه‌ای را که می‌خواهید عکس‌هایش را ببینید انتخاب کنید."))
            case .missing: empty(t("The folder can’t be opened", "پوشه باز نشد"), t("It may have been moved or deleted. Choose it again.", "شاید جابه‌جا یا حذف شده باشد. دوباره انتخابش کنید."))
            case .empty: empty(t("No photos in this folder", "در این پوشه عکسی نیست"), t("Put photos in it, or choose another one.", "عکس در آن بگذارید یا پوشهٔ دیگری انتخاب کنید."))
            case .ready:
                Group {
                    if let image = reel.image { Image(nsImage: image).resizable().scaledToFit() }
                    else { ZStack { Rectangle().fill(.primary.opacity(0.06)); Text(t("This photo can’t be read", "این عکس خوانده نشد")).font(.callout).foregroundStyle(.secondary) } }
                }
                .frame(maxWidth: .infinity).frame(height: 210).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                HStack {
                    IconButton(symbol: "chevron.backward", label: t("Previous Photo", "عکس قبلی")) { reel.move(-1) }.disabled(reel.count < 2)
                    Text(reel.photo?.lastPathComponent ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity)
                    IconButton(symbol: "chevron.forward", label: t("Next Photo", "عکس بعدی")) { reel.move(1) }.disabled(reel.count < 2)
                }
            }
        } accessory: {
            if let photo = reel.photo { IconButton(symbol: "arrow.up.forward.square", label: t("Open the Photo", "باز کردن عکس")) { NSWorkspace.shared.open(photo) } }
            if reel.state == .ready, setOption != nil { IconButton(symbol: "folder", label: t("Choose Another Folder", "انتخاب پوشهٔ دیگر"), action: choose) }
        }
        .task(id: widget) { await reel.run(widget) }
    }

    private func empty(_ title: String, _ advice: String) -> some View {
        CardEmpty(symbol: "photo.on.rectangle", title: title, advice: setOption == nil ? advice + " " + t("It is in this widget’s settings.", "جایش در تنظیمات همین ابزارک است.") : advice) {
            if setOption != nil { Button(t("Choose Folder…", "انتخاب پوشه…"), action: choose).buttonStyle(.borderedProminent) }
        }
    }
    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.prompt = t("Choose", "انتخاب")
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            setOption?("folder", url.path(percentEncoded: false))
            #if APPSTORE
            setOption?("folder" + PlacedWidget.bookmarkEnding, KeptFile.bookmark(url)?.base64EncodedString() ?? "")
            #endif
        }
    }
}

// MARK: - Mirror

enum MirrorWidget: DockWidget {
    static let id = "mirror"
    static var title: String { t("Mirror", "آینه") }
    static let symbol = "person.crop.square"
    static let group = DockWidgetGroup.media
    static var options: [WidgetOption] {
        [.toggle("flip", t("Like a mirror", "مثل آینه"), true),
         .choice("camera", t("Camera", "دوربین"), [("", t("The Mac’s usual one", "همان که مک انتخاب می‌کند"))] + MirrorCamera.cameras.map { ($0.uniqueID, $0.localizedName) })]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { MirrorFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { MirrorCard(widget: widget) }
}

/// Shows the camera and nothing more: there is no output that could record or keep a picture.
final class MirrorCamera: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "app.makista.mirror")

    static var cameras: [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external], mediaType: .video, position: .unspecified).devices
    }
    /// False when the camera can't be used.
    func start(_ id: String) async -> Bool {
        await withCheckedContinuation { done in
            queue.async { [self] in
                session.beginConfiguration()
                session.inputs.forEach(session.removeInput)
                let camera = AVCaptureDevice(uniqueID: id) ?? .default(for: .video)
                if let camera, let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) { session.addInput(input) }
                session.commitConfiguration()
                if !session.inputs.isEmpty { session.startRunning() }
                done.resume(returning: session.isRunning)
            }
        }
    }
    func stop() { queue.async { [self] in session.stopRunning(); session.inputs.forEach(session.removeInput) } }
}

private struct MirrorPreview: NSViewRepresentable {
    let session: AVCaptureSession, flip: Bool
    final class Holder: NSView {
        let preview = AVCaptureVideoPreviewLayer()
        override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; preview.videoGravity = .resizeAspectFill; layer?.addSublayer(preview) }
        required init?(coder: NSCoder) { nil }
        override func layout() { super.layout(); CATransaction.begin(); CATransaction.setDisableActions(true); preview.frame = bounds; CATransaction.commit() }
    }
    func makeNSView(context: Context) -> Holder { let view = Holder(); view.preview.session = session; return view }
    func updateNSView(_ view: Holder, context: Context) {
        // Turned as a layer, so it also works for cameras that can't mirror by themselves.
        view.preview.connection?.automaticallyAdjustsVideoMirroring = false
        if view.preview.connection?.isVideoMirroringSupported == true { view.preview.connection?.isVideoMirrored = flip }
    }
}

private struct MirrorFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        if widget.size == .wide {
            WideFace(height: height, name: MirrorWidget.title, title: MirrorWidget.title, detail: t("Click to look", "برای دیدن کلیک کنید")) { FaceSymbol(height: height, name: MirrorWidget.symbol) }
        } else { SmallFace(height: height, name: MirrorWidget.title, value: "") { FaceSymbol(height: height, name: MirrorWidget.symbol) } }
    }
}

private struct MirrorCard: View {
    let widget: PlacedWidget
    @State private var camera = MirrorCamera()
    @State private var status = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var works: Bool?
    /// macOS closes an app that asks for the camera without this text.
    private var canAsk: Bool { Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") != nil }

    var body: some View {
        WidgetCard(title: MirrorWidget.title, symbol: MirrorWidget.symbol, width: 340) {
            if status == .authorized {
                if works == false {
                    CardEmpty(symbol: "video.slash", title: t("No camera can be used", "دوربینی در دسترس نیست"), advice: t("Connect one, or close the app that is using it.", "یک دوربین وصل کنید یا برنامه‌ای را که از آن استفاده می‌کند ببندید."))
                } else {
                    MirrorPreview(session: camera.session, flip: widget.flag("flip", true)).frame(height: 230).background(.black).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityLabel(t("Camera picture", "تصویر دوربین"))
                    Text(t("Only shown here. Nothing is recorded.", "فقط همین‌جا دیده می‌شود. چیزی ضبط نمی‌شود.")).font(.caption).foregroundStyle(.secondary)
                }
            } else if status == .notDetermined {
                CardEmpty(symbol: "video", title: t("See yourself before a call", "پیش از تماس خودتان را ببینید"),
                          advice: canAsk ? t("The camera is on only while this card is open. Nothing is recorded.", "دوربین فقط تا وقتی این کارت باز است روشن می‌ماند. چیزی ضبط نمی‌شود.") : DataProblem.calendarUnavailable.advice) {
                    if canAsk {
                        Button(t("Use the Camera", "استفاده از دوربین")) { Task { _ = await AVCaptureDevice.requestAccess(for: .video); status = AVCaptureDevice.authorizationStatus(for: .video) } }.buttonStyle(.borderedProminent)
                        Text(t("macOS will ask you to allow it.", "مک از شما اجازه می‌گیرد.")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else {
                CardEmpty(symbol: "video.slash", title: t("Makista can’t use the camera", "مکیستا اجازهٔ دوربین ندارد"), advice: t("In System Settings, open Privacy & Security, then Camera, and turn on Makista.", "در تنظیمات سیستم، به Privacy & Security و سپس Camera بروید و Makista را روشن کنید.")) { SystemSettingsButton(page: "Camera") }
            }
        }
        .task(id: "\(status.rawValue)\(widget.value("camera", ""))") { if status == .authorized { works = await camera.start(widget.value("camera", "")) } }
        .onDisappear { camera.stop() }
    }
}
