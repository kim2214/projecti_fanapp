---
name: add-member
description: 멤버 또는 그룹을 추가/수정/삭제할 때 흩어진 동기화 지점을 빠짐없이 갱신한다. "멤버 추가", "새 멤버", "멤버 이름/채널 변경", "그룹 추가", "치지직/유튜브 채널 ID 수정" 요청 시 사용.
---

# 멤버 / 그룹 동기화

멤버 한 명의 정보가 **여러 파일에 흩어져** 있어, 한 곳만 고치면 조용히 깨진다.
(예: dart 카탈로그에만 추가하면 푸시 알림에서 멤버 이름이 안 나온다.)

## 멤버 추가/수정 시 반드시 함께 고칠 곳

1. **`lib/model/member_catalog.dart`** (`MemberCatalog`) — `honeyzMembers` / `acaxiaMembers` / `lymsltMembers`
   정적 카탈로그. `Member(key, name, group, chzzkBroadcastId, youtubeChannelId)`
   (`group`은 `Group` enum — functions 쪽 `group` 문자열은 `Group.id`와 일치).
   - `key`: Firestore 문서 키이자 shared_preferences 최애 저장 키 (변경 시 기존 최애 데이터 무효화 주의)
   - `chzzkBroadcastId`: 치지직 채널 ID (라이브 폴링용)
   - `youtubeChannelId`: `UC...` 형식 (RSS 피드용)
2. **`functions/index.js`** — `MEMBER_CATALOG` 배열 (`key`/`name`/`group`/
   `broadcastId`). 스케줄·생일 푸시와 서버 라이브
   폴링([[chzzk-live-polling]])이 함께 쓴다. dart 카탈로그의 key/name/group/
   `chzzkBroadcastId`와 **정확히 일치**해야 한다. 수정 후 재배포 필요:
   `firebase deploy --only functions`.
3. **Firestore 데이터** — 멤버 프로필 문서(`<그룹 id>/{key}` — `honeyz`·`acaxia`·`lymslt`)와
   스케줄 문서(`schedule/{key}`(허니즈)·`schedule_acaxia/{key}`·`schedule_lymslt/{key}`). 콘솔/Admin SDK로
   추가. 자세한 스키마는 [[firestore-data]] 참고.
4. **에셋** — 프로필 이미지를 `assets/<그룹 id>/{key}_profile.webp`로 추가하고
   `pubspec.yaml`의 assets 목록 확인. 365×365 WebP(품질 95):
   `ffmpeg -i 원본.png -vf scale=365:365 -c:v libwebp -preset drawing -quality 95 {key}_profile.webp`

## 멤버가 졸업(활동 종료)할 때

지우지 않고 **양쪽 카탈로그에 `graduated: true`**를 단다 (`member_catalog.dart`의
`Member(..., graduated: true)`와 `functions/index.js` `MEMBER_CATALOG` 항목 —
`member_catalog_sync_test`가 일치를 검사).

- `MemberCatalog.of`/`all`·`GlobalController.membersOf`와 서버의 `ACTIVE_MEMBERS`는
  활동 멤버만 돌려준다 → 라이브 폴링·푸시(라이브·스케줄·생일)·팔로워 기록·위젯·
  스케줄 탭·YouTube 탭·홈에서 자동으로 빠진다.
- 졸업 멤버는 `MemberCatalog.graduatedOf`로만 나온다 — 멤버 탭 아래 "활동 종료 멤버"
  구역("활동 종료" 배지 — 화면 문구에는 "졸업"을 쓰지 않는다)과 프로필(지난 방송·팔로워 추이·SNS·영상 보관).
- 이미 최애로 지정한 사용자는 홈 "내 최애"에 그대로 남는다. 별은 최애일 때만
  보여 해제만 할 수 있고, 새로 지정할 수는 없다. 라이브 알림 토픽은 구독하지 않는다.
- 프로필 영상 구역의 "더보기"(YouTube 탭 이동)는 숨긴다 — YouTube 탭에 없는 멤버다.
- Firestore 프로필 문서(`<그룹 id>/{key}`)와 에셋은 **지우지 않는다** (프로필이 쓴다).
- 마지막 방송이 끝난 뒤에 적용한다 — 먼저 하면 졸업 방송 시작 알림이 가지 않는다.
- 테스트에서 그 멤버를 "활동 멤버" 예시로 쓰던 곳과 멤버 수 기대값을 고친다.

## 그룹 자체를 추가할 때 (위 항목 + 아래)

- **`firestore.rules`** — 새 그룹의 프로필/스케줄 컬렉션 경로에 `allow read: if
  true; allow write: if false;` 규칙 추가. 규칙 없는 경로는 기본 차단된다.
  수정 후 배포: `firebase deploy --only firestore:rules`.
- **`functions/index.js`** — `GROUP_LABELS` 맵과 스케줄 쓰기 트리거 대상 추가.
- **`lib/model/group.dart`** — `Group` enum에 값 추가(`id`·`label`·`labelEn`·
  `scheduleCollection`). `id`는 기기 저장값·Firestore 컬렉션·FCM 토픽·에셋 폴더에
  쓰이므로 정한 뒤 바꾸지 않는다. 추가하면 `switch`로 분기하는 곳이 컴파일
  오류로 드러난다 — `MemberCatalog.of`(→`GlobalController.membersOf`),
  `AppColors.group`/`groupDark`·`context.groupInk`, `schedule_detail`의 글자색.
  단, 그룹별 캐시(`_schedules`·`_streamers`·`_liveStatus`)는 `Group.values`에서
  자동 생성되므로 **별도 RxMap을 추가할 필요가 없다** — 새 enum 값만 넣으면
  `schedulesOf`·`streamersOf`·`liveStatusOf`가 그대로 동작한다.
- `context.groupSwitchColor`(알림 설정 스위치 색)도 `switch`라 컴파일 오류로
  드러난다 — 브랜드색이 옅으면 글자용 진한 톤을 쓴다.
- 그룹 선택 화면 카드·상단바 그룹 토글·알림 설정 시트의 그룹별 스위치·스플래시
  배지·생일 푸시(`functions`)는 `Group.values`/`GROUP_LABELS`를 따라
  그려지므로 **코드를 따로 고칠 필요가 없다**(26.12.09). 다만 그룹 수가 늘면
  상단바 토글 폭과 그룹 선택 카드 높이를 실기기에서 확인한다.
- 브랜드색 면 위 글자색은 `AppColors.onGroup`(`switch` — 컴파일 오류로 드러남)에
  추가한다. 색으로 찾는 `AppColors.onBrand`는 그룹 목록을 돌므로 따로 고칠 필요가
  없다. `test/app_colors_test.dart`가 모든 그룹의 글자색 대비(4.5:1 이상)와
  그룹끼리 브랜드색이 겹치지 않는지를 검사한다 — 브랜드색만 바꿀 때도 이 테스트가
  관문이다.
- 컴파일러가 못 잡는 곳:
  - 배경 그라데이션 — `group_select_widget.dart`·`splash_screen.dart`·
    `live_page.dart`의 배경은 그룹 색을 하나씩 적어 넣는다. 새 그룹 색과 `stops`를
    직접 추가한다.
  - `scripts/schedule.mjs`의 `SCHEDULE_COLLECTIONS`, `test/group_test.dart`의
    id·컬렉션 계약.
- 로고 에셋 `assets/<id>_logo.png`, 멤버 에셋 폴더 `assets/<id>/`(`pubspec.yaml`
  assets에 폴더 추가). 로고는 **정사각형 심볼형**을 구한다 — 로고 칸이 정사각형
  (상단바 36dp)이라 가로로 긴 글자 로고는 화질과 무관하게 읽히지 않는다
  (라임솔트가 그렇다). 가로형뿐이면 글자 주변 여백을 잘라 넣는다.

### 순서와 서버 쪽 함정 (26.12.09 라임솔트 추가 때 겪음)

- **서버를 앱 출시보다 먼저** 끝낸다: `firestore.rules` 배포 → Firestore 프로필
  문서 생성 → `functions` 배포. 앱의 `liveCachesFromAggregate`는 어느 그룹이든
  서버 집계(`live_status/current`)에 없으면 집계 전체를 버리고 치지직을 직접
  조회한다 — 새 그룹이 든 앱이 먼저 나가면 모든 사용자가 폴백으로 떨어진다.
- 새 스케줄 트리거(`on<Group>ScheduleWrite`)를 처음 배포할 때 기본 컴퓨팅 서비스
  계정에 **"Eventarc 이벤트 수신자"** 역할이 없으면 403
  `eventarc.events.receiveEvent`로 실패한다. 이 PC에는 `gcloud`가 없어 역할은
  사용자가 콘솔(IAM)에서 추가한다. 역할 추가 직후 재배포가 한 번 더 실패할 수
  있으니 잠시 뒤 다시 시도한다.
- 기존 사용자는 업데이트하면 새 그룹 스케줄 알림이 기본 켜짐으로 구독된다.
- 공식 상징색을 못 찾으면 임시 색으로 시작하되 `app_colors.dart`에 임시임을
  적는다. 무채색 로고에서는 색을 뽑을 수 없다.

## 검증

수정 후 반드시 [[flutter-check]]로 정적분석/테스트를 돌린다. 멤버 수가 바뀌면
`test/global_controller_test.dart`, `test/youtube_controller_test.dart`의 멤버
수·첫 멤버 key 기대값도 함께 갱신해야 한다.
