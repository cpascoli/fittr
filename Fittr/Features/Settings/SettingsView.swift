import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var settings: [AppSettings]
    @Query private var profiles: [UserProfile]
    @Query(sort: \WorkoutTemplate.weekdayRaw) private var templates: [WorkoutTemplate]
    @State private var healthStatus = "Not connected"
    @State private var healthImportStatus: String?
    @State private var importingHealth = false
    @State private var calendarStatus = "Not connected"
    @State private var musicStatus = "Not connected"

    var body: some View {
        NavigationStack {
            Form {
                if let profile = profiles.first {
                    Section("Profile") {
                        NavigationLink("Edit profile") {
                            ProfileSettingsView(profile: profile)
                        }
                        LabeledContent("Age", value: "\(profile.ageYears)")
                        LabeledContent("Height", value: "\(Int(profile.heightCm)) cm")
                    }
                    Section("Units") {
                        Picker("Lifting weights", selection: Bindable(profile).liftingUnits) {
                            ForEach(UnitSystem.allCases) { system in
                                Text(system.weightTitle).tag(system)
                            }
                        }
                        Text("Affects the weights you lift. Body weight stays in kg and distances in km. The set logger shows both units either way.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if let current = settings.first {
                    Section("Training") {
                        Stepper(
                            "Weight increment \(NumberFormatting.weight(current.weightIncrementKg, units: profiles.first?.liftingUnits ?? .metric))",
                            value: Bindable(current).weightIncrementKg,
                            in: 0.5...10,
                            step: 0.5
                        )
                        Stepper(
                            heaviestDumbbellLabel(current.heaviestDumbbellKg),
                            value: Bindable(current).heaviestDumbbellKg,
                            in: 0...80,
                            step: 1
                        )
                        Toggle("Haptics", isOn: Bindable(current).hapticsEnabled)
                        Toggle("Rest timer sound / notification", isOn: Bindable(current).restRemindersEnabled)
                        Stepper("Default pool length \(Int(current.defaultPoolLengthMeters)) m", value: Bindable(current).defaultPoolLengthMeters, in: 15...50, step: 5)
                        DefaultStartTimeRows(settings: current)
                    }
                    Section("Notifications") {
                        Toggle("Workout reminders", isOn: Bindable(current).workoutRemindersEnabled)
                            .onChange(of: current.workoutRemindersEnabled) { _, _ in
                                Task { await WorkoutReminderService.reconcile(in: modelContext) }
                            }
                        Stepper("Remind \(current.reminderLeadMinutes) min before", value: Bindable(current).reminderLeadMinutes, in: 10...120, step: 10)
                            .onChange(of: current.reminderLeadMinutes) { _, _ in
                                Task { await WorkoutReminderService.reconcile(in: modelContext) }
                            }
                    }
                    Section("Apple Health") {
                        Text("Fittr can read weight, heart rate, steps and workouts, and can write completed workouts. Nothing leaves the phone.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Toggle("Write completed workouts to Health", isOn: Bindable(current).healthWriteEnabled)
                        Toggle("Import walks, runs and daily steps", isOn: Bindable(current).healthImportEnabled)
                            .onChange(of: current.healthImportEnabled) { _, enabled in
                                if enabled { Task { await importFromHealth() } }
                            }
                        Button(importingHealth ? "Importing…" : "Import from Health now") {
                            Task { await importFromHealth() }
                        }
                        .disabled(importingHealth)
                        Text(healthImportStatus ?? "Workouts recorded by a watch or another app come in as sessions. Steps, distance and active minutes come in per day, and show on Today and in Analytics.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("Connect Apple Health") {
                            Task { await connectHealth() }
                        }
                        Text(healthStatus).font(.caption).foregroundStyle(.secondary)
                    }
                    Section("Calendar") {
                        Text("Fittr only creates its own workout events unless you later enable two-way sync.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Toggle("Add workouts to Calendar", isOn: Bindable(current).calendarSyncEnabled)
                            .onChange(of: current.calendarSyncEnabled) { _, enabled in
                                Task {
                                    if enabled {
                                        await connectCalendar(current)
                                    } else {
                                        // Turning it off should take the events with
                                        // it, not leave the calendar littered.
                                        let removed = await CalendarSyncService.removeAllEvents(in: modelContext)
                                        calendarStatus = "Removed \(removed) workout event\(removed == 1 ? "" : "s")"
                                    }
                                }
                            }
                        Button("Remove all Fittr events") {
                            Task {
                                let removed = await CalendarSyncService.removeAllEvents(in: modelContext)
                                calendarStatus = "Removed \(removed) workout event\(removed == 1 ? "" : "s")"
                            }
                        }
                        Text(calendarStatus).font(.caption).foregroundStyle(.secondary)
                    }
                    Section("Workout music") {
                        Text("Tracks come from the Music library on this iPhone (playlists and local MP3s), not the Apple Music catalog.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Toggle("Auto-play exercise track", isOn: Bindable(current).autoPlayExerciseTrack)
                        Toggle("Restart track from beginning", isOn: Bindable(current).restartExerciseTrack)
                        Picker("After track / exercise", selection: Bindable(current).afterTrackBehavior) {
                            ForEach(AfterTrackBehavior.allCases) { behavior in
                                Text(behavior.title).tag(behavior)
                            }
                        }
                        Button("Allow Music library access") {
                            Task { await connectMusic() }
                        }
                        ForEach(templates.filter { $0.type.isTrainable }, id: \.id) { template in
                            NavigationLink("Tracks for \(template.weekday.shortTitle) \(template.name)") {
                                WorkoutMusicSetupView(template: template)
                            }
                        }
                        Text(musicStatus).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section("Library") {
                    NavigationLink("Exercise library") {
                        ExerciseLibraryView()
                    }
                }
                Section("Data") {
                    NavigationLink("Export / import") {
                        ExportImportView()
                    }
                }
                Section("About") {
                    LabeledContent("App", value: "Fittr")
                    Text("Local-first. No account. No analytics SDK. No health data is uploaded.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .onDisappear { try? modelContext.save() }
        }
    }

    /// Dumbbells are the limit, not the step: past the heaviest one the
    /// progression suggestion adds sets and reps instead.
    private func heaviestDumbbellLabel(_ kg: Double) -> String {
        guard kg > 0 else { return "Heaviest dumbbell: no limit" }
        return "Heaviest dumbbell \(NumberFormatting.weight(kg, units: profiles.first?.liftingUnits ?? .metric))"
    }

        private func importFromHealth() async {
        importingHealth = true
        defer { importingHealth = false }
        if let result = await HealthActivitySyncService.sync(in: modelContext, force: true) {
            healthImportStatus = result.summary
        } else {
            healthImportStatus = "Health is unavailable, or access was not granted. Check Settings › Health › Data Access."
        }
    }

    private func connectHealth() async {
        do {
            try await FittrDependencies.shared.health.requestAuthorization()
            healthStatus = FittrDependencies.shared.health.isAuthorized ? "Connected" : "Permission not granted"
        } catch {
            healthStatus = "Health is unavailable on this device or signing profile."
        }
    }

    private func connectCalendar(_ current: AppSettings) async {
        let granted = await FittrDependencies.shared.calendar.requestAccess()
        calendarStatus = granted ? "Connected" : "Permission not granted"
        if granted {
            current.calendarSyncEnabled = true
            await CalendarSyncService.reconcile(in: modelContext)
        } else {
            current.calendarSyncEnabled = false
        }
    }

    private func connectMusic() async {
        let granted = await FittrDependencies.shared.music.requestAuthorization()
        musicStatus = granted ? "Local Music library available" : "Permission not granted"
    }

}

/// Its own view so the toggle and picker can hold state initialised from the
/// stored setting, which a row written inline in `SettingsView` cannot do.
///
/// Until now this value was written once during onboarding and never again,
/// while every seeded workout falls back to it — so the setting driving all of
/// their times was the one the user could no longer reach.
private struct DefaultStartTimeRows: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var settings: AppSettings
    @State private var hasPreferredTime: Bool
    @State private var preferredTime: Date

    init(settings: AppSettings) {
        self.settings = settings
        let hour = settings.preferredWorkoutHour
        let minute = settings.preferredWorkoutMinute
        _hasPreferredTime = State(initialValue: hour != nil && minute != nil)
        _preferredTime = State(initialValue: DateHelpers.applying(hour: hour, minute: minute, to: .now))
    }

    var body: some View {
        Toggle("Usual start time", isOn: $hasPreferredTime)
            .onChange(of: hasPreferredTime) { _, enabled in
                if enabled {
                    apply()
                } else {
                    settings.preferredWorkoutHour = nil
                    settings.preferredWorkoutMinute = nil
                    sync()
                }
            }
        if hasPreferredTime {
            DatePicker("Time", selection: $preferredTime, displayedComponents: .hourAndMinute)
                .onChange(of: preferredTime) { _, _ in apply() }
        }
        Text("Used by every workout that has no time of its own. Changing it also moves the workouts already scheduled.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private func apply() {
        let components = Calendar.current.dateComponents([.hour, .minute], from: preferredTime)
        settings.preferredWorkoutHour = components.hour
        settings.preferredWorkoutMinute = components.minute
        sync()
    }

    private func sync() {
        settings.updatedAt = .now
        try? ScheduleService.syncUpcomingTimesToDefault(in: modelContext)
    }
}
