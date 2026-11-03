# HourlyFitness

An iOS 17+ SwiftUI & SwiftData application that schedules hourly movement prompts (Pushups, Squats, Sit-ups, Burpees, Jumping Jacks) from 8:00 AM to 8:00 PM with interactive Apple Watch & iPhone notification logging, customizable exercise checkboxes, and a Swift Charts dashboard.

## Features

- **Hourly Exercise Prompts (8:00 AM – 8:00 PM)**: Schedules a 4-day rolling window of randomized movement notifications (5–10 reps of Pushups, Squats, Sit-ups, Burpees, or Jumping Jacks firing between `:00` and `:15` of each hour).
- **Customizable Notification Exercises**: Toggle checkboxes in the app to choose which of the 5 exercises are included in your hourly notifications.
- **Apple Watch & iPhone Interactive Logging**: Tapping **Done** on a paired Apple Watch (or tapping the notification banner / **Done** action on iPhone) logs the set directly to SwiftData.
- **Dynamic Nightly Summary (8:30 PM)**: Automatically recalculates today's totals whenever a set is logged or deleted and updates the pending 8:30 PM summary notification.
- **Swift Charts Dashboard**: Filter by **Today**, **This Week**, or **This Month**, view total cards and per-exercise bar charts, trigger a 5-second Watch test alert, or log sets manually.

## Requirements

- iOS 17.0+
- Xcode 15.0+
- Frameworks: `SwiftUI`, `SwiftData`, `UserNotifications`, `Charts`
