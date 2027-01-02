import ServiceManagement
import SwiftUI
import DayDotCore

struct SettingsView: View {
    @ObservedObject var bar: Bar
    @ObservedObject var store: Store
    @ObservedObject var costs: Costs
    @State private var span = ProcessInfo.processInfo.environment["DAYDOT_CHECK"]?.contains("month") == true ? 30 : 1
    @State private var showPrices = false
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var loginNote: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(["Tasks", "Reminders", "Timer", "Bar", "Costs"].enumerated()), id: \.offset) { i, name in
                    Button { bar.tab = i } label: {
                        Text(name).type(15, .medium).foregroundStyle(bar.tab == i ? Ink.text : Ink.soft)
                            .padding(.horizontal, 8).frame(height: 30).contentShape(Rectangle())
                    }.buttonStyle(Touch()).accessibilityAddTraits(bar.tab == i ? .isSelected : [])
                }
                .padding(.vertical, -1).offset(x: -8)
                Spacer()
                Button { bar.close() } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 28, height: 28).background(Circle().fill(.white.opacity(0.13)))
                }.buttonStyle(Touch(radius: 14)).accessibilityLabel("Close")
            }
            .padding(.bottom, 12)
            ScrollViewReader { scroll in ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    switch bar.tab {
                    case 0: tasks
                    case 1: reminders
                    case 2: lengths
                    case 4: spending
                    default: options
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .task {
                // For the self-check's pictures.
                guard ProcessInfo.processInfo.environment["DAYDOT_CHECK"]?.contains("prices") == true else { return }
                try? await _Concurrency.Task.sleep(for: .seconds(6)); showPrices = true
            }
            .onChange(of: showPrices) { _, open in
                guard open else { return }
                // Once the rows are there to scroll to.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { withAnimation(.smooth(duration: 0.35)) { scroll.scrollTo("prices", anchor: .top) } }
            } }
            Button { bar.close() } label: {
                Text("Done").type(14, .medium).foregroundStyle(.black)
                    .frame(maxWidth: .infinity).frame(height: 38).background(Capsule().fill(.white))
            }.buttonStyle(.plain).padding(.top, 12)
        }
        .padding(20)
        .foregroundStyle(Ink.text)
    }

    private func heading(_ s: String) -> some View {
        Text(s).type(13).foregroundStyle(Ink.soft).padding(.bottom, 4)
    }

    private func remove(_ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "minus.circle").font(.system(size: 14)).foregroundStyle(Ink.soft).frame(width: 28, height: 28).contentShape(Rectangle())
        }.buttonStyle(Touch()).accessibilityLabel("Remove \(name)")
    }

    private func add(_ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: "plus").type(13, .medium).frame(height: 32).contentShape(Rectangle())
        }.buttonStyle(Touch(spread: 6))
    }

    private func field(_ hint: String, _ text: Binding<String>, size: CGFloat = 13.5, soft: Bool = false) -> some View {
        TextField(hint, text: text, prompt: Text("")).textFieldStyle(.plain).type(size + 0.5).foregroundStyle(soft ? Ink.soft : Ink.text)
            // The system draws its own hint too dim to read on black.
            .overlay(alignment: .leading) {
                if text.wrappedValue.isEmpty { Text(hint).type(size + 0.5).foregroundStyle(Ink.faint).allowsHitTesting(false).accessibilityHidden(true) }
            }
    }

    private var line: some View { Rectangle().fill(Ink.line).frame(height: 1) }

    /// Looks the item up each time, so a field that outlives its row cannot touch the wrong one.
    private func text<T: Identifiable>(_ list: WritableKeyPath<Day, [T]>, _ id: T.ID, _ key: WritableKeyPath<T, String>) -> Binding<String> {
        Binding(get: { store.day[keyPath: list].first { $0.id == id }?[keyPath: key] ?? "" },
                set: { v in if let i = store.day[keyPath: list].firstIndex(where: { $0.id == id }) { store.day[keyPath: list][i][keyPath: key] = v } })
    }

    @ViewBuilder private var tasks: some View {
        heading("Top 3")
        ForEach(store.day.top) { t in
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    field("Priority", text(\.top, t.id, \.title))
                    field("Done when", text(\.top, t.id, \.doneWhen), size: 12, soft: true)
                }
                remove(t.title) { store.day.top.removeAll { $0.id == t.id } }
            }.padding(.vertical, 7)
            line
        }
        if store.day.top.count < Day.topLimit { add("Add Priority") { store.day.top.append(DayDotCore.Task("")) } }
        heading("Quick Tasks").padding(.top, 20)
        ForEach(store.day.quick) { t in
            HStack(spacing: 8) {
                field("Task", text(\.quick, t.id, \.title))
                remove(t.title) { store.day.quick.removeAll { $0.id == t.id } }
            }.padding(.vertical, 3)
            line
        }
        add("Add Task") { store.day.quick.append(DayDotCore.Task("")) }
        Text("Finished tasks clear at 4 in the morning. The rest stay.").type(12.5).foregroundStyle(Ink.faint).padding(.top, 10)
    }

    private func time(_ id: UUID) -> Binding<Date> {
        let cal = Calendar.current
        return Binding(get: {
            let m = store.day.reminders.first { $0.id == id }?.minute ?? 0
            return cal.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: store.now) ?? store.now
        }, set: { d in
            if let i = store.day.reminders.firstIndex(where: { $0.id == id }) { store.day.reminders[i].minute = Day.minute(of: d) }
        })
    }

    @ViewBuilder private var reminders: some View {
        heading("Every Day")
        // Kept in the order added, so rows do not jump while a time is being changed.
        ForEach(store.day.reminders) { r in
            HStack(spacing: 8) {
                field("Reminder", text(\.reminders, r.id, \.title))
                DatePicker("", selection: time(r.id), displayedComponents: .hourAndMinute)
                    .datePickerStyle(.field).labelsHidden().fixedSize()
                remove(r.title) { store.day.reminders.removeAll { $0.id == r.id } }
            }.padding(.vertical, 3)
            line
        }
        add("Add Reminder") { store.day.reminders.append(Reminder("", hour: 9)) }
        Text("The dot turns orange when one is due.").type(12.5).foregroundStyle(Ink.faint).padding(.top, 10)
    }

    private func length(_ name: String, _ key: WritableKeyPath<TimerLengths, Int>, _ range: ClosedRange<Int>, step: Int) -> some View {
        let now = (store.day.timer ?? TimerLengths())[keyPath: key]
        func change(_ by: Int) {
            var t = store.day.timer ?? TimerLengths()
            t[keyPath: key] = min(range.upperBound, max(range.lowerBound, now + by))
            store.day.timer = t
        }
        return HStack(spacing: 4) {
            Text(name).type(14)
            Spacer()
            Button { change(-step) } label: { Image(systemName: "minus").font(.system(size: 12, weight: .medium)).frame(width: 30, height: 30).contentShape(Rectangle()) }
                .buttonStyle(Touch()).disabled(now <= range.lowerBound).accessibilityLabel("Shorter \(name)")
            Text("\(now) min").type(14).monospacedDigit().frame(width: 58)
            Button { change(step) } label: { Image(systemName: "plus").font(.system(size: 12, weight: .medium)).frame(width: 30, height: 30).contentShape(Rectangle()) }
                .buttonStyle(Touch()).disabled(now >= range.upperBound).accessibilityLabel("Longer \(name)")
        }.frame(height: 40)
    }

    @ViewBuilder private var lengths: some View {
        length("Focus", \.focus, 5...120, step: 5)
        line
        length("Short Break", \.rest, 1...30, step: 1)
        line
        length("Long Break", \.long, 5...60, step: 5)
        line
        Text("A long break comes after four focus sessions. When time is up you hear a sound and the timer opens for a moment.")
            .type(12.5).foregroundStyle(Ink.faint).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
    }

    /// One dark track with the current choice lit, so the white button stays the only white one.
    private func choice<T: Hashable>(_ all: [(T, String)], _ now: T, _ pick: @escaping (T) -> Void) -> some View {
        HStack(spacing: 2) {
            ForEach(all, id: \.0) { v, name in
                Button { pick(v) } label: {
                    Text(name).type(13.5, .medium).foregroundStyle(now == v ? Ink.text : Ink.soft)
                        .frame(maxWidth: .infinity).frame(height: 32)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(now == v ? 0.2 : 0)))
                        .contentShape(Rectangle())
                }.buttonStyle(Touch(radius: 9)).accessibilityAddTraits(now == v ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white.opacity(0.07)))
    }

    @ViewBuilder private var spending: some View {
        let list = costs.models(span), total = costs.spent(span)
        choice([(1, "Today"), (7, "Last 7 Days"), (30, "Last 30 Days")], span) { span = $0 }.padding(.bottom, 12)
        cost("Model", ["Share", "Tokens", "Spent"]).foregroundStyle(Ink.soft)
        if costs.ready, list.isEmpty { Text("Nothing used in this time").type(14).foregroundStyle(Ink.soft).padding(.vertical, 12) }
        // Few enough rows that the total is always in view.
        let few = list.count > 6 ? Array(list.prefix(5)) : list, rest = list.dropFirst(few.count)
        ForEach(few, id: \.model) { m, s in
            cost(Prices.name(m, full: true), [Self.share(s.cost, total), Prices.count(s.tokens.total), Prices.unit(m) == nil ? "No price" : Prices.money(s.cost)], logo: Costs.service(m))
        }
        if !rest.isEmpty {
            let small = rest.reduce(0) { $0 + $1.spent.cost }
            cost("\(rest.count) others", [Self.share(small, total), Prices.count(rest.reduce(0) { $0 + $1.spent.tokens.total }), Prices.money(small)], plain: true)
        }
        line.padding(.vertical, 8)
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("Total").type(17)
            Spacer(minLength: 0)
            Text(Prices.count(list.reduce(0) { $0 + $1.spent.tokens.total })).type(17).foregroundStyle(Ink.soft)
            Text(Prices.money(total)).type(17, .medium).lineLimit(1).minimumScaleFactor(0.6).frame(width: 68, alignment: .trailing)
        }.monospacedDigit().accessibilityElement(children: .combine).padding(.bottom, 8)
        if !costs.ready { Text("Still adding up. The first time takes a minute or two.").type(12.5).foregroundStyle(Ink.amber).padding(.bottom, 4) }
        Text("An estimate at the published pay-per-use prices. If you pay for a plan, this is not your bill.")
            .type(12.5).foregroundStyle(Ink.faint).fixedSize(horizontal: false, vertical: true)
        line.padding(.top, 12)
        Button { withAnimation(.smooth(duration: 0.25)) { showPrices.toggle() } } label: {
            HStack(spacing: 9) {
                Image(systemName: "play.fill").font(.system(size: 9)).rotationEffect(.degrees(showPrices ? 90 : 0))
                Text("Prices per Million Tokens").type(14)
                Spacer()
            }.frame(height: 40).contentShape(Rectangle())
        }.buttonStyle(Touch(spread: 6)).id("prices").accessibilityValue(showPrices ? "Open" : "Closed")
        if showPrices {
            VStack(spacing: 0) {
                cost("Model", ["Input", "Reused", "Output"]).foregroundStyle(Ink.soft)
                ForEach(list, id: \.model) { m, _ in
                    let u = Prices.unit(m)
                    cost(Prices.name(m, full: true), [u?.input, u?.reused, u?.output].map { $0.map { Prices.money($0) } ?? "None" }, logo: Costs.service(m))
                }
            }.padding(.bottom, 8).transition(.opacity)
        }
        line
        heading("Show on the Ring").padding(.top, 16)
        choice([(false, "Limit Used"), (true, "Spent Today")], store.day.ringCost ?? false) { store.day.ringCost = $0 ? true : nil }
    }

    static func share(_ part: Double, _ all: Double) -> String {
        guard all > 0, part > 0 else { return "0%" }
        let p = part / all * 100
        return p < 1 ? "<1%" : "\(Int(p.rounded()))%"
    }

    private func cost(_ name: String, _ values: [String], logo: String? = nil, plain: Bool = false) -> some View {
        HStack(spacing: 0) {
            if let logo, let image = Logo.image(logo) { Logo(image: image, size: 16, tint: Ink.service(logo)).padding(.trailing, 8) } else if plain { Spacer().frame(width: 24) }
            Text(name).lineLimit(1).minimumScaleFactor(0.85)
            Spacer(minLength: 4)
            ForEach(Array(zip(values, [48.0, 62, 68]).enumerated()), id: \.offset) { i, v in
                Text(v.0).monospacedDigit().lineLimit(1).foregroundStyle((logo != nil || plain) && i == 2 ? Ink.text : Ink.soft).frame(width: v.1, alignment: .trailing)
            }
        }
        .type(14).frame(height: 32).accessibilityElement(children: .combine)
    }

    private func toggle(_ name: String, _ on: Binding<Bool>, locked: Bool = false) -> some View {
        HStack {
            Text(name).type(14).lineLimit(1)
            Spacer()
            Toggle("", isOn: on).toggleStyle(Switch()).labelsHidden().disabled(locked)
                .accessibilityLabel(name)
        }.frame(height: 38)
    }

    @ViewBuilder private var options: some View {
        let app = NSApp.delegate as? AppDelegate
        heading("This Screen")
        choice([(false, "Left"), (true, "Right")], bar.right) { bar.setRight($0) }
        Text("You can also drag the bar up, down or across.").type(12.5).foregroundStyle(Ink.faint).padding(.top, 8)
        toggle("Always Open", Binding(get: { bar.stay }, set: { bar.setStay($0) })).padding(.top, 8)
        line
        heading("Show on This Screen").padding(.top, 20)
        ForEach(Slot.allCases, id: \.self) { s in
            let on = bar.slots.contains(s)
            toggle(s.title, Binding(get: { on }, set: { bar.setShown(s, $0) }), locked: on && bar.slots.count == 1)
            line
        }
        heading("Screens").padding(.top, 20)
        ForEach(NSScreen.screens, id: \.self) { s in
            let id = AppDelegate.id(s)
            let on = app?.isOn(id) ?? true
            toggle(s.localizedName, Binding(get: { on }, set: { app?.setOn(id, $0) }), locked: on && (app?.bars.count ?? 1) == 1)
            line
        }
        toggle("Open When I Log In", Binding(get: { login }, set: setLogin)).padding(.top, 14)
        if let loginNote { Text(loginNote).type(12.5).foregroundStyle(Ink.amber) }
        line
        Button { NSApp.terminate(nil) } label: {
            Text("Quit Day Dot").type(14).frame(height: 38).contentShape(Rectangle())
        }.buttonStyle(Touch(spread: 6))
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginNote = nil
        } catch { loginNote = "Mac did not allow that. Try System Settings, Login Items." }
        login = SMAppService.mainApp.status == .enabled
    }
}

/// Drawn here because the system switch turns grey in a window that is not in front.
struct Switch: ToggleStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        Button { c.isOn.toggle() } label: {
            Capsule().fill(c.isOn ? Ink.green : .white.opacity(0.2)).frame(width: 34, height: 20)
                .overlay(alignment: c.isOn ? .trailing : .leading) { Circle().fill(c.isOn ? .black : .white).padding(3) }
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: c.isOn)
        }
        .buttonStyle(.plain).opacity(enabled ? 1 : 0.45)
        .accessibilityValue(c.isOn ? "On" : "Off")
    }
}
