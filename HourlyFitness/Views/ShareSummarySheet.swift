import SwiftUI
import UIKit

struct ShareExerciseStat: Identifiable {
    let id: String
    let name: String
    let reps: Int
    let icon: String
    let color: Color
    let unitLabel: String
}

/// Branded 4:5 (1080×1350 @ 3x) dark progress summary card rendered strictly on-device via ImageRenderer.
struct ShareSummaryCardView: View {
    let timeframeTitle: String
    let subtitleDate: String
    let totalReps: Int
    let setCount: Int
    let dailyGoal: Int?
    let streakDays: Int
    let breakdown: [ShareExerciseStat]

    private var goalProgress: Double {
        guard let goal = dailyGoal, goal > 0 else { return 1.0 }
        return min(1.0, Double(totalReps) / Double(goal))
    }

    private var goalMet: Bool {
        guard let goal = dailyGoal, goal > 0 else { return totalReps > 0 }
        return totalReps >= goal
    }

    private var accentColor: Color {
        goalMet ? Color(red: 0.19, green: 0.82, blue: 0.35) : Color(red: 0.04, green: 0.52, blue: 1.0)
    }

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        ZStack {
            // Deep obsidian gradient backdrop
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.10, blue: 0.20),
                    Color(red: 0.02, green: 0.03, blue: 0.06)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Subtle ambient top halo
            RadialGradient(
                colors: [accentColor.opacity(0.28), .clear],
                center: .top,
                startRadius: 10,
                endRadius: 280
            )

            VStack(spacing: 18) {
                // Header: Brand + Streak pill
                HStack(alignment: .center) {
                    HStack(spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(accentColor.opacity(0.18))
                                .frame(width: 38, height: 38)
                            Image(systemName: "figure.strengthtraining.traditional")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(accentColor)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text("HourlyFitness")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                            Text("\(timeframeTitle) · \(subtitleDate)")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.65))
                        }
                    }

                    Spacer()

                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.orange)
                        Text("\(streakDays)d streak")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.orange)
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.orange.opacity(0.18))
                    .clipShape(Capsule())
                }

                // Hero Ring + Total Reps
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.08), lineWidth: 12)
                    Circle()
                        .trim(from: 0, to: max(0.03, goalProgress))
                        .stroke(
                            AngularGradient(
                                colors: [accentColor.opacity(0.7), accentColor],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 12, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))

                    VStack(spacing: 3) {
                        Text("\(totalReps)")
                            .font(.system(size: 46, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                            .monospacedDigit()
                        Text(totalReps == 1 ? "REP" : "REPS")
                            .font(.system(size: 11, weight: .heavy))
                            .tracking(2.0)
                            .foregroundStyle(accentColor)
                        if let goal = dailyGoal {
                            Text(goalMet ? "GOAL MET" : "of \(goal) goal")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(goalMet ? accentColor : Color.white.opacity(0.65))
                        } else {
                            Text("\(setCount) \(setCount == 1 ? "set" : "sets")")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.65))
                        }
                    }
                }
                .frame(width: 162, height: 162)
                .padding(.vertical, 4)

                // Exercise Breakdown Grid (top 6 active exercises)
                if !breakdown.isEmpty {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(breakdown.prefix(6)) { stat in
                            HStack(spacing: 8) {
                                Image(systemName: stat.icon)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(stat.color)
                                    .frame(width: 18)
                                Text(stat.name)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Color.white.opacity(0.88))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text("\(stat.reps)")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(stat.color)
                                    .monospacedDigit()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                } else {
                    Text("Turning 60-second hourly breaks into steady daily movement.")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                }

                Spacer(minLength: 4)

                // Clean Organic Footer
                VStack(spacing: 8) {
                    Rectangle()
                        .fill(Color.white.opacity(0.10))
                        .frame(height: 1)

                    HStack {
                        Text("HourlyFitness: Micro Workouts")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.72))
                        Spacer()
                        Text("Free on iOS App Store")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(accentColor)
                    }
                }
            }
            .padding(22)
        }
        .frame(width: 360, height: 450)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        )
    }
}

/// Interactive preview sheet with one-tap native iOS Share Sheet (iMessage, IG Stories, Slack, Save Image).
struct ShareSummarySheet: View {
    @Environment(\.dismiss) private var dismiss

    let timeframe: Timeframe
    let totalReps: Int
    let setCount: Int
    let dailyGoal: Int
    let streakDays: Int
    let breakdown: [ShareExerciseStat]

    @State private var renderedImage: UIImage?
    @State private var showingSystemShare = false

    private static let appStoreURL = "https://apps.apple.com/us/app/hourlyfitness-micro-workouts/id6842012097"

    private var formattedDate: String {
        Date.now.formatted(.dateTime.month(.abbreviated).day())
    }

    private var shareCaption: String {
        let periodPhrase: String = {
            switch timeframe {
            case .today: return "today"
            case .week: return "this week"
            case .month: return "this month"
            }
        }()
        let streakSuffix = streakDays > 1 ? " (\(streakDays)-day streak!)" : ""
        return "Just knocked out \(totalReps) reps \(periodPhrase) with HourlyFitness\(streakSuffix) 💪 \(Self.appStoreURL)"
    }

    private var cardView: ShareSummaryCardView {
        ShareSummaryCardView(
            timeframeTitle: timeframe.rawValue,
            subtitleDate: formattedDate,
            totalReps: totalReps,
            setCount: setCount,
            dailyGoal: timeframe == .today ? dailyGoal : nil,
            streakDays: streakDays,
            breakdown: breakdown
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Spacer(minLength: 4)

                cardView
                    .shadow(color: Color.black.opacity(0.35), radius: 24, y: 12)
                    .scaleEffect(0.95)

                Spacer(minLength: 4)

                Button {
                    if renderedImage == nil {
                        renderCardImage()
                    }
                    showingSystemShare = true
                } label: {
                    Label("Share Progress Card", systemImage: "square.and.arrow.up")
                        .font(.headline.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, 20)

                Text("Share to Messages, Instagram Stories, Slack, or save to Photos.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Share Progress")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .onAppear {
                renderCardImage()
            }
            .sheet(isPresented: $showingSystemShare) {
                let items: [Any] = {
                    if let img = renderedImage {
                        return [img, shareCaption]
                    }
                    return [shareCaption]
                }()
                ActivityShareView(activityItems: items)
                    .presentationDetents([.medium, .large])
            }
        }
    }

    @MainActor
    private func renderCardImage() {
        let renderer = ImageRenderer(content: cardView)
        renderer.scale = 3.0
        renderedImage = renderer.uiImage
    }
}

private struct ActivityShareView: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
