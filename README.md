# HourlyFitness

[![Download on the App Store](https://img.shields.io/badge/App%20Store-Live%20on%20iOS-0D96F6?style=flat-square&logo=apple&logoColor=white)](https://apps.apple.com/us/app/hourlyfitness-micro-workouts/id6842012097)
[![Platform: iOS 17+](https://img.shields.io/badge/Platform-iOS%2017%2B%20%7C%20Apple%20Watch%20Actions-000000?style=flat-square&logo=apple&logoColor=white)](#requirements)
[![SwiftUI & SwiftData](https://img.shields.io/badge/Stack-SwiftUI%20%7C%20SwiftData%20%7C%20HealthKit%20%7C%20StoreKit%202-F05138?style=flat-square&logo=swift&logoColor=white)](#features)
[![Android Companion](https://img.shields.io/badge/Android-Kotlin%20%2B%20Compose-3DDC84?style=flat-square&logo=android&logoColor=white)](https://github.com/vicks1981/HourlyFitness-Android)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg?style=flat-square)](LICENSE)

> **Now live on the App Store:** [Download HourlyFitness: Micro Workouts for iPhone](https://apps.apple.com/us/app/hourlyfitness-micro-workouts/id6842012097) · Also available as a native [Android companion (Kotlin & Jetpack Compose)](https://github.com/vicks1981/HourlyFitness-Android).

An iOS 17+ **SwiftUI & SwiftData** micro-workout app that turns desk work into steady daily movement—scheduling randomized hourly prompts with interactive **Apple Watch & iPhone notification actions** (`Done` and `Roll Again`), Home & Lock Screen widgets, custom exercises, workday schedules, consolidated daily Apple Health sync, streak tracking, and a Swift Charts dashboard.

<p align="center">
  <img src="docs/hero.jpg" alt="HourlyFitness iOS and Apple Watch micro-workout overview" width="760" />
</p>

---

## Architecture

```mermaid
flowchart LR
    A["OnboardingView &<br/>ScheduleSettingsSheet"] --> B["PromptSchedulerLogic<br/>(Pure 4-Day Rolling Planner)"]
    B --> C["NotificationManager<br/>(iPhone + Mirrored Watch Alerts)"]
    C -- "Tap Done" --> D["SwiftData (App Group)<br/>+ Optional HealthKit Sync"]
    C -- "Tap Roll Again" --> E["Re-Roll Different Exercise<br/>& Fire Immediate Prompt"]
    D --> F["StreakCalculator -> DashboardView,<br/>Swift Charts, CSV & Widget Snapshot"]
    G["StoreManager (StoreKit 2)"] --> A
```

### Modular Project Layout
- `HourlyFitness/App/` — `HourlyFitnessApp.swift` (`@main` with lightweight `XCTest` test-host guard)
- `HourlyFitness/Models/` — `WorkoutLog.swift`, `CustomExercise.swift`, `ExerciseCatalog.swift`, `SharedDatabase.swift` (App Group `group.com.hourlyfitness.app`), `DashboardModels.swift`
- `HourlyFitness/Services/` — `PromptSchedulerLogic.swift`, `StreakCalculator.swift`, `NotificationManager.swift`, `HealthKitService.swift`, `StoreManager.swift` (StoreKit 2)
- `HourlyFitness/Views/` — `DashboardView.swift`, `OnboardingView.swift`, `CustomLogSheet.swift`, `ScheduleSettingsSheet.swift`, `CustomExercisesSheet.swift`, `PaywallView.swift`
- `HourlyFitness/Resources/` — `HourlyFitness.storekit` (local StoreKit 2 test configuration)
- `HourlyFitnessWidget/` — `HourlyFitnessWidget.swift` (Home Screen Small & Medium + Lock Screen Circular, Rectangular & Inline widgets powered by App Group `group.com.hourlyfitness.app`)
- `HourlyFitnessTests/` — `HourlyFitnessTests.swift` (`XCTest` unit suite covering streaks, rolling schedules, weekday filters, Roll Again exclusion, custom exercises, CSV export, and in-memory SwiftData persistence)

---

## Features

- **Hourly Exercise Prompts:** Schedules a 4-day rolling window of randomized movement notifications firing between `:00` and `:15` of each active hour.
- **Interactive Apple Watch & iPhone Logging + Roll Again:**
  - Tap **Done** on a paired Apple Watch or iPhone Lock Screen to log sets directly to SwiftData in the background.
  - Tap **Roll Again** to swap to a different active exercise immediately.
- **3-Screen Onboarding:** Introduces exercise snacks, active hours, and notification permissions cleanly for new users.
- **Pro Customization & Integrations (StoreKit 2):**
  - **Unlimited Custom Exercises** (reps or seconds, custom SF Symbol icon & color).
  - **Active Days of Week** (Mon–Fri workday schedule or custom days).
  - **Optional Apple Health (`HealthKit`) Sync** consolidating the day's completed sets into one clean daily workout with MET-based active calories and exercise minutes (contributing to Move & Exercise rings with zero feed clutter).
  - **RFC-4180 CSV History Export**.
- **Swift Charts Dashboard, Streaks & Nightly Summary:** Filter by **Today**, **This Week**, or **This Month**, switch between **By Exercise** and **Daily Trend** charts, track daily goals & streaks, and receive a live-updated 8:30 PM wrap-up.

---

## Privacy

100% on-device—zero accounts, zero tracking, zero ads. See [Privacy Policy](docs/privacy-policy.md).

---

## Requirements & Running Locally

- iPhone running **iOS 17.0+** (paired Apple Watch optional for wrist notification actions)
- Xcode 15.0+
- Open `HourlyFitness.xcodeproj` in Xcode, press **`⌘U`** to run `HourlyFitnessTests`, or **`⌘R`** to run on Simulator/iPhone (StoreKit testing is pre-wired to `HourlyFitness.storekit`).

---

## License

MIT — see [LICENSE](LICENSE).
