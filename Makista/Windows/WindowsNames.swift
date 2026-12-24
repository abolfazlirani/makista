import MakistaKit
import SwiftUI

@MainActor extension WindowPlace {
    /// Thirds and quarters are named by where they lie, which differs on an upright screen.
    func title(portrait: Bool = false) -> String {
        switch self {
        case .leftHalf: t("Left Half", "نیمهٔ چپ")
        case .rightHalf: t("Right Half", "نیمهٔ راست")
        case .centerHalf: t("Middle Half", "نیمهٔ میانی")
        case .topHalf: t("Top Half", "نیمهٔ بالا")
        case .bottomHalf: t("Bottom Half", "نیمهٔ پایین")
        case .topLeft: t("Top Left", "بالا چپ")
        case .topRight: t("Top Right", "بالا راست")
        case .bottomLeft: t("Bottom Left", "پایین چپ")
        case .bottomRight: t("Bottom Right", "پایین راست")
        case .firstThird: portrait ? t("Top Third", "یک‌سوم بالا") : t("Left Third", "یک‌سوم چپ")
        case .centerThird: t("Middle Third", "یک‌سوم میانی")
        case .lastThird: portrait ? t("Bottom Third", "یک‌سوم پایین") : t("Right Third", "یک‌سوم راست")
        case .firstTwoThirds: portrait ? t("Top Two Thirds", "دوسوم بالا") : t("Left Two Thirds", "دوسوم چپ")
        case .centerTwoThirds: t("Middle Two Thirds", "دوسوم میانی")
        case .lastTwoThirds: portrait ? t("Bottom Two Thirds", "دوسوم پایین") : t("Right Two Thirds", "دوسوم راست")
        case .firstFourth: portrait ? t("Top Quarter Strip", "یک‌چهارم بالا") : t("Left Quarter Strip", "یک‌چهارم چپ")
        case .secondFourth: portrait ? t("Second Strip from the Top", "یک‌چهارم دوم از بالا") : t("Second Strip from the Left", "یک‌چهارم دوم از چپ")
        case .thirdFourth: portrait ? t("Third Strip from the Top", "یک‌چهارم سوم از بالا") : t("Third Strip from the Left", "یک‌چهارم سوم از چپ")
        case .lastFourth: portrait ? t("Bottom Quarter Strip", "یک‌چهارم پایین") : t("Right Quarter Strip", "یک‌چهارم راست")
        case .firstThreeFourths: portrait ? t("Top Three Quarters", "سه‌چهارم بالا") : t("Left Three Quarters", "سه‌چهارم چپ")
        case .centerThreeFourths: t("Middle Three Quarters", "سه‌چهارم میانی")
        case .lastThreeFourths: portrait ? t("Bottom Three Quarters", "سه‌چهارم پایین") : t("Right Three Quarters", "سه‌چهارم راست")
        case .topLeftSixth: t("Top Left Sixth", "یک‌ششم بالا چپ")
        case .topCenterSixth: portrait ? t("Middle Left Sixth", "یک‌ششم میانی چپ") : t("Top Middle Sixth", "یک‌ششم بالا وسط")
        case .topRightSixth: t("Top Right Sixth", "یک‌ششم بالا راست")
        case .bottomLeftSixth: t("Bottom Left Sixth", "یک‌ششم پایین چپ")
        case .bottomCenterSixth: portrait ? t("Middle Right Sixth", "یک‌ششم میانی راست") : t("Bottom Middle Sixth", "یک‌ششم پایین وسط")
        case .bottomRightSixth: t("Bottom Right Sixth", "یک‌ششم پایین راست")
        case .maximize: t("Fill the Screen", "پر کردن صفحه")
        case .almostMaximize: t("Nearly Fill the Screen", "تقریباً پر کردن صفحه")
        case .maximizeHeight: t("Full Height", "تمام ارتفاع")
        case .maximizeWidth: t("Full Width", "تمام عرض")
        case .larger: t("Larger", "بزرگ‌تر")
        case .smaller: t("Smaller", "کوچک‌تر")
        case .center: t("To the Middle", "به وسط صفحه")
        case .restore: t("Earlier Size", "اندازهٔ قبلی")
        case .moveLeft: t("To the Left Edge", "به لبهٔ چپ")
        case .moveRight: t("To the Right Edge", "به لبهٔ راست")
        case .moveUp: t("To the Top Edge", "به لبهٔ بالا")
        case .moveDown: t("To the Bottom Edge", "به لبهٔ پایین")
        case .nextDisplay: t("To the Next Display", "به نمایشگر بعدی")
        case .previousDisplay: t("To the Previous Display", "به نمایشگر قبلی")
        }
    }
    /// For orders that have no fixed part of the screen to draw.
    var symbol: String? {
        switch self {
        case .almostMaximize: "rectangle.center.inset.filled"
        case .maximizeHeight: "arrow.up.and.down"
        case .maximizeWidth: "arrow.left.and.right"
        case .larger: "plus"
        case .smaller: "minus"
        case .center: "rectangle.dashed"
        case .restore: "arrow.uturn.backward"
        case .moveLeft: "arrow.left.to.line"
        case .moveRight: "arrow.right.to.line"
        case .moveUp: "arrow.up.to.line"
        case .moveDown: "arrow.down.to.line"
        case .nextDisplay: "arrow.right.square"
        case .previousDisplay: "arrow.left.square"
        default: nil
        }
    }
}
@MainActor extension WindowPlace.Group {
    var title: String {
        switch self {
        case .halves: t("Halves", "نیمه‌ها")
        case .corners: t("Corners", "گوشه‌ها")
        case .thirds: t("Thirds", "یک‌سوم‌ها")
        case .fourths: t("Quarters", "یک‌چهارم‌ها")
        case .sixths: t("Sixths", "یک‌ششم‌ها")
        case .size: t("Size", "اندازه")
        case .move: t("Move", "جابه‌جایی")
        }
    }
}
@MainActor extension WindowZone { var title: String { name.trimmingCharacters(in: .whitespaces).isEmpty ? t("Zone", "ناحیه") : name } }
@MainActor extension WindowLayout { var title: String { name.trimmingCharacters(in: .whitespaces).isEmpty ? t("Layout", "چیدمان") : name } }
@MainActor extension WindowTarget {
    func title(_ s: WindowsSettings, portrait: Bool = false) -> String {
        switch self {
        case .none: t("Nothing", "هیچ")
        case .place(let p): p.title(portrait: portrait)
        case .zone(let id): s.zone(id)?.title ?? t("Zone no longer there", "ناحیه‌ای که دیگر نیست")
        }
    }
}
@MainActor extension WindowTrigger {
    func title(_ s: WindowsSettings) -> String {
        switch self {
        case .command(.place(let p)): p.title()
        case .command(.grid): t("Choose on a Grid", "انتخاب روی شبکه")
        case .command(.companion): t("Companion On or Off", "روشن و خاموش کردن همراه")
        case .command(.refit): t("Fit Windows Beside the Companion", "جا دادن پنجره‌ها کنار همراه")
        case .zone(let id): s.zone(id)?.title ?? t("Zone", "ناحیه")
        case .layout(let id): s.layouts.first { $0.id == id }?.title ?? t("Layout", "چیدمان")
        }
    }
}
@MainActor extension WindowSpot {
    var title: String {
        switch self {
        case .topLeft: t("Top left corner", "گوشهٔ بالا چپ")
        case .top: t("Top edge", "لبهٔ بالا")
        case .topRight: t("Top right corner", "گوشهٔ بالا راست")
        case .left: t("Left edge", "لبهٔ چپ")
        case .right: t("Right edge", "لبهٔ راست")
        case .bottomLeft: t("Bottom left corner", "گوشهٔ پایین چپ")
        case .bottom: t("Bottom edge", "لبهٔ پایین")
        case .bottomRight: t("Bottom right corner", "گوشهٔ پایین راست")
        }
    }
}
@MainActor extension WindowRepeat {
    var title: String {
        switch self {
        case .sizes: t("Changes the size", "اندازه را عوض می‌کند")
        case .displays: t("Goes on to the next display", "به نمایشگر کناری می‌برد")
        case .both: t("Changes the size, then the display", "اول اندازه، بعد نمایشگر")
        case .nothing: t("Does nothing", "کاری نمی‌کند")
        }
    }
}
@MainActor extension WindowShare {
    var title: String { switch self { case .twoThirds: t("Two thirds", "دوسوم"); case .third: t("A third", "یک‌سوم"); case .quarter: t("A quarter", "یک‌چهارم"); case .threeQuarters: t("Three quarters", "سه‌چهارم") } }
}
@MainActor extension WindowCornerAxis {
    var title: String { switch self { case .width: t("Their width", "عرضشان"); case .height: t("Their height", "ارتفاعشان"); case .both: t("Both", "هر دو") } }
}
@MainActor extension WindowCrossing {
    var title: String { self == .share ? t("Takes the same share of the screen", "همان سهم از صفحه را می‌گیرد") : t("Keeps its size", "اندازه‌اش را نگه می‌دارد") }
}
@MainActor extension WindowDragKey {
    var title: String { switch self { case .none: t("None", "هیچ‌کدام"); case .shift: "⇧"; case .control: "⌃"; case .option: "⌥"; case .command: "⌘" } }
}
@MainActor extension WindowGrab.Resize {
    var title: String { switch self { case .rightButton: t("With the right button", "با دکمهٔ راست"); case .withShift: t("With ⇧ held as well", "با نگه داشتن ⇧"); case .off: t("Not at all", "اصلاً") } }
}
@MainActor extension WindowGrab.Corner {
    var title: String { self == .nearest ? t("The nearest corner", "نزدیک‌ترین گوشه") : t("Always the bottom right", "همیشه پایین راست") }
}
@MainActor extension WindowCompanion.Side { var title: String { self == .left ? t("Left", "چپ") : t("Right", "راست") } }
@MainActor extension WindowSurroundings.DockRoom {
    var title: String { switch self { case .whenShown: t("While it never hides", "وقتی هیچ‌وقت پنهان نمی‌شود"); case .always: t("Always", "همیشه"); case .never: t("Never", "هیچ‌وقت") } }
}

@MainActor extension WindowReport {
    /// What to say on screen. Nil when the window itself is answer enough.
    var text: String? {
        switch self {
        case .done, .gone: nil
        case .notAllowed: t("Makista isn’t allowed to move windows", "مکیستا اجازهٔ جابه‌جایی پنجره‌ها را ندارد")
        case .noWindow: t("No window to arrange", "پنجره‌ای برای چیدن نیست")
        case .fullScreen: t("This window is in full screen", "این پنجره تمام‌صفحه است")
        case .ownWindow: t("Makista leaves its own window where it is", "مکیستا به پنجرهٔ خودش دست نمی‌زند")
        case .ignoredApp: t("This app is one of your exceptions", "این برنامه جزو استثناهای شماست")
        case .onlyOneDisplay: t("Only one display is connected", "فقط یک نمایشگر وصل است")
        case .noDisplayThere: t("This zone’s display isn’t connected", "نمایشگر این ناحیه وصل نیست")
        case .nothingToRestore: t("No earlier size to go back to", "اندازهٔ قبلی‌ای ثبت نشده")
        case .companionNotChosen: t("Choose a companion app first", "اول یک برنامهٔ همراه انتخاب کنید")
        case .companionClosed: t("The companion app has no window", "برنامهٔ همراه پنجره‌ای ندارد")
        case .layout(let placed, let closed, let unseen):
            ([closed.isEmpty && unseen.isEmpty ? t(placed == 1 ? "1 window in place" : "\(number(placed)) windows in place", "\(number(placed)) پنجره سر جایش رفت") : t("\(number(placed)) in place.", "\(number(placed)) پنجره سر جایش رفت.")]
                + (closed.isEmpty ? [] : [t("Not open: \(closed.joined(separator: ", ")).", "باز نیست: \(closed.joined(separator: "، ")).")])
                + (unseen.isEmpty ? [] : [t("No window in view: \(unseen.joined(separator: ", ")).", "پنجره‌ای در دید ندارد: \(unseen.joined(separator: "، ")).")])).joined(separator: " ")
        }
    }
}

/// A small screen with the part a window takes. Left stays left in every language.
struct WindowGlyph: View {
    var unit: CGRect?
    var symbol: String?
    var isPortrait = false
    var width = 28.0

    init(_ place: WindowPlace, portrait: Bool = false, width: Double = 28) { unit = place.symbol == nil ? place.unit(portrait: portrait) : nil; symbol = place.symbol; isPortrait = portrait; self.width = width }
    init(unit: CGRect, width: Double = 28) { self.unit = unit; self.width = width }

    var body: some View {
        let size = isPortrait ? CGSize(width: width * 0.64, height: width) : CGSize(width: width, height: width * 0.64)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: width * 0.13).strokeBorder(.secondary.opacity(0.7), lineWidth: 1)
            if let unit {
                RoundedRectangle(cornerRadius: width * 0.07).fill(.tint)
                    .frame(width: max(2, unit.width * (size.width - 4)), height: max(2, unit.height * (size.height - 4)))
                    .offset(x: 2 + unit.minX * (size.width - 4), y: 2 + unit.minY * (size.height - 4))
            } else if let symbol {
                Image(systemName: symbol).font(.system(size: width * 0.34, weight: .semibold)).foregroundStyle(.tint).frame(width: size.width, height: size.height)
            }
        }
        .frame(width: size.width, height: size.height)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}
