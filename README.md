# Project I Fan App

버츄얼 아이돌 그룹 **프로젝트아이(Project I)** 의 비공식 팬 어플리케이션입니다.

> 이 앱은 팬이 제작한 비공식 어플리케이션이며, 프로젝트아이 공식과는 무관합니다.

---

## 소개

Project I Fan App은 프로젝트아이 소속 그룹인 **허니즈(Honeyz)**, **아카시아(Acaxia)**, **라임솔트(LYMSLT)** 의 팬들을 위한 모바일 어플리케이션입니다.
멤버들의 실시간 라이브 방송 현황, 주간 스케줄, 최신 YouTube 영상, SNS 정보를 한 곳에서 확인하고,
방송 시작·스케줄 등록·생일을 푸시 알림으로 받을 수 있습니다. (Android 전용)

처음 실행할 때 그룹(허니즈/아카시아/라임솔트)을 선택하며, 다음 실행부터는 마지막으로 본 그룹으로 바로 들어갑니다.
앱 상단에서 언제든 그룹을 전환할 수 있습니다.

---

## 주요 기능

### 홈 대시보드

- 지금 방송 중인 멤버, 주간 스케줄 바로가기, 최신 영상을 한 화면에 요약해 보여줍니다.
- **내 최애**: 현재 그룹에서 최애로 지정한 멤버를 모아 보여주며(방송 중이면 LIVE 표시), 탭하면 프로필로 이동합니다.
- **다가오는 생일**: 가까운 순으로 3명까지 보여주고, 더 있으면 전체보기로 모두 볼 수 있습니다.
- **오늘 방송했어요**: 오늘 방송을 마친 멤버를 모아 보여주며, 탭하면 치지직 채널 다시보기 목록으로 이동해 놓친 방송을 바로 볼 수 있습니다.

### 통합 LIVE 현황

- 그룹 전환 없이 **모든 그룹**에서 방송 중인 멤버를 한 화면에 모아 봅니다.
- 시청자 수 기준으로 정렬되며, **최애 멤버는 맨 위로 우선 노출**됩니다.
- 방송 제목·카테고리·시청자 수·방송 경과 시간과 **방송 썸네일**을 표시하고, 카드를 누르면 치지직 방송으로 이동합니다.
- 2분 주기 및 앱 복귀 시 라이브 상태가 자동 갱신됩니다.

### 푸시 알림

- **라이브 알림**: 멤버가 방송을 시작하면 알려줍니다. 범위는 전체 멤버 / 최애만(기본) / 끄기 중에서 고릅니다. 알림을 누르면 치지직 방송이 열립니다.
- **스케줄 알림**: 주간 스케줄이 등록되면 알려줍니다. 그룹별로 켜고 끌 수 있으며, 알림을 누르면 해당 그룹의 스케줄 탭이 열립니다.
- **생일 알림**: 멤버 생일 당일 오전 9시에 알려줍니다(스케줄 알림 설정을 따름). 알림을 누르면 해당 멤버의 프로필이 열립니다.
- 기기에서 앱 알림이 꺼져 있거나 서버 발송이 멈춘 상태면 알림 설정 화면에서 안내합니다.

### 홈스크린 위젯 (Android)

- 앱을 열지 않고 홈 화면에서 **지금 방송 중인 멤버**(시청자 수 순, 최대 4명 + 추가 인원 표시)를 확인합니다.
- 멤버 줄을 탭하면 치지직 방송으로, 헤더를 탭하면 앱으로 이동합니다. 방송 중인 멤버가 한 명이면 카드 어디를 눌러도 그 방송이 열립니다.
- 멤버의 방송이 시작·종료되면 서버가 보내는 무음 푸시로 즉시 갱신되고(앱 실행 시에도 갱신), 그 외에는 30분 주기로 서버 집계를 다시 읽습니다 (마지막 갱신 시각을 "HH:mm 기준"으로 표시).

### 최애 멤버 (즐겨찾기)

- 멤버를 최애로 지정/해제할 수 있으며, 설정은 기기에 저장되어 앱을 재실행해도 유지됩니다.
- 멤버 탭의 카드나 프로필의 별(⭐) 아이콘으로 지정하고, 홈 "내 최애"와 통합 LIVE 화면 맨 위에 우선 노출됩니다.
- 라이브 알림 범위가 "최애만"이면 최애 멤버의 방송만 알림을 받습니다.

### 스케줄

- 각 멤버의 주간 방송 스케줄(이미지)을 그룹별로 확인할 수 있습니다.
- 이미지를 탭하면 확대/축소 보기를 지원하며, 갤러리에 저장하거나 다른 앱으로 공유할 수 있습니다.
- 카드에 스케줄이 등록된 날짜를 함께 표시합니다.

### 멤버 정보

- 각 멤버의 프로필과 실시간 라이브 방송 여부를 확인할 수 있습니다.
- 최근 방송 기록(제목·길이·최고 시청자)을 보여주며, 탭하면 치지직 다시보기 목록으로 이동합니다.
- 최근 10회 방송의 **최고 동시 시청자 추이**를 미니 차트로 보여줍니다 (최고점·평균 표시).
- 치지직 **팔로워 수와 최근 30일 추이**를 보여줍니다 (서버가 공식 Open API로 매일 기록).
- 생일과 최신 YouTube 영상(더보기를 누르면 YouTube 탭으로 이동)을 보여줍니다.
- SNS 바로가기(X/Twitter, YouTube)와 치지직(Chzzk) 라이브 채널 바로가기를 제공합니다. 네이버 카페·디스코드 링크는 등록된 멤버에게만 표시됩니다.

### YouTube 최신 영상

- 멤버별 최신 YouTube 영상을 확인할 수 있습니다. (공식 RSS 피드 기반, API 키 불필요)

### 그 밖에

- 라이트 / 다크 / 시스템 설정 따르기 테마를 앱 상단에서 전환할 수 있습니다.
- 홈 맨 아래의 도움말에서 자주 묻는 질문과 오픈소스 라이선스를 볼 수 있습니다.

---

## 기술 스택

| 분류               | 기술                              |
|------------------|---------------------------------|
| Language         | Dart                            |
| Framework        | Flutter                         |
| State Management | GetX                            |
| Routing          | go_router                       |
| Backend          | Firebase (Cloud Firestore, Cloud Functions, Cloud Messaging, Crashlytics) |
| Networking       | http                            |
| Local Storage    | shared_preferences              |
| Image            | extended_image                  |
| Notifications    | firebase_messaging, flutter_local_notifications |
| Home Widget      | home_widget (Android)           |

---

## 데이터 소스

| 데이터            | 소스                                                    |
|-----------------|-------------------------------------------------------|
| 멤버 정보·스케줄    | Firebase Cloud Firestore                              |
| 실시간 LIVE 상태   | 서버가 치지직(CHZZK) 폴링 API로 집계한 Firestore 문서 (서버가 멈추면 앱이 직접 폴링) |
| 방송 기록         | 서버가 방송 종료 시 Firestore에 기록                         |
| 팔로워 수         | 치지직 공식 Open API (`/open/v1/channels`, Client 인증, 서버 일 1회) |
| 최신 영상         | YouTube 공식 RSS 피드 (`feeds/videos.xml`, API 키 불필요) |
| 최애 멤버·알림 설정·테마 | 기기 로컬 저장 (shared_preferences)                |

---

## 아키텍처 개요

- **상태 관리**: GetX(`GetxController` + `Obx`)를 사용합니다. 화면용 컨트롤러는 `bindings.dart`에서 `lazyPut`으로, 테마·알림·리뷰 컨트롤러는 `main.dart`에서 앱 시작 시 등록합니다.
- **화면 전환**: `go_router`로 스플래시 → 그룹 선택 → 메인(하단 탭)으로 흐릅니다. 통합 LIVE 화면은 홈에서 진입합니다.
- **라이브 상태**: 서버(Cloud Functions `pollLiveStatus`)가 1분 주기(밤 2분·새벽 3분)로 치지직을 폴링해 Firestore 문서 하나에 집계합니다. 앱의 `GlobalController`는 이 문서를 2분마다 읽고, 문서가 5분 넘게 갱신되지 않으면 치지직을 직접 폴링합니다.
- **서버(`functions/`)**: 라이브 폴링·방송 시작 푸시·방송 기록, 스케줄 등록 푸시, 생일 푸시, 팔로워 수 일별 기록을 맡습니다.
- **Firestore**: 앱은 읽기 전용이며(`firestore.rules`), 쓰기는 Firebase 콘솔과 Cloud Functions만 합니다.

---

## 설치 방법

### 요구 사항

- Flutter SDK 3.44 이상 (개발·릴리스 기준 3.44.2)
- Firebase 프로젝트 설정 (`lib/default_firebase_options.dart`, `android/app/google-services.json` — 저장소에 포함되지 않음)
- 서버 함수를 고치거나 배포하려면 Node.js 22와 Firebase CLI

### 빌드

```bash
# 의존성 설치
flutter pub get

# 앱 실행
flutter run

# 앱 빌드 (Android, 디버그)
flutter build apk --debug
```

### 검사

CI를 쓰지 않으므로 커밋 전에 로컬에서 돌립니다.

```bash
flutter analyze && flutter test
(cd functions && npm run lint && npm test)   # functions를 고쳤을 때
node --test "scripts/test/*.test.mjs"        # scripts를 고쳤을 때
```

---

## 릴리스 빌드 & Crashlytics 심볼

릴리스(AOT) 빌드에서는 Dart 스택트레이스의 함수명이 제거되어, Crashlytics에 올라온
크래시가 메모리 오프셋만 보인다. `--split-debug-info`로 만든 심볼 파일이 있어야
`flutter symbolize`로 원래 스택을 복원할 수 있다. (Crashlytics는 Dart 심볼을 자동
해석하지 못한다.)

```bash
# 릴리스 빌드 (심볼을 release-symbols/<version>/ 에 보존)
scripts/build_release.sh            # appbundle (Play Store)
scripts/build_release.sh apk        # apk
# 빌드 뒤 심볼·서명·버전을 스크립트가 검사하고, 어긋나면 실패로 끝난다

# Crashlytics 콘솔의 스택트레이스를 stack.txt로 저장한 뒤 복원
scripts/symbolize.sh <version> stack.txt          # 예: 2.2.0+11
scripts/symbolize.sh <version> stack.txt arm      # 32비트 기기면 arch 지정
```

> ⚠️ `release-symbols/<version>/` 폴더는 **릴리스마다 반드시 백업**한다(클라우드/아티팩트).
> git에 커밋되지 않으며, 잃어버리면 그 버전에서 올라온 크래시는 복원할 수 없다.

---

## 스케줄 등록

주간 스케줄은 Firestore 문서의 이미지 주소 하나로 관리한다. Firebase 콘솔 대신
`scripts/schedule.mjs`로 등록한다. 등록하면 서버가 등록 시각을 남기고 그룹 구독자에게
푸시를 보낸다.

```bash
scripts/schedule.mjs list                               # 현재 스케줄
scripts/schedule.mjs set <멤버> <URL> [<멤버> <URL> …]   # 등록 (멤버는 key나 이름)
scripts/schedule.mjs clear all --older-than 7           # 등록한 지 7일 넘은 것만 비움
```

쓰기 전에 바뀔 내용을 보여 주고 확인을 받는다(`--dry-run`으로 미리 보기). 쓰기에는
`~/.config/projecti-fanapp/service-account.json`에 둔 서비스 계정 키가 필요하다
(Cloud Datastore 사용자 역할). 키 파일은 저장소에 넣지 않는다.

---

## 라이선스

이 프로젝트는 개인 프로젝트이며, 프로젝트아이의 공식 어플리케이션이 아닙니다.

---

## 제작자

**kimdev0821**

---

## 면책 조항

- 이 어플리케이션은 프로젝트아이(Project I)의 공식 어플리케이션이 아닙니다.
- 팬이 제작한 비공식 어플리케이션입니다.
- 앱에 사용된 이미지 등의 저작권은 각 권리자에게 있습니다.
