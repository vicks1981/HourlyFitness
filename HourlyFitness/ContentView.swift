import SwiftUI
import SwiftData
import UserNotifications
import Charts
import UIKit


// MARK: - 1. SwiftData Model
@Model
final class WorkoutLog {
    var id: UUID
    var exercise: String
    var reps: Int
    var timestamp: Date
    
    init(exercise: String, reps: Int, timestamp: Date = .now) {
        self.id = UUID()
        self.exercise = exercise
        self.reps = reps
        self.timestamp = timestamp
    }
}


// MARK: - 2. Shared ModelContainer
enum SharedDatabase {
    static let container: ModelContainer = {
        do {
            return try ModelContainer(for: WorkoutLog.self)
        } catch {
            fatalError("Failed to initialize SwiftData container: \(error)")
        }
    }()
}


// MARK: - 3. Exercise Metadata & Visual Identity
enum ExerciseCatalog {
    static let all = ["Pushups", "Squats", "Sit-ups", "Burpees", "Jumping Jacks"]
    
    static func icon(for exercise: String) -> String {
        switch exercise {
        case "Pushups": return "figure.strengthtraining.traditional"
        case "Squats": return "figure.flexibility"
        case "Sit-ups": return "figure.core.training"
        case "Burpees": return "flame.fill"
        case "Jumping Jacks": return "figure.jumprope"
        default: return "figure.MixedCardio"
        }
    }
    
    static func color(for exercise: String) -> Color {
        switch exercise {
        case "Pushups": return .blue
        case "Squats": return .green
        case "Sit-ups": return .orange
        case "Burpees": return .purple
        case "Jumping Jacks": return .cyan
        default: return .blue
        }
    }
    
    static func shortLabel(for exercise: String) -> String {
        switch exercise {
        case "Jumping Jacks": return "J. Jacks"
        default: return exercise
        }
    }
}


// MARK: - 4. Upcoming Prompt Preview Model
struct ScheduledPromptInfo: Equatable {
    let identifier: String
    let fireDate: Date
    let exercise: String
    let reps: Int
}


// MARK: - 5. Notification & Background Action Manager
@MainActor
final class NotificationManager: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()
    
    @Published var isAuthorized = false
    @Published var authorizationChecked = false
    @Published var selectedTab: Timeframe = .today
    @Published var lastLoggedChangeToken = UUID()
    @Published var enabledExercises: Set<String> = []
    @Published var nextScheduledPrompt: ScheduledPromptInfo?
    @Published var pendingPromptCount: Int = 0
    @Published var testBannerMessage: String?
    
    // User-configurable settings persisted in UserDefaults
    @Published var minReps: Int = 5
    @Published var maxReps: Int = 10
    @Published var startHour: Int = 8
    @Published var endHour: Int = 20
    @Published var dailyGoalReps: Int = 100
    @Published var pauseRestOfToday: Bool = false
    
    let exercises = ExerciseCatalog.all
    let workoutCategoryID = "WORKOUT_PROMPT_CATEGORY"
    let summaryCategoryID = "NIGHTLY_SUMMARY_CATEGORY"
    let doneActionID = "DONE_ACTION"
    let rollAgainActionID = "ROLL_AGAIN_ACTION"
    let skipActionID = "SKIP_ACTION"
    
    private let loggedIDsKey = "LoggedNotificationIdentifiers"
    private let enabledExercisesKey = "EnabledNotificationExercises"
    private let minRepsKey = "HourlyFitness.MinReps"
    private let maxRepsKey = "HourlyFitness.MaxReps"
    private let startHourKey = "HourlyFitness.StartHour"
    private let endHourKey = "HourlyFitness.EndHour"
    private let dailyGoalKey = "HourlyFitness.DailyGoalReps"
    private let pausedDateKey = "HourlyFitness.PausedDateString"
    
    private var needsInitialReschedule = false
    private var scheduleTask: Task<Void, Never>?
    
    /// Ordered list of exercises currently enabled for hourly notifications.
    var activeExercises: [String] {
        let filtered = exercises.filter { enabledExercises.contains($0) }
        return filtered.isEmpty ? exercises : filtered
    }
    
    override private init() {
        super.init()
        loadPersistedSettings()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        registerCategories()
    }
    
    private static func todayDateKey(for date: Date = .now) -> String {
        let cal = Calendar.current
        let y = cal.component(.year, from: date)
        let m = cal.component(.month, from: date)
        let d = cal.component(.day, from: date)
        return "\(y)-\(m)-\(d)"
    }
    
    private func loadPersistedSettings() {
        let defaults = UserDefaults.standard
        
        if let saved = defaults.stringArray(forKey: enabledExercisesKey) {
            let valid = Set(saved).intersection(exercises)
            enabledExercises = valid.isEmpty ? Set(exercises) : valid
        } else {
            enabledExercises = Set(exercises)
            defaults.set(exercises, forKey: enabledExercisesKey)
            needsInitialReschedule = true
        }
        
        let storedMin = defaults.integer(forKey: minRepsKey)
        let storedMax = defaults.integer(forKey: maxRepsKey)
        minReps = (storedMin >= 1 && storedMin <= 50) ? storedMin : 5
        maxReps = (storedMax >= minReps && storedMax <= 60) ? storedMax : max(10, minReps)
        
        if defaults.object(forKey: startHourKey) != nil {
            startHour = max(5, min(21, defaults.integer(forKey: startHourKey)))
        } else {
            startHour = 8
        }
        
        if defaults.object(forKey: endHourKey) != nil {
            endHour = max(startHour, min(23, defaults.integer(forKey: endHourKey)))
        } else {
            endHour = 20
        }
        
        let storedGoal = defaults.integer(forKey: dailyGoalKey)
        dailyGoalReps = storedGoal >= 20 ? storedGoal : 100
        
        let pausedDate = defaults.string(forKey: pausedDateKey) ?? ""
        pauseRestOfToday = (pausedDate == Self.todayDateKey())
        
        if !defaults.bool(forKey: "NotificationScheduleUnifiedSummaryV3") {
            defaults.set(true, forKey: "NotificationScheduleUnifiedSummaryV3")
            needsInitialReschedule = true
        }
    }
    
    func refreshPauseStateForCurrentDay() {
        let pausedDate = UserDefaults.standard.string(forKey: pausedDateKey) ?? ""
        let shouldPause = (pausedDate == Self.todayDateKey())
        if pauseRestOfToday != shouldPause {
            pauseRestOfToday = shouldPause
        }
    }
    
    func setPauseRestOfToday(_ paused: Bool) {
        pauseRestOfToday = paused
        UserDefaults.standard.set(paused ? Self.todayDateKey() : "", forKey: pausedDateKey)
        scheduleRollingPrompts(forceReschedule: true)
    }
    
    func updateRepRange(min newMin: Int, max newMax: Int) {
        let clampedMin = max(1, min(50, newMin))
        let clampedMax = max(clampedMin, min(60, newMax))
        minReps = clampedMin
        maxReps = clampedMax
        UserDefaults.standard.set(clampedMin, forKey: minRepsKey)
        UserDefaults.standard.set(clampedMax, forKey: maxRepsKey)
        scheduleRollingPrompts(forceReschedule: true)
    }
    
    func updateActiveHours(start newStart: Int, end newEnd: Int) {
        let clampedStart = max(5, min(21, newStart))
        let clampedEnd = max(clampedStart, min(22, newEnd))
        startHour = clampedStart
        endHour = clampedEnd
        UserDefaults.standard.set(clampedStart, forKey: startHourKey)
        UserDefaults.standard.set(clampedEnd, forKey: endHourKey)
        scheduleRollingPrompts(forceReschedule: true)
    }
    
    func updateDailyGoal(_ newGoal: Int) {
        let clamped = max(20, min(500, newGoal))
        dailyGoalReps = clamped
        UserDefaults.standard.set(clamped, forKey: dailyGoalKey)
    }
    
    func isExerciseEnabled(_ exercise: String) -> Bool {
        enabledExercises.contains(exercise)
    }
    
    func toggleExercise(_ exercise: String) {
        if enabledExercises.contains(exercise) {
            guard enabledExercises.count > 1 else { return }
            enabledExercises.remove(exercise)
        } else {
            enabledExercises.insert(exercise)
        }
        let ordered = exercises.filter { enabledExercises.contains($0) }
        UserDefaults.standard.set(ordered, forKey: enabledExercisesKey)
        
        // Immediately rebuild pending workout prompts so they only use the newly selected exercises
        scheduleRollingPrompts(forceReschedule: true)
    }
    
    func requestAuthorizationAndRefresh() {
        refreshPauseStateForCurrentDay()
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            Task { @MainActor in
                let settings = await center.notificationSettings()
                let effectivelyAuthorized = granted ||
                    settings.authorizationStatus == .authorized ||
                    settings.authorizationStatus == .provisional
                self.isAuthorized = effectivelyAuthorized
                self.authorizationChecked = true
                
                if effectivelyAuthorized {
                    let force = self.needsInitialReschedule
                    self.needsInitialReschedule = false
                    await self.scheduleRollingPromptsAsync(forceReschedule: force)
                    await self.updateTonightSummaryNotificationAsync()
                } else {
                    self.nextScheduledPrompt = nil
                    self.pendingPromptCount = 0
                }
            }
        }
    }
    
    private func registerCategories() {
        let doneAction = UNNotificationAction(
            identifier: doneActionID,
            title: "Done",
            options: []
        )
        
        let rollAgainAction = UNNotificationAction(
            identifier: rollAgainActionID,
            title: "Roll Again",
            options: []
        )
        
        let skipAction = UNNotificationAction(
            identifier: skipActionID,
            title: "Skip",
            options: []
        )
        
        let workoutCategory = UNNotificationCategory(
            identifier: workoutCategoryID,
            actions: [doneAction, rollAgainAction, skipAction],
            intentIdentifiers: [],
            options: []
        )
        
        let summaryCategory = UNNotificationCategory(
            identifier: summaryCategoryID,
            actions: [],
            intentIdentifiers: [],
            options: []
        )
        
        UNUserNotificationCenter.current().setNotificationCategories([workoutCategory, summaryCategory])
    }
    
    /// Cancels any in-flight scheduling task and schedules 4 days of hourly notifications.
    func scheduleRollingPrompts(forceReschedule: Bool = false) {
        scheduleTask?.cancel()
        scheduleTask = Task { @MainActor in
            await scheduleRollingPromptsAsync(forceReschedule: forceReschedule)
        }
    }
    
    func scheduleRollingPromptsAsync(forceReschedule: Bool = false) async {
        refreshPauseStateForCurrentDay()
        let center = UNUserNotificationCenter.current()
        let requests = await center.pendingNotificationRequests()
        
        // Clean up legacy summary identifiers from older versions so they never duplicate
        let legacySummaryIDs = requests
            .map(\.identifier)
            .filter { $0 == "tonight-summary" || $0.hasPrefix("summary-future-") }
        if !legacySummaryIDs.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: legacySummaryIDs)
        }
        
        let calendar = Calendar.current
        let now = Date.now
        let todayY = calendar.component(.year, from: now)
        let todayM = calendar.component(.month, from: now)
        let todayD = calendar.component(.day, from: now)
        let todayPrefix = "workout-\(todayY)-\(todayM)-\(todayD)-"
        
        if forceReschedule {
            let workoutIDs = requests
                .map(\.identifier)
                .filter { $0.hasPrefix("workout-") }
            center.removePendingNotificationRequests(withIdentifiers: workoutIDs)
            
            let remainingIDs = Set(requests.map(\.identifier))
                .subtracting(workoutIDs)
                .subtracting(legacySummaryIDs)
            await enqueueFourDaySchedule(existingIDs: remainingIDs)
        } else {
            // If paused for rest of today, remove any pending workout prompts for today
            if pauseRestOfToday {
                let todaysWorkoutIDs = requests
                    .map(\.identifier)
                    .filter { $0.hasPrefix(todayPrefix) }
                if !todaysWorkoutIDs.isEmpty {
                    center.removePendingNotificationRequests(withIdentifiers: todaysWorkoutIDs)
                }
            }
            let existingIDs = Set(requests.map(\.identifier)).subtracting(legacySummaryIDs)
            await enqueueFourDaySchedule(existingIDs: existingIDs)
        }
        
        await refreshUpcomingPromptPreview()
    }
    
    private func enqueueFourDaySchedule(existingIDs: Set<String>) async {
        let center = UNUserNotificationCenter.current()
        let calendar = Calendar.current
        let now = Date.now
        let pool = activeExercises
        let lowerReps = min(minReps, maxReps)
        let upperReps = max(minReps, maxReps)
        let firstHour = min(startHour, endHour)
        let lastHour = max(startHour, endHour)
        
        for dayOffset in 0..<4 {
            if Task.isCancelled { return }
            guard let targetDate = calendar.date(byAdding: .day, value: dayOffset, to: now) else { continue }
            let year = calendar.component(.year, from: targetDate)
            let month = calendar.component(.month, from: targetDate)
            let day = calendar.component(.day, from: targetDate)
            
            // Skip today's remaining workout prompts if user paused notifications for the rest of today
            if !(dayOffset == 0 && pauseRestOfToday) {
                for hour in firstHour...lastHour {
                    let id = "workout-\(year)-\(month)-\(day)-\(hour)"
                    
                    // Keep existing scheduled notifications intact and don't re-schedule an hour already logged
                    if existingIDs.contains(id) || hasAlreadyLogged(notificationID: id) {
                        continue
                    }
                    
                    let randomMinute = Int.random(in: 0...15) // Fires between :00 and :15 of each hour
                    
                    var components = DateComponents()
                    components.year = year
                    components.month = month
                    components.day = day
                    components.hour = hour
                    components.minute = randomMinute
                    
                    guard let fireDate = calendar.date(from: components), fireDate > now else { continue }
                    
                    let exercise = pool.randomElement() ?? "Pushups"
                    let reps = Int.random(in: lowerReps...upperReps)
                    
                    let content = UNMutableNotificationContent()
                    content.title = "Hourly Movement"
                    content.body = "Time for \(reps) \(exercise)! Tap notification or Done when finished."
                    content.sound = .default
                    content.categoryIdentifier = workoutCategoryID
                    content.userInfo = [
                        "exercise": exercise,
                        "reps": reps
                    ]
                    
                    let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                    let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
                    try? await center.add(request)
                }
            }
            
            // Schedule unified nightly summary identifier `summary-YYYY-M-D` for future days (days 1..3) at 8:30 PM.
            // Day 0 is managed dynamically by `updateTonightSummaryNotificationAsync()` using the same ID format.
            if dayOffset > 0 {
                let id = "summary-\(year)-\(month)-\(day)"
                if existingIDs.contains(id) {
                    continue
                }
                
                var summaryComp = DateComponents()
                summaryComp.year = year
                summaryComp.month = month
                summaryComp.day = day
                summaryComp.hour = 20
                summaryComp.minute = 30
                
                let content = UNMutableNotificationContent()
                content.title = "Daily Workout Wrap-Up"
                content.body = "Tap to view your daily, weekly, and monthly exercise totals."
                content.sound = .default
                content.categoryIdentifier = summaryCategoryID
                
                let trigger = UNCalendarNotificationTrigger(dateMatching: summaryComp, repeats: false)
                try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
        }
    }
    
    /// Queries UNUserNotificationCenter to find the next upcoming workout prompt and total queued count.
    func refreshUpcomingPromptPreview() async {
        let center = UNUserNotificationCenter.current()
        let requests = await center.pendingNotificationRequests()
        let calendar = Calendar.current
        let now = Date.now
        
        var upcoming: [ScheduledPromptInfo] = []
        for req in requests where req.identifier.hasPrefix("workout-") {
            guard let calTrigger = req.trigger as? UNCalendarNotificationTrigger,
                  let nextDate = calTrigger.nextTriggerDate(),
                  nextDate > now else { continue }
            let info = req.content.userInfo
            let ex = (info["exercise"] as? String) ?? "Workout"
            let reps = (info["reps"] as? Int) ?? (info["reps"] as? NSNumber)?.intValue ?? 10
            upcoming.append(ScheduledPromptInfo(identifier: req.identifier, fireDate: nextDate, exercise: ex, reps: reps))
        }
        
        upcoming.sort { $0.fireDate < $1.fireDate }
        pendingPromptCount = upcoming.count
        nextScheduledPrompt = upcoming.first
        let _ = calendar
    }
    
    /// Dynamically overwrites tonight's 8:30 PM summary notification (`summary-YYYY-M-D`) with today's exact reps.
    func updateTonightSummaryNotification() {
        Task { @MainActor in
            await updateTonightSummaryNotificationAsync()
        }
    }
    
    func updateTonightSummaryNotificationAsync() async {
        let context = SharedDatabase.container.mainContext
        let calendar = Calendar.current
        let now = Date.now
        let startOfDay = calendar.startOfDay(for: now)
        
        let descriptor = FetchDescriptor<WorkoutLog>(
            predicate: #Predicate { $0.timestamp >= startOfDay }
        )
        
        let todaysLogs = (try? context.fetch(descriptor)) ?? []
        
        var totals: [String: Int] = [:]
        var grandTotal = 0
        for log in todaysLogs {
            totals[log.exercise, default: 0] += log.reps
            grandTotal += log.reps
        }
        
        let summaryParts = exercises.compactMap { ex -> String? in
            guard let count = totals[ex], count > 0 else { return nil }
            return "\(count) \(ex)"
        }
        
        let summaryText = summaryParts.isEmpty
            ? "No exercises logged yet today. Tap to see weekly & monthly totals."
            : "Today (\(grandTotal) reps): \(summaryParts.joined(separator: ", ")). Tap for weekly & monthly totals."
        
        let year = calendar.component(.year, from: now)
        let month = calendar.component(.month, from: now)
        let day = calendar.component(.day, from: now)
        
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = 20
        components.minute = 30
        
        guard let fireDate = calendar.date(from: components), fireDate > now else { return }
        
        let content = UNMutableNotificationContent()
        content.title = "Daily Workout Wrap-Up"
        content.body = summaryText
        content.sound = .default
        content.categoryIdentifier = summaryCategoryID
        
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let todaySummaryID = "summary-\(year)-\(month)-\(day)"
        let request = UNNotificationRequest(identifier: todaySummaryID, content: content, trigger: trigger)
        
        // Remove any legacy summary identifiers for today and replace `summary-YYYY-M-D`
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["tonight-summary", "summary-future-\(year)-\(month)-\(day)"])
        try? await center.add(request)
    }
    
    /// Fires a test notification in 5 seconds so you can test the iPhone or Apple Watch notification right away.
    func sendFiveSecondTestPrompt() {
        let exercise = activeExercises.randomElement() ?? "Pushups"
        let lowerReps = min(minReps, maxReps)
        let upperReps = max(minReps, maxReps)
        let reps = Int.random(in: lowerReps...upperReps)
        
        let content = UNMutableNotificationContent()
        content.title = "Test Hourly Movement"
        content.body = "Do \(reps) \(exercise)! Tap notification or Done to log."
        content.sound = .default
        content.categoryIdentifier = workoutCategoryID
        content.userInfo = ["exercise": exercise, "reps": reps]
        
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        let request = UNNotificationRequest(identifier: "test-\(UUID().uuidString)", content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
        
        withAnimation {
            testBannerMessage = "Test alert (\(reps) \(exercise)) scheduled for 5s — lock your iPhone now to route to Apple Watch."
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 6_500_000_000)
            withAnimation {
                self.testBannerMessage = nil
            }
        }
    }
    
    /// Immediately schedules a replacement prompt (firing in 1s) with a different exercise from `activeExercises`.
    func sendReRolledPromptAsync(excluding currentExercise: String?) async {
        let pool = activeExercises
        let alternatives = pool.filter { $0 != currentExercise }
        let newExercise = (alternatives.isEmpty ? pool : alternatives).randomElement() ?? "Pushups"
        let lowerReps = min(minReps, maxReps)
        let upperReps = max(minReps, maxReps)
        let newReps = Int.random(in: lowerReps...upperReps)
        
        let content = UNMutableNotificationContent()
        content.title = "Hourly Movement (Re-Rolled)"
        content.body = "Time for \(newReps) \(newExercise)! Tap notification or Done when finished."
        content.sound = .default
        content.categoryIdentifier = workoutCategoryID
        content.userInfo = [
            "exercise": newExercise,
            "reps": newReps
        ]
        
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: "reroll-\(UUID().uuidString)", content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(request)
    }
    
    private func hasAlreadyLogged(notificationID: String) -> Bool {
        let logged = UserDefaults.standard.stringArray(forKey: loggedIDsKey) ?? []
        return logged.contains(notificationID)
    }
    
    private func markAsLogged(notificationID: String) {
        var logged = UserDefaults.standard.stringArray(forKey: loggedIDsKey) ?? []
        if !logged.contains(notificationID) {
            logged.append(notificationID)
            if logged.count > 200 {
                logged.removeFirst(logged.count - 200)
            }
            UserDefaults.standard.set(logged, forKey: loggedIDsKey)
        }
    }
    
    // MARK: UNUserNotificationCenterDelegate
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }
    
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let request = response.notification.request
        let notificationID = request.identifier
        let userInfo = request.content.userInfo
        let actionID = response.actionIdentifier
        let categoryID = request.content.categoryIdentifier
        
        let exercise = userInfo["exercise"] as? String
        let reps = (userInfo["reps"] as? Int) ?? (userInfo["reps"] as? NSNumber)?.intValue
        
        Task { @MainActor in
            let isWorkoutCompletion = (actionID == self.doneActionID) ||
                (categoryID == self.workoutCategoryID && actionID == UNNotificationDefaultActionIdentifier)
            
            if isWorkoutCompletion, let exercise, let reps {
                if !self.hasAlreadyLogged(notificationID: notificationID) {
                    self.markAsLogged(notificationID: notificationID)
                    
                    let context = SharedDatabase.container.mainContext
                    let newLog = WorkoutLog(exercise: exercise, reps: reps, timestamp: .now)
                    context.insert(newLog)
                    try? context.save()
                    
                    self.lastLoggedChangeToken = UUID()
                }
                
                if actionID == UNNotificationDefaultActionIdentifier {
                    self.selectedTab = .today
                }
                
                await self.updateTonightSummaryNotificationAsync()
                await self.scheduleRollingPromptsAsync()
            } else if actionID == self.rollAgainActionID {
                await self.sendReRolledPromptAsync(excluding: exercise)
                await self.refreshUpcomingPromptPreview()
            } else if categoryID == self.summaryCategoryID {
                self.selectedTab = .week
            } else if actionID == self.skipActionID {
                await self.refreshUpcomingPromptPreview()
            }
            completionHandler()
        }
    }
}


// MARK: - 6. Timeframe & Chart Mode Filters
enum Timeframe: String, CaseIterable, Identifiable {
    case today = "Today"
    case week = "This Week"
    case month = "This Month"
    
    var id: String { rawValue }
}

enum ChartDisplayMode: String, CaseIterable, Identifiable {
    case byExercise = "By Exercise"
    case dailyTrend = "Daily Trend"
    
    var id: String { rawValue }
}


// MARK: - 7. Main Dashboard UI
struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \WorkoutLog.timestamp, order: .reverse) private var allLogs: [WorkoutLog]
    @StateObject private var notifier = NotificationManager.shared
    
    @State private var chartMode: ChartDisplayMode = .byExercise
    @State private var showingCustomLogSheet = false
    @State private var showingSettingsSheet = false
    @State private var customExercise = "Pushups"
    @State private var customReps = 10
    
    private let summaryColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]
    
    private var filteredLogs: [WorkoutLog] {
        _ = notifier.lastLoggedChangeToken
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: .now)
        return allLogs.filter { log in
            switch notifier.selectedTab {
            case .today:
                return calendar.isDateInToday(log.timestamp)
            case .week:
                // True 7-day rolling window: today + previous 6 calendar days
                guard let sevenDayStart = calendar.date(byAdding: .day, value: -6, to: startOfToday) else { return false }
                return log.timestamp >= sevenDayStart
            case .month:
                // True 30-day rolling window: today + previous 29 calendar days
                guard let thirtyDayStart = calendar.date(byAdding: .day, value: -29, to: startOfToday) else { return false }
                return log.timestamp >= thirtyDayStart
            }
        }
    }
    
    private var todaysTotalReps: Int {
        _ = notifier.lastLoggedChangeToken
        let calendar = Calendar.current
        return allLogs
            .filter { calendar.isDateInToday($0.timestamp) }
            .reduce(0) { $0 + $1.reps }
    }
    
    private var timeframeTotalReps: Int {
        filteredLogs.reduce(0) { $0 + $1.reps }
    }
    
    /// Calculates consecutive active days (including today or starting from yesterday if no sets logged yet today).
    private var activeDayStreak: Int {
        _ = notifier.lastLoggedChangeToken
        let calendar = Calendar.current
        let activeDays = Set(allLogs.map { calendar.startOfDay(for: $0.timestamp) })
        guard !activeDays.isEmpty else { return 0 }
        
        let today = calendar.startOfDay(for: .now)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return 0 }
        
        var cursor: Date
        if activeDays.contains(today) {
            cursor = today
        } else if activeDays.contains(yesterday) {
            cursor = yesterday
        } else {
            return 0
        }
        
        var streak = 0
        while activeDays.contains(cursor) {
            streak += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return streak
    }
    
    private func totalReps(for exercise: String) -> Int {
        filteredLogs
            .filter { $0.exercise == exercise }
            .reduce(0) { $0 + $1.reps }
    }
    
    /// Aggregates daily rep totals for the Daily Trend chart in This Week / This Month views.
    private var dailyTrendPoints: [(date: Date, reps: Int)] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let dayCount = (notifier.selectedTab == .month) ? 14 : 7
        
        var totalsByDay: [Date: Int] = [:]
        for log in filteredLogs {
            let d = calendar.startOfDay(for: log.timestamp)
            totalsByDay[d, default: 0] += log.reps
        }
        
        var points: [(date: Date, reps: Int)] = []
        for offset in stride(from: -(dayCount - 1), through: 0, by: 1) {
            if let d = calendar.date(byAdding: .day, value: offset, to: today) {
                points.append((date: d, reps: totalsByDay[d, default: 0]))
            }
        }
        return points
    }
    
    private func logManualSet(exercise: String, reps: Int) {
        let log = WorkoutLog(exercise: exercise, reps: reps)
        modelContext.insert(log)
        try? modelContext.save()
        notifier.lastLoggedChangeToken = UUID()
        notifier.updateTonightSummaryNotification()
    }
    
    private static func formatHour(_ hour: Int) -> String {
        let h = ((hour + 11) % 12) + 1
        let suffix = hour >= 12 ? "PM" : "AM"
        return "\(h) \(suffix)"
    }
    
    var body: some View {
        NavigationStack {
            List {
                // Notification Permission Warning Banner (if denied in iOS Settings)
                if notifier.authorizationChecked && !notifier.isAuthorized {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Notifications Are Disabled", systemImage: "bell.slash.fill")
                                .font(.headline)
                                .foregroundStyle(.red)
                            Text("Enable notifications in iOS Settings so HourlyFitness can prompt your hourly sets on iPhone and Apple Watch.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            } label: {
                                Text("Open iOS Settings")
                                    .font(.subheadline.bold())
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                
                // Timeframe Picker + Daily Goal / Streak Card
                Section {
                    VStack(spacing: 12) {
                        Picker("Timeframe", selection: $notifier.selectedTab) {
                            ForEach(Timeframe.allCases) { frame in
                                Text(frame.rawValue).tag(frame)
                            }
                        }
                        .pickerStyle(.segmented)
                        
                        // Daily Goal Progress & Active Streak Bar
                        VStack(spacing: 8) {
                            HStack {
                                Label(
                                    "Today's Goal: \(todaysTotalReps) / \(notifier.dailyGoalReps) reps",
                                    systemImage: todaysTotalReps >= notifier.dailyGoalReps ? "checkmark.seal.fill" : "target"
                                )
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(todaysTotalReps >= notifier.dailyGoalReps ? .green : .primary)
                                
                                Spacer()
                                
                                HStack(spacing: 4) {
                                    Image(systemName: "flame.fill")
                                        .foregroundStyle(activeDayStreak > 0 ? .orange : .secondary)
                                    Text("\(activeDayStreak)d streak")
                                        .font(.caption.bold())
                                        .foregroundStyle(activeDayStreak > 0 ? .orange : .secondary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.orange.opacity(activeDayStreak > 0 ? 0.14 : 0.06))
                                .clipShape(Capsule())
                            }
                            
                            ProgressView(
                                value: min(Double(todaysTotalReps), Double(notifier.dailyGoalReps)),
                                total: Double(max(1, notifier.dailyGoalReps))
                            )
                            .tint(todaysTotalReps >= notifier.dailyGoalReps ? .green : .blue)
                        }
                        .padding(12)
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                
                // Totals Summary Cards (Symmetrical 3x2 Grid: 5 Exercises + 6th "Total Reps" Card)
                Section("\(notifier.selectedTab.rawValue) Totals") {
                    LazyVGrid(columns: summaryColumns, spacing: 10) {
                        ForEach(notifier.exercises, id: \.self) { exercise in
                            let count = totalReps(for: exercise)
                            let color = ExerciseCatalog.color(for: exercise)
                            
                            Button {
                                customExercise = exercise
                                customReps = max(5, min(20, (notifier.minReps + notifier.maxReps) / 2))
                                showingCustomLogSheet = true
                            } label: {
                                VStack(spacing: 5) {
                                    HStack(spacing: 4) {
                                        Image(systemName: ExerciseCatalog.icon(for: exercise))
                                            .font(.caption2)
                                            .foregroundStyle(color)
                                        Text("\(count)")
                                            .font(.title2.bold())
                                            .foregroundStyle(color)
                                            .monospacedDigit()
                                    }
                                    Text(exercise)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.center)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .padding(.horizontal, 6)
                                .background(Color(.secondarySystemGroupedBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                        
                        // 6th Card: Highlighted Total Reps Card
                        VStack(spacing: 5) {
                            Text("\(timeframeTotalReps)")
                                .font(.title2.bold())
                                .foregroundStyle(.primary)
                                .monospacedDigit()
                            Text("Total (\(filteredLogs.count) sets)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.blue)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .padding(.horizontal, 6)
                        .background(Color.blue.opacity(0.12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(Color.blue.opacity(0.35), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                
                // Visual Chart (Supports both By-Exercise Breakdown and Daily Trend)
                Section {
                    if notifier.selectedTab != .today {
                        Picker("Chart View", selection: $chartMode) {
                            ForEach(ChartDisplayMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.vertical, 4)
                    }
                    
                    if notifier.selectedTab == .today || chartMode == .byExercise {
                        Chart {
                            ForEach(notifier.exercises, id: \.self) { exercise in
                                let count = totalReps(for: exercise)
                                BarMark(
                                    x: .value("Exercise", ExerciseCatalog.shortLabel(for: exercise)),
                                    y: .value("Reps", count)
                                )
                                .foregroundStyle(ExerciseCatalog.color(for: exercise).gradient)
                                .cornerRadius(6)
                                .annotation(position: .top) {
                                    Text("\(count)")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                            }
                        }
                        .frame(height: 190)
                        .padding(.vertical, 8)
                    } else {
                        Chart {
                            ForEach(dailyTrendPoints, id: \.date) { item in
                                BarMark(
                                    x: .value("Day", item.date, unit: .day),
                                    y: .value("Reps", item.reps)
                                )
                                .foregroundStyle(Color.blue.gradient)
                                .cornerRadius(4)
                            }
                            RuleMark(y: .value("Daily Goal", notifier.dailyGoalReps))
                                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                                .foregroundStyle(.green)
                                .annotation(position: .top, alignment: .trailing) {
                                    Text("Goal \(notifier.dailyGoalReps)")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.green)
                                }
                        }
                        .frame(height: 190)
                        .padding(.vertical, 8)
                    }
                } header: {
                    Text("Breakdown Chart")
                } footer: {
                    Text("Tap any exercise summary card above to log a custom set.")
                }
                
                // Notification Exercise Checkboxes
                Section {
                    ForEach(notifier.exercises, id: \.self) { exercise in
                        let isSelected = notifier.isExerciseEnabled(exercise)
                        let isLastSelected = isSelected && notifier.enabledExercises.count == 1
                        let color = ExerciseCatalog.color(for: exercise)
                        
                        Button {
                            notifier.toggleExercise(exercise)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                                    .font(.title3)
                                    .foregroundStyle(isSelected ? .blue : .secondary)
                                
                                Image(systemName: ExerciseCatalog.icon(for: exercise))
                                    .font(.subheadline)
                                    .foregroundStyle(color)
                                    .frame(width: 22)
                                
                                Text(exercise)
                                    .foregroundStyle(.primary)
                                
                                Spacer()
                                
                                Text("\(notifier.minReps)–\(notifier.maxReps) reps")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isLastSelected)
                        .opacity(isLastSelected ? 0.6 : 1.0)
                    }
                } header: {
                    Text("Notification Exercises (\(notifier.activeExercises.count)/\(notifier.exercises.count))")
                } footer: {
                    Text("Select which exercises are included in your hourly notifications (at least one required).")
                }
                
                // Upcoming Schedule Status & Controls
                Section {
                    // Next Prompt Status Row
                    if notifier.pauseRestOfToday {
                        HStack {
                            Label("Paused for Rest of Today", systemImage: "moon.zzz.fill")
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("Resume") {
                                notifier.setPauseRestOfToday(false)
                            }
                            .font(.subheadline.bold())
                        }
                    } else if let next = notifier.nextScheduledPrompt {
                        HStack {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Next: \(next.reps) \(next.exercise)")
                                        .font(.subheadline.weight(.semibold))
                                    Text(next.fireDate.formatted(date: .omitted, time: .shortened) + " (\(Self.formatHour(notifier.startHour))–\(Self.formatHour(notifier.endHour)))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "clock.badge.checkmark")
                                    .foregroundStyle(.blue)
                            }
                            Spacer()
                            Text("\(notifier.pendingPromptCount) queued")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color(.tertiarySystemFill))
                                .clipShape(Capsule())
                        }
                    }
                    
                    Button {
                        notifier.sendFiveSecondTestPrompt()
                    } label: {
                        Label("Send Test Alert (Lock Phone Within 5s)", systemImage: "applewatch.radiowaves.left.and.right")
                    }
                    
                    if let banner = notifier.testBannerMessage {
                        Text(banner)
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                    
                    Button {
                        customExercise = notifier.activeExercises.first ?? "Pushups"
                        customReps = 10
                        showingCustomLogSheet = true
                    } label: {
                        Label("Log Custom Set…", systemImage: "plus.circle.fill")
                    }
                    
                    Menu {
                        ForEach(notifier.exercises, id: \.self) { exercise in
                            Button("Log 10 \(exercise)") {
                                logManualSet(exercise: exercise, reps: 10)
                            }
                        }
                    } label: {
                        Label("Quick Log 10 Reps", systemImage: "bolt.circle")
                    }
                    
                    Button {
                        showingSettingsSheet = true
                    } label: {
                        Label(
                            "Schedule & Rep Settings (\(notifier.minReps)–\(notifier.maxReps) reps, \(Self.formatHour(notifier.startHour))–\(Self.formatHour(notifier.endHour)))",
                            systemImage: "slider.horizontal.3"
                        )
                    }
                } header: {
                    Text("Controls & Schedule")
                }
                
                // Recent Activity Log
                Section("Recent Sets (\(filteredLogs.count))") {
                    if filteredLogs.isEmpty {
                        Text("No sets logged for \(notifier.selectedTab.rawValue.lowercased()).")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(filteredLogs) { log in
                            let color = ExerciseCatalog.color(for: log.exercise)
                            HStack(spacing: 10) {
                                Image(systemName: ExerciseCatalog.icon(for: log.exercise))
                                    .font(.subheadline)
                                    .foregroundStyle(color)
                                    .frame(width: 22)
                                
                                Text(log.exercise)
                                    .font(.body.weight(.medium))
                                
                                Spacer()
                                
                                Text("\(log.reps) reps")
                                    .foregroundStyle(color)
                                    .bold()
                                    .monospacedDigit()
                                
                                Text(log.timestamp.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 115, alignment: .trailing)
                            }
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                modelContext.delete(filteredLogs[index])
                            }
                            try? modelContext.save()
                            notifier.lastLoggedChangeToken = UUID()
                            notifier.updateTonightSummaryNotification()
                        }
                    }
                }
            }
            .navigationTitle("Hourly Reps")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSettingsSheet = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Schedule & Rep Settings")
                }
            }
            .onAppear {
                notifier.requestAuthorizationAndRefresh()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    notifier.requestAuthorizationAndRefresh()
                }
            }
            .sheet(isPresented: $showingCustomLogSheet) {
                CustomLogSheet(
                    exercises: notifier.exercises,
                    selectedExercise: $customExercise,
                    selectedReps: $customReps
                ) { exercise, reps in
                    logManualSet(exercise: exercise, reps: reps)
                }
                .presentationDetents([.medium])
            }
            .sheet(isPresented: $showingSettingsSheet) {
                ScheduleSettingsSheet(notifier: notifier)
                    .presentationDetents([.medium, .large])
            }
        }
    }
}


// MARK: - 8. Custom Set Logging Sheet
struct CustomLogSheet: View {
    let exercises: [String]
    @Binding var selectedExercise: String
    @Binding var selectedReps: Int
    let onSave: (String, Int) -> Void
    
    @Environment(\.dismiss) private var dismiss
    private let presetReps = [5, 8, 10, 12, 15, 20, 25]
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Exercise") {
                    Picker("Exercise", selection: $selectedExercise) {
                        ForEach(exercises, id: \.self) { ex in
                            Label(ex, systemImage: ExerciseCatalog.icon(for: ex))
                                .tag(ex)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                
                Section("Reps") {
                    Stepper(value: $selectedReps, in: 1...100) {
                        HStack {
                            Text("Rep Count")
                            Spacer()
                            Text("\(selectedReps) reps")
                                .font(.title3.bold())
                                .foregroundStyle(.blue)
                                .monospacedDigit()
                        }
                    }
                    
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(presetReps, id: \.self) { preset in
                                Button {
                                    selectedReps = preset
                                } label: {
                                    Text("\(preset)")
                                        .font(.subheadline.bold())
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(selectedReps == preset ? Color.blue : Color(.tertiarySystemFill))
                                        .foregroundStyle(selectedReps == preset ? .white : .primary)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("Log Set")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Log \(selectedReps)") {
                        onSave(selectedExercise, selectedReps)
                        dismiss()
                    }
                    .bold()
                }
            }
        }
    }
}


// MARK: - 9. Schedule & Rep Range Settings Sheet
struct ScheduleSettingsSheet: View {
    @ObservedObject var notifier: NotificationManager
    @Environment(\.dismiss) private var dismiss
    
    @State private var minReps: Int = 5
    @State private var maxReps: Int = 10
    @State private var startHour: Int = 8
    @State private var endHour: Int = 20
    @State private var dailyGoal: Int = 100
    
    private static func formatHour(_ hour: Int) -> String {
        let h = ((hour + 11) % 12) + 1
        let suffix = hour >= 12 ? "PM" : "AM"
        return "\(h):00 \(suffix)"
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("Min Reps per Prompt: \(minReps)", value: $minReps, in: 1...40)
                        .onChange(of: minReps) { _, newVal in
                            if maxReps < newVal { maxReps = newVal }
                        }
                    Stepper("Max Reps per Prompt: \(maxReps)", value: $maxReps, in: minReps...50)
                } header: {
                    Text("Hourly Prompt Rep Range")
                } footer: {
                    Text("Each hourly notification randomly picks between \(minReps) and \(maxReps) reps.")
                }
                
                Section {
                    Picker("Start Hour", selection: $startHour) {
                        ForEach(5...18, id: \.self) { h in
                            Text(Self.formatHour(h)).tag(h)
                        }
                    }
                    .onChange(of: startHour) { _, newStart in
                        if endHour < newStart { endHour = newStart }
                    }
                    
                    Picker("End Hour", selection: $endHour) {
                        ForEach(startHour...22, id: \.self) { h in
                            Text(Self.formatHour(h)).tag(h)
                        }
                    }
                    
                    Toggle("Pause Prompts for Rest of Today", isOn: Binding(
                        get: { notifier.pauseRestOfToday },
                        set: { notifier.setPauseRestOfToday($0) }
                    ))
                } header: {
                    Text("Active Hours Window")
                } footer: {
                    Text("Prompts fire once per hour between :00 and :15 within your active hours window.")
                }
                
                Section("Daily Goal") {
                    Stepper("Daily Target: \(dailyGoal) reps", value: $dailyGoal, in: 20...400, step: 10)
                }
                
                Section {
                    Button {
                        notifier.updateRepRange(min: minReps, max: maxReps)
                        notifier.updateActiveHours(start: startHour, end: endHour)
                        notifier.updateDailyGoal(dailyGoal)
                        notifier.scheduleRollingPrompts(forceReschedule: true)
                        dismiss()
                    } label: {
                        Label("Reshuffle All Upcoming Prompts Now", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
            }
            .navigationTitle("Schedule & Reps")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                minReps = notifier.minReps
                maxReps = notifier.maxReps
                startHour = notifier.startHour
                endHour = notifier.endHour
                dailyGoal = notifier.dailyGoalReps
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        notifier.updateRepRange(min: minReps, max: maxReps)
                        notifier.updateActiveHours(start: startHour, end: endHour)
                        notifier.updateDailyGoal(dailyGoal)
                        dismiss()
                    }
                    .bold()
                }
            }
        }
    }
}


// MARK: - 10. App Entry Point
@main
struct HourlyFitnessApp: App {
    init() {
        // Ensure UNUserNotificationCenter.current().delegate is registered immediately at launch
        // (including background or cold launches triggered by tapping a notification).
        _ = NotificationManager.shared
    }
    
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(SharedDatabase.container)
    }
}
