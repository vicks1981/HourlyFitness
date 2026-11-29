# HourlyFitness

An iOS 17+ SwiftUI & SwiftData application that schedules hourly movement prompts (Pushups, Squats, Sit-ups, Burpees, Jumping Jacks) with interactive Apple Watch & iPhone notification logging, customizable exercise checkboxes, configurable rep ranges and active hours, daily streak & goal tracking, and a Swift Charts dashboard.

## Features

- **Hourly Exercise Prompts**: Schedules a 4-day rolling window of randomized movement notifications firing between `:00` and `:15` of each active hour (default 8:00 AM – 8:00 PM, configurable from 5:00 AM – 10:00 PM).
- **Customizable Exercises, Rep Ranges & Active Hours**:
  - Toggle checkboxes for **Pushups**, **Squats**, **Sit-ups**, **Burpees**, and **Jumping Jacks**.
  - Configure your min/max reps per prompt (default 5–10), active hours window, and daily rep goal, or pause prompts for the rest of today.
- **Apple Watch & iPhone Interactive Logging + Roll Again**:
  - Tapping **Done** on a paired Apple Watch (or tapping the notification banner / **Done** action on iPhone) logs the set directly to SwiftData.
  - Tapping **Roll Again** on the notification picks a different active exercise and immediately sends a new prompt.
- **Upcoming Prompt Preview**: View your next scheduled notification (exercise, reps, and fire time) and total queued notifications right from the dashboard.
- **Daily Goal Progress & Streak Counter**: Track your daily rep target progress bar and consecutive active day streak.
- **Dynamic Nightly Summary (8:30 PM)**: Automatically recalculates today's totals whenever a set is logged or deleted and updates tonight's 8:30 PM summary notification (`summary-YYYY-M-D`).
- **Swift Charts Dashboard**: Filter by **Today**, **This Week** (7 days), or **This Month** (30 days), switch between **By Exercise** and **Daily Trend** charts, tap any exercise card to log a custom set, or trigger a 5-second Watch test alert.

## Requirements

- iOS 17.0+
- Xcode 15.0+
- Frameworks: `SwiftUI`, `SwiftData`, `UserNotifications`, `Charts`
