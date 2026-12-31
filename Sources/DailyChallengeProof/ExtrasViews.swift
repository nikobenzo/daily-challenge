import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// Today's Extras section under the goal stops. With extras it is the collapsible checklist
/// (header badge, chevron and the Manage extras pencil). With none it is one slim row,
/// "Extras · Add your own to-dos", that drops the add field down inline, so the first
/// extra can be added from the main screen rather than Account › Extras. The moment one
/// exists the checklist appears above the retained quick-add field while the slab's height animates
/// (`AnimatedPopupStack`). Extras never count toward the five (`isComplete`).
struct ExtrasSection: View {
    @Bindable var model: TrackerModel
    @State var expanded: Bool
    @State private var newTitle = ""
    @State private var error: String?
    @State private var managing = false
    /// With extras the add field stays away until the plus key asks for it.
    @State var adding = false
    @FocusState private var focus: Bool?
    @Environment(\.trackerReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    /// The checklist starts open; the empty row starts collapsed.
    init(model: TrackerModel, expanded: Bool? = nil) {
        self.model = model
        _expanded = State(initialValue: expanded ?? (model.summary?.extrasTotal ?? 0 > 0))
    }

    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    private var hasExtras: Bool { model.summary?.extrasTotal ?? 0 > 0 }

    var body: some View {
        let done = model.summary?.extrasDone ?? 0
        let total = model.summary?.extrasTotal ?? 0
        let hasExtras = hasExtras
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button(action: toggle) {
                    HStack(spacing: 10) {
                        Image(systemName: "checklist").font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                        Eyebrow(text: "Extras", font: .system(size: 12, weight: .bold))
                        if hasExtras {
                            Badge(symbol: done == total ? "checkmark" : nil, text: "\(done)/\(total)",
                                  fill: done == total ? Theme.doneTint : Theme.controlFill,
                                  foreground: done == total ? Theme.doneText : Theme.textPrimary, height: 22)
                                .transition(.opacity)
                        } else {
                            Text("Add your own to-dos").font(Theme.Fonts.caption).foregroundStyle(Theme.textTertiary)
                                .lineLimit(1)
                                .transition(.opacity)
                        }
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.textSecondary)
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                    }
                    .frame(height: 40)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(hasExtras ? "Extras, \(done) of \(total) done" : "Add extras, your own to-dos")
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                .accessibilityHint(hasExtras ? "Press to \(expanded ? "collapse" : "expand") the checklist"
                                   : "Press to \(expanded ? "hide" : "show") the add field")
                .help(hasExtras ? "Your own daily extras. They never count toward the five or your streak."
                      : "Add extras: your own to-dos. They never count toward the five or your streak.")
                if hasExtras {
                    Button(action: toggleAdding) { Image(systemName: "plus") }
                        .buttonStyle(RoundKeyStyle(look: adding && expanded ? .chosen : .grey, size: 30))
                        .help(model.canAddExtra ? "Add an extra" : "10 open extras. Archive one in Manage extras to add another.")
                        .accessibilityLabel("Add an extra")
                        .accessibilityValue(adding && expanded ? "Field shown" : "Field hidden")
                        .transition(.opacity)
                    Button { managing = true } label: { Image(systemName: "square.and.pencil") }
                        .buttonStyle(RoundKeyStyle(size: 30))
                        .help("Manage extras")
                        .accessibilityLabel("Manage extras")
                        .popover(isPresented: $managing, arrowEdge: .bottom) { ManageExtrasView(model: model) }
                        .transition(.opacity)
                }
            }
            // The clip keeps the editor's drop-down under the header; 4 pt of room for the field's focus halo.
            VStack(spacing: 0) {
                if expanded {
                    VStack(spacing: 6) {
                        if hasExtras {
                            ScrollView {
                                ExtrasChecklist(model: model)
                            }
                            .frame(height: CGFloat(min(total, 5)) * ExtrasChecklist.rowHeight)
                            .transition(.opacity)
                        }
                        if !hasExtras || adding {
                            if model.canAddExtra {
                                editor.transition(.opacity)
                            } else {
                                Text("10 open extras. Archive one in Manage extras to add another.")
                                    .font(Theme.Fonts.caption).foregroundStyle(Theme.textSecondary)
                                    .padding(.bottom, 10)
                            }
                        } else {
                            Color.clear.frame(height: 6)
                        }
                    }
                    .transition(reduceMotion || hasExtras ? .opacity : .move(edge: .top).combined(with: .opacity))
                }
            }
            .clipShape(Rectangle().inset(by: -4))
        }
        .animation(reduceMotion ? Theme.Motion.reducedResize : Theme.Motion.sectionResize, value: hasExtras)
        .onChange(of: hasExtras) { _, has in
            // The first extra keeps the field it was typed in; archiving the last one
            // returns the slim row, collapsed.
            if has { adding = true; return }
            adding = false
            withAnimation(reduceMotion ? Theme.Motion.reducedResize : Theme.Motion.sectionResize) { expanded = false }
        }
        // Only the developer popup probe and the interface fixtures post this; it toggles exactly as a click does.
        .onReceive(NotificationCenter.default.publisher(for: PopupProbe.toggleExtrasRow)) { _ in toggle() }
    }

    /// Caption, the "New extra" field and its plus button, as in Manage extras.
    private var editor: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !hasExtras {
                Text(ManageExtrasView.caption)
                    .font(Theme.Fonts.caption).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ExtrasAddRow(title: $newTitle, focus: $focus, equals: true, add: add)
            if let error { FieldError(text: error) }
        }
        .padding(.top, 2)
        .padding(.bottom, 12)
        .onAppear { focus = true }
    }

    private func toggle() {
        let opening = !expanded
        if hasExtras {
            withAnimation(reduceMotion ? nil : Theme.Motion.crossFade) { expanded.toggle() }
            return
        }
        withAnimation(reduceMotion ? Theme.Motion.reducedResize : Theme.Motion.sectionResize) { expanded.toggle() }
        if opening {
            AccessibilityNotification.Announcement("Add extras expanded. Type a name and press Return to add one.").post()
        } else {
            error = nil
        }
    }

    /// The plus key: shows the add field under the checklist, or puts it away again.
    private func toggleAdding() {
        withAnimation(reduceMotion ? Theme.Motion.reducedResize : Theme.Motion.sectionResize) {
            if expanded { adding.toggle() } else { expanded = true; adding = true }
        }
        if !adding { error = nil }
    }

    private func add() {
        guard Challenge.extraTitle(newTitle) != nil else { return }
        error = model.addExtra(newTitle)
        if error == nil { newTitle = ""; focus = true }
    }
}

/// One checkbox row per extra shown on the selected day, with "Late" once it has
/// carried over. Ticks obey the same edit rules as habit marks: today, or a past day
/// after Edit this day.
struct ExtrasChecklist: View {
    @Bindable var model: TrackerModel
    static let rowHeight: CGFloat = 36

    var body: some View {
        let summary = model.summary
        VStack(spacing: 0) {
            ForEach(summary?.extras ?? []) { extra in
                let done = summary?.completedExtras.contains(extra.id) ?? false
                let late = summary?.isLate(extra) ?? false
                // A repeating extra is never late; its caption says how it repeats.
                let repeats = summary.flatMap { ExtraRepeat.rowCaption(extra.schedule(on: $0.interval.start)) }
                let spoken = late ? "\(extra.title), late" : repeats.map { "\(extra.title), \($0)" } ?? extra.title
                Button { model.toggleExtra(extra.id) } label: {
                    HStack(spacing: 12) {
                        ExtraCheckbox(done: done)
                        Text(extra.title).font(Theme.Fonts.field)
                            .foregroundStyle(done ? Theme.textSecondary : Theme.textPrimary)
                            .lineLimit(1).truncationMode(.tail)
                        if late { LateMarker() }
                        if let repeats {
                            Text(repeats).font(Theme.Fonts.caption).foregroundStyle(Theme.textTertiary)
                                .lineLimit(1).layoutPriority(-1)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(height: ExtrasChecklist.rowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressingLabelStyle())
                .disabled(!model.canEdit)
                .help(spoken)
                .accessibilityLabel(spoken)
                .accessibilityValue(done ? "Done" : "Not done")
                .accessibilityHint("Press to \(done ? "undo" : "mark done")")
            }
        }
    }
}

/// An extra's checkbox: the small toy key, ticked in the accent once done.
struct ExtraCheckbox: View {
    let done: Bool

    var body: some View { CheckFace(checked: done) }
}

/// History's day card: a fifth pill beside the habit pills with the day's extras count,
/// opening that day's checklist. Shown only when the day has extras.
struct ExtrasDayPill: View {
    @Bindable var model: TrackerModel
    @State private var showing = false

    var body: some View {
        let done = model.summary?.extrasDone ?? 0
        let total = model.summary?.extrasTotal ?? 0
        let all = total > 0 && done == total
        Button { showing = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "checklist").font(.system(size: 15, weight: .bold))
                Text("\(done)/\(total)").font(Theme.Fonts.badge).monospacedDigit()
            }
        }
        .buttonStyle(KeyStyle(look: all ? .chosen : .plain, height: 44, expands: true, padding: 6))
        .accessibilityLabel("Extras, \(done) of \(total) done")
        .help("Extras: \(done) of \(total) done. They never count toward the five.")
        .popover(isPresented: $showing, arrowEdge: .bottom) { ExtrasDayPopover(model: model) }
    }
}

/// The History pill's popover: the selected day's checklist.
struct ExtrasDayPopover: View {
    @Bindable var model: TrackerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Extras · \(model.dates.label(model.selectedDay, format: "EEE d MMM"))", systemImage: "checklist")
                .font(Theme.Fonts.appName).foregroundStyle(Theme.textPrimary)
            ExtrasChecklist(model: model)
            if !model.canEdit {
                Text("Select Edit this day to correct these ticks.")
                    .font(Theme.Fonts.caption).foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(16).frame(width: 300).trackerSurface().focusEffectDisabled()
    }
}

/// Account's settings row for extras, opening the same Manage extras popover as Today.
struct ExtrasSettingRow: View {
    let model: TrackerModel
    @State private var managing = false

    var body: some View {
        Button { managing = true } label: {
            SettingRow(symbol: "checklist", title: "Extras") {
                Badge(text: "\(model.activeExtras.count)/\(Challenge.maximumActiveExtras)", height: 24)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.textSecondary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.challenge == nil)
        .accessibilityLabel("Manage extras, \(model.activeExtras.count) of \(Challenge.maximumActiveExtras)")
        .help("Manage extras: your own to-dos. They never count toward the five or your streak.")
        .popover(isPresented: $managing, arrowEdge: .trailing) { ManageExtrasView(model: model) }
    }
}

/// The "New extra" field and its plus button: Manage extras and Today's empty row share it.
struct ExtrasAddRow<Focus: Hashable>: View {
    @Binding var title: String
    let focus: FocusState<Focus?>.Binding
    let equals: Focus
    let add: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            InputField(symbol: "plus", placeholder: "New extra", text: $title, focus: focus, equals: equals, onSubmit: add)
            Button(action: add) { Image(systemName: "plus") }
                .buttonStyle(RoundKeyStyle(look: .accent, size: 40))
                .disabled(Challenge.extraTitle(title) == nil)
                .help("Add extra").accessibilityLabel("Add extra")
        }
    }
}

/// Add, edit (name and repeat) and archive, at most 10 active. No reordering, reminders,
/// notes or icons.
struct ManageExtrasView: View {
    static let caption = "Your own to-dos: once, carried over until done, or repeating on days you choose. "
        + "They never count toward the five or your streak."

    @Bindable var model: TrackerModel
    @State var newTitle = ""
    @State private var newRepeat = RepeatChoice.once
    /// The extra whose name and repeat are being edited.
    @State var renaming: UUID?
    @State var renameTitle = ""
    @State var repeatChoice = RepeatChoice.once
    @State var repeatDays: Set<Int> = []
    @State var repeatEvery = 2
    @State var confirmingArchive: UUID?
    @State var error: String?
    @FocusState private var focus: Field?
    private enum Field: Hashable { case new, rename }

    /// The repeat picker's five choices (plan section 7.2).
    enum RepeatChoice: String, CaseIterable {
        case once = "Once", everyDay = "Every day", weekdays = "Weekdays", chooseDays = "Choose days", everyN = "Every N days"

        init(_ schedule: Challenge.ExtraSchedule) {
            switch schedule {
            case .once: self = .once
            case .every(1): self = .everyDay
            case .every: self = .everyN
            case .weekdays(let days): self = days == [1, 2, 3, 4, 5] ? .weekdays : .chooseDays
            }
        }
    }

    /// The rule the picker describes, or nil while "Choose days" has none chosen.
    var chosenSchedule: Challenge.ExtraSchedule? {
        switch repeatChoice {
        case .once: .once
        case .everyDay: .every(1)
        case .weekdays: .weekdays([1, 2, 3, 4, 5])
        case .chooseDays: repeatDays.isEmpty ? nil : .weekdays(repeatDays)
        case .everyN: .every(repeatEvery)
        }
    }

    var body: some View {
        let extras = model.activeExtras
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Extras", systemImage: "checklist").font(Theme.Fonts.appName).foregroundStyle(Theme.textPrimary)
                Spacer()
                Badge(text: "\(extras.count)/\(Challenge.maximumActiveExtras)", height: 24)
                    .accessibilityLabel("\(extras.count) of \(Challenge.maximumActiveExtras) extras")
            }
            Text(Self.caption)
                .font(Theme.Fonts.caption).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if !extras.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(extras.enumerated()), id: \.element.id) { index, extra in
                            if index > 0 { Theme.hairline.frame(height: 1).accessibilityHidden(true) }
                            row(extra)
                        }
                    }
                }
                .frame(height: min(340, CGFloat(extras.count) * 40 + (renaming != nil ? 310 : confirmingArchive != nil ? 80 : 0)))
            }
            if model.canAddExtra {
                ExtrasAddRow(title: $newTitle, focus: $focus, equals: .new, add: add)
                // The same caption and choice keys as a row's editor, not the system's segmented
                // control. Beside the caption the three keys are 2 pt too wide for the popover.
                VStack(alignment: .leading, spacing: 6) {
                    Text("Repeat").font(Theme.Fonts.caption).foregroundStyle(Theme.textSecondary)
                        .accessibilityHidden(true)
                    ChipFlow(spacing: 6) {
                        ForEach([RepeatChoice.once, .everyDay, .weekdays], id: \.self) { choice in
                            GoalChip(title: choice.rawValue, selected: newRepeat == choice) { newRepeat = choice }
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Repeat")
                .help("For chosen weekdays or every N days, edit the extra after adding it.")
            } else {
                // Replaces the 46 pt add field; a whole-point height keeps the popover's edges crisp.
                Label("Up to \(Challenge.maximumActiveExtras) extras. Archive one to add another.", systemImage: "info.circle")
                    .font(Theme.Fonts.caption).foregroundStyle(Theme.danger)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            }
            if let error { FieldError(text: error) }
        }
        .padding(16).frame(width: 320).trackerSurface().focusEffectDisabled()
        .onAppear { if extras.isEmpty { focus = .new } }
    }

    @ViewBuilder
    private func row(_ extra: Challenge.Extra) -> some View {
        if renaming == extra.id {
            editor(extra)
        } else if confirmingArchive == extra.id {
            VStack(alignment: .leading, spacing: 8) {
                Text("Archive “\(extra.title)”? It disappears from today on and can't be restored. Earlier days keep their ticks.")
                    .font(Theme.Fonts.caption).foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Cancel") { confirmingArchive = nil }.buttonStyle(KeyStyle.plain(height: 32))
                    Spacer()
                    Button("Archive") { archive(extra) }
                        .buttonStyle(KeyStyle.plain(height: 32, ink: Theme.danger))
                }
            }
            .padding(.vertical, 8)
        } else {
            let caption = ExtraRepeat.caption(extra.schedule)
            HStack(spacing: 8) {
                Text(extra.title).font(Theme.Fonts.field).foregroundStyle(Theme.textPrimary)
                    .lineLimit(1).truncationMode(.tail).help(extra.title)
                Spacer(minLength: 4)
                Text(caption).font(Theme.Fonts.caption).foregroundStyle(Theme.textSecondary)
                    .lineLimit(1).layoutPriority(-1)
                Button { edit(extra) } label: { Image(systemName: "pencil") }
                    .buttonStyle(RoundKeyStyle(size: 30))
                    .help("Edit name and repeat").accessibilityLabel("Edit \(extra.title), \(caption)")
                Button { error = nil; renaming = nil; confirmingArchive = extra.id } label: { Image(systemName: "archivebox") }
                    .buttonStyle(RoundKeyStyle(size: 30))
                    .help("Archive").accessibilityLabel("Archive \(extra.title)")
            }
            .frame(minHeight: 40)
        }
    }

    private func add() {
        guard Challenge.extraTitle(newTitle) != nil else { return }
        let schedule: Challenge.ExtraSchedule = newRepeat == .everyDay ? .every(1)
            : newRepeat == .weekdays ? .weekdays([1, 2, 3, 4, 5]) : .once
        error = model.addExtra(newTitle, schedule: schedule)
        if error == nil { newTitle = ""; focus = .new }
    }

    /// Name, the repeat chips, then the weekday toggles or the N stepper when they apply.
    private func editor(_ extra: Challenge.Extra) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            InputField(symbol: "pencil", placeholder: "Name", text: $renameTitle,
                       focus: $focus, equals: .rename, onSubmit: { saveRename(extra) })
            Text("Repeat").font(Theme.Fonts.caption).foregroundStyle(Theme.textSecondary)
                .accessibilityAddTraits(.isHeader)
            ChipFlow(spacing: 6) {
                ForEach(RepeatChoice.allCases, id: \.self) { choice in
                    GoalChip(title: choice.rawValue, selected: repeatChoice == choice) {
                        repeatChoice = choice
                        error = nil
                        if choice == .chooseDays, repeatDays.isEmpty { repeatDays = [Self.weekday(model.today, model.dates.calendar)] }
                    }
                }
            }
            switch repeatChoice {
            case .chooseDays:
                HStack(spacing: 6) {
                    ForEach(1...7, id: \.self) { day in
                        let on = repeatDays.contains(day)
                        Button { if on { repeatDays.remove(day) } else { repeatDays.insert(day) } } label: {
                            Text(ExtraRepeat.weekdayInitials[day - 1]).font(Theme.Fonts.badge)
                        }
                        .buttonStyle(RoundKeyStyle(look: on ? .chosen : .plain, size: 34))
                        .help(ExtraRepeat.weekdayNames[day - 1])
                        .accessibilityLabel(ExtraRepeat.weekdayNames[day - 1])
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                if repeatDays.isEmpty { FieldError(text: "Choose at least one day.") }
            case .everyN:
                HStack {
                    Text("Every").font(Theme.Fonts.field).foregroundStyle(Theme.textPrimary)
                    PillStepper(text: "\(repeatEvery) days", accessibilityText: "Repeat every",
                                decrement: repeatEvery > 2 ? { repeatEvery -= 1 } : nil,
                                increment: repeatEvery < Challenge.ExtraSchedule.intervals.upperBound ? { repeatEvery += 1 } : nil)
                }
                Text("2 to \(Challenge.ExtraSchedule.intervals.upperBound) days, counted from today.")
                    .font(Theme.Fonts.caption).foregroundStyle(Theme.textTertiary)
            default: EmptyView()
            }
            Text(repeatChoice == .once
                 ? "A to-do carries over, marked Late, until it's done."
                 : "Repeats from today. It comes back on its days, is never late and doesn't carry over.")
                .font(Theme.Fonts.caption).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Cancel") { renaming = nil; error = nil }.buttonStyle(KeyStyle.plain(height: 32))
                Spacer()
                Button("Save") { saveRename(extra) }
                    .buttonStyle(KeyStyle.primary(height: 32, expands: false))
                    .disabled(Challenge.extraTitle(renameTitle) == nil || chosenSchedule == nil)
            }
        }
        .padding(.vertical, 8)
    }

    private func edit(_ extra: Challenge.Extra) {
        error = nil; confirmingArchive = nil
        renameTitle = extra.title
        repeatChoice = RepeatChoice(extra.schedule)
        if case .weekdays(let days) = extra.schedule { repeatDays = days } else { repeatDays = [] }
        if case .every(let days) = extra.schedule, days > 1 { repeatEvery = days } else { repeatEvery = 2 }
        renaming = extra.id
        focus = .rename
    }

    /// The ISO weekday (Monday = 1) of `day`.
    static func weekday(_ day: Date, _ calendar: Calendar) -> Int {
        (calendar.component(.weekday, from: day) + 5) % 7 + 1
    }

    private func saveRename(_ extra: Challenge.Extra) {
        guard let schedule = chosenSchedule else { return }
        error = model.renameExtra(extra.id, to: renameTitle)
        if error == nil, schedule != extra.schedule(on: model.today) { error = model.scheduleExtra(extra.id, schedule) }
        if error == nil { renaming = nil }
    }

    private func archive(_ extra: Challenge.Extra) {
        error = model.archiveExtra(extra.id)
        confirmingArchive = nil
    }
}
