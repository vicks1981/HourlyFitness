import SwiftUI
import SwiftData
import UserNotifications
import Charts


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


// MARK: - 3. Notification & Background Action Manager
@MainActor
final class NotificationManager: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()
    
    @Published var isAuthorized = false
    @Published var selectedTab: Timeframe = .today
    @Published var lastLoggedChangeToken = UUID()
    
    let exercises = ["Pushups", "Squats", "Sit-ups"]
    let workoutCategoryID = "WORKOUT_PROMPT_CATEGORY"
    let summaryCategoryID = "NIGHTLY_SUMMARY_CATEGORY"
    let doneActionID = "DONE_ACTION"
    let skipActionID = "SKIP_ACTION"
    
    private let loggedIDsKey = "LoggedNotificationIdentifiers"
    
    override private init() {
        super.init()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        registerCategories()
    }
    
    func requestAuthorization() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            Task { @MainActor in
                self.isAuthorized = granted
                if granted {
                    await self.scheduleRollingPromptsAsync()
                    await self.updateTonightSummaryNotificationAsync()
                }
            }
        }
    }
    
    private func registerCategories() {
        // Empty options [] allows logging directly from Apple Watch or iPhone lock screen in the background
        let doneAction = UNNotificationAction(
            identifier: doneActionID,
            title: "Done",
            options: []
        )
        
        let skipAction = UNNotificationAction(
            identifier: skipActionID,
            title: "Skip",
            options: []
        )
        
        let workoutCategory = UNNotificationCategory(
            identifier: workoutCategoryID,
            actions: [doneAction, skipAction],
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
    
    /// Schedules 4 days of hourly notifications (8 AM - 8 PM) to stay safely under the 64-notification iOS limit.
    func scheduleRollingPrompts() {
        Task { @MainActor in
            await scheduleRollingPromptsAsync()
        }
    }
    
    func scheduleRollingPromptsAsync() async {
        let center = UNUserNotificationCenter.current()
        let requests = await center.pendingNotificationRequests()
        let existingIDs = Set(requests.map(\.identifier))
        
        await enqueueFourDaySchedule(existingIDs: existingIDs)
    }
    
    private func enqueueFourDaySchedule(existingIDs: Set<String>) async {
        let center = UNUserNotificationCenter.current()
        let calendar = Calendar.current
        let now = Date.now
        
        for dayOffset in 0..<4 {
            guard let targetDate = calendar.date(byAdding: .day, value: dayOffset, to: now) else { continue }
            let year = calendar.component(.year, from: targetDate)
            let month = calendar.component(.month, from: targetDate)
            let day = calendar.component(.day, from: targetDate)
            
            // Schedule hourly prompts from 8:00 AM (8) to 8:00 PM (20)
            for hour in 8...20 {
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
                
                let exercise = exercises.randomElement() ?? "Pushups"
                let reps = Int.random(in: 5...10)
                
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
            
            // Schedule placeholder nightly summaries for future days (days 1..3) at 8:30 PM
            if dayOffset > 0 {
                let id = "summary-future-\(year)-\(month)-\(day)"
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
                content.title = "Daily Exercise Summary"
                content.body = "Tap to view your weekly and monthly exercise totals."
                content.sound = .default
                content.categoryIdentifier = summaryCategoryID
                
                let trigger = UNCalendarNotificationTrigger(dateMatching: summaryComp, repeats: false)
                try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
        }
    }
    
    /// Dynamically overwrites tonight's 8:30 PM summary notification with today's exact reps.
    func updateTonightSummaryNotification() {
        Task { @MainActor in
            await updateTonightSummaryNotificationAsync()
        }
    }
    
    func updateTonightSummaryNotificationAsync() async {
        let context = SharedDatabase.container.mainContext
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: .now)
        
        let descriptor = FetchDescriptor<WorkoutLog>(
            predicate: #Predicate { $0.timestamp >= startOfDay }
        )
        
        let todaysLogs = (try? context.fetch(descriptor)) ?? []
        
        var totals: [String: Int] = [:]
        for log in todaysLogs {
            totals[log.exercise, default: 0] += log.reps
        }
        
        let summaryParts = exercises.compactMap { ex -> String? in
            guard let count = totals[ex], count > 0 else { return nil }
            return "\(count) \(ex)"
        }
        
        let summaryText = summaryParts.isEmpty
            ? "No exercises logged yet today. Tap to see weekly & monthly totals."
            : "Today: \(summaryParts.joined(separator: ", ")). Tap for weekly & monthly totals."
        
        var components = calendar.dateComponents([.year, .month, .day], from: .now)
        components.hour = 20
        components.minute = 30
        
        guard let fireDate = calendar.date(from: components), fireDate > .now else { return }
        
        let content = UNMutableNotificationContent()
        content.title = "Daily Workout Wrap-Up"
        content.body = summaryText
        content.sound = .default
        content.categoryIdentifier = summaryCategoryID
        
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(identifier: "tonight-summary", content: content, trigger: trigger)
        
        // Adding a request with the same identifier replaces the existing pending notification
        try? await UNUserNotificationCenter.current().add(request)
    }
    
    /// Fires a test notification in 5 seconds so you can test the iPhone or Apple Watch notification right away.
    func sendFiveSecondTestPrompt() {
        let exercise = exercises.randomElement() ?? "Pushups"
        let reps = Int.random(in: 5...10)
        
        let content = UNMutableNotificationContent()
        content.title = "Test Hourly Movement"
        content.body = "Do \(reps) \(exercise)! Tap notification or Done to log."
        content.sound = .default
        content.categoryIdentifier = workoutCategoryID
        content.userInfo = ["exercise": exercise, "reps": reps]
        
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        let request = UNNotificationRequest(identifier: "test-\(UUID().uuidString)", content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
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
            // Record the workout whether the user tapped the "Done" action button (Watch / long-press on iPhone)
            // OR tapped the workout notification banner directly on iPhone (UNNotificationDefaultActionIdentifier).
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
            } else if categoryID == self.summaryCategoryID {
                // When tapping the nightly summary notification, open the Weekly dashboard
                self.selectedTab = .week
            }
            completionHandler()
        }
    }
}


// MARK: - 4. Timeframe Filter
enum Timeframe: String, CaseIterable, Identifiable {
    case today = "Today"
    case week = "This Week"
    case month = "This Month"
    
    var id: String { rawValue }
}


// MARK: - 5. Main Dashboard UI
struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \WorkoutLog.timestamp, order: .reverse) private var allLogs: [WorkoutLog]
    @StateObject private var notifier = NotificationManager.shared
    
    private var filteredLogs: [WorkoutLog] {
        _ = notifier.lastLoggedChangeToken
        let calendar = Calendar.current
        let now = Date.now
        return allLogs.filter { log in
            switch notifier.selectedTab {
            case .today:
                return calendar.isDateInToday(log.timestamp)
            case .week:
                guard let weekAgo = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: now)) else { return false }
                return log.timestamp >= weekAgo
            case .month:
                guard let monthAgo = calendar.date(byAdding: .day, value: -30, to: calendar.startOfDay(for: now)) else { return false }
                return log.timestamp >= monthAgo
            }
        }
    }
    
    private func totalReps(for exercise: String) -> Int {
        filteredLogs
            .filter { $0.exercise == exercise }
            .reduce(0) { $0 + $1.reps }
    }
    
    var body: some View {
        NavigationStack {
            List {
                // Timeframe Picker
                Section {
                    Picker("Timeframe", selection: $notifier.selectedTab) {
                        ForEach(Timeframe.allCases) { frame in
                            Text(frame.rawValue).tag(frame)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                
                // Totals Summary Cards
                Section("\(notifier.selectedTab.rawValue) Totals") {
                    HStack(spacing: 12) {
                        ForEach(notifier.exercises, id: \.self) { exercise in
                            VStack(spacing: 6) {
                                Text("\(totalReps(for: exercise))")
                                    .font(.title.bold())
                                    .foregroundStyle(.blue)
                                Text(exercise)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color(.secondarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                
                // Visual Chart
                Section("Breakdown Chart") {
                    Chart {
                        ForEach(notifier.exercises, id: \.self) { exercise in
                            BarMark(
                                x: .value("Exercise", exercise),
                                y: .value("Reps", totalReps(for: exercise))
                            )
                            .foregroundStyle(by: .value("Exercise", exercise))
                            .annotation(position: .top) {
                                Text("\(totalReps(for: exercise))")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(height: 180)
                    .padding(.vertical, 8)
                }
                
                // Quick Actions & Watch Test
                Section("Controls & Testing") {
                    Button {
                        notifier.sendFiveSecondTestPrompt()
                    } label: {
                        Label("Send Test Alert (Lock Phone Within 5s)", systemImage: "applewatch.radiowaves.left.and.right")
                    }
                    
                    Menu {
                        ForEach(notifier.exercises, id: \.self) { exercise in
                            Button("Log 10 \(exercise)") {
                                let log = WorkoutLog(exercise: exercise, reps: 10)
                                modelContext.insert(log)
                                try? modelContext.save()
                                notifier.updateTonightSummaryNotification()
                            }
                        }
                    } label: {
                        Label("Log Quick Set Manually", systemImage: "plus.circle")
                    }
                }
                
                // Recent Activity Log
                Section("Recent Sets (\(filteredLogs.count))") {
                    if filteredLogs.isEmpty {
                        Text("No sets logged for \(notifier.selectedTab.rawValue.lowercased()).")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(filteredLogs) { log in
                            HStack {
                                Text(log.exercise)
                                    .font(.body.weight(.medium))
                                Spacer()
                                Text("\(log.reps) reps")
                                    .foregroundStyle(.blue)
                                    .bold()
                                Text(log.timestamp.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 110, alignment: .trailing)
                            }
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                modelContext.delete(filteredLogs[index])
                            }
                            try? modelContext.save()
                            notifier.updateTonightSummaryNotification()
                        }
                    }
                }
            }
            .navigationTitle("Hourly Reps")
            .onAppear {
                notifier.requestAuthorization()
            }
        }
    }
}


// MARK: - 6. App Entry Point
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
