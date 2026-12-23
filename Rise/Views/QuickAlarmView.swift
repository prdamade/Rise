import SwiftUI
import SwiftData

/// Rings once, a few minutes or hours from now.
struct QuickAlarmView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = 20
    @State private var mission: MissionType?
    private let presets = [1, 5, 10, 15, 20, 30, 45, 60, 90, 120, 180, 240]

    private var length: String {
        minutes < 60 ? "\(minutes) min" : (minutes % 60 == 0 ? "\(minutes / 60) hr" : "\(minutes / 60) hr \(minutes % 60) min")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 4) {
                        Text(length).font(.system(size: 52, weight: .bold, design: .rounded)).monospacedDigit()
                            .contentTransition(.numericText())
                        TimelineView(.periodic(from: .now, by: 15)) { time in
                            Text("Rings at \(time.date.addingTimeInterval(Double(minutes) * 60).formatted(date: .omitted, time: .shortened))")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 8) {
                        ForEach(presets, id: \.self) { m in
                            Button {
                                Haptics.selection()
                                withAnimation { minutes = m }
                            } label: {
                                Text(m < 60 ? "\(m) min" : (m % 60 == 0 ? "\(m / 60) hr" : "\(m / 60)½ hr"))
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .foregroundStyle(minutes == m ? .white : .primary)
                                    .background(minutes == m ? AccentTheme.current.fill : Color.secondary.opacity(0.14),
                                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(minutes == m ? .isSelected : [])
                        }
                    }
                    Stepper("Adjust by one minute", value: $minutes, in: 1...720)
                }
                Section {
                    Picker("Mission", selection: $mission) {
                        Text("None").tag(MissionType?.none)
                        ForEach(MissionType.allCases.filter { !$0.needsRegistration }) { Text($0.title).tag(MissionType?.some($0)) }
                    }
                } footer: {
                    Text("Uses your default sound and difficulty. It disappears once you turn it off.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(SkyBackground())
            .navigationTitle("Quick Alarm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Start") { start() }.fontWeight(.semibold) }
            }
        }
    }

    private func start() {
        let fire = Date().addingTimeInterval(Double(minutes) * 60)
        let parts = Calendar.current.dateComponents([.hour, .minute], from: fire)
        let a = Alarm()
        a.hour = parts.hour ?? 0
        a.minute = parts.minute ?? 0
        a.fireDate = fire
        a.isQuick = true
        a.label = "Quick alarm"
        a.soundID = AppSettings.defaultSound
        a.gradualVolume = false
        a.snoozeMinutes = AppSettings.defaultSnooze
        a.missions = mission.map { [MissionConfig(type: $0)] } ?? []
        context.insert(a)
        try? context.save()
        Haptics.success()
        refreshSchedule()
        dismiss()
    }
}
