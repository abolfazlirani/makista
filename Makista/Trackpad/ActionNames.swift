import AppKit
import Carbon.HIToolbox
import MakistaKit
import PadKit

extension ActionKind {
    @MainActor var title: String {
        switch self {
        case .none: t("Nothing", "هیچ‌کار")
        case .playPause: t("Play/Pause", "پخش/توقف")
        case .nextTrack: t("Next Track", "آهنگ بعدی")
        case .previousTrack: t("Previous Track", "آهنگ قبلی")
        case .volumeUp: t("Volume Up", "صدای بیشتر")
        case .volumeDown: t("Volume Down", "صدای کمتر")
        case .mute: t("Mute", "بی‌صدا")
        case .brightnessUp: t("Brighter", "نور بیشتر")
        case .brightnessDown: t("Dimmer", "نور کمتر")
        case .sleepDisplay: t("Sleep Display", "خاموشی صفحه")
        case .lockScreen: t("Lock Screen", "قفل صفحه")
        case .screenshotFull: t("Screenshot of Screen", "عکس از کل صفحه")
        case .screenshotArea: t("Screenshot of Area", "عکس از بخشی از صفحه")
        case .screenshotTools: t("Screenshot Tools", "ابزار عکس صفحه")
        case .missionControl: t("Mission Control", "میشن کنترل")
        case .appWindows: t("App Windows", "پنجره‌های برنامه")
        case .showDesktop: t("Show Desktop", "نمایش دسکتاپ")
        case .spotlight: t("Spotlight", "اسپات‌لایت")
        case .copy: t("Copy", "کپی")
        case .paste: t("Paste", "چسباندن")
        case .cut: t("Cut", "برش")
        case .undo: t("Undo", "واگرد")
        case .redo: t("Redo", "ازنو")
        case .selectAll: t("Select All", "انتخاب همه")
        case .newTab: t("New Tab", "زبانهٔ تازه")
        case .closeTab: t("Close Tab", "بستن زبانه")
        case .nextTab: t("Next Tab", "زبانهٔ بعدی")
        case .previousTab: t("Previous Tab", "زبانهٔ قبلی")
        case .back: t("Back", "عقب")
        case .forward: t("Forward", "جلو")
        case .reload: t("Reload", "بارگذاری دوباره")
        case .minimize: t("Minimize", "کوچک کردن پنجره")
        case .fullScreen: t("Full Screen", "تمام‌صفحه")
        case .lastApp: t("Switch to Last App", "رفتن به برنامهٔ قبلی")
        case .open: t("Open App, File or Folder", "باز کردن برنامه، فایل یا پوشه")
        case .link: t("Open a Link", "باز کردن لینک")
        case .shortcut: t("Keyboard Shortcut", "میان‌بر صفحه‌کلید")
        case .typeText: t("Type Text", "نوشتن متن")
        case .runShortcut: t("Run a Shortcut", "اجرای Shortcut")
        }
    }

    var symbol: String {
        switch self {
        case .none: "circle.dashed"
        case .playPause: "playpause.fill"
        case .nextTrack: "forward.fill"
        case .previousTrack: "backward.fill"
        case .volumeUp: "speaker.wave.3.fill"
        case .volumeDown: "speaker.wave.1.fill"
        case .mute: "speaker.slash.fill"
        case .brightnessUp: "sun.max.fill"
        case .brightnessDown: "sun.min.fill"
        case .sleepDisplay: "moon.zzz.fill"
        case .lockScreen: "lock.fill"
        case .screenshotFull: "camera.viewfinder"
        case .screenshotArea: "rectangle.dashed"
        case .screenshotTools: "camera.badge.ellipsis"
        case .missionControl: "rectangle.3.group"
        case .appWindows: "macwindow.on.rectangle"
        case .showDesktop: "menubar.dock.rectangle"
        case .spotlight: "magnifyingglass"
        case .copy: "doc.on.doc"
        case .paste: "doc.on.clipboard"
        case .cut: "scissors"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .selectAll: "selection.pin.in.out"
        case .newTab: "plus.square"
        case .closeTab: "xmark.square"
        case .nextTab: "arrow.right.square"
        case .previousTab: "arrow.left.square"
        case .back: "chevron.left"
        case .forward: "chevron.right"
        case .reload: "arrow.clockwise"
        case .minimize: "minus.rectangle"
        case .fullScreen: "arrow.up.left.and.arrow.down.right"
        case .lastApp: "arrow.left.arrow.right"
        case .open: "folder"
        case .link: "link"
        case .shortcut: "command"
        case .typeText: "text.cursor"
        case .runShortcut: "square.2.layers.3d"
        }
    }
}

extension ActionKind.Group {
    @MainActor var title: String {
        switch self {
        case .sound: t("Music and Sound", "موسیقی و صدا")
        case .screen: t("Screen", "صفحه")
        case .mac: t("Your Mac", "مک")
        case .editing: t("Editing", "ویرایش")
        case .tabs: t("Tabs and Windows", "زبانه‌ها و پنجره‌ها")
        case .custom: t("Your Own", "دلخواه")
        }
    }
}

extension PadAction {
    @MainActor var label: String {
        switch kind {
        case .shortcut: combo?.label ?? kind.title
        case .open where !value.isEmpty: FileManager.default.displayName(atPath: value)
        case .link where !value.isEmpty: URL(string: value)?.host() ?? value
        case .runShortcut where !value.isEmpty, .typeText where !value.isEmpty: value
        default: kind.title
        }
    }
}

extension PadButton {
    /// Titles that came from a template follow the app's language; the user's own titles stay as typed.
    @MainActor var label: String {
        if title.isEmpty { return action.label }
        return t(title, PadTemplate.persianTitle(title) ?? title)
    }
    var icon: String { symbol.isEmpty ? action.kind.symbol : symbol }
}

extension SliderKind {
    @MainActor var title: String {
        switch self {
        case .off: t("Off", "خاموش")
        case .volume: t("Volume", "صدا")
        case .brightness: t("Brightness", "نور صفحه")
        case .keyboardBrightness: t("Keyboard Brightness", "نور صفحه‌کلید")
        case .scroll: t("Scroll", "پیمایش")
        case .zoom: t("Zoom", "بزرگ‌نمایی")
        case .switchApps: t("Switch Apps", "جابه‌جایی برنامه‌ها")
        case .switchTabs: t("Switch Tabs", "جابه‌جایی زبانه‌ها")
        case .switchDesktops: t("Switch Desktops", "جابه‌جایی دسکتاپ‌ها")
        case .undoRedo: t("Undo and Redo", "واگرد و ازنو")
        case .trackPosition: t("Place in the Track", "جای پخش آهنگ")
        case .custom: t("Two Actions of Your Own", "دو کار دلخواه")
        }
    }
    var symbol: String {
        switch self {
        case .off: "circle.slash"
        case .volume: "speaker.wave.2.fill"
        case .brightness: "sun.max.fill"
        case .keyboardBrightness: "light.max"
        case .scroll: "arrow.up.and.down"
        case .zoom: "plus.magnifyingglass"
        case .switchApps: "square.stack"
        case .switchTabs: "rectangle.on.rectangle"
        case .switchDesktops: "rectangle.split.3x1"
        case .undoRedo: "arrow.uturn.backward"
        case .trackPosition: "timeline.selection"
        case .custom: "slider.horizontal.3"
        }
    }
}

extension HoldKey {
    var symbol: String {
        switch self {
        case .leftCommand, .rightCommand: "⌘"
        case .leftOption, .rightOption: "⌥"
        case .leftControl, .rightControl: "⌃"
        case .leftShift, .rightShift: "⇧"
        case .function: "fn"
        }
    }
    @MainActor var title: String {
        switch self {
        case .leftCommand, .leftOption, .leftControl, .leftShift: t("Left \(symbol)", "\(symbol) چپ")
        case .rightCommand, .rightOption, .rightControl, .rightShift: t("Right \(symbol)", "\(symbol) راست")
        case .function: symbol
        }
    }
}

