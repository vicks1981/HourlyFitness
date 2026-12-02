import SwiftUI

struct OnboardingView: View {
    @ObservedObject var notifier: NotificationManager
    @State private var currentPage = 0
    @State private var startHour = 8
    @State private var endHour = 20

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $currentPage) {
                // Page 1: Value proposition
                VStack(spacing: 24) {
                    Spacer()
                    Image(systemName: "figure.strengthtraining.traditional")
                        .font(.system(size: 64))
                        .foregroundStyle(.blue.gradient)
                        .padding(24)
                        .background(Color.blue.opacity(0.12))
                        .clipShape(Circle())

                    VStack(spacing: 10) {
                        Text("Exercise Snacks for Your Workday")
                            .font(.title.bold())
                            .multilineTextAlignment(.center)
                        Text("Turn sitting at a desk into effortless daily movement with randomized 5–10 rep sets once an hour.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 28)

                    VStack(alignment: .leading, spacing: 12) {
                        Label("One tap on iPhone or Apple Watch to log", systemImage: "applewatch")
                        Label("Tap Roll Again to swap exercises instantly", systemImage: "dice")
                        Label("100% private — stays on your device, no account", systemImage: "lock.shield")
                    }
                    .font(.subheadline)
                    .padding()
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal, 24)

                    Spacer()
                }
                .tag(0)

                // Page 2: Schedule & exercises
                VStack(spacing: 20) {
                    Spacer()
                    Text("Set Your Active Hours")
                        .font(.title2.bold())
                    Text("Prompts fire once per hour between :00 and :15 inside your window.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)

                    VStack(spacing: 14) {
                        HStack {
                            Text("Start")
                                .font(.headline)
                            Spacer()
                            Picker("Start", selection: $startHour) {
                                ForEach(5...18, id: \.self) { h in
                                    Text(StreakCalculator.formatHourClock(h)).tag(h)
                                }
                            }
                            .onChange(of: startHour) { _, newStart in
                                if endHour < newStart { endHour = newStart }
                            }
                        }

                        Divider()

                        HStack {
                            Text("End")
                                .font(.headline)
                            Spacer()
                            Picker("End", selection: $endHour) {
                                ForEach(startHour...22, id: \.self) { h in
                                    Text(StreakCalculator.formatHourClock(h)).tag(h)
                                }
                            }
                        }
                    }
                    .padding()
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal, 24)

                    Spacer()
                }
                .tag(1)

                // Page 3: Notification permission
                VStack(spacing: 24) {
                    Spacer()
                    Image(systemName: "bell.badge.fill")
                        .font(.system(size: 60))
                        .foregroundStyle(.orange.gradient)
                        .padding(24)
                        .background(Color.orange.opacity(0.12))
                        .clipShape(Circle())

                    VStack(spacing: 10) {
                        Text("Allow Hourly Prompts")
                            .font(.title.bold())
                        Text("HourlyFitness uses local notifications so you can tap Done or Roll Again right from your Lock Screen or Apple Watch without opening the app.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 28)

                    Spacer()
                }
                .tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            // Primary bottom button
            Button {
                if currentPage < 2 {
                    withAnimation {
                        currentPage += 1
                    }
                } else {
                    notifier.updateActiveHours(start: startHour, end: endHour)
                    notifier.completeOnboarding()
                }
            } label: {
                Text(currentPage < 2 ? "Continue" : "Enable Notifications & Start")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .onAppear {
            startHour = notifier.startHour
            endHour = notifier.endHour
        }
    }
}
