import Carbon.HIToolbox
import MakistaKit
import PadKit

/// A ready-made layout. Shortcuts are each app's own defaults.
struct PadTemplate: Identifiable {
    let id: String
    let name: () -> String
    let apps: [String]
    let left: PadSlider, right: PadSlider, bottom: PadSlider
    let buttons: [PadButton]
    var draws = true

    @MainActor var title: String { name() }

    @MainActor func make() -> PadLayout {
        PadLayout(name: apps.isEmpty ? "" : title, apps: apps, left: left, right: right, bottom: bottom,
                  buttons: buttons.map { var b = $0; b.id = UUID(); return b }, buttonsEnabled: !buttons.isEmpty, drawEnabled: draws)
    }

    static func forApp(_ id: String) -> PadTemplate? { all.first { $0.apps.contains { PadLayout.isSameApp($0, id) } } }

    // MARK: Building blocks

    private static let c = KeyCombo.command, s = KeyCombo.shift, o = KeyCombo.option, k = KeyCombo.control

    private static func b(_ kind: ActionKind) -> PadButton { PadButton(PadAction(kind)) }
    private static func b(_ en: String, _ fa: String, _ symbol: String, _ key: Int, _ mods: UInt64 = 0) -> PadButton {
        // The title is translated when shown, so it follows the language: see `persianTitle`.
        assert(localizedTitles[en] == nil || localizedTitles[en] == fa, "two translations for \(en)")
        localizedTitles[en] = fa
        return PadButton(.key(UInt16(key), mods), title: en, symbol: symbol)
    }
    nonisolated(unsafe) private static var localizedTitles: [String: String] = [:]
    /// The Persian for a template's own title. Asking builds the templates, which is what fills the list.
    static func persianTitle(_ english: String) -> String? { _ = all; return localizedTitles[english] }

    private static func app(_ name: String, _ ids: [String], left: PadSlider = PadSlider(.scroll), right: PadSlider = PadSlider(.zoom),
                            bottom: PadSlider = PadSlider(.off), _ buttons: [PadButton]) -> PadTemplate {
        PadTemplate(id: name, name: { name }, apps: ids, left: left, right: right, bottom: bottom, buttons: buttons)
    }
    private static func general(_ en: String, _ fa: String, left: PadSlider = PadSlider(.brightness), right: PadSlider = PadSlider(.volume),
                                bottom: PadSlider = PadSlider(.off), draws: Bool = true, _ buttons: [PadButton]) -> PadTemplate {
        PadTemplate(id: "general." + en, name: { MainActor.assumeIsolated { t(en, fa) } }, apps: [], left: left, right: right, bottom: bottom,
                    buttons: buttons, draws: draws)
    }
    private static let undo = PadSlider(.undoRedo), tabs = PadSlider(.switchTabs, steps: 8), scroll = PadSlider(.scroll)
    private static let volume = PadSlider(.volume), zoom = PadSlider(.zoom), track = PadSlider(.trackPosition)
    private static func pair(_ up: PadAction, _ down: PadAction, steps: Int = 10) -> PadSlider {
        PadSlider(.custom, steps: steps, increase: up, decrease: down)
    }

    static let all: [PadTemplate] = generalTemplates + assistants + browsers + developer + everydayApps + media + design + office

    private static let generalTemplates: [PadTemplate] = [
        general("Media", "رسانه", bottom: track, [b(.previousTrack), b(.playPause), b(.nextTrack), b(.mute)]),
        general("Everyday", "روزمره", [b(.copy), b(.paste), b(.undo), b(.screenshotArea), b(.missionControl)]),
        general("Windows and Spaces", "پنجره‌ها و دسکتاپ‌ها", left: PadSlider(.switchApps, steps: 8), right: PadSlider(.switchDesktops, steps: 4),
                [b(.missionControl), b(.appWindows), b(.showDesktop), b(.minimize), b(.fullScreen)]),
        general("Browsing", "وب‌گردی", left: scroll, right: tabs, [b(.back), b(.forward), b(.reload), b(.newTab), b(.closeTab)]),
        general("Writing", "نوشتن", left: undo, right: scroll, [b(.cut), b(.copy), b(.paste), b(.selectAll)]),
        general("Reading", "خواندن", left: PadSlider(.brightness), right: scroll, bottom: zoom, [b(.back), b(.forward), b(.fullScreen)]),
        general("Screenshots", "عکس صفحه", [b(.screenshotFull), b(.screenshotArea), b(.screenshotTools)]),
        general("Presenter", "ارائه", right: volume, draws: false,
                [b("Previous", "قبلی", "chevron.left", kVK_LeftArrow), b("Next", "بعدی", "chevron.right", kVK_RightArrow), b("End", "پایان", "xmark", kVK_Escape)]),
        general("Video", "ویدئو", left: PadSlider(.brightness), bottom: pair(.key(UInt16(kVK_RightArrow)), .key(UInt16(kVK_LeftArrow)), steps: 12),
                [b("Play", "پخش", "playpause.fill", kVK_Space), b(.fullScreen), b(.mute)]),
        general("Mac Controls", "کنترل‌های مک", bottom: PadSlider(.keyboardBrightness), [b(.spotlight), b(.showDesktop), b(.sleepDisplay), b(.lockScreen)]),
        general("Minimal", "ساده", draws: false, []),
    ]

    private static let assistants: [PadTemplate] = [
        app("Claude", ["com.anthropic.claudefordesktop"], left: scroll, right: zoom, [b("New Chat", "گفت‌وگوی تازه", "square.and.pencil", kVK_ANSI_N, c), b(.copy), b(.paste), b(.undo)]),
        app("ChatGPT", ["com.openai.chat"], left: scroll, right: zoom, [b("New Chat", "گفت‌وگوی تازه", "square.and.pencil", kVK_ANSI_N, c), b(.copy), b(.paste), b(.undo)]),
        app("Codex", ["com.openai.codex"], left: scroll, right: zoom, [b("New Chat", "گفت‌وگوی تازه", "square.and.pencil", kVK_ANSI_N, c), b(.copy), b(.paste), b(.undo)]),
    ]

    private static let browserButtons = [b(.back), b(.forward), b(.reload), b(.newTab), b(.closeTab), b("Reopen", "باز کردن دوباره", "arrow.uturn.left.square", kVK_ANSI_T, c | s)]
    private static let browsers: [PadTemplate] = [
        app("Safari", ["com.apple.Safari"], left: scroll, right: tabs, bottom: zoom,
            browserButtons + [b("All Tabs", "همهٔ زبانه‌ها", "square.grid.2x2", kVK_ANSI_Backslash, c | s), b("Reader", "حالت خواندن", "doc.plaintext", kVK_ANSI_R, c | s)]),
        app("Chrome", ["com.google.Chrome"], left: scroll, right: tabs, bottom: zoom, browserButtons + [b("Find", "یافتن", "magnifyingglass", kVK_ANSI_F, c)]),
    ]

    private static let developer: [PadTemplate] = [
        app("Xcode", ["com.apple.dt.Xcode"], right: undo, [b("Build", "ساخت", "hammer", kVK_ANSI_B, c), b("Run", "اجرا", "play.fill", kVK_ANSI_R, c), b("Stop", "توقف", "stop.fill", kVK_ANSI_Period, c),
            b("Test", "تست", "checkmark.diamond", kVK_ANSI_U, c), b("Open Quickly", "باز کردن سریع", "magnifyingglass", kVK_ANSI_O, c | s)]),
        app("VS Code", ["com.microsoft.VSCode"], right: tabs, [b("Commands", "فرمان‌ها", "command", kVK_ANSI_P, c | s), b("Go to File", "رفتن به فایل", "doc", kVK_ANSI_P, c), b("Terminal", "ترمینال", "terminal", kVK_ANSI_Grave, k),
            b("Side Bar", "نوار کناری", "sidebar.left", kVK_ANSI_B, c), b("Comment", "توضیح", "text.bubble", kVK_ANSI_Slash, c)]),
        app("Cursor", ["com.todesktop.230313mzl4w4u92"], right: tabs, [b("Commands", "فرمان‌ها", "command", kVK_ANSI_P, c | s), b("Go to File", "رفتن به فایل", "doc", kVK_ANSI_P, c), b("Chat", "گفت‌وگو", "bubble.left", kVK_ANSI_L, c),
            b("Edit Here", "ویرایش همین‌جا", "sparkles", kVK_ANSI_K, c)]),
        app("Terminal", ["com.apple.Terminal"], right: tabs, bottom: zoom, [b(.newTab), b("Clear", "پاک کردن", "eraser", kVK_ANSI_K, c), b("Interrupt", "قطع", "stop.fill", kVK_ANSI_C, k), b(.copy), b(.paste)]),
    ]

    private static let everydayApps: [PadTemplate] = [
        app("Finder", ["com.apple.finder"], right: tabs, [b(.back), b(.forward), b("Quick Look", "نگاه سریع", "eye", kVK_ANSI_Y, c), b("New Folder", "پوشهٔ تازه", "folder.badge.plus", kVK_ANSI_N, c | s), b("Get Info", "اطلاعات", "info.circle", kVK_ANSI_I, c)]),
        app("Mail", ["com.apple.mail"], right: pair(.key(UInt16(kVK_UpArrow)), .key(UInt16(kVK_DownArrow))), [b("New", "تازه", "square.and.pencil", kVK_ANSI_N, c), b("Reply", "پاسخ", "arrowshape.turn.up.left", kVK_ANSI_R, c),
            b("Forward", "بازفرستادن", "arrowshape.turn.up.right", kVK_ANSI_F, c | s), b("Archive", "بایگانی", "archivebox", kVK_ANSI_A, c | k), b("Get Mail", "دریافت", "arrow.clockwise", kVK_ANSI_N, c | s)]),
        app("Notes", ["com.apple.Notes"], right: undo, [b("New Note", "یادداشت تازه", "square.and.pencil", kVK_ANSI_N, c), b("Checklist", "فهرست کار", "checklist", kVK_ANSI_L, c | s), b("Title", "عنوان", "textformat.size", kVK_ANSI_T, c | s), b("Body", "متن", "text.alignleft", kVK_ANSI_B, c | s)]),
        app("Messages", ["com.apple.MobileSMS"], right: volume, [b("New Message", "پیام تازه", "square.and.pencil", kVK_ANSI_N, c), b("Find", "یافتن", "magnifyingglass", kVK_ANSI_F, c), b(.copy), b(.paste)]),
        app("Photos", ["com.apple.Photos"], left: zoom, right: pair(.key(UInt16(kVK_RightArrow)), .key(UInt16(kVK_LeftArrow))), [b("Edit", "ویرایش", "slider.horizontal.3", kVK_Return), b("Favorite", "دلخواه", "heart", kVK_ANSI_Period),
            b("Rotate", "چرخش", "rotate.left", kVK_ANSI_R, c), b("Info", "اطلاعات", "info.circle", kVK_ANSI_I, c)]),
        app("Slack", ["com.tinyspeck.slackmacgap"], [b("Jump To", "پرش", "magnifyingglass", kVK_ANSI_K, c), b("Unreads", "خوانده‌نشده", "tray", kVK_ANSI_A, c | s), b("Threads", "رشته‌ها", "bubble.left.and.bubble.right", kVK_ANSI_T, c | s), b(.back), b(.forward)]),
        app("Zoom", ["us.zoom.xos"], left: PadSlider(.brightness), right: volume, [b("Mute", "بی‌صدا", "mic.slash", kVK_ANSI_A, c | s), b("Camera", "دوربین", "video.slash", kVK_ANSI_V, c | s), b("Share", "اشتراک صفحه", "rectangle.on.rectangle", kVK_ANSI_S, c | s), b("Raise Hand", "بالا بردن دست", "hand.raised", kVK_ANSI_Y, o)]),
        app("Notion", ["notion.id"], right: undo, [b("New Page", "صفحهٔ تازه", "square.and.pencil", kVK_ANSI_N, c), b("Search", "جست‌وجو", "magnifyingglass", kVK_ANSI_P, c), b("Side Bar", "نوار کناری", "sidebar.left", kVK_ANSI_Backslash, c), b(.newTab)]),
    ]

    private static let media: [PadTemplate] = [
        app("Music", ["com.apple.Music"], left: PadSlider(.brightness), right: volume, bottom: track, [b(.previousTrack), b(.playPause), b(.nextTrack)]),
        app("Spotify", ["com.spotify.client"], left: PadSlider(.brightness), right: volume, bottom: track, [b(.previousTrack), b(.playPause), b(.nextTrack), b("Search", "جست‌وجو", "magnifyingglass", kVK_ANSI_K, c)]),
        app("Final Cut Pro", ["com.apple.FinalCut"], left: undo, right: zoom, bottom: pair(.key(UInt16(kVK_RightArrow)), .key(UInt16(kVK_LeftArrow)), steps: 24),
            [b("Play", "پخش", "playpause.fill", kVK_Space), b("Blade", "برش", "scissors", kVK_ANSI_B, c), b("In", "شروع", "arrow.right.to.line", kVK_ANSI_I), b("Out", "پایان", "arrow.left.to.line", kVK_ANSI_O), b("Marker", "نشانه", "bookmark", kVK_ANSI_M)]),
        app("Logic Pro", ["com.apple.logic10"], left: undo, right: volume, [b("Play", "پخش", "playpause.fill", kVK_Space), b("Record", "ضبط", "record.circle", kVK_ANSI_R), b("Cycle", "چرخه", "repeat", kVK_ANSI_C), b("Metronome", "مترونوم", "metronome", kVK_ANSI_K), b("Mixer", "میکسر", "slider.vertical.3", kVK_ANSI_X)]),
        app("Premiere Pro", ["com.adobe.PremierePro"], left: undo, right: pair(.key(UInt16(kVK_ANSI_Equal)), .key(UInt16(kVK_ANSI_Minus))), bottom: pair(.key(UInt16(kVK_RightArrow)), .key(UInt16(kVK_LeftArrow)), steps: 24),
            [b("Play", "پخش", "playpause.fill", kVK_Space), b("Cut", "برش", "scissors", kVK_ANSI_K, c), b("In", "شروع", "arrow.right.to.line", kVK_ANSI_I), b("Out", "پایان", "arrow.left.to.line", kVK_ANSI_O), b("Marker", "نشانه", "bookmark", kVK_ANSI_M)]),
        app("After Effects", ["com.adobe.AfterEffects"], left: undo, right: pair(.key(UInt16(kVK_ANSI_Equal)), .key(UInt16(kVK_ANSI_Minus))), bottom: pair(.key(UInt16(kVK_RightArrow), c), .key(UInt16(kVK_LeftArrow), c), steps: 24),
            [b("Preview", "پیش‌نمایش", "play.fill", kVK_Space), b("Split", "جدا کردن", "scissors", kVK_ANSI_D, c | s), b("Easy Ease", "حرکت نرم", "point.topleft.down.to.point.bottomright.curvepath", kVK_F9), b("Duplicate", "تکثیر", "plus.square.on.square", kVK_ANSI_D, c)]),
    ]

    private static let design: [PadTemplate] = [
        app("Figma", ["com.figma.Desktop"], left: undo, right: zoom, [b("Move", "جابه‌جایی", "cursorarrow", kVK_ANSI_V), b("Frame", "قاب", "number", kVK_ANSI_F), b("Rectangle", "مستطیل", "rectangle", kVK_ANSI_R), b("Text", "متن", "textformat", kVK_ANSI_T), b("Pen", "قلم", "pencil.tip", kVK_ANSI_P), b("Duplicate", "تکثیر", "plus.square.on.square", kVK_ANSI_D, c)]),
        app("Photoshop", ["com.adobe.Photoshop"], left: pair(.key(UInt16(kVK_ANSI_RightBracket)), .key(UInt16(kVK_ANSI_LeftBracket)), steps: 14), right: zoom, bottom: undo,
            [b("Brush", "قلم‌مو", "paintbrush", kVK_ANSI_B), b("Eraser", "پاک‌کن", "eraser", kVK_ANSI_E), b("Move", "جابه‌جایی", "arrow.up.and.down.and.arrow.left.and.right", kVK_ANSI_V), b("New Layer", "لایهٔ تازه", "square.3.layers.3d", kVK_ANSI_N, c | s), b("Transform", "تغییر شکل", "crop.rotate", kVK_ANSI_T, c)]),
    ]

    private static let format = [b("Bold", "پررنگ", "bold", kVK_ANSI_B, c), b("Italic", "کج", "italic", kVK_ANSI_I, c)]
    private static let present = b("Present", "نمایش", "play.rectangle", kVK_ANSI_P, c | o)
    private static let office: [PadTemplate] = [
        app("Pages", ["com.apple.Pages", "com.apple.iWork.Pages"], right: undo, format + [b("Underline", "زیرخط", "underline", kVK_ANSI_U, c), b(.copy), b(.paste)]),
        app("Keynote", ["com.apple.Keynote", "com.apple.iWork.Keynote"], right: undo, [b("New Slide", "اسلاید تازه", "plus.rectangle", kVK_ANSI_N, c | s), present, b("Duplicate", "تکثیر", "plus.square.on.square", kVK_ANSI_D, c), b("Group", "گروه", "square.on.square.dashed", kVK_ANSI_G, c | o)]),
        app("Numbers", ["com.apple.Numbers", "com.apple.iWork.Numbers"], right: undo, format + [b(.copy), b(.paste)]),
        app("Word", ["com.microsoft.Word"], right: undo, format + [b("Underline", "زیرخط", "underline", kVK_ANSI_U, c), b("Find", "یافتن", "magnifyingglass", kVK_ANSI_F, c), b("Save", "ذخیره", "square.and.arrow.down", kVK_ANSI_S, c)]),
        app("Excel", ["com.microsoft.Excel"], right: undo, [b("AutoSum", "جمع", "sum", kVK_ANSI_T, c | s), b("Filter", "صافی", "line.3.horizontal.decrease", kVK_ANSI_F, c | s), b("Edit Cell", "ویرایش خانه", "pencil", kVK_ANSI_U, k), b("Save", "ذخیره", "square.and.arrow.down", kVK_ANSI_S, c)]),
        app("PowerPoint", ["com.microsoft.Powerpoint"], right: undo, [b("New Slide", "اسلاید تازه", "plus.rectangle", kVK_ANSI_N, c | s), b("Slide Show", "نمایش اسلاید", "play.rectangle", kVK_Return, c | s), b("Duplicate", "تکثیر", "plus.square.on.square", kVK_ANSI_D, c), b("Group", "گروه", "square.on.square.dashed", kVK_ANSI_G, c | o)]),
    ]
}
