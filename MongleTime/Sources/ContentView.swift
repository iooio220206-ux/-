import SwiftUI
import UIKit
import Combine

// MARK: - 팔레트 (퓨어 화이트 기반)

enum MongleTheme {
    static let white = Color(hex: 0xFFFFFF)
    static let background = Color(hex: 0xF7F7FA)
    static let peach = Color(hex: 0xFFE6DA)      // 오전
    static let butter = Color(hex: 0xFFF3C4)     // 마감
    static let lavender = Color(hex: 0xEEE9FF)   // 중간
    static let sky = Color(hex: 0xE3F3FC)        // 휴무
    static let ink = Color(hex: 0x2A2633)        // 코코아 잉크

    static func tint(for shift: ShiftType) -> Color {
        switch shift {
        case .morning: return peach
        case .middle: return lavender
        case .closing: return butter
        case .off: return sky
        }
    }
}

extension Color {
    init(hex: UInt, alpha: Double = 1.0) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

// MARK: - 공용 도우미

enum MongleAssets {
    /// 번들에 들어 있는 PNG를 이름으로 불러옵니다. (mascot_sleepy / mascot_ring)
    static func image(_ name: String) -> UIImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png") else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}

func dateFrom(time: DayTime, on day: Date = Date()) -> Date {
    var comps = Calendar.current.dateComponents([.year, .month, .day], from: day)
    comps.hour = time.hour
    comps.minute = time.minute
    comps.second = 0
    return Calendar.current.date(from: comps) ?? day
}

func timeFrom(date: Date) -> DayTime {
    let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
    return DayTime(hour: comps.hour ?? 7, minute: comps.minute ?? 30)
}

func monthDayText(_ date: Date) -> String {
    let comps = Calendar.current.dateComponents([.month, .day], from: date)
    return "\(comps.month ?? 0)월 \(comps.day ?? 0)일"
}

// MARK: - 4탭 루트

struct ContentView: View {
    @EnvironmentObject var store: AlarmStore
    @EnvironmentObject var scheduler: AlarmScheduler

    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("홈", systemImage: "house.fill") }

            NavigationStack { CalendarView() }
                .tabItem { Label("캘린더", systemImage: "calendar") }

            NavigationStack { AlarmsView() }
                .tabItem { Label("알람", systemImage: "alarm.fill") }

            NavigationStack { SettingsView() }
                .tabItem { Label("설정", systemImage: "gearshape.fill") }
        }
        .tint(MongleTheme.ink)
        .preferredColorScheme(.light)
        .task {
            await scheduler.bootstrap(store: store)
        }
        .onChange(of: store.rules) { _, _ in rescheduleSoon() }
        .onChange(of: store.pattern) { _, _ in rescheduleSoon() }
        .onChange(of: store.overrides) { _, _ in rescheduleSoon() }
        .onChange(of: store.defaultTimes) { _, _ in rescheduleSoon() }
    }

    private func rescheduleSoon() {
        Task { await scheduler.reschedule(store: store) }
    }
}

// MARK: - 1. 홈 (3초 확인 · 테스트 알람)

struct HomeView: View {
    @EnvironmentObject var store: AlarmStore
    @EnvironmentObject var scheduler: AlarmScheduler

    @State private var countdown: Int? = nil
    @State private var testQuote: String? = nil
    @State private var testShift: ShiftType? = nil

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        let now = Date()
        let today = store.resolve(date: now)
        let tomorrowDate = Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now
        let tomorrow = store.resolve(date: tomorrowDate)

        ScrollView {
            VStack(spacing: 16) {
                header
                heroCard(today: today)

                if scheduler.isRinging {
                    ringingBanner
                }

                tomorrowCard(tomorrow, date: tomorrowDate)
                testCard(today: today)
                permissionCard
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(MongleTheme.background.ignoresSafeArea())
        .onReceive(ticker) { _ in tick() }
    }

    private var header: some View {
        VStack(spacing: 6) {
            Text("몽글타임")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .foregroundStyle(MongleTheme.ink)
            Text("오늘 근무도 고생했어. 내일은 내가 깨워줄게.")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(MongleTheme.ink.opacity(0.65))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    private func heroCard(today: ResolvedDay) -> some View {
        VStack(spacing: 12) {
            if let image = MongleAssets.image(scheduler.isRinging ? "mascot_ring" : "mascot_sleepy") {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 168, height: 168)
                    .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
            }

            HStack(spacing: 8) {
                Text("\(monthDayText(Date())) \(DateKey.weekdayName(DateKey.weekday(of: Date())))요일")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(MongleTheme.ink.opacity(0.55))
                if let shift = today.shift {
                    Label(shift.label, systemImage: shift.symbolName)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(MongleTheme.tint(for: shift))
                        .foregroundStyle(MongleTheme.ink)
                        .clipShape(Capsule())
                }
            }

            if let time = today.wakeTime {
                Text(time.formatted)
                    .font(.system(size: 54, weight: .heavy, design: .rounded))
                    .foregroundStyle(MongleTheme.ink)
                Text("내가 깨워줄게")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(MongleTheme.ink.opacity(0.55))
            } else {
                Text(today.shift == .off ? "푹 쉬는 날" : "알람 없는 날")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundStyle(MongleTheme.ink)
                Text(today.shift == .off ? "오늘은 알람 없이 푹 자" : "오늘은 알람 설정이 없어")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(MongleTheme.ink.opacity(0.55))
            }

            Text(today.alarms.first?.body ?? today.shift?.quote ?? "알람을 추가하면 내가 깨워줄게.")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(MongleTheme.ink.opacity(0.8))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text("우선순위 · \(today.source)")
                .font(.caption2)
                .foregroundStyle(MongleTheme.ink.opacity(0.45))
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(MongleTheme.white)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: MongleTheme.ink.opacity(0.06), radius: 14, y: 6)
    }

    private var ringingBanner: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "bell.badge.fill")
                Text(scheduler.nowPlayingTitle.isEmpty ? "알람 울리는 중" : scheduler.nowPlayingTitle)
            }
            .font(.system(size: 16, weight: .heavy, design: .rounded))
            .foregroundStyle(MongleTheme.ink)

            if let shift = testShift {
                Text(shift.label)
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(MongleTheme.tint(for: shift))
                    .clipShape(Capsule())
                    .foregroundStyle(MongleTheme.ink)
            }

            Text(testQuote ?? "일어날 시간이야.")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(MongleTheme.ink.opacity(0.8))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(MongleTheme.peach)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func tomorrowCard(_ tomorrow: ResolvedDay, date: Date) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("내일 알람")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(MongleTheme.ink.opacity(0.5))
                Text(tomorrowTitle(tomorrow))
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundStyle(MongleTheme.ink)
                Text("\(monthDayText(date)) \(DateKey.weekdayName(DateKey.weekday(of: date)))요일 · \(tomorrow.source)")
                    .font(.caption)
                    .foregroundStyle(MongleTheme.ink.opacity(0.5))
            }
            Spacer()
            if let shift = tomorrow.shift {
                Text(shift.label)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(MongleTheme.tint(for: shift))
                    .foregroundStyle(MongleTheme.ink)
                    .clipShape(Capsule())
            }
        }
        .padding(18)
        .background(MongleTheme.white)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func tomorrowTitle(_ tomorrow: ResolvedDay) -> String {
        if let time = tomorrow.wakeTime {
            return "\(time.formatted)에 깨워줄게"
        }
        if tomorrow.shift == .off {
            return "알람 없이 푹 자"
        }
        return "알람 없음"
    }

    private func testCard(today: ResolvedDay) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("3초 확인 · 테스트 알람")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(MongleTheme.ink)
            Text("3초 뒤에 진짜 알람음(chime)이 울려요. 오늘 기상 멘트로 바로 확인해 보세요.")
                .font(.caption)
                .foregroundStyle(MongleTheme.ink.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)

            Button {
                if scheduler.isRinging {
                    scheduler.stopTestAlarm()
                    testQuote = nil
                    testShift = nil
                } else if countdown == nil {
                    testQuote = today.alarms.first?.body ?? (today.shift?.quote ?? "일어날 시간이야. 오늘도 천천히 시작하자.")
                    testShift = today.shift
                    countdown = 3
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: scheduler.isRinging ? "stop.circle.fill" : "bell.and.waves.left.and.right.fill")
                    Text(testButtonTitle)
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(scheduler.isRinging ? MongleTheme.peach : MongleTheme.lavender)
                .foregroundStyle(MongleTheme.ink)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(MongleTheme.white)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var testButtonTitle: String {
        if scheduler.isRinging { return "테스트 알람 멈추기" }
        if let current = countdown { return "\(current)초 뒤 알람이 울려요…" }
        return "3초 뒤 테스트 알람 울려보기"
    }

    private var permissionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("알람 권한 · 예약")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(MongleTheme.ink)
            Text(scheduler.authStatus)
                .font(.subheadline)
                .foregroundStyle(MongleTheme.ink.opacity(0.7))

            HStack(spacing: 10) {
                Button {
                    Task {
                        await scheduler.requestPermission()
                        await scheduler.reschedule(store: store)
                    }
                } label: {
                    Text("권한 요청")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(MongleTheme.sky)
                        .foregroundStyle(MongleTheme.ink)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    Task { await scheduler.reschedule(store: store) }
                } label: {
                    Text("알람 다시 예약")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(MongleTheme.butter)
                        .foregroundStyle(MongleTheme.ink)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            Text("앞으로 14일 · 예약된 알람 \(scheduler.scheduledCount)개")
                .font(.caption)
                .foregroundStyle(MongleTheme.ink.opacity(0.5))

            if let error = scheduler.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Color(hex: 0xB23A3A))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(MongleTheme.white)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func tick() {
        guard let current = countdown else { return }
        if current > 1 {
            countdown = current - 1
        } else {
            countdown = nil
            let today = store.resolve(date: Date())
            if testQuote == nil {
                testQuote = today.alarms.first?.body ?? (today.shift?.quote ?? "일어날 시간이야. 오늘도 천천히 시작하자.")
                testShift = today.shift
            }
            scheduler.playTestAlarm(title: "몽글타임 · 3초 테스트 알람")
        }
    }
}

// MARK: - 2. 캘린더 (날짜별 터치 변경)

struct CalendarView: View {
    @EnvironmentObject var store: AlarmStore

    @State private var monthAnchor: Date = Calendar.current.startOfDay(for: Date())
    @State private var selectedDate: Date = Calendar.current.startOfDay(for: Date())

    private let cal: Calendar = {
        var calendar = Calendar.current
        calendar.firstWeekday = 1
        return calendar
    }()

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
    private let weekdaySymbols = ["일", "월", "화", "수", "목", "금", "토"]

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                monthHeader
                weekdayHeader
                monthGrid
                legend
                detailCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(MongleTheme.background.ignoresSafeArea())
        .navigationTitle("캘린더")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var monthDate: Date {
        var comps = cal.dateComponents([.year, .month], from: monthAnchor)
        comps.day = 1
        return cal.date(from: comps) ?? monthAnchor
    }

    private var monthTitle: String {
        let year = cal.component(.year, from: monthDate)
        let month = cal.component(.month, from: monthDate)
        return "\(year)년 \(month)월"
    }

    private var monthDays: [Date?] {
        guard let range = cal.range(of: .day, in: .month, for: monthDate) else { return [] }
        let leading = max(0, cal.component(.weekday, from: monthDate) - 1)
        var cells: [Date?] = Array(repeating: nil as Date?, count: leading)
        for day in range {
            var comps = cal.dateComponents([.year, .month], from: monthDate)
            comps.day = day
            cells.append(cal.date(from: comps))
        }
        while cells.count % 7 != 0 {
            cells.append(nil)
        }
        return cells
    }

    private var monthHeader: some View {
        HStack {
            Button {
                shiftMonth(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .bold))
                    .frame(width: 40, height: 40)
                    .background(MongleTheme.white)
                    .clipShape(Circle())
                    .foregroundStyle(MongleTheme.ink)
            }
            .buttonStyle(.plain)

            Spacer()

            VStack(spacing: 2) {
                Text(monthTitle)
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundStyle(MongleTheme.ink)
                Text("날짜를 누르면 그날 근무·시각을 바꿀 수 있어요")
                    .font(.caption2)
                    .foregroundStyle(MongleTheme.ink.opacity(0.5))
            }

            Spacer()

            Button {
                shiftMonth(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 17, weight: .bold))
                    .frame(width: 40, height: 40)
                    .background(MongleTheme.white)
                    .clipShape(Circle())
                    .foregroundStyle(MongleTheme.ink)
            }
            .buttonStyle(.plain)
        }
    }

    private var weekdayHeader: some View {
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(weekdaySymbols, id: \.self) { symbol in
                Text(symbol)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(symbol == "일" ? Color(hex: 0xC25B5B) : MongleTheme.ink.opacity(0.55))
            }
        }
    }

    private var monthGrid: some View {
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(Array(monthDays.enumerated()), id: \.offset) { _, date in
                if let date = date {
                    dayCell(date)
                } else {
                    Color.clear.frame(height: 58)
                }
            }
        }
    }

    private func dayCell(_ date: Date) -> some View {
        let resolution = store.resolve(date: date)
        let isSelected = cal.isDate(date, inSameDayAs: selectedDate)
        let isToday = cal.isDateInToday(date)
        let hasOverride = store.override(for: date) != nil
        let dayNumber = cal.component(.day, from: date)
        let background: Color = resolution.shift.map { MongleTheme.tint(for: $0) } ?? MongleTheme.white

        return Button {
            selectedDate = date
        } label: {
            VStack(spacing: 2) {
                Text("\(dayNumber)")
                    .font(.system(size: 15, weight: isToday ? .heavy : .semibold, design: .rounded))
                    .foregroundStyle(MongleTheme.ink)

                if let shift = resolution.shift {
                    Text(shift.label)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(MongleTheme.ink.opacity(0.75))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else if resolution.hasAlarm {
                    Text("알람")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(MongleTheme.ink.opacity(0.75))
                } else {
                    Text(" ")
                        .font(.system(size: 10))
                }

                Circle()
                    .fill(MongleTheme.ink)
                    .frame(width: 4, height: 4)
                    .opacity(resolution.hasAlarm ? 0.75 : 0)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(
                        isSelected ? MongleTheme.ink : (isToday ? MongleTheme.ink.opacity(0.35) : Color.clear),
                        lineWidth: isSelected ? 2 : 1
                    )
            )
            .overlay(alignment: .topTrailing) {
                if hasOverride {
                    Circle()
                        .fill(Color(hex: 0xB45A2E))
                        .frame(width: 6, height: 6)
                        .padding(5)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var legend: some View {
        HStack(spacing: 12) {
            ForEach(ShiftType.allCases) { shift in
                HStack(spacing: 4) {
                    Circle()
                        .fill(MongleTheme.tint(for: shift))
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(MongleTheme.ink.opacity(0.15), lineWidth: 1))
                    Text(shift.label)
                        .font(.caption2)
                        .foregroundStyle(MongleTheme.ink.opacity(0.65))
                }
            }
            Spacer()
            HStack(spacing: 4) {
                Circle()
                    .fill(Color(hex: 0xB45A2E))
                    .frame(width: 6, height: 6)
                Text("날짜 예외")
                    .font(.caption2)
                    .foregroundStyle(MongleTheme.ink.opacity(0.65))
            }
        }
        .padding(.horizontal, 4)
    }

    private var detailCard: some View {
        let date = selectedDate
        let resolution = store.resolve(date: date)
        let override = store.override(for: date)
        let weekday = DateKey.weekdayName(DateKey.weekday(of: date))

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("\(monthDayText(date)) (\(weekday))")
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundStyle(MongleTheme.ink)
                Spacer()
                Text(resolution.source)
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(MongleTheme.background)
                    .clipShape(Capsule())
                    .foregroundStyle(MongleTheme.ink.opacity(0.7))
            }

            Text(resolution.hasAlarm ? "깨울 시각 \(resolution.alarms.map { $0.time.formatted }.joined(separator: ", "))" : "알람 없음")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(MongleTheme.ink)

            Text(resolution.alarms.first?.body ?? resolution.shift?.quote ?? "이 날은 알람이 없어요.")
                .font(.subheadline)
                .foregroundStyle(MongleTheme.ink.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)

            Text(override == nil ? "아래에서 근무를 누르면 이 날만 날짜별 예외로 바뀌어요." : "날짜별 예외 적용 중 · 다시 누르면 예외가 지워져요.")
                .font(.caption)
                .foregroundStyle(MongleTheme.ink.opacity(0.5))

            HStack(spacing: 8) {
                ForEach(ShiftType.allCases) { shift in
                    shiftButton(shift, override: override, date: date)
                }
            }

            if let override = override {
                Toggle("이 날만 시각 바꾸기", isOn: Binding(
                    get: { override.customTime != nil },
                    set: { isOn in
                        let newTime: DayTime? = isOn
                            ? (store.defaultTime(for: override.shift) ?? DayTime(hour: 9, minute: 0))
                            : nil
                        store.setOverride(shift: override.shift, customTime: newTime, for: date)
                    }
                ))
                .font(.subheadline)
                .tint(MongleTheme.ink)

                if let custom = override.customTime {
                    DatePicker(
                        "깨울 시각",
                        selection: Binding(
                            get: { dateFrom(time: custom, on: date) },
                            set: { newDate in
                                store.setOverride(shift: override.shift, customTime: timeFrom(date: newDate), for: date)
                            }
                        ),
                        displayedComponents: .hourAndMinute
                    )
                    .font(.subheadline)
                }

                Button {
                    store.removeOverride(for: date)
                } label: {
                    Text("날짜별 예외 삭제")
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(MongleTheme.background)
                        .foregroundStyle(Color(hex: 0xB23A3A))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(MongleTheme.white)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func shiftButton(_ shift: ShiftType, override: ShiftOverride?, date: Date) -> some View {
        let isSelected = override?.shift == shift
        return Button {
            if isSelected {
                store.removeOverride(for: date)
            } else {
                store.setOverride(shift: shift, customTime: nil, for: date)
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: shift.symbolName)
                    .font(.system(size: 16, weight: .bold))
                Text(shift.label)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(isSelected ? MongleTheme.tint(for: shift) : MongleTheme.background)
            .foregroundStyle(MongleTheme.ink)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isSelected ? MongleTheme.ink.opacity(0.6) : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }

    private func shiftMonth(_ delta: Int) {
        if let newDate = cal.date(byAdding: .month, value: delta, to: monthDate) {
            monthAnchor = newDate
        }
    }
}

// MARK: - 3. 알람 (요일별 · 근무별 · 날짜별 추가·토글·삭제)

struct AlarmsView: View {
    @EnvironmentObject var store: AlarmStore
    @State private var showEditor = false

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("우선순위 · 날짜별 예외 > 근무 패턴 > 요일 기본 알람")
                        .font(.caption.bold())
                        .foregroundStyle(MongleTheme.ink)
                    Text("요일별·근무별·날짜별 알람을 추가하고 켜고 끌 수 있어요.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            ruleSection(title: "날짜별 알람 (최우선)", kind: .date)
            ruleSection(title: "근무별 알람 (근무 패턴에 적용)", kind: .shift)
            ruleSection(title: "요일별 기본 알람 (최하위)", kind: .weekday)

            if store.rules.isEmpty {
                Section {
                    Text("아직 추가한 알람이 없어요. 아래 ‘알람 추가’ 또는 오른쪽 위 + 를 눌러 보세요.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button {
                    showEditor = true
                } label: {
                    Label("알람 추가", systemImage: "plus.circle.fill")
                        .font(.subheadline.bold())
                        .foregroundStyle(MongleTheme.ink)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(MongleTheme.background.ignoresSafeArea())
        .navigationTitle("알람")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showEditor = true
                } label: {
                    Image(systemName: "plus")
                        .foregroundStyle(MongleTheme.ink)
                }
            }
        }
        .sheet(isPresented: $showEditor) {
            AddAlarmSheet()
                .environmentObject(store)
        }
    }

    @ViewBuilder
    private func ruleSection(title: String, kind: AlarmRuleKind) -> some View {
        let items = store.rules.filter { $0.kind == kind }
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { rule in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(MongleTheme.ink)
                            if !rule.note.isEmpty {
                                Text(rule.note)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { rule.enabled },
                            set: { _ in store.toggleRule(id: rule.id) }
                        ))
                        .labelsHidden()
                        .tint(MongleTheme.ink)
                        Button(role: .destructive) {
                            store.deleteRule(id: rule.id)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }
}

struct AddAlarmSheet: View {
    @EnvironmentObject var store: AlarmStore
    @Environment(\.dismiss) private var dismiss

    @State private var kind: AlarmRuleKind = .weekday
    @State private var weekday: Int = 2
    @State private var shift: ShiftType = .morning
    @State private var date: Date = Date()
    @State private var time: Date = Calendar.current.date(from: DateComponents(hour: 7, minute: 30)) ?? Date()
    @State private var note: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("알람 종류") {
                    Picker("종류", selection: $kind) {
                        ForEach(AlarmRuleKind.allCases) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    if kind == .weekday {
                        Picker("요일", selection: $weekday) {
                            ForEach(1..<8, id: \.self) { value in
                                Text("\(DateKey.weekdayName(value))요일").tag(value)
                            }
                        }
                    } else if kind == .shift {
                        Picker("근무", selection: $shift) {
                            ForEach(ShiftType.allCases) { item in
                                Text(item.label).tag(item)
                            }
                        }
                    } else {
                        DatePicker("날짜", selection: $date, displayedComponents: .date)
                    }
                }

                Section("시각") {
                    DatePicker("깨울 시각", selection: $time, displayedComponents: .hourAndMinute)
                    TextField("메모 (선택, 예: 스케줄 변경)", text: $note)
                }

                Section {
                    Text(kind.explanation)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Button {
                        save()
                    } label: {
                        Text("이 알람 추가하기")
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity)
                            .foregroundStyle(MongleTheme.ink)
                    }
                }
            }
            .navigationTitle("알람 추가")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
            }
        }
    }

    private func save() {
        let selectedTime = timeFrom(date: time)
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var newRule = AlarmRule(kind: kind, time: selectedTime, note: trimmedNote)
        switch kind {
        case .weekday:
            newRule.weekday = weekday
        case .shift:
            newRule.shift = shift
        case .date:
            newRule.dateKey = DateKey.key(for: date)
        }
        store.addRule(newRule)
        dismiss()
    }
}

// MARK: - 4. 설정 (근무 패턴 · 기본 시각 · 권한 상태)

struct SettingsView: View {
    @EnvironmentObject var store: AlarmStore
    @EnvironmentObject var scheduler: AlarmScheduler

    var body: some View {
        Form {
            Section("우선순위") {
                Text("날짜별 예외  >  근무 패턴  >  요일 기본 알람")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(MongleTheme.ink)
                Text("같은 날에 여러 설정이 겹치면 앞쪽 규칙이 이겨요.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("근무 패턴") {
                Toggle("근무 패턴 사용", isOn: $store.pattern.enabled)
                    .tint(MongleTheme.ink)
                DatePicker("패턴 1일차 날짜", selection: $store.pattern.startDate, displayedComponents: .date)

                ForEach(Array(store.pattern.sequence.enumerated()), id: \.offset) { index, _ in
                    HStack {
                        Text("\(index + 1)일차")
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 54, alignment: .leading)
                        Picker("근무", selection: Binding(
                            get: { index < store.pattern.sequence.count ? store.pattern.sequence[index] : .off },
                            set: { newValue in
                                if index < store.pattern.sequence.count {
                                    store.pattern.sequence[index] = newValue
                                }
                            }
                        )) {
                            ForEach(ShiftType.allCases) { item in
                                Text(item.label).tag(item)
                            }
                        }
                        .labelsHidden()
                        Spacer()
                        Text(patternDateLabel(index))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .onDelete { offsets in
                    store.pattern.sequence.remove(atOffsets: offsets)
                }

                Button {
                    store.pattern.sequence.append(.off)
                } label: {
                    Label("주기 하루 추가", systemImage: "plus.circle")
                }
            }

            Section("기본 기상 시각 (임시)") {
                ForEach(ShiftType.allCases) { item in
                    if let time = store.defaultTime(for: item) {
                        DatePicker("\(item.label) 근무", selection: Binding(
                            get: { dateFrom(time: time) },
                            set: { store.setDefaultTime(timeFrom(date: $0), for: item) }
                        ), displayedComponents: .hourAndMinute)
                    } else {
                        HStack {
                            Text("\(item.label)")
                            Spacer()
                            Text("알람 없음")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("알람 권한 · 예약") {
                Text(scheduler.authStatus)
                    .font(.subheadline)
                    .foregroundStyle(MongleTheme.ink)
                Button {
                    Task {
                        await scheduler.requestPermission()
                        await scheduler.reschedule(store: store)
                    }
                } label: {
                    Label("알람 권한 요청하기", systemImage: "bell.badge")
                }
                Button {
                    Task { await scheduler.reschedule(store: store) }
                } label: {
                    Label("지금 알람 다시 예약하기", systemImage: "arrow.clockwise")
                }
                Text("앞으로 14일 · 예약된 알람 \(scheduler.scheduledCount)개")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let error = scheduler.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(Color(hex: 0xB23A3A))
                }
            }

            Section("미리보기 (앞으로 8일)") {
                ForEach(store.upcoming(days: 8), id: \.date) { day in
                    previewRow(day)
                }
            }

            Section("앱 정보") {
                HStack {
                    Text("이름")
                    Spacer()
                    Text("몽글타임 (MongleTime)")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("번들 ID")
                    Spacer()
                    Text("com.parkjuseog.mongletime")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("지원 버전")
                    Spacer()
                    Text("iOS 17.0+ · AlarmKit iOS 26+")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(MongleTheme.background.ignoresSafeArea())
        .navigationTitle("설정")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func patternDateLabel(_ index: Int) -> String {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: store.pattern.startDate)
        guard let date = calendar.date(byAdding: .day, value: index, to: start) else { return "" }
        return "\(monthDayText(date)) (\(DateKey.weekdayName(DateKey.weekday(of: date))))"
    }

    private func previewRow(_ day: ResolvedDay) -> some View {
        let weekday = DateKey.weekdayName(DateKey.weekday(of: day.date))
        return HStack(spacing: 8) {
            Text("\(monthDayText(day.date)) (\(weekday))")
                .font(.caption.weight(.semibold))
                .frame(width: 96, alignment: .leading)
                .foregroundStyle(MongleTheme.ink)

            if let shift = day.shift {
                Text(shift.label)
                    .font(.caption.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(MongleTheme.tint(for: shift))
                    .clipShape(Capsule())
                    .foregroundStyle(MongleTheme.ink)
            } else {
                Text("요일 알람")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(day.hasAlarm ? day.alarms.map { $0.time.formatted }.joined(separator: ", ") : "알람 없음")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
