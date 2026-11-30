# HourlyFitness

[![Platform: iOS 17+](https://img.shields.io/badge/Platform-iOS%2017%2B%20%7C%20Apple%20Watch%20Actions-000000?style=flat-square&logo=apple&logoColor=white)](#requirements)
[![SwiftUI & SwiftData](https://img.shields.io/badge/Stack-SwiftUI%20%7C%20SwiftData%20%7C%20Swift%20Charts-F05138?style=flat-square&logo=swift&logoColor=white)](#features)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg?style=flat-square)](LICENSE)

An iOS 17+ **SwiftUI & SwiftData** micro-workout app that turns desk work into steady daily movement—scheduling randomized hourly prompts with interactive **Apple Watch & iPhone notification actions** (`Done` and `Roll Again`), streak tracking, and a Swift Charts dashboard.

<p align="center">
  <img src="docs/hero.jpg" alt="HourlyFitness iOS and Apple Watch micro-workout overview" width="760" />
</p>

---

## Architecture & Notification Lifecycle

```mermaid
flowchart LR
    A["ScheduleSettingsSheet<br/>(Active Hours, Exercises, Rep Range)"] --> B["NotificationManager<br/>(4-Day Rolling Local Queue)"]
    B --> C["iPhone & Mirrored Apple Watch Alert"]
    C -- "Tap Done" --> D["Background Log -> SwiftData<br/>(WorkoutLog)"]
    C -- "Tap Roll Again" --> E["Re-Roll Different Exercise<br/>& Fire Immediate Prompt"]
    D --> F["Recalculate 8:30 PM Summary<br/>& Refresh Swift Charts + Streak"]
```

---

## Features

- **Hourly Exercise Prompts:** Schedules a 4-day rolling window of randomized movement notifications firing between `:00` and `:15` of each active hour (default 8:00 AM – 8:00 PM, configurable from 5:00 AM – 10:00 PM).
- **Customizable Exercises, Rep Ranges & Active Hours:**
  - Toggle **Pushups**, **Squats**, **Sit-ups**, **Burpees**, and **Jumping Jacks**.
  - Configure min/max reps per prompt (default 5–10), active hours window, daily rep goal, or pause prompts for the rest of today.
- **Apple Watch & iPhone Interactive Logging + Roll Again:**
  - Tapping **Done** on a paired Apple Watch (via mirrored interactive `UNNotificationCategory` actions) or on iPhone logs the set directly to SwiftData in the background—no need to open the app.
  - Tapping **Roll Again** selects a different enabled exercise and immediately fires a replacement prompt.
- **Upcoming Prompt Preview:** Displays the next scheduled prompt (exercise, reps, and fire time) plus queued notification count directly on the dashboard.
- **Daily Goal Progress & Streak Counter:** Tracks daily rep goal completion and consecutive active-day streaks.
- **Dynamic Nightly Summary (8:30 PM):** Automatically recalculates today's totals whenever a set is logged or deleted and updates tonight's `summary-YYYY-M-D` notification.
- **Swift Charts Dashboard:** Filter by **Today**, **This Week** (7 days), or **This Month** (30 days), switch between **By Exercise** and **Daily Trend** charts, and tap any exercise card to log a custom set.

---

## Engineering Decisions & Tradeoffs

- **Local-Only Scheduling (Zero Servers, Zero Accounts):** Uses a 4-day rolling `UNUserNotificationCenter` queue to stay cleanly under iOS's 64-pending-notification limit while keeping 100% of workout data private on-device in SwiftData.
- **Frictionless Wrist Logging via Interactive Actions:** Leveraging mirrored `UNNotificationAction` handlers delivers one-tap Apple Watch logging without requiring a background WatchConnectivity relay on v1.1. *(Modular refactor, XCTest suite, HealthKit sync, WidgetKit, and StoreKit 2 are planned for v1.2.)*

---

## Requirements

- iOS 17.0+ (paired Apple Watch optional for wrist notification actions)
- Xcode 15.0+
- Frameworks: `SwiftUI`, `SwiftData`, `UserNotifications`, `Charts`

## Getting Started

1. Clone the repository and open `HourlyFitness.xcodeproj` in Xcode 15+.
2. Select your Apple Development Team under **Signing & Capabilities**.
3. Build and run on a physical iPhone (recommended for testing Apple Watch mirrored notification actions) or iOS Simulator.

---

## License

MIT — see [LICENSE](LICENSE).
