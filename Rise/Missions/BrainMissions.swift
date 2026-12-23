import SwiftUI

// MARK: - Math

struct MathProblem {
    let text: String
    let answer: Int

    static func make(_ d: Difficulty) -> MathProblem {
        func r(_ x: ClosedRange<Int>) -> Int { Int.random(in: x) }
        switch d {
        case .easy:
            let a = r(2...20), b = r(2...20)
            return MathProblem(text: "\(a) + \(b)", answer: a + b)
        case .medium:
            if Bool.random() {
                let a = r(11...49), b = r(11...49), c = r(2...9)
                return MathProblem(text: "\(a) + \(b) + \(c)", answer: a + b + c)
            } else {
                let a = r(3...12), b = r(3...12), c = r(5...30)
                return MathProblem(text: "\(a) × \(b) + \(c)", answer: a * b + c)
            }
        case .hard:
            let a = r(12...49), b = r(3...9), c = r(10...99)
            return MathProblem(text: "(\(a) × \(b)) + \(c)", answer: a * b + c)
        case .extreme:
            let a = r(12...49), b = r(6...19), c = r(11...29), d = r(3...9)
            return MathProblem(text: "(\(a) × \(b)) + (\(c) × \(d))", answer: a * b + c * d)
        }
    }
}

struct MathMissionView: View {
    let config: MissionConfig
    let activity: () -> Void
    let complete: () -> Void

    @State private var problem = MathProblem.make(.easy)
    @State private var input = ""
    @State private var solved = 0
    @State private var wrong = 0
    @State private var started = false

    var body: some View {
        VStack(spacing: 18) {
            Text("\(solved + 1) of \(config.count)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(problem.text + " = ?")
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .padding(.horizontal)
                .accessibilityLabel("What is \(problem.text.replacingOccurrences(of: "×", with: "times"))")
            Text(input.isEmpty ? " " : input)
                .font(.system(size: 48, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(maxWidth: .infinity, minHeight: 70)
                .background(RoundedRectangle(cornerRadius: 18).fill(.thinMaterial))
                .modifier(ShakeEffect(shakes: CGFloat(wrong)))
                .padding(.horizontal)
            NumberPad(input: $input, onKey: activity, onSubmit: submit)
        }
        .onAppear {
            if !started { problem = MathProblem.make(config.difficulty); started = true }
        }
    }

    private func submit() {
        guard let v = Int(input) else { return }
        if v == problem.answer {
            solved += 1
            input = ""
            Haptics.medium()
            if solved >= config.count { complete() } else { problem = MathProblem.make(config.difficulty) }
        } else {
            Haptics.error()
            withAnimation(.default) { wrong += 1 }
            input = ""
        }
    }
}

struct NumberPad: View {
    @Binding var input: String
    var onKey: () -> Void
    var onSubmit: () -> Void

    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "⌫", "0", "✓"]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
            ForEach(keys, id: \.self) { k in
                Button {
                    onKey()
                    Haptics.tap()
                    switch k {
                    case "⌫": if !input.isEmpty { input.removeLast() }
                    case "✓": onSubmit()
                    default: if input.count < 6 { input.append(k) }
                    }
                } label: {
                    Group {
                        if k == "⌫" { Image(systemName: "delete.left") }
                        else if k == "✓" { Image(systemName: "checkmark") }
                        else { Text(k) }
                    }
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(RoundedRectangle(cornerRadius: 18)
                        .fill(k == "✓" ? AnyShapeStyle(AccentTheme.current.fill) : AnyShapeStyle(.regularMaterial)))
                    .foregroundStyle(k == "✓" ? Color.white : Color.primary)
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(k == "⌫" ? "Delete" : (k == "✓" ? "Submit" : k))
            }
        }
        .padding(.horizontal)
    }
}

struct ShakeEffect: GeometryEffect {
    var shakes: CGFloat
    var animatableData: CGFloat {
        get { shakes }
        set { shakes = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 10 * sin(shakes * .pi * 4), y: 0))
    }
}

// MARK: - Typing

enum TypingBank {
    static let short = [
        "I am awake and ready.",
        "Today will be a good day.",
        "Up and at it.",
        "Coffee first, then the world.",
        "Feet on the floor.",
        "No more snoozing for me.",
    ]
    static let medium = [
        "I got out of bed because my goals matter more than five more minutes.",
        "The early morning is quiet, calm and completely mine.",
        "Every morning I choose to show up for the person I want to become.",
        "I will drink a glass of water and open the curtains right now.",
        "Small steps every morning build a life I am proud of.",
    ]
    static let long = [
        "Waking up on time is a promise I keep to myself. Each kept promise makes the next one easier.",
        "The bed is warm but the day is waiting. I would rather chase my plans than chase sleep.",
        "Discipline is remembering what I want. Today I want a clear head and an early start.",
        "Morning light, fresh air and a plan for the day. That is how champions begin.",
    ]

    static func sentence(_ d: Difficulty) -> String {
        switch d {
        case .easy: return short.randomElement()!
        case .medium: return medium.randomElement()!
        case .hard: return long.randomElement()!
        case .extreme: return long.randomElement()! + " " + medium.randomElement()!
        }
    }
}

struct TypingMissionView: View {
    let config: MissionConfig
    let activity: () -> Void
    let complete: () -> Void

    @State private var target = ""
    @State private var typed = ""
    @State private var done = 0
    @FocusState private var focused: Bool

    /// Easy and medium ignore case and punctuation. Hard and up must be exact.
    private var strict: Bool { config.difficulty.rawValue >= Difficulty.hard.rawValue }

    private func normalize(_ s: String) -> String {
        guard !strict else { return s.trimmingCharacters(in: .whitespaces) }
        return s.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }
            .split(separator: " ").joined(separator: " ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Sentence \(done + 1) of \(config.count)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            highlighted
                .font(.title3.weight(.medium))
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 18).fill(.thinMaterial))
            TextField("Type the sentence above", text: $typed, axis: .vertical)
                .font(.title3)
                .lineLimit(2...6)
                .textInputAutocapitalization(.sentences)
                .autocorrectionDisabled()
                .focused($focused)
                .padding()
                .background(RoundedRectangle(cornerRadius: 18).stroke(Color.accentColor.opacity(0.6), lineWidth: 2))
                .onChange(of: typed) { _, v in
                    activity()
                    if normalize(v) == normalize(target) { advance() }
                }
            if !strict {
                Text("Case and punctuation don't matter on this difficulty.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal)
        .onAppear {
            if target.isEmpty { target = TypingBank.sentence(config.difficulty) }
            focused = true
        }
    }

    /// Shows correct characters in the accent color.
    private var highlighted: Text {
        let t = Array(target), u = Array(typed)
        var matched = 0
        for i in 0..<min(t.count, u.count) {
            let a = String(t[i]), b = String(u[i])
            let same = strict ? (a == b) : (a.lowercased() == b.lowercased())
            if same { matched += 1 } else { break }
        }
        let first = String(t.prefix(matched)), rest = String(t.dropFirst(matched))
        return Text(first).foregroundColor(.accentColor) + Text(rest).foregroundColor(.primary)
    }

    private func advance() {
        Haptics.medium()
        done += 1
        typed = ""
        if done >= config.count { complete() } else { target = TypingBank.sentence(config.difficulty) }
    }
}

// MARK: - Memory

struct MemoryMissionView: View {
    let config: MissionConfig
    let activity: () -> Void
    let complete: () -> Void

    @State private var sequence: [Int] = []
    @State private var userIndex = 0
    @State private var lit: Int?
    @State private var showing = false
    @State private var round = 0
    @State private var message = "Watch the pattern"
    @State private var startedRun = false

    private var size: Int { config.difficulty.rawValue >= Difficulty.hard.rawValue ? 4 : 3 }
    private var baseLength: Int { 3 + config.difficulty.rawValue }
    private let colors: [Color] = [.orange, .pink, .purple, .blue, .teal, .green, .yellow, .red, .indigo, .mint, .cyan, .brown]

    var body: some View {
        VStack(spacing: 20) {
            Text("Round \(round + 1) of \(config.count)")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            Text(message).font(.title3.weight(.semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: size), spacing: 10) {
                ForEach(0..<(size * size), id: \.self) { i in
                    RoundedRectangle(cornerRadius: 16)
                        .fill(lit == i ? colors[i % colors.count] : Color.secondary.opacity(0.18))
                        .aspectRatio(1, contentMode: .fit)
                        .scaleEffect(lit == i ? 1.06 : 1)
                        .animation(.easeOut(duration: 0.15), value: lit)
                        .onTapGesture { tap(i) }
                        .accessibilityLabel("Tile \(i + 1)")
                        .accessibilityAddTraits(.isButton)
                }
            }
            .padding(.horizontal, 24)
            .allowsHitTesting(!showing)
        }
        .onAppear {
            guard !startedRun else { return }
            startedRun = true
            newRound()
        }
    }

    private func newRound() {
        sequence = (0..<(baseLength + round)).map { _ in Int.random(in: 0..<(size * size)) }
        play()
    }

    private func play() {
        userIndex = 0
        showing = true
        message = "Watch the pattern"
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            for i in sequence {
                lit = i
                try? await Task.sleep(nanoseconds: 550_000_000)
                lit = nil
                try? await Task.sleep(nanoseconds: 180_000_000)
            }
            showing = false
            message = "Your turn"
        }
    }

    private func tap(_ i: Int) {
        activity()
        lit = i
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 180_000_000)
            if lit == i { lit = nil }
        }
        guard sequence.indices.contains(userIndex) else { return }
        if sequence[userIndex] == i {
            Haptics.tap()
            userIndex += 1
            if userIndex == sequence.count {
                round += 1
                if round >= config.count { complete() } else {
                    message = "Nice!"
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 500_000_000)
                        newRound()
                    }
                }
            }
        } else {
            Haptics.error()
            message = "Not quite, watch again"
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 700_000_000)
                play()
            }
        }
    }
}

// MARK: - Puzzle

struct PuzzleMissionView: View {
    let config: MissionConfig
    let activity: () -> Void
    let complete: () -> Void

    @State private var tiles: [Int] = Array(0..<9)   // 0 = empty
    @State private var solvedCount = 0
    @State private var moves = 0
    @State private var startedRun = false

    private let n = 3
    private var goal: [Int] { Array(1..<9) + [0] }

    var body: some View {
        VStack(spacing: 18) {
            Text("Puzzle \(solvedCount + 1) of \(config.count) · \(moves) moves")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            Text("Slide the tiles into order 1–8")
                .font(.title3.weight(.semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: n), spacing: 8) {
                ForEach(0..<9, id: \.self) { pos in
                    let v = tiles[pos]
                    ZStack {
                        if v != 0 {
                            RoundedRectangle(cornerRadius: 16).fill(AccentTheme.current.gradient)
                            Text("\(v)").font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        } else {
                            RoundedRectangle(cornerRadius: 16).fill(Color.secondary.opacity(0.08))
                        }
                    }
                    .aspectRatio(1, contentMode: .fit)
                    .onTapGesture { move(pos) }
                    .accessibilityLabel(v == 0 ? "Empty" : "Tile \(v)")
                }
            }
            .padding(.horizontal, 32)
            .animation(.spring(response: 0.25, dampingFraction: 0.85), value: tiles)
        }
        .onAppear {
            guard !startedRun else { return }
            startedRun = true
            shuffle()
        }
    }

    private func neighbors(_ p: Int) -> [Int] {
        var r: [Int] = []
        let row = p / n, col = p % n
        if row > 0 { r.append(p - n) }
        if row < n - 1 { r.append(p + n) }
        if col > 0 { r.append(p - 1) }
        if col < n - 1 { r.append(p + 1) }
        return r
    }

    /// Random legal moves from the solved state, so every puzzle can be solved.
    private func shuffle() {
        var t = goal
        let steps = [12, 22, 40, 70][config.difficulty.rawValue]
        var prev = -1
        for _ in 0..<steps {
            let empty = t.firstIndex(of: 0)!
            let options = neighbors(empty).filter { $0 != prev }
            let pick = options.randomElement()!
            t.swapAt(empty, pick)
            prev = empty
        }
        if t == goal { t.swapAt(8, 5); t.swapAt(5, 4) }   // two legal moves of the empty tile
        tiles = t
        moves = 0
    }

    private func move(_ pos: Int) {
        activity()
        guard let empty = tiles.firstIndex(of: 0), neighbors(empty).contains(pos) else {
            Haptics.error(); return
        }
        Haptics.tap()
        tiles.swapAt(empty, pos)
        moves += 1
        if tiles == goal {
            solvedCount += 1
            if solvedCount >= config.count { complete() } else { shuffle() }
        }
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}
