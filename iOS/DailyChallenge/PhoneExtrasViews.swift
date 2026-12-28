import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// Optional to-dos that carry over until done; their count comes from the selected day's summary.
struct PhoneExtrasSection: View {
    @Bindable var tracker: TrackerModel
    let feel: TodayFeel
    @State private var managing = false

    var body: some View {
        let _ = noteUpdate("PhoneExtrasSection")
        VStack(alignment: .leading, spacing: 8) {
            if (tracker.summary?.extrasTotal ?? 0) == 0 {
                Button { managing = true } label: {
                    HStack(spacing: 12) {
                        Label("Extras · Add your own to-dos", systemImage: "checklist")
                            .brandText(.bodyStrong).foregroundStyle(Brand.text)
                        Spacer(minLength: 8)
                        RowChevron()
                    }
                    .frame(maxWidth: .infinity, minHeight: Brand.Metric.row, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("extras-empty")
            } else {
                HStack {
                    PhoneExtrasHeading(tracker: tracker)
                    Spacer(minLength: 8)
                    Button { managing = true } label: { Image(systemName: "square.and.pencil") }
                        .buttonStyle(IconButtonStyle(size: 44))
                        .accessibilityLabel("Manage extras").accessibilityIdentifier("extras-manage")
                }
                PhoneExtrasChecklist(tracker: tracker, feel: feel)
            }
        }
        .padding(.vertical, 6)
        .sheet(isPresented: $managing) { PhoneManageExtrasView(tracker: tracker) }
        #if DEBUG
        .onAppear { managing = PhoneFixtures.showingManagement }
        #endif
    }
}

struct PhoneExtrasHeading: View {
    let tracker: TrackerModel

    var body: some View {
        let done = tracker.summary?.extrasDone ?? 0
        let total = tracker.summary?.extrasTotal ?? 0
        Label("Extras · \(done)/\(total)", systemImage: "checklist")
            .brandText(.headline).foregroundStyle(Brand.text)
            .accessibilityLabel("Extras, \(done) of \(total) done")
            .accessibilityIdentifier("extras-count")
            .accessibilityAddTraits(.isHeader)
    }
}

/// The selected day's extras: carried-over ones marked "Late", repeating ones captioned
/// with how they repeat, completed to-dos gone from later days, and extras archived after
/// that day.
struct PhoneExtrasChecklist: View {
    @Bindable var tracker: TrackerModel
    /// History keeps its compact checklist. Today shares its feedback and trailing ticks with the five.
    var feel: TodayFeel?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(tracker.summary?.extras ?? []) { extra in
                let done = tracker.summary?.completedExtras.contains(extra.id) == true
                let late = tracker.summary?.isLate(extra) == true
                let repeats = tracker.summary.flatMap { GoalWords.repeatCaption(extra.schedule(on: $0.interval.start)) }
                Button {
                    if let feel { feel.perform(on: tracker) { tracker.toggleExtra(extra.id) } }
                    else { tracker.toggleExtra(extra.id) }
                } label: {
                    HStack(spacing: 12) {
                        if feel != nil {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(extra.title).brandText(.bodyStrong)
                                    .foregroundStyle(done ? Brand.textSecondary : Brand.text)
                                if late { LateMarker() }
                                if let repeats {
                                    Text(repeats).brandText(.footnote).foregroundStyle(Brand.textSecondary)
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, 6)
                            Spacer(minLength: 0)
                            GoalStateMark(state: done ? .done : .empty)
                        } else {
                            GoalStateMark(state: done ? .done : .empty, size: 26)
                            Text(extra.title).brandText(.body)
                                .foregroundStyle(done ? Brand.textSecondary : Brand.text)
                                .fixedSize(horizontal: false, vertical: true)
                            if late { LateMarker() }
                            if let repeats {
                                Text(repeats).brandText(.footnote).foregroundStyle(Brand.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .contentShape(Rectangle())
                }
                // Not `.plain`: a day that cannot be edited keeps its ticks readable instead of dimmed.
                .buttonStyle(QuietButtonStyle()).disabled(!tracker.canEdit)
                .accessibilityLabel([extra.title, late ? "late" : nil, repeats].compactMap { $0 }.joined(separator: ", "))
                .accessibilityValue(done ? "Done" : "Not done")
                .accessibilityHint(tracker.canEdit ? "Double-tap to \(done ? "undo" : "mark done")" : "Select Edit this day to correct this tick")
                .accessibilityIdentifier("extra-\(extra.id.uuidString)")
            }
        }
    }
}

/// One native, scrolling management sheet used by Today and Account.
struct PhoneManageExtrasView: View {
    @Bindable var tracker: TrackerModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var controlHeight = 44.0
    @State private var newTitle = ""
    @State private var renaming: Challenge.Extra?
    @State private var renameTitle = ""
    @State private var archiving: Challenge.Extra?
    @State private var repeating: Challenge.Extra?
    @State private var error: String?
    @FocusState private var focusedField: String?

    var body: some View {
        NavigationStack {
            PhoneScreen {
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(tracker.activeExtras.count)/\(Challenge.maximumActiveExtras) extras")
                        .brandText(.title).accessibilityIdentifier("extras-active-count")
                    Text("To-dos of your own that carry over until done, or items that repeat on the days you choose. "
                         + "They never count toward the five or your streak.")
                        .brandText(.footnote).foregroundStyle(Brand.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if tracker.canAddExtra {
                        TextField("New extra", text: $newTitle, prompt: Text("New extra").foregroundStyle(Brand.textSecondary))
                            .phoneField(focus: $focusedField, id: "new", height: controlHeight)
                            .accessibilityIdentifier("extras-new-title")
                        titleHelp(newTitle)
                        Button("Add extra", action: add)
                            .buttonStyle(PrimaryPillStyle())
                            .disabled(Challenge.extraTitle(newTitle) == nil)
                            .accessibilityIdentifier("extras-add")
                    } else {
                        Label("Up to 10 extras. Archive one to add another.", systemImage: "info.circle")
                            .brandText(.footnote).foregroundStyle(Brand.danger)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("extras-cap")
                    }
                    if let error { FieldError(text: error) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
                if !tracker.activeExtras.isEmpty {
                    RowGroup {
                        ForEach(tracker.activeExtras) { extra in
                            SectionSeparator()
                            row(extra).padding(.vertical, 14)
                                .id(extra.id == tracker.activeExtras.first?.id ? "fixture-extra-actions" : extra.id.uuidString)
                        }
                        SectionSeparator()
                    }
                }
            }
            .navigationTitle("Manage extras").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }.sharedBackgroundVisibility(.hidden) }
            .sheet(item: $repeating) { extra in
                NavigationStack { ExtraRepeatEditor(tracker: tracker, extra: extra) }.brandSheet()
            }
            #if DEBUG
            .onAppear {
                if PhoneFixtures.showingRepeat { repeating = tracker.activeExtras.first }
            }
            #endif
            .alert("Archive extra?", isPresented: Binding(
                get: { archiving != nil }, set: { if !$0 { archiving = nil } }
            )) {
                if let extra = archiving {
                    Button("Archive \(extra.title)", role: .destructive) {
                        error = tracker.archiveExtra(extra.id); archiving = nil
                    }
                }
                Button("Cancel", role: .cancel) { archiving = nil }
            } message: {
                Text("It disappears from today on and can't be restored. Earlier days keep their ticks.")
            }
        }
        .brandSheet()
    }

    private func row(_ extra: Challenge.Extra) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if renaming?.id == extra.id {
                TextField("Name", text: $renameTitle, prompt: Text("Name").foregroundStyle(Brand.textSecondary))
                    .phoneField(focus: $focusedField, id: "rename", height: controlHeight)
                    .accessibilityIdentifier("extras-rename-title")
                titleHelp(renameTitle)
                actionLayout {
                    Button("Save name") {
                        error = tracker.renameExtra(extra.id, to: renameTitle)
                        if error == nil { renaming = nil }
                    }
                    .buttonStyle(PrimaryPillStyle(size: .compact))
                    .disabled(Challenge.extraTitle(renameTitle) == nil)
                    Button("Cancel") { renaming = nil }.buttonStyle(SecondaryPillStyle(size: .compact))
                }
            } else {
                HStack(alignment: .center, spacing: 8) {
                    Text(extra.title).brandText(.headline).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button { error = nil; renaming = nil; repeating = extra } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "repeat").font(.system(size: 14, weight: .bold))
                            Text(GoalWords.repeatTitle(extra.schedule(on: tracker.today)))
                            RowChevron()
                        }
                        .brandText(.bodyStrong).foregroundStyle(Brand.accent)
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Repeat \(extra.title)")
                    .accessibilityValue(GoalWords.repeatTitle(extra.schedule(on: tracker.today)))
                    .accessibilityHint("Choose once, every day, weekdays, chosen days or every few days")
                    .accessibilityIdentifier("extras-repeat")
                }
                actionLayout {
                    Button { error = nil; renameTitle = extra.title; renaming = extra } label: {
                        Label("Rename", systemImage: "pencil")
                    }
                    .buttonStyle(SecondaryPillStyle(size: .compact)).accessibilityLabel("Rename \(extra.title)")
                    Button { error = nil; renaming = nil; archiving = extra } label: {
                        Label("Archive", systemImage: "archivebox")
                    }
                    .buttonStyle(SecondaryPillStyle(size: .compact, tone: .danger))
                    .accessibilityLabel("Archive \(extra.title)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var actionLayout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
    }

    private func titleHelp(_ title: String) -> some View {
        Text(title.isEmpty || Challenge.extraTitle(title) != nil
             ? "One line, 1 to 40 characters." : "Use a name of 1 to 40 characters on one line.")
            .brandText(.footnote)
            .foregroundStyle(!title.isEmpty && Challenge.extraTitle(title) == nil ? Brand.danger : Brand.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func add() {
        error = tracker.addExtra(newTitle)
        if error == nil { newTitle = "" }
    }
}

/// How one extra repeats, from today: once (a to-do that carries over), every day,
/// weekdays, chosen days or every N days. A repeating extra is never late and a missed
/// day doesn't carry over.
struct ExtraRepeatEditor: View {
    let tracker: TrackerModel
    let extra: Challenge.Extra
    @Environment(\.dismiss) private var dismiss
    @State private var choice: Choice
    @State private var days: Set<Int>
    @State private var interval: Int
    @State private var error: String?

    enum Choice: String, CaseIterable, Identifiable {
        case once = "Once", daily = "Every day", weekdays = "Weekdays", chosen = "Choose days", every = "Every N days"
        var id: String { rawValue }
    }

    init(tracker: TrackerModel, extra: Challenge.Extra) {
        self.tracker = tracker
        self.extra = extra
        let current = extra.schedule(on: tracker.today)
        switch current {
        case .once: _choice = State(initialValue: .once); _days = State(initialValue: []); _interval = State(initialValue: 2)
        case .every(1): _choice = State(initialValue: .daily); _days = State(initialValue: []); _interval = State(initialValue: 2)
        case .every(let n): _choice = State(initialValue: .every); _days = State(initialValue: []); _interval = State(initialValue: n)
        case .weekdays(let set):
            _choice = State(initialValue: set == Set(1...5) ? .weekdays : .chosen)
            _days = State(initialValue: set); _interval = State(initialValue: 2)
        }
    }

    private var schedule: Challenge.ExtraSchedule? {
        switch choice {
        case .once: .once
        case .daily: .every(1)
        case .weekdays: .weekdays(Set(1...5))
        case .chosen: days.isEmpty ? nil : .weekdays(days)
        case .every: Challenge.ExtraSchedule.intervals.contains(interval) ? .every(interval) : nil
        }
    }

    var body: some View {
        PhoneScreen {
            VStack(alignment: .leading, spacing: 12) {
                Text(extra.title).brandText(.title).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                SectionLabel(text: "Repeat")
                FlowLayout(spacing: 8) {
                    ForEach(Choice.allCases) { option in
                        Button(option.rawValue) { choice = option; error = nil }
                            .buttonStyle(ChoiceChipStyle(selected: choice == option))
                            .accessibilityAddTraits(choice == option ? .isSelected : [])
                            .accessibilityIdentifier("repeat-\(option.id)")
                    }
                }
                if choice == .chosen { dayPicker }
                if choice == .every { intervalPicker }
                Text(explanation).brandText(.footnote).foregroundStyle(Brand.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("repeat-explanation")
                if let error { FieldError(text: error).accessibilityIdentifier("repeat-error") }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
            SectionSeparator()
            Text("Applies from today, \(tracker.dates.label(tracker.today, format: "EEE d MMM")). Earlier days keep how they showed.")
                .brandText(.footnote).foregroundStyle(Brand.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            GoalsServerNotice(tracker: tracker)
        }
        .navigationTitle("Repeat").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }.sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", action: done).disabled(schedule == nil).accessibilityIdentifier("repeat-done")
            }
            .sharedBackgroundVisibility(.hidden)
        }
    }

    private var explanation: String {
        switch choice {
        case .once: "A to-do: it carries over, marked late, until you tick it."
        case .chosen where days.isEmpty: "Choose at least one day."
        default: "Shows on its days and is never late. A missed day doesn't carry over."
        }
    }

    private var dayPicker: some View {
        HStack(spacing: 6) {
            ForEach(1...7, id: \.self) { day in
                let on = days.contains(day)
                Button {
                    if on { days.remove(day) } else { days.insert(day) }
                } label: {
                    Text(String(GoalWords.shortWeekdayNames[day - 1].prefix(1)))
                        .font(Brand.Font.label)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .foregroundStyle(on ? Brand.onAccent : Brand.text)
                        .background(Circle().fill(on ? Brand.accent : Brand.surface))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(GoalWords.weekdayNames[day - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var intervalPicker: some View {
        HStack(spacing: 12) {
            Text("Every").brandText(.body)
            Button { interval = max(2, interval - 1) } label: { Image(systemName: "minus") }
                .buttonStyle(IconButtonStyle(size: 44)).disabled(interval <= 2)
                .accessibilityHidden(true)
            Text("\(interval)").brandText(.title).fontWeight(.heavy).monospacedDigit().frame(minWidth: 40)
                .accessibilityHidden(true)
            Button { interval = min(Challenge.ExtraSchedule.intervals.upperBound, interval + 1) } label: { Image(systemName: "plus") }
                .buttonStyle(IconButtonStyle(size: 44)).disabled(interval >= Challenge.ExtraSchedule.intervals.upperBound)
                .accessibilityHidden(true)
            Text("days").brandText(.body)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Repeat every")
        .accessibilityValue("\(interval) days")
        .accessibilityAdjustableAction { direction in
            interval = direction == .increment ? min(Challenge.ExtraSchedule.intervals.upperBound, interval + 1) : max(2, interval - 1)
        }
        .accessibilityIdentifier("repeat-interval")
    }

    private func done() {
        guard let schedule else { return }
        error = tracker.scheduleExtra(extra.id, schedule)
        if error == nil { dismiss() }
    }
}

extension View {
    /// The brand's text field on a plain `TextField`: the flat `surface` capsule with the accent
    /// outline while focused (the system rounded border draws an opaque black box in Dark).
    func phoneField(focus: FocusState<String?>.Binding, id: String, height: CGFloat) -> some View {
        let focused = focus.wrappedValue == id
        return textFieldStyle(.plain)
            .font(Brand.Font.body)
            .foregroundStyle(Brand.text)
            .focused(focus, equals: id)
            .padding(.horizontal, 18)
            .brandField(focused: focused, height: height)
            .onTapGesture { focus.wrappedValue = id }
    }
}
