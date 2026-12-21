import Foundation
import UserNotifications
import AVFoundation
import SwiftUI
import CryptoKit

#if canImport(AlarmKit)
import AlarmKit
import ActivityKit
#endif

enum ScheduledChannel: String, Codable {
    case alarmKit
    case notification
}

struct ScheduledRecord: Codable {
    var identifier: String
    var uuid: String
    var fireDate: Date
    var channel: ScheduledChannel
}

#if canImport(AlarmKit)
@available(iOS 26.0, *)
struct MongleAlarmMetadata: AlarmMetadata {
    var title: String
}
#endif

/// 알람 예약 담당.
/// - iOS 26+ : AlarmKit(시스템 알람)으로 무음 모드·집중 모드에서도 확실히 울림 (권한 허용 시)
/// - 그 외 / AlarmKit 실패 : UNUserNotificationCenter 로컬 알림 fallback (chime.caf 커스텀 사운드)
/// - 테스트 알람 : 앱 안에서 AVAudioPlayer로 chime.mp3 재생 (무음 스위치 무시하는 playback 세션)
final class AlarmScheduler: NSObject, ObservableObject {

    @Published var authStatus: String = "권한 확인 전"
    @Published var notificationAuthorized: Bool = false
    @Published var alarmKitAuthorized: Bool = false
    @Published var scheduledCount: Int = 0
    @Published var lastError: String? = nil
    @Published var isRinging: Bool = false
    @Published var nowPlayingTitle: String = ""

    private var player: AVAudioPlayer?
    private let defaults = UserDefaults.standard
    private let scheduledKey = "mongle.scheduled.v1"
    private let dayCount = 14

    // MARK: - 시작 · 권한

    func bootstrap(store: AlarmStore) async {
        await refreshAuthorizationStatus()
        await reschedule(store: store)
    }

    func refreshAuthorizationStatus() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let notifOK = settings.authorizationStatus == .authorized
            || settings.authorizationStatus == .provisional
            || settings.authorizationStatus == .ephemeral
        notificationAuthorized = notifOK

        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let state = AlarmManager.shared.authorizationState
            alarmKitAuthorized = (state == .authorized)
            let alarmKitText: String
            switch state {
            case .authorized: alarmKitText = "허용"
            case .denied: alarmKitText = "거부"
            case .notDetermined: alarmKitText = "미결정"
            @unknown default: alarmKitText = "알 수 없음"
            }
            authStatus = "알림 \(notifOK ? "허용" : "미허용") · AlarmKit \(alarmKitText)"
            return
        }
        #endif

        authStatus = notifOK ? "알림 허용됨 · 기본 알림 방식" : "알림 권한 미허용"
    }

    func requestPermission() async {
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            notificationAuthorized = granted
        } catch {
            lastError = "알림 권한 요청 오류: \(error.localizedDescription)"
        }

        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            do {
                let state = try await AlarmManager.shared.requestAuthorization()
                alarmKitAuthorized = (state == .authorized)
            } catch {
                lastError = "AlarmKit 권한 요청 오류: \(error.localizedDescription)"
            }
        }
        #endif

        await refreshAuthorizationStatus()
    }

    // MARK: - 예약 (앞으로 14일)

    func reschedule(store: AlarmStore) async {
        let alarms = store.upcomingAlarms(days: dayCount)

        cancelAllScheduled()

        var records: [ScheduledRecord] = []
        var errors: [String] = []

        for alarm in alarms {
            let uuid = Self.stableUUID(for: alarm.id)
            var scheduled = false

            #if canImport(AlarmKit)
            if #available(iOS 26.0, *), alarmKitAuthorized {
                do {
                    try await scheduleWithAlarmKit(uuid: uuid, fireDate: alarm.fireDate, title: alarm.title)
                    records.append(ScheduledRecord(
                        identifier: alarm.id,
                        uuid: uuid.uuidString,
                        fireDate: alarm.fireDate,
                        channel: .alarmKit
                    ))
                    scheduled = true
                } catch {
                    errors.append("AlarmKit 예약 실패(\(alarm.title)): \(error.localizedDescription)")
                }
            }
            #endif

            if !scheduled {
                do {
                    try await scheduleWithNotification(
                        identifier: "mongle-\(alarm.id)",
                        fireDate: alarm.fireDate,
                        title: alarm.title,
                        body: alarm.body
                    )
                    records.append(ScheduledRecord(
                        identifier: alarm.id,
                        uuid: uuid.uuidString,
                        fireDate: alarm.fireDate,
                        channel: .notification
                    ))
                    scheduled = true
                } catch {
                    errors.append("알림 예약 실패(\(alarm.title)): \(error.localizedDescription)")
                }
            }
        }

        saveRecords(records)
        scheduledCount = records.count
        lastError = errors.first
    }

    private func cancelAllScheduled() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()

        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            // iOS 26 SDK: AlarmManager.shared.alarms 는 throwing 프로퍼티(get throws)
            let existingAlarms = (try? AlarmManager.shared.alarms) ?? []
            for alarm in existingAlarms {
                try? AlarmManager.shared.cancel(id: alarm.id)
            }
        }
        #endif

        saveRecords([])
    }

    // MARK: - AlarmKit (iOS 26+)

    #if canImport(AlarmKit)
    @available(iOS 26.0, *)
    private func scheduleWithAlarmKit(uuid: UUID, fireDate: Date, title: String) async throws {
        // AlarmPresentation.Alert(title:stopButton:...) 는 iOS 26.0부터 있는 초기화 메서드라
        // SDK 26.0~26.x 어디서든 컴파일되도록 이 형태를 사용합니다. (26.1+에서는 deprecation 경고만 나옴)
        let stopButton = AlarmButton(
            text: "그만",
            textColor: .white,
            systemImageName: "stop.circle"
        )
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: title),
            stopButton: stopButton
        )
        let presentation = AlarmPresentation(alert: alert)
        let metadata = MongleAlarmMetadata(title: title)
        let attributes = AlarmAttributes<MongleAlarmMetadata>(
            presentation: presentation,
            metadata: metadata,
            tintColor: Color(red: 1.0, green: 0.902, blue: 0.855)
        )
        let configuration = AlarmManager.AlarmConfiguration<MongleAlarmMetadata>(
            schedule: .fixed(fireDate),
            attributes: attributes,
            sound: .named("chime.caf")
        )
        _ = try await AlarmManager.shared.schedule(id: uuid, configuration: configuration)
    }
    #endif

    // MARK: - UNUserNotificationCenter fallback

    private func scheduleWithNotification(identifier: String, fireDate: Date, title: String, body: String) async throws {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if Bundle.main.url(forResource: "chime", withExtension: "caf") != nil {
            content.sound = UNNotificationSound(named: UNNotificationSoundName("chime.caf"))
        } else {
            content.sound = .default
        }

        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        try await UNUserNotificationCenter.current().add(request)
    }

    // MARK: - 테스트 알람 소리 (앱 내 AVAudioPlayer)

    func playTestAlarm(title: String) {
        stopTestAlarm()

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.duckOthers])
            try session.setActive(true)
        } catch {
            lastError = "오디오 세션 오류: \(error.localizedDescription)"
        }

        guard let url = Bundle.main.url(forResource: "chime", withExtension: "mp3") else {
            lastError = "chime.mp3 파일을 앱 번들에서 찾지 못했어요"
            return
        }

        do {
            let newPlayer = try AVAudioPlayer(contentsOf: url)
            newPlayer.numberOfLoops = 3
            newPlayer.volume = 1.0
            newPlayer.prepareToPlay()
            newPlayer.play()
            player = newPlayer
            isRinging = true
            nowPlayingTitle = title
        } catch {
            lastError = "알람음 재생 오류: \(error.localizedDescription)"
        }
    }

    func stopTestAlarm() {
        player?.stop()
        player = nil
        isRinging = false
        nowPlayingTitle = ""
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    // MARK: - 저장

    private func loadRecords() -> [ScheduledRecord] {
        guard let data = defaults.data(forKey: scheduledKey),
              let records = try? JSONDecoder().decode([ScheduledRecord].self, from: data) else {
            return []
        }
        return records
    }

    private func saveRecords(_ records: [ScheduledRecord]) {
        if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: scheduledKey)
        }
    }

    /// 같은 알람 id면 매번 같은 UUID가 나오도록 SHA-256으로 결정적 UUID 생성
    static func stableUUID(for identifier: String) -> UUID {
        let digest = SHA256.hash(data: Data(identifier.utf8))
        var bytes = Array(digest.prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        let tuple: uuid_t = (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        )
        return UUID(uuid: tuple)
    }
}
