import SwiftUI

/// Every kind of Dock widget, in the order the gallery shows them. The Dock looks one up by its id with `kind(_:)`, in DockSettings.swift.
@MainActor enum DockWidgets {
    #if APPSTORE
    static let all: [any DockWidget.Type] = [
        ClockWidget.self, UpNextWidget.self, CountdownWidget.self, ProgressWidget.self, MoonWidget.self,
        TimerWidget.self, StopwatchWidget.self, PomodoroWidget.self, ToDoWidget.self, CounterWidget.self, BreatheWidget.self, ScreenTimeWidget.self,
        NowPlayingWidget.self, PhotoFrameWidget.self, MirrorWidget.self,
        BatteryWidget.self, SoundWidget.self, KeepAwakeWidget.self, ActivityWidget.self, NetworkWidget.self, MicCameraWidget.self, StorageWidget.self,
        DesktopIconsWidget.self, ProfileWidget.self,
        EndpointsWidget.self, TimestampWidget.self,
        NoteWidget.self, ColorPickerWidget.self, ShortcutsWidget.self, CalculatorWidget.self, EmojiWidget.self, ClipboardWidget.self,
        DictionaryWidget.self, ConverterWidget.self, QRCodeWidget.self, GeneratorWidget.self, TextToolsWidget.self, ShelfWidget.self,
    ]
    #else
    static let all: [any DockWidget.Type] = [
        ClockWidget.self, UpNextWidget.self, CountdownWidget.self, ProgressWidget.self, MoonWidget.self,
        TimerWidget.self, StopwatchWidget.self, PomodoroWidget.self, ToDoWidget.self, CounterWidget.self, BreatheWidget.self, ScreenTimeWidget.self,
        NowPlayingWidget.self, PhotoFrameWidget.self, MirrorWidget.self,
        BatteryWidget.self, SoundWidget.self, KeepAwakeWidget.self, ActivityWidget.self, NetworkWidget.self, MicCameraWidget.self, StorageWidget.self, LockSleepWidget.self,
        DesktopIconsWidget.self, ControlsWidget.self, SpacesWidget.self, ProfileWidget.self,
        DevServersWidget.self, GitWidget.self, GitHubWidget.self, ContributionsWidget.self, ContainersWidget.self, SimulatorsWidget.self, EndpointsWidget.self, TimestampWidget.self, AIUsageWidget.self,
        NoteWidget.self, ColorPickerWidget.self, ShortcutsWidget.self, AppearanceWidget.self, CalculatorWidget.self, EmojiWidget.self, ClipboardWidget.self,
        DictionaryWidget.self, ConverterWidget.self, QRCodeWidget.self, GeneratorWidget.self, TextToolsWidget.self, ShelfWidget.self,
    ]
    #endif
    /// Wakes what has to go on without a widget on screen: the Pomodoro's next part, and the count of time in apps when it is on. Call it once at launch.
    static func start() { _ = PomodoroClock.shared; _ = FrontAppTime.shared }
}
