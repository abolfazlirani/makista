/// How strongly a change is felt in the trackpad.
enum Haptics: String, Codable, CaseIterable, Identifiable { case off, light, strong; var id: Self { self } }
