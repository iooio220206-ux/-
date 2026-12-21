import Foundation
import Combine

/// 알람 설정(날짜별 예외 · 근무 패턴 · 알람 규칙 · 기본 기상 시각)을 UserDefaults에 JSON으로 저장하고,
/// 우선순위 `날짜별 예외 > 근무 패턴 > 요일 기본 알람`에 따라 날짜별 알람을 계산합니다.
final class AlarmStore: ObservableObject {

    @Published var overrides: [String: ShiftOverride] = [:] { didSet { persist() } }
    @Published var pattern: ShiftPattern = ShiftPattern() { didSet { persist() } }
    @Published var rules: [AlarmRule] = [] { didSet { persist() } }
    @Published var defaultTimes: [String: DayTime] = [
        ShiftType.morning.rawValue: DayTime(hour: 7, minute: 30),
        ShiftType.middle.rawValue: DayTime(hour: 10, minute: 0),
        ShiftType.closing.rawValue: DayTime(hour: 12, minute: 0)
    ] { didSet { persist() } }

    private let defaults = UserDefaults.standard
    private var isLoading = false

    private enum StorageKey {
        static let overrides = "mongle.overrides.v1"
        static let pattern = "mongle.pattern.v1"
        static let rules = "mongle.rules.v1"
        static let defaultTimes = "mongle.defaultTimes.v1"
    }

    init() {
        load()
    }

    // MARK: - 영속화

    private func load() {
        isLoading = true
        defer { isLoading = false }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970

        if let data = defaults.data(forKey: StorageKey.overrides),
           let value = try? decoder.decode([String: ShiftOverride].self, from: data) {
            overrides = value
        }
        if let data = defaults.data(forKey: StorageKey.pattern),
           let value = try? decoder.decode(ShiftPattern.self, from: data) {
            pattern = value
        }
        if let data = defaults.data(forKey: StorageKey.rules),
           let value = try? decoder.decode([AlarmRule].self, from: data) {
            rules = value
        }
        if let data = defaults.data(forKey: StorageKey.defaultTimes),
           let value = try? decoder.decode([String: DayTime].self, from: data) {
            defaultTimes = value
        }
    }

    private func persist() {
        guard !isLoading else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970

        if let data = try? encoder.encode(overrides) {
            defaults.set(data, forKey: StorageKey.overrides)
        }
        if let data = try? encoder.encode(pattern) {
            defaults.set(data, forKey: StorageKey.pattern)
        }
        if let data = try? encoder.encode(rules) {
            defaults.set(data, forKey: StorageKey.rules)
        }
        if let data = try? encoder.encode(defaultTimes) {
            defaults.set(data, forKey: StorageKey.defaultTimes)
        }
    }

    // MARK: - 기본 기상 시각

    func defaultTime(for shift: ShiftType) -> DayTime? {
        if shift == .off { return nil }
        return defaultTimes[shift.rawValue] ?? shift.defaultWakeTime
    }

    func setDefaultTime(_ time: DayTime, for shift: ShiftType) {
        defaultTimes[shift.rawValue] = time
    }

    // MARK: - 규칙 편집

    func addRule(_ rule: AlarmRule) {
        rules.append(rule)
    }

    func deleteRule(id: UUID) {
        rules.removeAll { $0.id == id }
    }

    func toggleRule(id: UUID) {
        guard let index = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[index].enabled.toggle()
    }

    // MARK: - 날짜별 예외 편집

    func setOverride(shift: ShiftType, customTime: DayTime?, for date: Date) {
        let key = DateKey.key(for: date)
        overrides[key] = ShiftOverride(dateKey: key, shift: shift, customTime: customTime)
    }

    func removeOverride(for date: Date) {
        overrides.removeValue(forKey: DateKey.key(for: date))
    }

    func override(for date: Date) -> ShiftOverride? {
        overrides[DateKey.key(for: date)]
    }

    // MARK: - 우선순위 계산 : 날짜별 예외 > 근무 패턴 > 요일 기본 알람

    func patternShift(for day: Date) -> ShiftType? {
        guard !pattern.sequence.isEmpty else { return nil }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: pattern.startDate)
        let target = calendar.startOfDay(for: day)
        let days = calendar.dateComponents([.day], from: start, to: target).day ?? 0
        let count = pattern.sequence.count
        let index = ((days % count) + count) % count
        return pattern.sequence[index]
    }

    func resolve(date: Date) -> ResolvedDay {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        let key = DateKey.key(for: day)

        var shift: ShiftType?
        var source = "설정 없음"
        var alarms: [ResolvedAlarm] = []

        if let override = overrides[key] {
            // 1순위 : 날짜별 예외
            shift = override.shift
            source = "날짜별 예외"
            alarms.append(contentsOf: resolveShiftAlarms(
                shift: override.shift,
                customTime: override.customTime,
                on: day,
                key: key,
                source: source
            ))
        } else if pattern.enabled && !pattern.sequence.isEmpty {
            // 2순위 : 근무 패턴
            shift = patternShift(for: day)
            source = "근무 패턴"
            if let shift = shift {
                alarms.append(contentsOf: resolveShiftAlarms(
                    shift: shift,
                    customTime: nil,
                    on: day,
                    key: key,
                    source: source
                ))
            }
        } else {
            // 3순위 : 요일 기본 알람
            let weekday = calendar.component(.weekday, from: day)
            let weekdayRules = rules.filter { $0.kind == .weekday && $0.weekday == weekday && $0.enabled }
            if !weekdayRules.isEmpty {
                source = "요일 기본 알람"
                for (index, rule) in weekdayRules.enumerated() {
                    let time = rule.time ?? DayTime(hour: 7, minute: 30)
                    alarms.append(makeAlarm(
                        key: key,
                        suffix: "weekday-\(index)",
                        time: time,
                        shift: nil,
                        source: source,
                        on: day,
                        note: rule.note
                    ))
                }
            }
        }

        // 날짜별 알람(.date)은 언제나 추가로 적용 (최우선 레이어)
        let dateRules = rules.filter { $0.kind == .date && $0.dateKey == key && $0.enabled }
        for (index, rule) in dateRules.enumerated() {
            let time = rule.time ?? DayTime(hour: 9, minute: 0)
            alarms.append(makeAlarm(
                key: key,
                suffix: "date-\(index)",
                time: time,
                shift: nil,
                source: "날짜별 알람",
                on: day,
                note: rule.note
            ))
        }

        alarms.sort { $0.time < $1.time }
        return ResolvedDay(date: day, shift: shift, source: source, alarms: alarms)
    }

    private func resolveShiftAlarms(
        shift: ShiftType,
        customTime: DayTime?,
        on day: Date,
        key: String,
        source: String
    ) -> [ResolvedAlarm] {
        // 이 날만 시각을 직접 정한 경우
        if let custom = customTime {
            return [makeAlarm(
                key: key,
                suffix: "custom",
                time: custom,
                shift: shift,
                source: source,
                on: day,
                note: nil
            )]
        }

        if shift == .off {
            return []
        }

        // 근무별 알람(.shift) 규칙이 있으면 그 규칙을 따릅니다.
        let shiftRules = rules.filter { $0.kind == .shift && $0.shift == shift }
        if !shiftRules.isEmpty {
            let enabledRules = shiftRules.filter { $0.enabled }
            if enabledRules.isEmpty {
                return []
            }
            var result: [ResolvedAlarm] = []
            for (index, rule) in enabledRules.enumerated() {
                if let time = rule.time ?? defaultTime(for: shift) {
                    result.append(makeAlarm(
                        key: key,
                        suffix: "shift-\(index)",
                        time: time,
                        shift: shift,
                        source: source,
                        on: day,
                        note: rule.note
                    ))
                }
            }
            return result
        }

        guard let time = defaultTime(for: shift) else { return [] }
        return [makeAlarm(
            key: key,
            suffix: "basic",
            time: time,
            shift: shift,
            source: source,
            on: day,
            note: nil
        )]
    }

    private func makeAlarm(
        key: String,
        suffix: String,
        time: DayTime,
        shift: ShiftType?,
        source: String,
        on day: Date,
        note: String?
    ) -> ResolvedAlarm {
        let calendar = Calendar.current
        var comps = calendar.dateComponents([.year, .month, .day], from: day)
        comps.hour = time.hour
        comps.minute = time.minute
        comps.second = 0
        let fireDate = calendar.date(from: comps) ?? day

        let title: String
        let body: String
        if let shift = shift {
            title = "몽글타임 · \(shift.label) 근무"
            let trimmed = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            body = trimmed.isEmpty ? shift.quote : "\(trimmed)\n\(shift.quote)"
        } else {
            title = "몽글타임 · 알람"
            let trimmed = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            body = trimmed.isEmpty ? "일어날 시간이야. 오늘도 천천히 시작하자." : trimmed
        }

        let identifier = "\(key)-\(suffix)-\(time.hour)\(time.minute)"
        return ResolvedAlarm(
            id: identifier,
            fireDate: fireDate,
            time: time,
            shift: shift,
            title: title,
            body: body,
            source: source
        )
    }

    // MARK: - 미리보기 · 예약용 목록

    func upcoming(days: Int, from startDate: Date = Date()) -> [ResolvedDay] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: startDate)
        var result: [ResolvedDay] = []
        for offset in 0..<days {
            if let day = calendar.date(byAdding: .day, value: offset, to: today) {
                result.append(resolve(date: day))
            }
        }
        return result
    }

    /// 지금 이후로 울릴 알람 목록 (기본 14일)
    func upcomingAlarms(days: Int = 14, from now: Date = Date()) -> [ResolvedAlarm] {
        var result: [ResolvedAlarm] = []
        for day in upcoming(days: days, from: now) {
            for alarm in day.alarms where alarm.fireDate > now {
                result.append(alarm)
            }
        }
        return result.sorted { $0.fireDate < $1.fireDate }
    }
}
