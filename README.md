# 몽글타임 (MongleTime) — 교대근무 기상 알람 iOS 앱

> 오늘 근무도 고생했어. 내일은 내가 깨워줄게.

교대근무(오전 / 중간 / 마감 / 휴무) 일정에 맞춰 기상 알람을 예약해 주는 iPhone 앱입니다.
이 저장소는 **GitHub Actions의 macOS 러너에서 서명 없는 `.ipa`를 자동으로 빌드**합니다.
(작성: 두콩 · AI 팀 합작 프로젝트)

## 앱 기능

- 근무 유형: **오전 / 중간 / 마감 / 휴무**
- 기본 기상 시각(임시): 오전 `07:30` · 중간 `10:00` · 마감 `12:00` · 휴무 없음 (설정 탭에서 변경 가능)
- 우선순위 규칙: **날짜별 예외 > 근무 패턴 > 요일 기본 알람**
- **4개 탭**
  1. **홈** — 오늘/내일 알람 3초 확인, 3초 뒤 테스트 알람(chime.mp3 재생), 권한 상태, 예약 알람 수
  2. **캘린더** — 달력 날짜를 터치해 그날만 근무(오전/중간/마감/휴무)나 기상 시각 변경 (날짜별 예외)
  3. **알람** — 요일별 · 근무별 · 날짜별 알람 추가 · 토글 · 삭제
  4. **설정** — 근무 패턴(순환 주기·시작일), 기본 기상 시각, 권한 상태, 미리보기
- 디자인 팔레트(퓨어 화이트 기반): `#FFFFFF` `#F7F7FA` `#FFE6DA`(오전 피치) `#FFF3C4`(마감 버터) `#EEE9FF`(중간 라벤더) `#E3F3FC`(휴무 스카이) `#2A2633`(코코아 잉크)
- 알람 방식
  - **iOS 26 이상**: `AlarmKit`으로 시스템 알람 예약 (무음 모드·집중 모드에서도 울리는 시스템 알람)
  - **iOS 26 미만 또는 AlarmKit 권한이 없을 때**: `UNUserNotificationCenter` 로컬 알림 fallback (`chime.caf` 커스텀 사운드)
  - **테스트 알람**: 앱 안에서 `AVAudioPlayer`로 `chime.mp3` 재생 (playback 세션이라 무음 스위치 상태에서도 재생)
- `com.apple.developer.alarmkit` entitlement는 사용하지 않습니다.

## 저장소 구조

```
project.yml                      XcodeGen 프로젝트 정의
MongleTime/
  Info.plist                     CFBundleDisplayName=몽글타임, NSAlarmKitUsageDescription, UILaunchScreen
  Sources/
    MongleTimeApp.swift          앱 진입점
    Models.swift                 ShiftType(오전/중간/마감/휴무), ShiftOverride, ShiftPattern, AlarmRule
    AlarmStore.swift             UserDefaults JSON 영속화 + 우선순위 계산
    AlarmScheduler.swift         AlarmKit + UNUserNotificationCenter fallback + AVAudioPlayer 테스트 알람
    ContentView.swift            4탭 UI (홈 · 캘린더 · 알람 · 설정)
  Resources/
    mascot_sleepy.png            앱 아이콘 겸 홈 캐릭터 (1024×1024 RGB PNG)
    mascot_ring.png              알람 울림 캐릭터 (1024×1024 RGB PNG)
    chime.mp3                    오르골 차임벨 알람음
    Assets.xcassets/             AppIcon(mascot-sleepy), AccentColor
.github/workflows/ios.yml        macOS 러너에서 unsigned Release .ipa 빌드 + artifact 업로드
```

> `chime.caf`는 워크플로에서 `afconvert`로 `chime.mp3`를 변환해 빌드 직전에 생성합니다(저장소에는 커밋하지 않음).

## GitHub Actions 빌드

`main` 브랜치에 push하거나 **Actions → iOS Unsigned IPA Build → Run workflow**로 실행합니다.

1. 러너 Xcode/SDK 버전 출력
2. `brew install xcodegen` → `xcodegen generate`
3. `xcodebuild` unsigned Release `iphoneos` 빌드
   (`CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""`)
4. `Payload/MongleTime.app`을 묶어 `MongleTime-unsigned.ipa` 생성
5. `actions/upload-artifact@v4`로 artifact **`MongleTime-unsigned.ipa`** 업로드

### `.ipa` 다운로드 방법

- GitHub 웹: **Actions → 성공한 실행 → 하단 Artifacts → `MongleTime-unsigned.ipa`** 클릭
- 또는 GitHub CLI:

```bash
gh run list --repo iooio220206-ux/- --workflow "iOS Unsigned IPA Build"
gh run download <RUN_ID> --repo iooio220206-ux/- --name MongleTime-unsigned.ipa
```

> Artifact 보관 기간은 30일입니다. 만료되면 워크플로를 다시 실행하면 됩니다.

## 아이폰 설치 방법 (무료 Apple ID + Sideloadly / AltStore)

이 `.ipa`는 **서명되지 않은(개발자 서명 없는)** 파일이라 그대로는 아이폰에 설치되지 않습니다.
PC(Windows/macOS)에서 본인 Apple ID로 다시 서명해 설치합니다.

### 방법 A — Sideloadly (Windows / macOS)

1. [sideloadly.io](https://sideloadly.io)에서 Sideloadly 설치
2. 아이폰을 USB로 연결하고, 아이폰에서 "이 컴퓨터를 신뢰" 선택
3. Sideloadly에 `MongleTime-unsigned.ipa` 파일을 끌어다 놓기
4. Apple ID(무료 계정 가능) 입력 → **Start**
5. 처음 설치 후 아이폰 **설정 → 일반 → VPN 및 기기 관리 → 개발자 앱**에서 본인 Apple ID를 **신뢰**
6. 홈 화면의 **몽글타임** 실행

### 방법 B — AltStore / SideStore

1. PC에 AltServer를 설치하고 아이폰에 AltStore를 설치 (AltStore 공식 안내 참고)
2. AltStore → **My Apps → +** → `MongleTime-unsigned.ipa` 선택
3. 같은 Apple ID로 로그인되어 있으면 자동 서명·설치

### 꼭 알아둘 점

- **무료 Apple ID 서명은 7일 뒤 만료**됩니다. 기간이 지나면 앱이 실행되지 않으니
  Sideloadly로 다시 설치하거나 AltStore/SideStore의 7일 백그라운드 새로고침을 켜 두세요.
- 번들 ID는 `com.parkjuseog.mongletime`입니다. 무료 계정 기간 중 같은 번들 ID로 다시 설치하면
  기존 설정(UserDefaults)은 대개 유지되지만, 앱을 삭제하면 설정도 함께 지워집니다.
- **AlarmKit은 iOS 26 이상 + 실기기**에서만 사용됩니다. iOS 17~25에서는 일반 로컬 알림으로 동작해
  무음 모드·집중 모드에서는 소리가 나지 않을 수 있습니다. iOS 26 이상에서도 알람 권한을 허용해야
  시스템 알람으로 예약됩니다.
- 알람을 미리 보고 싶으면 앱 홈의 **"3초 뒤 테스트 알람 울려보기"**를 누르세요.
  (앱이 화면에 떠 있는 동안 `chime.mp3`를 실제로 재생합니다.)
- 앱을 열 때마다(그리고 설정을 바꿀 때마다) **앞으로 14일치** 알람을 다시 예약합니다.
  며칠 동안 앱을 열지 않으면 예약이 줄어들니 주 1회 이상 열어 주세요.
- GitHub Actions 빌드는 `.ipa` 생성까지만 검증합니다. **실제 아이폰 설치와 무음 알람 울림은 아직 실기기에서 검증하지 않았습니다.**

## 라이선스 / 자산

- `mascot_sleepy.png`, `mascot_ring.png`, `chime.mp3`는 프로젝트용으로 제작된 자산입니다.
