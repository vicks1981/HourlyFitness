import SwiftUI
import SwiftData
import UserNotifications
import WidgetKit

@MainActor
final class NotificationManager: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    @Published var isAuthorized = false
    @Published var authorizationChecked = false
    @Published var selectedTab: Timeframe = .today
    @Published var lastLoggedChangeToken = UUID()
    @Published var enabledExercises: Set<String> = []
    @Published var customExercises: [CustomExercise] = []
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
    @Published var activeWeekdays: Set<Int> = Weekday.allDays
    @Published var hasCompletedOnboarding: Bool = false

    let workoutCategoryID = "WORKOUT_PROMPT_CATEGORY"
    let summaryCategoryID = "NIGHTLY_SUMMARY_CATEGORY"
    let doneActionID = "DONE_ACTION"
    let rollAgainActionID = "ROLL_AGAIN_ACTION"
    let skipActionID = "SKIP_ACTION"

    private let loggedIDsKey = "LoggedNotificationIdentifiers"
    private let enabledExercisesKey = "EnabledNotificationExercises"
    private let customExercisesKey = "HourlyFitness.CustomExercises.v1"
    private let minRepsKey = "HourlyFitness.MinReps"
    private let maxRepsKey = "HourlyFitness.MaxReps"
    private let startHourKey = "HourlyFitness.StartHour"
    private let endHourKey = "HourlyFitness.EndHour"
    private let dailyGoalKey = "HourlyFitness.DailyGoalReps"
    private let pausedDateKey = "HourlyFitness.PausedDateString"
    private let activeWeekdaysKey = "HourlyFitness.ActiveWeekdays.v1"
    private let onboardingCompletedKey = "HourlyFitness.OnboardingCompleted.v1"

    private var needsInitialReschedule = false
    private var scheduleTask: Task<Void, Never>?

    /// Full ordered catalog combining built-in and custom exercises.
    var exercises: [String] {
        ExerciseCatalog.allNames(customExercises: customExercises)
    }

    /// Ordered list of exercises currently enabled for hourly notifications.
    var activeExercises: [String] {
        let filtered = exercises.filter { enabledExercises.contains($0) }
        return filtered.isEmpty ? ExerciseCatalog.builtIn : filtered
    }

    override private init() {
        super.init()
        loadPersistedSettings()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        registerCategories()
    }

    private func loadPersistedSettings() {
        let defaults = UserDefaults.standard

        if let data = defaults.data(forKey: customExercisesKey),
           let decoded = try? JSONDecoder().decode([CustomExercise].self, from: data) {
            customExercises = decoded
        }

        let allAvailable = exercises
        if let saved = defaults.stringArray(forKey: enabledExercisesKey) {
            let valid = Set(saved).intersection(allAvailable)
            enabledExercises = valid.isEmpty ? Set(ExerciseCatalog.builtIn) : valid
            // Existing v1.1 users already have persisted exercises, so skip onboarding automatically
            if defaults.object(forKey: onboardingCompletedKey) == nil {
                defaults.set(true, forKey: onboardingCompletedKey)
            }
        } else {
            enabledExercises = Set(ExerciseCatalog.builtIn)
            defaults.set(ExerciseCatalog.builtIn, forKey: enabledExercisesKey)
            needsInitialReschedule = true
        }

        hasCompletedOnboarding = defaults.bool(forKey: onboardingCompletedKey)

        let storedMin = defaults.integer(forKey: minRepsKey)
        let storedMax = defaults.integer(forKey: maxRepsKey)
        let repBounds = PromptSchedulerLogic.clampedRepRange(
            min: storedMin >= 1 ? storedMin : 5,
            max: storedMax >= 1 ? storedMax : 10
        )
        minReps = repBounds.min
        maxReps = repBounds.max

        let rawStart = defaults.object(forKey: startHourKey) != nil ? defaults.integer(forKey: startHourKey) : 8
        let rawEnd = defaults.object(forKey: endHourKey) != nil ? defaults.integer(forKey: endHourKey) : 20
        let hourBounds = PromptSchedulerLogic.clampedActiveHours(start: rawStart, end: rawEnd)
        startHour = hourBounds.start
        endHour = hourBounds.end

        let storedGoal = defaults.integer(forKey: dailyGoalKey)
        dailyGoalReps = storedGoal >= 20 ? storedGoal : 100

        if let savedDays = defaults.array(forKey: activeWeekdaysKey) as? [Int], !savedDays.isEmpty {
            activeWeekdays = Set(savedDays).intersection(Weekday.allDays)
        } else {
            activeWeekdays = Weekday.allDays
        }

        let pausedDate = defaults.string(forKey: pausedDateKey) ?? ""
        pauseRestOfToday = (pausedDate == PromptSchedulerLogic.dateKey(for: .now))

        if !defaults.bool(forKey: "NotificationScheduleUnifiedSummaryV3") {
            defaults.set(true, forKey: "NotificationScheduleUnifiedSummaryV3")
            needsInitialReschedule = true
        }
    }

    func completeOnboarding() {
        hasCompletedOnboarding = true
        UserDefaults.standard.set(true, forKey: onboardingCompletedKey)
        requestAuthorizationAndRefresh()
    }

    func refreshPauseStateForCurrentDay() {
        let pausedDate = UserDefaults.standard.string(forKey: pausedDateKey) ?? ""
        let shouldPause = (pausedDate == PromptSchedulerLogic.dateKey(for: .now))
        if pauseRestOfToday != shouldPause {
            pauseRestOfToday = shouldPause
        }
    }

    func setPauseRestOfToday(_ paused: Bool) {
        pauseRestOfToday = paused
        UserDefaults.standard.set(
            paused ? PromptSchedulerLogic.dateKey(for: .now) : "",
            forKey: pausedDateKey
        )
        scheduleRollingPrompts(forceReschedule: true)
    }

    func updateRepRange(min newMin: Int, max newMax: Int) {
        let bounds = PromptSchedulerLogic.clampedRepRange(min: newMin, max: newMax)
        minReps = bounds.min
        maxReps = bounds.max
        UserDefaults.standard.set(bounds.min, forKey: minRepsKey)
        UserDefaults.standard.set(bounds.max, forKey: maxRepsKey)
        scheduleRollingPrompts(forceReschedule: true)
    }

    func updateActiveHours(start newStart: Int, end newEnd: Int) {
        let bounds = PromptSchedulerLogic.clampedActiveHours(start: newStart, end: newEnd)
        startHour = bounds.start
        endHour = bounds.end
        UserDefaults.standard.set(bounds.start, forKey: startHourKey)
        UserDefaults.standard.set(bounds.end, forKey: endHourKey)
        scheduleRollingPrompts(forceReschedule: true)
    }

    func updateDailyGoal(_ newGoal: Int) {
        let clamped = max(20, min(500, newGoal))
        dailyGoalReps = clamped
        UserDefaults.standard.set(clamped, forKey: dailyGoalKey)
        syncWidgetSnapshot()
    }

    func updateActiveWeekdays(_ weekdays: Set<Int>) {
        let valid = weekdays.intersection(Weekday.allDays)
        guard !valid.isEmpty else { return }
        activeWeekdays = valid
        UserDefaults.standard.set(Array(valid).sorted(), forKey: activeWeekdaysKey)
        scheduleRollingPrompts(forceReschedule: true)
    }

    func addCustomExercise(_ exercise: CustomExercise) {
        let trimmed = exercise.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard !exercises.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) else { return }

        var cleaned = exercise
        cleaned.name = trimmed
        customExercises.append(cleaned)
        persistCustomExercises()

        enabledExercises.insert(trimmed)
        persistEnabledExercises()
        scheduleRollingPrompts(forceReschedule: true)
    }

    func deleteCustomExercise(id: UUID) {
        guard let idx = customExercises.firstIndex(where: { $0.id == id }) else { return }
        let removed = customExercises.remove(at: idx)
        persistCustomExercises()

        enabledExercises.remove(removed.name)
        if enabledExercises.isEmpty {
            enabledExercises = [ExerciseCatalog.builtIn[0]]
        }
        persistEnabledExercises()
        scheduleRollingPrompts(forceReschedule: true)
    }

    private func persistCustomExercises() {
        if let data = try? JSONEncoder().encode(customExercises) {
            UserDefaults.standard.set(data, forKey: customExercisesKey)
        }
    }

    private func persistEnabledExercises() {
        let ordered = exercises.filter { enabledExercises.contains($0) }
        UserDefaults.standard.set(ordered, forKey: enabledExercisesKey)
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
        persistEnabledExercises()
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
        let doneAction = UNNotificationAction(identifier: doneActionID, title: "Done", options: [])
        let rollAgainAction = UNNotificationAction(identifier: rollAgainActionID, title: "Roll Again", options: [])
        let skipAction = UNNotificationAction(identifier: skipActionID, title: "Skip", options: [])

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

        let legacySummaryIDs = requests
            .map(\.identifier)
            .filter { $0 == "tonight-summary" || $0.hasPrefix("summary-future-") }
        if !legacySummaryIDs.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: legacySummaryIDs)
        }

        let calendar = Calendar.current
        let now = Date.now
        let todayPrefix = "workout-\(PromptSchedulerLogic.dateKey(for: now, calendar: calendar))-"

        if forceReschedule {
            let workoutIDs = requests.map(\.identifier).filter { $0.hasPrefix("workout-") }
            center.removePendingNotificationRequests(withIdentifiers: workoutIDs)
            let remainingIDs = Set(requests.map(\.identifier))
                .subtracting(workoutIDs)
                .subtracting(legacySummaryIDs)
            await enqueueFourDaySchedule(existingIDs: remainingIDs)
        } else {
            if pauseRestOfToday {
                let todaysWorkoutIDs = requests.map(\.identifier).filter { $0.hasPrefix(todayPrefix) }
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
        let loggedIDs = Set(UserDefaults.standard.stringArray(forKey: loggedIDsKey) ?? [])

        let slots = PromptSchedulerLogic.planRollingSlots(
            now: now,
            dayCount: 4,
            startHour: startHour,
            endHour: endHour,
            minReps: minReps,
            maxReps: maxReps,
            activePool: activeExercises,
            activeWeekdays: activeWeekdays,
            pauseRestOfToday: pauseRestOfToday,
            existingIDs: existingIDs,
            loggedIDs: loggedIDs,
            calendar: calendar
        )

        for slot in slots {
            if Task.isCancelled { return }
            let unit = ExerciseCatalog.unitLabel(for: slot.exercise, customExercises: customExercises)
            let content = UNMutableNotificationContent()
            content.title = "Hourly Movement"
            content.body = "Time for \(slot.reps) \(unit) of \(slot.exercise)! Tap Done when finished."
            content.sound = .default
            content.categoryIdentifier = workoutCategoryID
            content.userInfo = ["exercise": slot.exercise, "reps": slot.reps]

            let trigger = UNCalendarNotificationTrigger(dateMatching: slot.dateComponents, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: slot.identifier, content: content, trigger: trigger))
        }

        // Future nightly summaries for days 1..3
        for dayOffset in 1..<4 {
            if Task.isCancelled { return }
            guard let targetDate = calendar.date(byAdding: .day, value: dayOffset, to: now) else { continue }
            let weekday = calendar.component(.weekday, from: targetDate)
            if !activeWeekdays.contains(weekday) { continue }

            let year = calendar.component(.year, from: targetDate)
            let month = calendar.component(.month, from: targetDate)
            let day = calendar.component(.day, from: targetDate)
            let id = "summary-\(year)-\(month)-\(day)"
            if existingIDs.contains(id) { continue }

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

    func refreshUpcomingPromptPreview() async {
        let center = UNUserNotificationCenter.current()
        let requests = await center.pendingNotificationRequests()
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
        syncWidgetSnapshot()
    }

    func syncWidgetSnapshot() {
        let context = SharedDatabase.container.mainContext
        let allLogs = (try? context.fetch(FetchDescriptor<WorkoutLog>())) ?? []
        let todaysReps = StreakCalculator.filterLogs(allLogs, timeframe: .today).reduce(0) { $0 + $1.reps }
        let streak = StreakCalculator.activeDayStreak(timestamps: allLogs.map(\.timestamp))

        let snapshot = WidgetSnapshot(
            todaysReps: todaysReps,
            dailyGoal: dailyGoalReps,
            streakDays: streak,
            nextExercise: nextScheduledPrompt?.exercise,
            nextReps: nextScheduledPrompt?.reps,
            nextFireDate: nextScheduledPrompt?.fireDate,
            updatedAt: .now
        )
        if let encoded = try? JSONEncoder().encode(snapshot) {
            SharedDatabase.sharedDefaults.set(encoded, forKey: WidgetSnapshot.storageKey)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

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

        syncWidgetSnapshot()
        guard let fireDate = calendar.date(from: components), fireDate > now else { return }

        let content = UNMutableNotificationContent()
        content.title = "Daily Workout Wrap-Up"
        content.body = summaryText
        content.sound = .default
        content.categoryIdentifier = summaryCategoryID

        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let todaySummaryID = "summary-\(year)-\(month)-\(day)"
        let request = UNNotificationRequest(identifier: todaySummaryID, content: content, trigger: trigger)

        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["tonight-summary", "summary-future-\(year)-\(month)-\(day)"])
        try? await center.add(request)
    }

    func sendFiveSecondTestPrompt() {
        let exercise = activeExercises.randomElement() ?? "Pushups"
        let bounds = PromptSchedulerLogic.clampedRepRange(min: minReps, max: maxReps)
        let reps = Int.random(in: bounds.min...bounds.max)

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

    func sendReRolledPromptAsync(excluding currentExercise: String?) async {
        let newExercise = PromptSchedulerLogic.pickExerciseForRollAgain(
            excluding: currentExercise,
            activePool: activeExercises
        )
        let bounds = PromptSchedulerLogic.clampedRepRange(min: minReps, max: maxReps)
        let newReps = Int.random(in: bounds.min...bounds.max)

        let content = UNMutableNotificationContent()
        content.title = "Hourly Movement (Re-Rolled)"
        content.body = "Time for \(newReps) \(newExercise)! Tap notification or Done when finished."
        content.sound = .default
        content.categoryIdentifier = workoutCategoryID
        content.userInfo = ["exercise": newExercise, "reps": newReps]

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
                    await HealthKitService.shared.logMicroWorkout(exercise: exercise, reps: reps)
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
