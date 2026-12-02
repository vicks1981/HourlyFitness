import WidgetKit
import SwiftUI

// MARK: - Shared Snapshot Reader (matches main app's WidgetSnapshot)
struct SharedWidgetSnapshot: Codable {
    static let appGroupID = "group.com.hourlyfitness.app"
    static let storageKey = "HourlyFitness.WidgetSnapshot.v1"

    let todaysReps: Int
    let dailyGoal: Int
    let streakDays: Int
    let nextExercise: String?
    let nextReps: Int?
    let nextFireDate: Date?
    let updatedAt: Date

    static func load() -> SharedWidgetSnapshot {
        let defaults = UserDefaults(suiteName: appGroupID) ?? .standard
        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(SharedWidgetSnapshot.self, from: data) {
            return decoded
        }
        return SharedWidgetSnapshot(
            todaysReps: 0,
            dailyGoal: 100,
            streakDays: 0,
            nextExercise: "Pushups",
            nextReps: 10,
            nextFireDate: nil,
            updatedAt: .now
        )
    }

    static var placeholder: SharedWidgetSnapshot {
        SharedWidgetSnapshot(
            todaysReps: 65,
            dailyGoal: 100,
            streakDays: 5,
            nextExercise: "Pushups",
            nextReps: 10,
            nextFireDate: Calendar.current.date(byAdding: .minute, value: 22, to: .now),
            updatedAt: .now
        )
    }
}

// MARK: - Timeline Entry & Provider
struct HourlyFitnessEntry: TimelineEntry {
    let date: Date
    let snapshot: SharedWidgetSnapshot

    var progress: Double {
        let goal = max(1, snapshot.dailyGoal)
        return min(1.0, Double(snapshot.todaysReps) / Double(goal))
    }

    var goalMet: Bool {
        snapshot.todaysReps >= max(1, snapshot.dailyGoal)
    }
}

struct HourlyFitnessProvider: TimelineProvider {
    func placeholder(in context: Context) -> HourlyFitnessEntry {
        HourlyFitnessEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (HourlyFitnessEntry) -> Void) {
        let snapshot = context.isPreview ? .placeholder : SharedWidgetSnapshot.load()
        completion(HourlyFitnessEntry(date: .now, snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HourlyFitnessEntry>) -> Void) {
        let snapshot = SharedWidgetSnapshot.load()
        let entry = HourlyFitnessEntry(date: .now, snapshot: snapshot)

        // Refresh at the next scheduled prompt fire time, or every 30 minutes
        let fallbackRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: .now) ?? .now.addingTimeInterval(1800)
        let nextRefresh: Date
        if let fire = snapshot.nextFireDate, fire > .now {
            nextRefresh = min(fire.addingTimeInterval(60), fallbackRefresh)
        } else {
            nextRefresh = fallbackRefresh
        }

        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

// MARK: - Widget Views
struct HourlyFitnessWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: HourlyFitnessEntry

    var body: some View {
        switch family {
        case .systemSmall:
            smallView
        case .systemMedium:
            mediumView
        case .accessoryCircular:
            circularLockView
        case .accessoryRectangular:
            rectangularLockView
        case .accessoryInline:
            inlineLockView
        default:
            smallView
        }
    }

    private var accentColor: Color {
        entry.goalMet ? .green : .blue
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                ZStack {
                    Circle()
                        .stroke(accentColor.opacity(0.2), lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: entry.progress)
                        .stroke(accentColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(entry.snapshot.todaysReps)")
                        .font(.system(.headline, design: .rounded).bold())
                        .monospacedDigit()
                }
                .frame(width: 48, height: 48)

                Spacer()

                HStack(spacing: 3) {
                    Image(systemName: "flame.fill")
                        .font(.caption2)
                        .foregroundStyle(entry.snapshot.streakDays > 0 ? .orange : .secondary)
                    Text("\(entry.snapshot.streakDays)d")
                        .font(.caption.bold())
                        .foregroundStyle(entry.snapshot.streakDays > 0 ? .orange : .secondary)
                        .monospacedDigit()
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.orange.opacity(0.14))
                .clipShape(Capsule())
            }

            Spacer(minLength: 2)

            VStack(alignment: .leading, spacing: 2) {
                Text("Goal \(entry.snapshot.todaysReps)/\(entry.snapshot.dailyGoal)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                if let ex = entry.snapshot.nextExercise, let reps = entry.snapshot.nextReps {
                    Text("Next: \(reps) \(ex)")
                        .font(.caption.bold())
                        .lineLimit(1)
                    if let fire = entry.snapshot.nextFireDate, fire > .now {
                        Text(fire, style: .time)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(entry.goalMet ? "Daily Goal Met!" : "Open to Schedule")
                        .font(.caption.bold())
                        .foregroundStyle(entry.goalMet ? .green : .secondary)
                }
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private var mediumView: some View {
        HStack(spacing: 16) {
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .stroke(accentColor.opacity(0.2), lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: entry.progress)
                        .stroke(accentColor, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 1) {
                        Text("\(entry.snapshot.todaysReps)")
                            .font(.system(.title3, design: .rounded).bold())
                            .monospacedDigit()
                        Text("/ \(entry.snapshot.dailyGoal)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .frame(width: 78, height: 78)

                HStack(spacing: 4) {
                    Image(systemName: "flame.fill")
                        .font(.caption2)
                        .foregroundStyle(entry.snapshot.streakDays > 0 ? .orange : .secondary)
                    Text("\(entry.snapshot.streakDays)-day streak")
                        .font(.caption2.bold())
                        .foregroundStyle(entry.snapshot.streakDays > 0 ? .orange : .secondary)
                }
            }
            .frame(maxWidth: 110)

            VStack(alignment: .leading, spacing: 6) {
                Label("HourlyFitness", systemImage: "figure.strengthtraining.traditional")
                    .font(.caption.bold())
                    .foregroundStyle(accentColor)

                if let ex = entry.snapshot.nextExercise, let reps = entry.snapshot.nextReps {
                    Text("Up Next")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("\(reps) \(ex)")
                        .font(.headline.bold())
                        .lineLimit(1)
                    if let fire = entry.snapshot.nextFireDate, fire > .now {
                        Label {
                            Text(fire, style: .time)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } icon: {
                            Image(systemName: "clock")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Text(entry.goalMet ? "Daily Goal Complete!" : "Ready for Your Next Set")
                        .font(.subheadline.bold())
                    Text("Tap to log a quick set or adjust your hourly schedule.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private var circularLockView: some View {
        ZStack {
            AccessoryWidgetBackground()
            Gauge(value: entry.progress) {
                Image(systemName: "flame.fill")
            } currentValueLabel: {
                Text("\(entry.snapshot.todaysReps)")
                    .font(.system(.title3, design: .rounded).bold())
                    .minimumScaleFactor(0.6)
                    .monospacedDigit()
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .widgetAccentable()
        }
        .containerBackground(.clear, for: .widget)
    }

    private var rectangularLockView: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Image(systemName: "figure.strengthtraining.traditional")
                        .font(.caption.bold())
                    Text("\(entry.snapshot.todaysReps)/\(entry.snapshot.dailyGoal) reps")
                        .font(.caption.bold())
                        .monospacedDigit()
                    Spacer(minLength: 2)
                    Label("\(entry.snapshot.streakDays)d", systemImage: "flame.fill")
                        .font(.caption2.bold())
                        .labelStyle(.titleAndIcon)
                        .monospacedDigit()
                }
                .widgetAccentable()

                ProgressView(value: entry.progress)
                    .progressViewStyle(.linear)

                if let ex = entry.snapshot.nextExercise, let reps = entry.snapshot.nextReps {
                    Text("Next: \(reps) \(ex)")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                } else {
                    Text(entry.goalMet ? "Daily Goal Met!" : "HourlyFitness")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .containerBackground(.clear, for: .widget)
    }

    private var inlineLockView: some View {
        Label(
            "\(entry.snapshot.todaysReps)/\(entry.snapshot.dailyGoal) reps · \(entry.snapshot.streakDays)d",
            systemImage: "flame.fill"
        )
        .containerBackground(.clear, for: .widget)
    }
}

// MARK: - Widget & Bundle Entry Point
struct HourlyFitnessWidget: Widget {
    let kind: String = "HourlyFitnessWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: HourlyFitnessProvider()) { entry in
            HourlyFitnessWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("HourlyFitness Progress")
        .description("Track your daily rep goal, active streak, and next hourly exercise prompt.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline
        ])
    }
}

@main
struct HourlyFitnessWidgetBundle: WidgetBundle {
    var body: some Widget {
        HourlyFitnessWidget()
    }
}
