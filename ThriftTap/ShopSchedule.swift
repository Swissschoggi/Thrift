import SwiftUI
import Foundation

struct ShopTimeRange: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    var openMinutes: Int
    var closeMinutes: Int
}

struct WeekdayHours: Codable, Hashable, Identifiable, Sendable {
    var weekday: Int // Calendar weekday: 1 = Sunday ... 7 = Saturday
    var isClosed: Bool
    var intervals: [ShopTimeRange]

    var id: Int { weekday }
}

struct SeasonalHours: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    var name: String
    var startMonth: Int
    var startDay: Int
    var endMonth: Int
    var endDay: Int
    var weekly: [WeekdayHours]?
    var note: String?
}

struct SpecialHours: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    var date: Date
    var isClosed: Bool
    var intervals: [ShopTimeRange]
    var note: String?
}

struct ShopSchedule: Codable, Hashable, Sendable {
    var weekly: [WeekdayHours]
    var seasons: [SeasonalHours]
    var specials: [SpecialHours]
    var notes: String?

    static let displayWeekdays = [2, 3, 4, 5, 6, 7, 1]

    static func makeDefault() -> ShopSchedule {
        let days = displayWeekdays.map { weekday -> WeekdayHours in
            let closed = weekday == 1
            return WeekdayHours(
                weekday: weekday,
                isClosed: closed,
                intervals: closed ? [] : [ShopTimeRange(openMinutes: 10 * 60,
                                                         closeMinutes: 18 * 60)]
            )
        }
        return ShopSchedule(weekly: days, seasons: [], specials: [], notes: nil)
    }

    var hasContent: Bool {
        weekly.contains { !$0.isClosed && !$0.intervals.isEmpty }
            || !seasons.isEmpty
            || !specials.isEmpty
    }

    func isOpen(at date: Date = Date(), calendar: Calendar = .current) -> Bool {
        let components = calendar.dateComponents([.year, .month, .day, .weekday, .hour, .minute],
                                                 from: date)
        guard let weekday = components.weekday,
              let hour = components.hour,
              let minute = components.minute else {
            return false
        }
        let now = hour * 60 + minute

        if let special = specials.first(where: { calendar.isDate($0.date, inSameDayAs: date) }) {
            guard !special.isClosed else { return false }
            return isOpen(intervals: special.intervals, now: now)
        }

        let month = components.month ?? 1
        let day = components.day ?? 1
        let hours = activeWeekly(forMonth: month, day: day) ?? weekly

        guard let today = hours.first(where: { $0.weekday == weekday }),
              !today.isClosed else {
            return false
        }

        return isOpen(intervals: today.intervals, now: now)
    }

    /// True only when the schedule explicitly says the shop is closed on this
    /// date. Unknown/missing hours return false so those shops remain eligible.
    func isClosed(on date: Date, calendar: Calendar = .current) -> Bool {
        let components = calendar.dateComponents([.month, .day, .weekday], from: date)
        guard let weekday = components.weekday else { return false }

        if let special = specials.first(where: { calendar.isDate($0.date, inSameDayAs: date) }) {
            return special.isClosed || special.intervals.isEmpty
        }

        let month = components.month ?? 1
        let day = components.day ?? 1
        let hours = activeWeekly(forMonth: month, day: day) ?? weekly

        guard let today = hours.first(where: { $0.weekday == weekday }) else {
            return false
        }

        return today.isClosed || today.intervals.isEmpty
    }

    var summaryLines: [String] {
        Self.displayWeekdays.map { weekday in
            let day = weekly.first { $0.weekday == weekday }
            return "\(Self.weekdayName(weekday)): \(dayText(day))"
        }
    }

    var summaryText: String {
        summaryLines.joined(separator: "\n")
    }

    static func weekdayName(_ weekday: Int) -> String {
        let symbols = Calendar.current.weekdaySymbols
        guard weekday >= 1, weekday <= symbols.count else { return "—" }
        return symbols[weekday - 1]
    }

    static func monthName(_ month: Int) -> String {
        let symbols = Calendar.current.monthSymbols
        guard month >= 1, month <= symbols.count else { return "—" }
        return symbols[month - 1]
    }

    private func activeWeekly(forMonth month: Int, day: Int) -> [WeekdayHours]? {
        for season in seasons {
            guard contains(month: month, day: day, season: season) else { continue }
            if let weekly = season.weekly, !weekly.isEmpty {
                return weekly
            }
            return self.weekly
        }
        return nil
    }

    private func contains(month: Int, day: Int, season: SeasonalHours) -> Bool {
        let value = month * 100 + day
        let start = season.startMonth * 100 + season.startDay
        let end = season.endMonth * 100 + season.endDay

        if start <= end {
            return value >= start && value <= end
        }
        return value >= start || value <= end
    }

    private func isOpen(intervals: [ShopTimeRange], now: Int) -> Bool {
        intervals.contains { interval in
            let close = interval.closeMinutes <= interval.openMinutes
                ? interval.closeMinutes + 1440
                : interval.closeMinutes
            return now >= interval.openMinutes && now < close
        }
    }

    private func dayText(_ day: WeekdayHours?) -> String {
        guard let day else { return "—" }
        if day.isClosed || day.intervals.isEmpty { return "Closed" }
        return day.intervals.map {
            "\(Self.timeText($0.openMinutes))–\(Self.timeText($0.closeMinutes))"
        }.joined(separator: ", ")
    }

    static func timeText(_ minutes: Int) -> String {
        let normalized = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", normalized / 60, normalized % 60)
    }
}

private enum ScheduleTime {
    static func date(minutes: Int) -> Date {
        let start = Calendar.current.startOfDay(for: Date())
        return start.addingTimeInterval(TimeInterval(minutes * 60))
    }

    static func minutes(from date: Date) -> Int {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    static func binding(_ interval: Binding<ShopTimeRange>,
                        keyPath: WritableKeyPath<ShopTimeRange, Int>) -> Binding<Date> {
        Binding(
            get: { date(minutes: interval.wrappedValue[keyPath: keyPath]) },
            set: { interval.wrappedValue[keyPath: keyPath] = minutes(from: $0) }
        )
    }
}

struct ScheduleEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var schedule: ShopSchedule

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TTCard {
                        VStack(alignment: .leading, spacing: 12) {
                            TTSectionHeader(title: "Regular hours",
                                            subtitle: "Select open and close times for each day")
                            WeeklyHoursEditor(weekly: $schedule.weekly)
                        }
                    }

                    TTCard {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                TTSectionHeader(title: "Seasonal hours",
                                                subtitle: "Summer, holiday season, etc.")
                                Spacer()
                                Button {
                                    schedule.seasons.append(
                                        SeasonalHours(name: "Season",
                                                      startMonth: 6,
                                                      startDay: 1,
                                                      endMonth: 8,
                                                      endDay: 31,
                                                      weekly: nil,
                                                      note: nil)
                                    )
                                } label: {
                                    Image(systemName: "plus.circle")
                                        .foregroundStyle(TTTheme.accent)
                                }
                                .buttonStyle(.plain)
                            }

                            if schedule.seasons.isEmpty {
                                Text("No seasonal overrides.")
                                    .font(.subheadline)
                                    .foregroundStyle(TTTheme.subtleInk)
                            } else {
                                ForEach($schedule.seasons) { seasonBinding in
                                    HStack(spacing: 8) {
                                        NavigationLink {
                                            SeasonEditorView(season: seasonBinding)
                                        } label: {
                                            seasonRow(seasonBinding.wrappedValue)
                                        }
                                        .buttonStyle(TTPressableStyle(scale: 0.98))

                                        Button(role: .destructive) {
                                            schedule.seasons.removeAll {
                                                $0.id == seasonBinding.wrappedValue.id
                                            }
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.caption)
                                                .foregroundStyle(.red)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    TTCard {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                TTSectionHeader(title: "Special dates",
                                                subtitle: "Holidays, closures, one-off hours")
                                Spacer()
                                Button {
                                    schedule.specials.append(
                                        SpecialHours(date: Date(),
                                                     isClosed: true,
                                                     intervals: [],
                                                     note: nil)
                                    )
                                } label: {
                                    Image(systemName: "plus.circle")
                                        .foregroundStyle(TTTheme.accent)
                                }
                                .buttonStyle(.plain)
                            }

                            if schedule.specials.isEmpty {
                                Text("No special dates.")
                                    .font(.subheadline)
                                    .foregroundStyle(TTTheme.subtleInk)
                            } else {
                                ForEach($schedule.specials) { specialBinding in
                                    HStack(spacing: 8) {
                                        NavigationLink {
                                            SpecialEditorView(special: specialBinding)
                                        } label: {
                                            specialRow(specialBinding.wrappedValue)
                                        }
                                        .buttonStyle(TTPressableStyle(scale: 0.98))

                                        Button(role: .destructive) {
                                            schedule.specials.removeAll {
                                                $0.id == specialBinding.wrappedValue.id
                                            }
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.caption)
                                                .foregroundStyle(.red)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    TTCard {
                        VStack(alignment: .leading, spacing: 10) {
                            TTSectionHeader(title: "Notes", subtitle: "Optional")
                            TextField("Anything else about these hours…",
                                      text: Binding(
                                        get: { schedule.notes ?? "" },
                                        set: { schedule.notes = $0.isEmpty ? nil : $0 }
                                      ),
                                      axis: .vertical)
                                .textInputAutocapitalization(.sentences)
                                .padding(12)
                                .background(TTTheme.canvas.opacity(0.65),
                                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("Hours & Schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func seasonRow(_ season: SeasonalHours) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(season.name.isEmpty ? "Season" : season.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(TTTheme.ink)
                Text("\(ShopSchedule.monthName(season.startMonth)) \(season.startDay) – \(ShopSchedule.monthName(season.endMonth)) \(season.endDay)")
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(TTTheme.subtleInk)
        }
        .padding(.vertical, 4)
    }

    private func specialRow(_ special: SpecialHours) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(special.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(TTTheme.ink)
                Text(special.isClosed ? "Closed" : special.intervals.map {
                    "\(ShopSchedule.timeText($0.openMinutes))–\(ShopSchedule.timeText($0.closeMinutes))"
                }.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(TTTheme.subtleInk)
        }
        .padding(.vertical, 4)
    }
}

private struct WeeklyHoursEditor: View {
    @Binding var weekly: [WeekdayHours]

    var body: some View {
        VStack(spacing: 10) {
            ForEach(ShopSchedule.displayWeekdays, id: \.self) { weekday in
                if let index = weekly.firstIndex(where: { $0.weekday == weekday }) {
                    DayHoursRow(day: $weekly[index])
                    if weekday != ShopSchedule.displayWeekdays.last {
                        Divider()
                    }
                }
            }
        }
    }
}

private struct DayHoursRow: View {
    @Binding var day: WeekdayHours

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(ShopSchedule.weekdayName(day.weekday))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(TTTheme.ink)

                Spacer()

                Toggle("Open", isOn: Binding(
                    get: { !day.isClosed },
                    set: { open in
                        day.isClosed = !open
                        if open && day.intervals.isEmpty {
                            day.intervals = [ShopTimeRange(openMinutes: 10 * 60,
                                                           closeMinutes: 18 * 60)]
                        }
                    }
                ))
                .labelsHidden()
            }

            if !day.isClosed {
                ForEach($day.intervals) { intervalBinding in
                    HStack(spacing: 8) {
                        DatePicker("", selection: ScheduleTime.binding(intervalBinding, keyPath: \.openMinutes),
                                   displayedComponents: .hourAndMinute)
                            .labelsHidden()

                        Text("–")
                            .foregroundStyle(TTTheme.subtleInk)

                        DatePicker("", selection: ScheduleTime.binding(intervalBinding, keyPath: \.closeMinutes),
                                   displayedComponents: .hourAndMinute)
                            .labelsHidden()

                        if day.intervals.count > 1 {
                            Button {
                                day.intervals.removeAll { $0.id == intervalBinding.wrappedValue.id }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Button {
                    day.intervals.append(ShopTimeRange(openMinutes: 10 * 60,
                                                       closeMinutes: 18 * 60))
                } label: {
                    Label("Add hours", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TTTheme.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct SeasonEditorView: View {
    @Binding var season: SeasonalHours

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TTCard {
                    VStack(alignment: .leading, spacing: 12) {
                        TTSectionHeader(title: "Season")
                        TextField("Name, e.g. Summer", text: $season.name)
                            .textInputAutocapitalization(.words)
                            .padding(12)
                            .background(TTTheme.canvas.opacity(0.65),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        monthDayPicker(title: "Starts",
                                       month: $season.startMonth,
                                       day: $season.startDay)
                        monthDayPicker(title: "Ends",
                                       month: $season.endMonth,
                                       day: $season.endDay)

                        TextField("Note (optional)",
                                  text: Binding(
                                    get: { season.note ?? "" },
                                    set: { season.note = $0.isEmpty ? nil : $0 }
                                  ),
                                  axis: .vertical)
                            .padding(12)
                            .background(TTTheme.canvas.opacity(0.65),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }

                TTCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Use custom weekly hours", isOn: Binding(
                            get: { season.weekly != nil },
                            set: { custom in
                                season.weekly = custom ? ShopSchedule.makeDefault().weekly : nil
                            }
                        ))
                        .font(.subheadline)

                        if season.weekly != nil {
                            WeeklyHoursEditor(weekly: Binding(
                                get: { season.weekly ?? [] },
                                set: { season.weekly = $0 }
                            ))
                        } else {
                            Text("Uses the regular weekly hours during this season.")
                                .font(.caption)
                                .foregroundStyle(TTTheme.subtleInk)
                        }
                    }
                }

            }
            .padding(18)
        }
        .background(TTBackground())
        .navigationTitle("Seasonal Hours")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func monthDayPicker(title: String, month: Binding<Int>, day: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(TTTheme.subtleInk)

            HStack(spacing: 8) {
                Picker("Month", selection: month) {
                    ForEach(1...12, id: \.self) { value in
                        Text(ShopSchedule.monthName(value)).tag(value)
                    }
                }
                .pickerStyle(.menu)

                Picker("Day", selection: day) {
                    ForEach(1...31, id: \.self) { value in
                        Text("\(value)").tag(value)
                    }
                }
                .pickerStyle(.menu)
            }
            .padding(10)
            .background(TTTheme.canvas.opacity(0.65),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

private struct SpecialEditorView: View {
    @Binding var special: SpecialHours

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TTCard {
                    VStack(alignment: .leading, spacing: 12) {
                        TTSectionHeader(title: "Special date")
                        DatePicker("Date", selection: $special.date, displayedComponents: .date)
                            .font(.subheadline)

                        Toggle("Closed all day", isOn: $special.isClosed)
                            .font(.subheadline)
                    }
                }

                if !special.isClosed {
                    TTCard {
                        VStack(alignment: .leading, spacing: 12) {
                            TTSectionHeader(title: "Hours")
                            ForEach($special.intervals) { intervalBinding in
                                HStack(spacing: 8) {
                                    DatePicker("", selection: ScheduleTime.binding(intervalBinding, keyPath: \.openMinutes),
                                               displayedComponents: .hourAndMinute)
                                        .labelsHidden()
                                    Text("–")
                                    DatePicker("", selection: ScheduleTime.binding(intervalBinding, keyPath: \.closeMinutes),
                                               displayedComponents: .hourAndMinute)
                                        .labelsHidden()
                                    if special.intervals.count > 1 {
                                        Button {
                                            special.intervals.removeAll { $0.id == intervalBinding.wrappedValue.id }
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.caption)
                                                .foregroundStyle(.red)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            Button {
                                special.intervals.append(ShopTimeRange(openMinutes: 10 * 60,
                                                                       closeMinutes: 18 * 60))
                            } label: {
                                Label("Add hours", systemImage: "plus")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(TTTheme.accent)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                TTCard {
                    VStack(alignment: .leading, spacing: 12) {
                        TTSectionHeader(title: "Note", subtitle: "Optional")
                        TextField("e.g. Public holiday",
                                  text: Binding(
                                    get: { special.note ?? "" },
                                    set: { special.note = $0.isEmpty ? nil : $0 }
                                  ),
                                  axis: .vertical)
                            .padding(12)
                            .background(TTTheme.canvas.opacity(0.65),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
            .padding(18)
        }
        .background(TTBackground())
        .navigationTitle("Special Date")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: special.isClosed) { _, closed in
            if !closed && special.intervals.isEmpty {
                special.intervals = [ShopTimeRange(openMinutes: 10 * 60,
                                                   closeMinutes: 18 * 60)]
            }
        }
    }
}
