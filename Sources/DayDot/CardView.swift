import SwiftUI
import DayDotCore

struct CardView: View {
    let slot: Slot
    let active: Bool
    @ObservedObject var bar: Bar
    @ObservedObject var store: Store
    @ObservedObject var player: Player
    @ObservedObject var usage: Usage
    @ObservedObject var costs: Costs
    @ObservedObject var timer: FocusTimer
    @State private var draft = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                Text(slot.title).type(16, .medium)
                Spacer()
                if canAdd { icon("plus", "Add") { bar.startAdding() } }
                icon(pinned ? "pin.fill" : "pin", pinned ? "Unpin" : "Pin to This Screen", tint: !pinned ? Ink.soft : slot == .ai ? Ink.service(usage.highestName) : slot.color) { bar.togglePin(slot) }
            }
            .frame(height: 28)
            .padding(.bottom, 4)
            switch slot {
            case .music: music
            case .timer: clock
            case .top: top
            case .quick: quick
            case .reminders: reminders
            case .ai: ai
            }
            if adding { addField }
            if let problem = store.problem { Text(problem).type(12).foregroundStyle(Ink.amber).padding(.top, 6) }
        }
        .foregroundStyle(Ink.text)
        .padding(.leading, bar.right ? 20 : 8)
        .padding(.trailing, bar.right ? 8 : 20)
        .padding(.top, 13)
        .padding(.bottom, 17)
    }

    private var pinned: Bool { bar.pinned == slot }
    private var adding: Bool { bar.adding && active && canAdd }
    private var canAdd: Bool { slot == .quick || (slot == .top && store.day.top.count < Day.topLimit) }

    private func icon(_ name: String, _ label: String, tint: Color = Ink.soft, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(tint)
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(Touch()).help(label).accessibilityLabel(label)
    }

    private func note(_ s: String) -> some View { Text(s).type(13.5).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true).padding(.vertical, 3) }

    // MARK: Now playing

    @ViewBuilder private var music: some View {
        if let song = player.song {
            HStack(spacing: 11) {
                Group {
                    if let cover = player.cover { Image(nsImage: cover).resizable().scaledToFill() } else {
                        Color.white.opacity(0.12).overlay(Image(systemName: "music.note").font(.system(size: 18)).foregroundStyle(Ink.soft))
                    }
                }
                .frame(width: 50, height: 50).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).type(15).lineLimit(1)
                    Text(song.artist.isEmpty ? song.app : song.artist).type(13).foregroundStyle(Ink.soft).lineLimit(1)
                }
            }
            .padding(.top, 2)
            HStack(spacing: 0) {
                control("backward.fill", 17, "Previous") { player.previous() }
                Spacer()
                control(song.playing ? "pause.fill" : "play.fill", 25, song.playing ? "Pause" : "Play") { player.toggle() }
                Spacer()
                control("forward.fill", 17, "Next") { player.next() }
            }
            .padding(.horizontal, 22).padding(.top, 10)
        } else { note("Nothing playing") }
        if player.song?.playing != true, player.song?.bundle != Player.spotify, player.hasSpotify {
            Button { player.openSpotify() } label: {
                Text("Open Spotify")
            }.buttonStyle(Solid()).padding(.top, 10).padding(.trailing, bar.right ? 12 : 0)
        }
    }

    private func control(_ name: String, _ size: CGFloat, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: size)).contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 38).contentShape(Rectangle())
        }.buttonStyle(Touch(radius: 10)).help(label).accessibilityLabel(label)
    }

    // MARK: Timer

    @ViewBuilder private var clock: some View {
        let s = timer.state
        TimelineView(.periodic(from: .now, by: active ? 1 : 3600)) { t in
            Text(FocusTimer.clock(s.remaining(t.date))).type(46).monospacedDigit().contentTransition(.numericText(countsDown: true))
        }
        .frame(height: 50)
        HStack(spacing: 6) {
            Text(s.phase == .focus ? "Focus" : s.phase == .rest ? "Short break" : "Long break").type(13.5).foregroundStyle(Ink.soft)
            Spacer()
            ForEach(0..<Pomodoro.rounds, id: \.self) { i in
                Circle().fill(i < s.finished ? Ink.green : Ink.track).frame(width: 7, height: 7)
            }
        }
        .padding(.trailing, bar.right ? 12 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(s.finished) of \(Pomodoro.rounds) focus sessions done")
        HStack(spacing: 6) {
            Button { timer.toggle() } label: { Text(s.running ? "Pause" : s.started ? "Resume" : "Start") }.buttonStyle(Solid())
            control("forward.end.fill", 14, "Skip") { timer.skip() }
            control("arrow.counterclockwise", 14, "Reset") { timer.reset() }
        }
        .padding(.top, 10)
    }

    // MARK: AI usage

    @ViewBuilder private var ai: some View {
        let list = usage.current
        if list.isEmpty { note(usage.asked ? "Sign in to Claude Code or Codex to see your usage" : "Reading your usage") }
        ForEach(Array(list.enumerated()), id: \.element.id) { i, s in
            if i > 0 { Rectangle().fill(Ink.line).frame(height: 1).padding(.trailing, bar.right ? 12 : 0).padding(.vertical, 11) }
            HStack(spacing: 7) {
                if let logo = Logo.image(s.id) { Logo(image: logo, size: 15, tint: Ink.service(s.id)) }
                Text(s.id).type(14.5)
            }.padding(.top, 2)
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(s.windows.prefix(3).enumerated()), id: \.offset) { _, w in
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(Int(w.percent.rounded()))%").type(23).monospacedDigit().foregroundStyle(w.percent >= 75 ? Ink.amber : .white)
                        Text(w.label).type(12.5, .medium).foregroundStyle(Ink.label).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 5)
            if let w = s.windows.max(by: { $0.percent < $1.percent }), let r = w.resets {
                Text("\(w.label) resets \(Self.when(r, store.now))").type(12.5).foregroundStyle(Ink.faint).padding(.top, 7)
            }
        }
        if !costs.models(Ledger.days).isEmpty {
            Rectangle().fill(Ink.line).frame(height: 1).padding(.trailing, bar.right ? 12 : 0).padding(.vertical, 11)
            Text(costs.ready ? "Token Cost" : "Token Cost, adding up").type(14.5).padding(.top, 2)
            HStack(alignment: .top, spacing: 0) {
                ForEach([(1, "Today"), (7, "7 days"), (30, "30 days")], id: \.0) { n, label in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(Prices.money(costs.spent(n), short: true)).type(20).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                        Text(label).type(12.5, .medium).foregroundStyle(Ink.label).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 5)
        }
    }

    static func when(_ d: Date, _ now: Date) -> String {
        let c = Calendar.current, f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("jmm")
        let time = f.string(from: d)
        if c.isDate(d, inSameDayAs: now) { return "at \(time)" }
        if let t = c.date(byAdding: .day, value: 1, to: now), c.isDate(d, inSameDayAs: t) { return "tomorrow, \(time)" }
        f.setLocalizedDateFormatFromTemplate("EEEE")
        return "\(f.string(from: d)), \(time)"
    }

    // MARK: Lists

    @ViewBuilder private var top: some View {
        let now = store.day.currentTop?.id
        if store.day.top.isEmpty && !adding { note("Nothing set for today") }
        ForEach(store.day.top) { t in
            row(t.title, detail: t.id == now ? t.doneWhen : "", done: t.done) { store.toggleTop(t.id) }
        }
    }

    @ViewBuilder private var quick: some View {
        let open = store.day.quick.filter { !$0.done }, done = store.day.quick.filter(\.done)
        let shown = Array((open + done).prefix(adding ? 6 : 7))
        if shown.isEmpty && !adding { note("Nothing to do") }
        ForEach(shown) { t in row(t.title, done: t.done) { store.toggleQuick(t.id) } }
        let hidden = store.day.quick.count - shown.count
        if hidden > 0 {
            Button { bar.showSettings(true) } label: {
                Text("\(hidden) more").type(13).foregroundStyle(Ink.soft).padding(.leading, 28).padding(.trailing, 8).frame(height: 24)
            }.buttonStyle(Touch(spread: 6))
        }
    }

    @ViewBuilder private var reminders: some View {
        let minute = store.minute
        let next = store.day.next(nowMinute: minute)
        let list = store.day.sortedReminders
        // Seven fit; slide the list so the next one is always visible.
        let at = next.flatMap { n in list.firstIndex { $0.id == n.id } } ?? list.count
        let start = max(0, min(at - 2, list.count - 7))
        if list.isEmpty { note("No reminders yet") } else {
            Text(summary(next, minute)).type(13).foregroundStyle(store.due ? Ink.amber : Ink.soft).padding(.bottom, 4)
        }
        ForEach(Array(list.dropFirst(start).prefix(7))) { r in
            row(r.title, time: Store.clock(r.minute), done: r.done, dim: store.day.state(r, nowMinute: minute) == .missed) { store.toggleReminder(r.id) }
        }
    }

    private func summary(_ next: Reminder?, _ minute: Int) -> String {
        guard let next else { return store.day.reminders.allSatisfy(\.done) ? "All done today" : "Nothing left today" }
        let gap = Day.sinceReset(next.minute) - Day.sinceReset(minute)
        if gap <= 0 { return "\(next.title) now" }
        return gap < 60 ? "Next in \(gap) min" : "Next in \(gap / 60) h" + (gap % 60 == 0 ? "" : " \(gap % 60) min")
    }

    private func row(_ title: String, detail: String = "", time: String? = nil, done: Bool, dim: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Tick(on: done)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).type(14.5).lineLimit(slot == .top ? 2 : 1)
                    if !detail.isEmpty { Text(detail).type(12.5).foregroundStyle(Ink.soft).lineLimit(2) }
                }
                .foregroundStyle(done || dim ? Ink.faint : Ink.text)
                Spacer(minLength: 4)
                if let time {
                    Text(time).type(13.5).monospacedDigit().foregroundStyle(done || dim ? Ink.faint : Ink.soft)
                        .padding(.trailing, bar.right ? 6 : 0)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(Touch(spread: 6))
        .accessibilityValue(done ? "Done" : "Not done")
    }

    private var addField: some View {
        TextField(slot == .top ? "New Priority" : "New Task", text: $draft)
            .textFieldStyle(.plain).type(14.5)
            .padding(.horizontal, 10).frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.12)))
            .padding(.top, 5).padding(.trailing, bar.right ? 6 : 0)
            .focused($typing)
            .onAppear { typing = true }
            .onSubmit(add)
            .onExitCommand { draft = ""; bar.stopAdding() }
    }

    private func add() {
        let title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = ""
        guard !title.isEmpty else { bar.stopAdding(); return }
        bar.animate {
            if slot == .top { store.day.top.append(DayDotCore.Task(title)) } else { store.day.quick.append(DayDotCore.Task(title)) }
        }
        if canAdd { typing = true } else { bar.stopAdding() }
    }
}
