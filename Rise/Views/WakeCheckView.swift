import SwiftUI

/// Full-screen "are you up?" with a countdown. No answer means the alarm rings again.
struct WakeCheckView: View {
    let check: WakeCheck
    @ObservedObject private var center = WakeCheckCenter.shared
    @EnvironmentObject private var router: AppRouter
    @State private var answering = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Text("Are you up?").font(.largeTitle.bold())
            CountdownRing(remaining: check.secondsLeft(at: center.now), total: WakeCheck.answerSeconds, tint: .white)
            Text("\(check.label) rings again when this reaches zero.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.85))
            Spacer()
            Button {
                answering = true
                if router.showingSummary { router.close() }
                Task { await center.confirm() }
            } label: {
                Text("I'm up")
                    .font(.title3.bold())
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .foregroundStyle(.black)
            }
            .buttonStyle(PressableStyle())
            .disabled(answering)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [AccentTheme.current.fill, .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }
}

/// Shown on the Alarms tab while the check is on its way.
struct WakeCheckCard: View {
    let check: WakeCheck
    @ObservedObject private var center = WakeCheckCenter.shared
    @State private var ending = false

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Wake-up check", systemImage: "checkmark.circle").font(.headline)
                    Spacer()
                    Text(RingingView.clock(check.due.timeIntervalSince(center.now))).font(.headline).monospacedDigit()
                }
                Text("You have \(WakeCheck.answerSeconds) seconds to answer when it appears.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("I'm already up") { ending = true }
                    .frame(minHeight: 44)
            }
        }
        .sheet(isPresented: $ending) { EndCheckSheet(check: check) }
    }
}

/// Typing a phrase proves you are awake before the check is due.
struct EndCheckSheet: View {
    let check: WakeCheck
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @FocusState private var focused: Bool
    private var phrase: String { WakeCheck.phrase(for: check.id) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Type this to finish early") {
                    Text(phrase).font(.title3.weight(.semibold))
                    TextField("Type the phrase", text: $typed, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focused)
                }
                Section {
                    Button("Finish") {
                        Task { await WakeCheckCenter.shared.confirm(); dismiss() }
                    }
                    .disabled(!WakeCheck.matches(typed, phrase))
                }
            }
            .navigationTitle("End the check")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { focused = true }
        }
    }
}
