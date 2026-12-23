---
name: firestore-data
description: Firestore 컬렉션 구조·읽기전용 보안 규칙·데이터 갱신 방법과 스케줄 푸시 알림 흐름을 다룬다. "Firestore 스키마", "데이터 업데이트", "보안 규칙", "스케줄 이미지 변경", "푸시 알림", "Cloud Function" 관련 작업 시 사용.
---

# Firestore 데이터 & 보안 규칙

## 원칙: 클라이언트는 읽기 전용

팬앱은 Firestore를 **읽기 전용**으로만 쓴다. 쓰기는 Firebase 콘솔 또는
Admin SDK(Cloud Functions)로만 하며, `firestore.rules`는 클라이언트 쓰기를
전면 차단(`allow write: if false`)한다. Admin SDK는 규칙을 우회한다.

## 컬렉션 구조

| 컬렉션 | 문서 키 | 용도 |
|---|---|---|
| `honeyz/{key}` | 멤버 key | 허니즈 멤버 프로필 (생일, SNS 등) |
| `acaxia/{key}` | 멤버 key | 아카시아 멤버 프로필 |
| `lymslt/{key}` | 멤버 key | 라임솔트 멤버 프로필 |
| `schedule/{key}` | 멤버 key | 허니즈 주간 스케줄 (`schedule_image` 필드. `schedule_updated_at`은 이미지가 바뀔 때 서버 트리거가 남기는 등록 시각 — 콘솔에서 직접 넣지 않는다. 앱 카드에 "11/18 등록"으로 표시) |
| `schedule_acaxia/{key}` | 멤버 key | 아카시아 주간 스케줄 |
| `schedule_lymslt/{key}` | 멤버 key | 라임솔트 주간 스케줄 |
| `live_status/current` | 고정 문서 | 서버 폴링 라이브 집계(멤버별 `liveImageUrl` 썸네일 템플릿 포함) + `lastSessions`(멤버별 마지막 세션 요약, 48h 보존 — 홈 "오늘 방송했어요") ([[chzzk-live-polling]]) |
| `follower_history/{key}/daily/{yyyyMMdd}` | KST 날짜 | 치지직 팔로워 수 일별 기록 (`followerCount`, `recordedAt`). 서버 `recordFollowerCounts`(매일 KST 09:05, 공식 Open API Client 인증, Secret `CHZZK_CLIENT_ID`/`CHZZK_CLIENT_SECRET`)가 기록, 클라 멤버 프로필 "팔로워" 섹션이 `recordedAt` 내림차순 30개를 읽음 (`FollowerPointModel`). **문서 ID(`__name__`) 내림차순 정렬은 복합 인덱스가 필요해 실패하므로 쓰지 않는다** — 하위 컬렉션 정렬은 단일 필드(자동 인덱스)로만 하거나 `firestore.indexes.json`에 인덱스를 추가·배포 |
| `live_history/{key}/sessions/{id}` | openDate 숫자 | 지난 방송 세션 (제목·카테고리·openDate·startedAt(절대 시각)·peak 시청자·endedAt(마지막 OPEN 관측과 CLOSE 관측의 중간값)). 서버가 방송 종료 시 기록, 클라 멤버 프로필 "지난 방송"이 endedAt 내림차순으로 읽음 (`LiveSessionModel`) |
| `server_status/chzzk_app` | 고정 문서 | 치지직 앱 유지 호출의 마지막 성공 시각(`keepaliveAt`). 서버가 쓰고 `scripts/health_check.mjs`만 읽는다(앱은 안 읽음). 공개 읽기라 시각 외의 값은 넣지 않는다 |

- `{key}`는 dart 카탈로그(`lib/model/member_catalog.dart`)의 `Member.key`와 동일
  (예: `honeychurros`, `popopopo`). 멤버 추가는 [[add-member]] 참고.
- 프로필 필드는 `StreamerModel`, 스케줄은 `ScheduleModel`(`lib/model/`)에 매핑된다.
  프로필 선택 필드 `cafe`/`discord`(URL 문자열)는 값이 있는 멤버만 프로필 "SNS & 채널"에
  카드로 나타난다 — 콘솔에서 필드를 추가하면 앱 변경 없이 바로 보인다.
- 그 외 모든 경로는 기본 차단. **새 컬렉션은 `firestore.rules`에 명시적으로
  허용**해야 앱에서 읽을 수 있다.

## 규칙 변경 후 배포

```bash
firebase deploy --only firestore:rules
```

## 스케줄 푸시 알림 흐름

`functions/index.js`의 `onDocumentWritten` 트리거가 스케줄 문서 쓰기를 감지한다.

- `schedule_image` 필드가 **새로 들어오거나 바뀐 경우에만** 해당 그룹 토픽으로
  푸시를 보낸다 (다른 필드 변경/삭제는 무시).
- 같은 조건에서 문서에 `schedule_updated_at`(서버 시각)을 먼저 남긴다. 이 쓰기로
  트리거가 한 번 더 불리지만 `schedule_image`가 같아 바로 끝난다.
- 발송이 실패하면 throw하고 트리거의 `retry: true`로 다시 불린다(이벤트 발생 후
  1시간까지 — `functions/schedule_logic.js`). `schedule_push_log/{group}_{key}`의
  마지막 발송 이미지와 같거나, 그 사이 문서의 이미지가 또 바뀌었으면 건너뛴다.
- 알림 문구는 `MEMBER_CATALOG`의 이름과 `GROUP_LABELS`(그룹→라벨) 맵을 쓴다 —
  dart 카탈로그와 동기화 필수.

**생일 푸시**: `birthdayPush`(매일 KST 09:00 스케줄러)가 모든 그룹(`GROUP_LABELS`의 키)
프로필의 `birthday("MM-DD")`가 오늘(KST)인 멤버를 찾아 발송한다. 판정은
`functions/birthday_logic.js` 순수 함수(node --test 검증). 별도 토픽 없이
**`schedule_{group}` 토픽·`schedule_channel` 채널을 재사용**하므로 클라 변경이
필요 없고, 그룹 알림을 끈 사용자에게는 가지 않는다. 생일 데이터는 콘솔에서
프로필 문서의 `birthday` 필드로 관리한다. 발송이 실패하면 스케줄러가 재시도하고
(`retryCount: 3`), `birthday_push_log/{group}_{key}`의 발송 날짜로 이미 보낸
멤버는 건너뛴다(Admin 전용 컬렉션 — `firestore.rules` 추가 불필요).
유효 시간(`android.ttl`)은 15시간(그날 자정까지) — 다음 날 이후에 "오늘은 생일"이
뒤늦게 도착하지 않게 한다.

**팔로워 기록**: `recordFollowerCounts`(매일 KST 09:05)가 치지직 공식 Open API
`GET https://openapi.chzzk.naver.com/open/v1/channels?channelIds=...`(요청당 20채널)로
전원 팔로워 수를 받아 `follower_history`에 남긴다. 판정은 `functions/follower_logic.js`
순수 함수. 자격 증명은 Secret Manager(`firebase functions:secrets:set CHZZK_CLIENT_ID` /
`CHZZK_CLIENT_SECRET`).

**등록 앱 유지**: 개발자센터(developers.chzzk.naver.com) 앱은 **90일간 "API Scope
사용량"이 0이면 삭제**되는데, 위 채널 조회(Client 인증)는 사용량으로 집계되지 않는다
(26.12 고객센터 답변). 그래서 `recordFollowerCounts`가 기록을 마친 뒤
`functions/chzzk_app_keepalive.js`로 로그인 토큰을 갱신해 "유저 정보 조회"
(`GET /open/v1/users/me`)를 한 번 부른다. Refresh Token(30일·일회용, 갱신마다 교체)은
`server_secrets/chzzk_oauth`(Admin 전용 — `firestore.rules` 추가 불필요)에 둔다.
로그에 `chzzk app keepalive 실패`가 뜨면 사슬이 끊긴 것이니 `node scripts/chzzk_login.mjs`로
다시 로그인한다(로그인 주소 출력 → 동의 후 이동한 주소를 인자로 재실행). 앱의 스코프를
바꾸면 기존 토큰이 무효가 되므로 그때도 다시 로그인한다. 이 함수를 내리면 앱 등록도
다시 해야 한다. 유저 정보 조회까지 성공하면 `server_status/chzzk_app.keepaliveAt`(공개
읽기 — 시각만 담고 비밀 값은 넣지 않는다)에 시각을 남기고, `node scripts/health_check.mjs`가
그날 성공했는지 본다.

- 함수 수정 후 배포:

```bash
firebase deploy --only functions
```

## 데이터 갱신

스케줄 이미지는 `scripts/schedule.mjs`로 등록한다 (26.12.03부터 — 콘솔에서 문서를
찾아 고치는 것과 결과는 같다):

```bash
node scripts/schedule.mjs list                          # 현재 스케줄 (자격 증명 불필요)
node scripts/schedule.mjs set <멤버> <URL> [--dry-run]   # 등록 → 푸시 발송
node scripts/schedule.mjs set <멤버> <URL> <멤버> <URL>  # 여러 명을 한 번에 (확인 한 번, 푸시는 멤버마다)
node scripts/schedule.mjs clear <멤버|honeyz|acaxia|lymslt|all> # "등록 전"으로 (푸시 없음)
node scripts/schedule.mjs clear all --older-than 7      # 등록한 지 7일 넘은 것만 비움 (지난 주 정리)
```

- `<멤버>`는 key 또는 이름, `<URL>`은 이미지 주소나 X 게시글 주소(사진이 여러 장이면
  `--image N`). 멤버 목록은 `functions/index.js`의 `MEMBER_CATALOG`를 읽는다.
- 쓰기 전에 주소가 실제 이미지인지 확인하고, 바뀔 내용을 보여 준 뒤 확인을 받는다
  (`--yes`로 생략). `--dry-run`과 `list`는 공개 읽기만 쓴다.
- 쓰기에는 서비스 계정 키가 필요하다: `~/.config/projecti-fanapp/service-account.json`
  또는 `GOOGLE_APPLICATION_CREDENTIALS`. **키 파일은 저장소에 넣지 않는다.**
- 순수 로직 테스트: `node --test "scripts/test/*.test.mjs"`.

그 밖의 데이터 변경(프로필·생일 등)은 Firebase 콘솔에서 해당 문서의 필드를 수정한다.
어느 쪽으로든 `schedule_image`를 바꾸면 위 트리거로 푸시가 자동 발송되므로,
푸시를 원치 않는 소규모 수정 시 유의한다.
