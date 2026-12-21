import Foundation

// MARK: - 근무 유형 (오전 / 중간 / 마감 / 휴무)

enum ShiftType: String, CaseIterable, Codable, Identifiable {
    case morning
    case middle
    case closing
    case off

    var id: String { rawValue }

    /// 화면에 표시되는 근무 이름. 항상 오전 / 중간 / 마감 / 휴무만 사용합니다.
    var label: String {
        switch self {
        case .morning: return "오전"
        case .middle: return "중간"
        case .closing: return "마감"
        case .off: return "휴무"
        }
    }

    /// 기상 멘트
    var quote: String {
        switch self {
        case .morning:
            return "좋은 아침이야. 오늘 오전 근무도 무리하지 말고, 따뜻한 거 한 잔 마시고 가자."
        case .middle:
            return "천천히 일어나도 돼. 든든하게 먹고 중간 근무 여유 있게 가자."
        case .closing:
            return "오늘 마감 근무 화이팅! 늦게까지 고생 많으니까 힘내."
        case .off:
            return "오늘은 알람 없이 푹 쉬는 날이야. 일어나고 싶을 때 일어나."
        }
    }

    var symbolName: String {
        switch self {
        case .morning: return "sunrise.fill"
        case .middle: return "sun.max.fill"
        case .closing: return "moon.stars.fill"
        case .off: return "bed.double.fill"
        }
    }

    /// 임시 기본 기상 시각 — 오전 07:30 / 중간 10:00 / 마감 12:00 / 휴무 없음
    var defaultWakeTime: DayTime? {
        switch self {
        case .morning: return DayTime(hour: 7, minute: 30)
        case .middle: return DayTime(hour: 10, minute: 0)
        case .closing: return DayTime(hour: 12, minute: 0)
        case .off: return nil
        }
    }
}

// MARK: - 시각 (시/분)

struct DayTime: Codable, Hashable, Comparable {
    var hour: Int
    var minute: Int

    init(hour: Int, minute: Int) {
        self.hour = max(0, min(23, hour))
        self.minute = max(0, min(59, minute))
    }

    var formatted: String {
        String(format: "%02d:%02d", hour, minute)
    }

    var totalMinutes: Int { hour * 60 + minute }

    static func < (lhs: DayTime, rhs: DayTime) -> Bool {
        lhs.totalMinutes < rhs.totalMinutes
    }
}

// MARK: - 날짜별 예외 (최우선 순위)

struct ShiftOverride: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var dateKey: String          // yyyy-MM-dd
    var shift: ShiftType
    var customTime: DayTime? = nil   // nil이면 그 근무의 기본/근무별 시각 사용
}

// MARK: - 알람 규칙 (날짜별 / 근무별 / 요일별)

enum AlarmRuleKind: String, CaseIterable, Codable, Identifiable {
    case date
    case shift
    case weekday

    var id: String { rawValue }

    var label: String {
        switch self {
        case .date: return "날짜별"
        case .shift: return "근무별"
        case .weekday: return "요일별"
        }
    }

    var explanation: String {
        switch self {
        case .date:
            return "특정 날짜 하루만 울리는 알람이에요. 다른 어떤 설정보다 먼저 적용돼요."
        case .shift:
            return "그 근무인 날에 울릴 시각을 정해요. 끄면 그 근무 날엔 알람이 울리지 않아요."
        case .weekday:
            return "근무 패턴이 꺼져 있을 때 요일 기준으로 울리는 기본 알람이에요."
        }
    }
}

struct AlarmRule: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var kind: AlarmRuleKind
    var enabled: Bool = true
    var weekday: Int? = nil      // 1 = 일요일 ... 7 = 토요일 (Calendar 기준)
    var shift: ShiftType? = nil  // .shift 규칙에서 대상 근무
    var dateKey: String? = nil   // .date 규칙에서 대상 날짜 (yyyy-MM-dd)
    var time: DayTime? = nil     // nil이면 그 근무의 기본 시각 사용
    var note: String = ""

    var title: String {
        switch kind {
        case .date:
            let day = dateKey.map { DateKey.displayString(for: $0) } ?? "날짜 미지정"
            let t = time?.formatted ?? "09:00"
            return "\(day) \(t)"
        case .shift:
            let s = shift?.label ?? "근무"
            let t = time?.formatted ?? "기본 시각"
            return "\(s) 근무 · \(t)"
        case .weekday:
            let w = DateKey.weekdayName(weekday ?? 1)
            let t = time?.formatted ?? "07:30"
            return "매주 \(w)요일 · \(t)"
        }
    }
}

// MARK: - 근무 패턴 (순환)

struct ShiftPattern: Codable, Equatable {
    var enabled: Bool = true
    var startDate: Date = Date()
    var sequence: [ShiftType] = [.morning, .morning, .middle, .middle, .closing, .closing, .off, .off]
}

// MARK: - 계산 결과

struct ResolvedAlarm: Identifiable, Hashable {
    var id: String
    var fireDate: Date
    var time: DayTime
    var shift: ShiftType?
    var title: String
    var body: String
    var source: String
}

struct ResolvedDay {
    var date: Date
    var shift: ShiftType?
    var source: String
    var alarms: [ResolvedAlarm]

    var wakeTime: DayTime? { alarms.first?.time }
    var hasAlarm: Bool { !alarms.isEmpty }
}

// MARK: - 날짜 키 도우미

enum DateKey {
    static func key(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    static func date(from key: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: key)
    }

    /// Calendar 기준 요일 (1 = 일요일 ... 7 = 토요일)
    static func weekday(of date: Date) -> Int {
        Calendar.current.component(.weekday, from: date)
    }

    static func weekdayName(_ weekday: Int) -> String {
        let names = ["일", "월", "화", "수", "목", "금", "토"]
        let index = max(0, min(6, weekday - 1))
        return names[index]
    }

    static func displayString(for key: String) -> String {
        guard let date = date(from: key) else { return key }
        let comps = Calendar.current.dateComponents([.month, .day], from: date)
        return "\(comps.month ?? 0)월 \(comps.day ?? 0)일"
    }
}
