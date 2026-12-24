import Foundation

struct EmojiItem: Identifiable, Sendable {
    var id: String { text }
    var text: String, english: String
    #if !APPSTORE
    var persian: String { EmojiWords.persian[text] ?? "" }
    #endif
}

/// The emoji people look for most. The rest come from Unicode. All are found by their English names.
enum EmojiList {
    enum Group: String, CaseIterable, Identifiable, Sendable { case faces, hands, nature, food, places, things, signs, more
        var id: Self { self }
        @MainActor var title: String {
            switch self {
            case .faces: t("Faces", "چهره‌ها"); case .hands: t("People", "آدم‌ها"); case .nature: t("Nature", "طبیعت"); case .food: t("Food", "خوراکی")
            case .places: t("Travel", "سفر"); case .things: t("Objects", "چیزها"); case .signs: t("Symbols", "نمادها"); case .more: t("More", "بیشتر")
            }
        }
        var symbol: String {
            switch self { case .faces: "face.smiling"; case .hands: "hand.wave"; case .nature: "leaf"; case .food: "fork.knife"; case .places: "airplane"; case .things: "lightbulb"; case .signs: "heart"; case .more: "ellipsis" }
        }
    }

    static let all: [(group: Group, items: [EmojiItem])] = {
        var seen = Set<String>()
        var groups = table.map { group, text in
            (group: group, items: text.split(whereSeparator: \.isWhitespace).compactMap { part -> EmojiItem? in
                guard seen.insert(String(part)).inserted else { return nil }
                return EmojiItem(text: String(part), english: name(String(part)))
            })
        }
        let rest = [0x231A...0x2BFF, 0x1F000...0x1FAFF].joined().compactMap { code -> EmojiItem? in
            // The letters that only make up flags are left out.
            guard let scalar = Unicode.Scalar(UInt32(code)), scalar.properties.isEmojiPresentation, !scalar.properties.isEmojiModifier, !(0x1F1E6...0x1F1FF).contains(code) else { return nil }
            let text = String(scalar)
            return seen.contains(text) || seen.contains(text + "\u{FE0F}") ? nil : EmojiItem(text: text, english: name(text))
        }
        groups.append((group: .more, items: rest))
        return groups
    }()

    static func search(_ text: String) -> [EmojiItem] {
        let words = plain(text).split(separator: " ")
        guard !words.isEmpty else { return [] }
        return all.flatMap(\.items).filter { item in words.allSatisfy { item.english.contains($0) || item.text == String($0) || isNamed(item, String($0)) } }
    }

    #if APPSTORE
    private static func plain(_ s: String) -> String { s.lowercased() }
    private static func isNamed(_ item: EmojiItem, _ word: String) -> Bool { false }
    #else
    private static func plain(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "ي", with: "ی").replacingOccurrences(of: "ك", with: "ک").replacingOccurrences(of: "\u{200C}", with: " ") }
    private static func isNamed(_ item: EmojiItem, _ word: String) -> Bool { plain(item.persian).contains(word) }
    #endif

    /// Puts a skin tone on a hand or a person, when it can take one. `tone` is 1...5.
    static func toned(_ emoji: String, _ tone: Int) -> String {
        guard (1...5).contains(tone), let first = emoji.unicodeScalars.first, first.properties.isEmojiModifierBase, let modifier = Unicode.Scalar(UInt32(0x1F3FA + tone)) else { return emoji }
        var scalars = String.UnicodeScalarView([first, modifier])
        scalars.append(contentsOf: emoji.unicodeScalars.dropFirst().filter { $0.value != 0xFE0F })
        return String(scalars)
    }

    private static func name(_ emoji: String) -> String { emoji.unicodeScalars.compactMap { $0.value == 0xFE0F || $0.value == 0x200D ? nil : $0.properties.name?.lowercased() }.joined(separator: " ") }

    private static let table: [(Group, String)] = [
        (.faces, """
        😀 😃 😄 😁 😆 😅 🤣 😂 🙂 🙃 😉 😊 😇
        🥰 😍 🤩 😘 😗 😋 😛 😜 🤪 🤑 🤗 🤭 🤫 🤔
        🤐 😐 😑 😶 😏 😒 🙄 😬 😌 😔 😪 😴 😷 🤒 🤕 🤢 🤮 🤧
        🥵 🥶 😵 🤯 🥳 😎 🤓 😕 😟 🙁 😮 😯 😲 😳 🥺 😨 😰 😢 😭 😱
        😖 😞 😓 😩 😫 🥱 😤 😡 😠 🤬 😈 💀 💩 🤡 👻 👽 🤖 🫠 🫡 🫣
        """),
        (.hands, """
        👋 ✋ 👌 🤏 ✌️ 🤞 🤟 🤘 👈 👉 👆 👇 👍 👎 ✊ 👊 👏 🙌 🫶 🤲 🤝 🙏 ✍️ 💪
        👂 👀 🧠 👶 🧒 👦 👧 👨 👩 👴 👵 🙋 🤦 🤷 💁 🙇 🚶 🏃 💃 🕺 👫 👪 👨‍💻 👩‍💻 👨‍🏫 👩‍🏫 👨‍⚕️ 👩‍⚕️ 👨‍🍳 👩‍🍳
        """),
        (.nature, """
        🐶 🐱 🐭 🐹 🐰 🦊 🐻 🐼 🐨 🐯 🦁 🐮 🐷 🐸 🐵 🐔 🐧 🐦 🦅 🦉 🐺 🐴 🦄 🐝 🦋 🐌 🐞 🐜 🐢 🐍 🐙 🐠 🐟 🐬 🐳 🦈 🐘 🦒 🐪 🐑 🐐
        🌸 🌹 🌷 🌻 🌺 💐 🌱 🌳 🌲 🌵 🍀 🍁 🍂 🍃 ☀️ 🌤️ ☁️ 🌧️ ⛈️ ❄️ ☃️ 💨 🌈 🌙 ⭐ 🌟 ✨ ⚡ 🔥 💧 🌊 🌍 🌋 ⛰️
        """),
        (.food, """
        🍎 🍐 🍊 🍋 🍌 🍉 🍇 🍓 🍒 🍑 🥭 🍍 🥥 🥝 🍅 🍆 🥑 🥒 🌶️ 🌽 🥕 🧄 🧅 🥔 🍞 🥐 🧀 🥚 🍳 🥩 🍗 🌭 🍔 🍟 🍕 🥪 🌯 🥗 🍲 🍚 🍝 🍢 🍣 🍦 🍩 🍪 🎂 🍰 🍫 🍬 🍯 🍼 🥛 ☕ 🫖 🍵 🧃 🥤 🧊 🍽️
        """),
        (.places, """
        🚗 🚕 🚌 🚑 🚒 🚚 🚲 🏍️ 🚂 🚇 ✈️ 🚀 🚁 ⛵ 🚢 ⚓ ⛽ 🚦 🗺️ 🏖️ 🏕️ 🏔️ 🏠 🏡 🏢 🏥 🏦 🏨 🏫 🏭 🕌 🕋 ⛪ 🏰 🌃 🌅 🌇 🧳 ⏰ ⌚ ⏳ 📍
        """),
        (.things, """
        ⚽ 🏀 🏐 🎾 🏓 🏆 🥇 🎯 🎮 🎲 ♟️ 🎨 🎬 🎤 🎧 🎵 🎸 🎹 🥁 🎁 🎉 🎊 🎈
        📱 💻 ⌨️ 🖥️ 🖨️ 💾 📷 📹 📺 🔋 🔌 💡 🔦 📚 📖 📝 ✏️ 🖊️ 📎 📌 ✂️ 📁 📅 📊 📈 📉 📧 📦 📞 🔍 🔑 🔒 🔓 🔨 🔧 ⚙️ 🧪 💊 🩺 🛒 💰 💳 💎 🕯️ 🛏️ 🚪 🧹 🧺 👕 👖 👗 👟 👓 👑 💍 🎓 ☂️
        """),
        (.signs, """
        ❤️ 🧡 💛 💚 💙 💜 🖤 🤍 🤎 💔 💕 💖 💯 ✅ ☑️ ✔️ ❌ ❗ ❓ ⚠️ 🚫 ⛔ 🔴 🟠 🟡 🟢 🔵 🟣 ⚫ ⚪ ➡️ ⬅️ ⬆️ ⬇️ 🔄 🔁 ▶️ ⏸️ ⏹️ 🔊 🔇 🔔 🔕 ➕ ➖ ✖️ ➗ ♾️ ♻️ 🆕 🆗 🆘 💤 💬 💭 ☪️ 🏁 🚩 🇹🇷
        """),
    ]
}
