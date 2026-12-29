import ChallengeSyncKit
import SwiftUI

// The iPhone screens' own pieces, built on the brand layer (iOS/Shared/Brand): the screen
// scaffold on the flat ground, the header with the logo, the tab bar, and the chips and rows that
// need the tracker. Tokens and the reusable components are in `Brand` and BrandComponents.swift.

/// A screen: the flat ground with scrolling content at the standard margins. Its children are
/// the screen's sections, a `sectionGap` apart; put a `SectionSeparator` between groups of rows.
struct PhoneScreen<Content: View>: View {
    var spacing: CGFloat = Brand.Metric.sectionGap
    @ViewBuilder var content: () -> Content
    /// Told when the screen starts and stops scrolling. A jug on the screen stops idling meanwhile.
    @State private var scroll = JugScroll()

    var body: some View {
        #if DEBUG
        ScrollViewReader { proxy in
            screen.task {
                if PhoneFixtures.isFixtureLaunch {
                    // iOS restores scene scroll positions between fixture launches.
                    // Reset explicitly so captures start at the requested surface.
                    try? await Task.sleep(for: .milliseconds(300))
                    proxy.scrollTo(PhoneFixtures.scrollAnchor ?? "fixture-screen-top", anchor: .top)
                }
            }
        }
        #else
        screen
        #endif
    }

    private var screen: some View {
        ScrollView {
            VStack(spacing: spacing, content: content)
                .padding(.horizontal, Brand.Metric.margin)
                .padding(.bottom, 32)
                .id("fixture-screen-top")
        }
        .scrollIndicators(.automatic)
        .onScrollPhaseChange { [scroll] _, phase in scroll.phaseChanged(to: phase) }
        // A screen that goes away in the middle of a scroll (another tab) may never be told the
        // scroll ended; a jug must not wait for that for good.
        .onDisappear { [scroll] in scroll.set(moving: false) }
        .environment(\.jugScroll, scroll)
        // Flat edges: no blur where content scrolls under the status bar, a band of the ground
        // instead, so the clock never sits on scrolled text.
        .scrollEdgeEffectHidden(true, for: .all)
        .overlay(alignment: .top) { Brand.ground.ignoresSafeArea(edges: .top).frame(height: 0) }
        .background(Brand.ground.ignoresSafeArea())
        .foregroundStyle(Brand.text)
    }
}

/// Rows or parts that belong together, stacked without gaps; hairlines go between them.
/// The flat replacement for the old glass card.
struct RowGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0, content: content)
    }
}

/// The top of a screen: the one-line logo, or the screen's own title set large, with an
/// optional trailing chip.
struct PhoneHeader<Trailing: View>: View {
    /// Nil shows the logo; a title shows that word as the screen's headline.
    var title: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        // Side by side; at large text sizes the chip moves under the title instead of being cut.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                lead.fixedSize()
                Spacer(minLength: 8)
                trailing()
            }
            VStack(alignment: .leading, spacing: 10) {
                lead
                trailing()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 44)
        .padding(.top, 8)
    }

    @ViewBuilder private var lead: some View {
        if let title {
            Text(title).brandText(.display).foregroundStyle(Brand.text)
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
        } else {
            BrandLogo(layout: .inline, size: 22)
        }
    }
}

extension PhoneHeader where Trailing == EmptyView {
    init(title: String? = nil) { self.init(title: title) { EmptyView() } }
}

/// "Day 12" (filled with the accent and a check once today is complete).
struct DayBadge: View {
    let tracker: TrackerModel

    var body: some View {
        let today = tracker.challenge?.summary(on: tracker.today, asOf: tracker.now)
        let complete = today?.isComplete == true
        let done = today.map { $0.completedHabits.count + ($0.waterComplete ? 1 : 0) + ($0.diet == .clean ? 1 : 0) } ?? 0
        Chip(symbol: complete ? "checkmark" : nil, text: "Day \(tracker.dayNumber)", tone: complete ? .accent : .quiet)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Day \(tracker.dayNumber)\(complete ? ", complete" : ", \(done) of 5 done")")
    }
}

/// The sync state as a chip: glyph and a short word or time; tapping syncs now.
struct SyncChip: View {
    let tracker: TrackerModel

    var body: some View {
        let state = tracker.syncState
        Button {
            guard tracker.syncActive, !tracker.isSyncing else { return }
            Task { await tracker.sync(force: true) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: SyncWords.symbol(state)).font(.system(size: 15, weight: .bold))
                    .foregroundStyle(SyncWords.tint(state))
                Text(SyncWords.shortText(state)).brandText(.label).monospacedDigit()
                    .foregroundStyle(SyncWords.textTint(state))
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(Capsule(style: .circular).fill(Brand.surface))
            .contentShape(Capsule(style: .circular))
            .fixedSize()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tracker.syncState.plainText(on: .iPhone))
        .accessibilityHint(tracker.syncActive ? "Syncs your challenge now" : "")
        .accessibilityIdentifier("sync-status")
    }
}

/// The sync glyphs and short words, as on the Mac.
enum SyncWords {
    static func symbol(_ state: SyncState) -> String {
        switch state {
        case .synced(_, true): "clock.badge.exclamationmark"
        case .synced: "checkmark.icloud"
        case .checking, .savedLocally: "icloud.and.arrow.up"
        case .awaitingCheck: "icloud"
        case .unavailable: "exclamationmark.icloud"
        case .localOnly: "icloud.slash"
        }
    }

    static func shortText(_ state: SyncState) -> String {
        switch state {
        case let .synced(date, _): date.formatted(date: .omitted, time: .shortened)
        case .checking: "Syncing"
        case let .savedLocally(pending): "\(pending) pending"
        case .awaitingCheck: "Checking"
        case .unavailable: "Retry"
        case .localOnly: "Local only"
        }
    }

    static func tint(_ state: SyncState) -> Color {
        switch state {
        case .synced(_, false), .checking, .savedLocally, .awaitingCheck: Brand.accent
        case .synced(_, true), .unavailable: Brand.detail
        case .localOnly: Brand.outline
        }
    }

    static func textTint(_ state: SyncState) -> Color {
        switch state {
        case .unavailable: Brand.danger
        case .localOnly: Brand.textSecondary
        default: Brand.text
        }
    }
}

/// A flat disc with a glyph: the picture of a notice or a step (sign in, checking, an error).
struct IconDisc: View {
    let symbol: String
    var tint: Color = Brand.accent
    var diameter: CGFloat = 72

    var body: some View {
        Circle().fill(Brand.surface)
            .frame(width: diameter, height: diameter)
            .overlay {
                Image(systemName: symbol).font(.system(size: diameter * 0.4, weight: .semibold)).foregroundStyle(tint)
            }
            .accessibilityHidden(true)
    }
}

/// A centred glyph, title, detail and actions: unavailable, checking and configuration states.
struct NoticeCard<Actions: View>: View {
    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: 14) {
            IconDisc(symbol: symbol)
            Text(title).brandText(.title2).foregroundStyle(Brand.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(detail).brandText(.body).foregroundStyle(Brand.textSecondary)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            actions()
        }
        .padding(.vertical, 32)
        .frame(maxWidth: .infinity)
    }
}

/// The tracker's last error under the content, dismissible.
struct ErrorBanner: View {
    let tracker: TrackerModel

    var body: some View {
        if let error = tracker.errorMessage {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Brand.danger)
                    .accessibilityHidden(true)
                Text(error).brandText(.footnote).foregroundStyle(Brand.danger)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button { tracker.dismissError() } label: { Image(systemName: "xmark") }
                    .buttonStyle(IconButtonStyle(size: 32, outlined: true))
                    .accessibilityLabel("Dismiss error")
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Brand.surface))
        }
    }
}

/// A notice inside a screen that is not an error of the moment: saved here, waiting for the server.
struct InlineNotice: View {
    let symbol: String
    let text: String

    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(Brand.detail)
        }
        .brandText(.footnote).foregroundStyle(Brand.text)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Brand.surface))
    }
}

/// A settings row: a glyph in a fixed column, a label, a trailing control or value.
struct SettingRow<Trailing: View>: View {
    let symbol: String
    let title: String
    var tint: Color = Brand.text
    @ViewBuilder var trailing: () -> Trailing
    @ScaledMetric(relativeTo: .body) private var iconColumn = 28.0

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 19, weight: .semibold))
                .frame(width: iconColumn).foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(title).brandText(.bodyStrong).foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            trailing()
        }
        .frame(minHeight: Brand.Metric.row)
    }
}

/// The chevron at the end of a row that opens something.
struct RowChevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundStyle(Brand.outline)
            .accessibilityHidden(true)
    }
}

extension View {
    /// A sheet in the brand's look: the flat ground behind it and the accent on its bar buttons.
    /// Apply to the sheet's root (usually its `NavigationStack`).
    func brandSheet() -> some View {
        self
            .tint(Brand.accent)
            // A sheet inherits the foreground style of the row that presents it, and bar buttons
            // would take that text colour instead of the tint. The screen inside sets its own.
            .foregroundStyle(Brand.accent)
            .presentationBackground(Brand.ground)
            .toolbarBackground(Brand.ground, for: .navigationBar)
    }
}

// MARK: Tab bar

/// The flat tab bar: Today, Journey and Me, each a glyph over its name; the selected one is
/// filled and in the accent colour. It replaces the system's glass bar.
struct BrandTabBar: View {
    @Binding var selection: PhoneTab
    @ScaledMetric(relativeTo: .subheadline) private var glyph = 28.0

    var body: some View {
        let _ = noteUpdate("BrandTabBar")
        VStack(spacing: 0) {
            SectionSeparator()
            HStack(spacing: 0) {
                item(.today, "Today", identifier: "tab-today")
                item(.history, "Journey", identifier: "tab-history")
                item(.account, "Me", identifier: "tab-account")
            }
            .padding(.top, 8)
            .padding(.bottom, 2)
            // The glyphs are drawings of a fixed weight: the names stop growing at the first
            // accessibility size, where the system's own tab bar stops too.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .background(Brand.ground.ignoresSafeArea(edges: .bottom))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }

    private func item(_ tab: PhoneTab, _ title: String, identifier: String) -> some View {
        let selected = selection == tab
        return Button { selection = tab } label: {
            VStack(spacing: 3) {
                icon(tab, selected: selected).frame(width: glyph + 8, height: glyph)
                Text(title).brandText(selected ? .label : .footnote).lineLimit(1)
            }
            .foregroundStyle(selected ? Brand.accent : Brand.text)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier(identifier)
    }

    /// A sun on the horizon, a winding path, a person.
    @ViewBuilder private func icon(_ tab: PhoneTab, selected: Bool) -> some View {
        switch tab {
        case .today:
            Image(systemName: selected ? "sun.horizon.fill" : "sun.horizon").font(.system(size: glyph * 0.86, weight: .semibold))
        case .history:
            WindingPathShape()
                .stroke(style: StrokeStyle(lineWidth: glyph / 24 * (selected ? 3 : 2.4), lineCap: .round, lineJoin: .round))
                .frame(width: glyph, height: glyph)
        case .account:
            Image(systemName: selected ? "person.fill" : "person").font(.system(size: glyph * 0.82, weight: .semibold))
        }
    }
}
