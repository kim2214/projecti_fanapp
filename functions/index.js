const { onDocumentWritten } = require("firebase-functions/v2/firestore");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const { defineSecret } = require("firebase-functions/params");
const { initializeApp } = require("firebase-admin/app");
const { getMessaging } = require("firebase-admin/messaging");
const { getFirestore, FieldValue, Timestamp } = require("firebase-admin/firestore");
const {
  parseLiveContent,
  expireLongFailedLive,
  nextMemberState,
  isQuietHourSkip,
  parseKstOpenDate,
  estimateEndedAtMs,
  isRecentOpen,
  liveSetChanged,
  needsLiveImage,
  parseLiveImageUrl,
} = require("./live_logic");
const { birthdayKeysOn } = require("./birthday_logic");
const { isExpiredScheduleEvent } = require("./schedule_logic");
const { kstDateKey, followerCountsByKey } = require("./follower_logic");
const { keepChzzkAppAlive } = require("./chzzk_app_keepalive");

initializeApp();

// 멤버 정적 카탈로그 — lib/model/member_catalog.dart 의 Member 카탈로그와
// 반드시 동기화한다 (key/name/group/broadcastId/graduated). add-member skill 참고.
// 졸업한 멤버는 지우지 않고 graduated: true로 남긴다 (앱이 프로필을 보관한다).
const MEMBER_CATALOG = [
  { key: "honeychurros", name: "허니츄러스",     group: "honeyz", broadcastId: "c0d9723cbb75dc223c6aa8a9d4f56002" },
  { key: "ayauke",       name: "아야",           group: "honeyz", broadcastId: "abe8aa82baf3d3ef54ad8468ee73e7fc" },
  { key: "damyui",       name: "담유이",         group: "honeyz", broadcastId: "b82e8bc2505e37156b2d1140ba1fc05c", graduated: true },
  { key: "ddddragon",    name: "디디디용",       group: "honeyz", broadcastId: "798e100206987b59805cfb75f927e965" },
  { key: "ohwayo",       name: "오화요",         group: "honeyz", broadcastId: "65a53076fe1a39636082dd6dba8b8a4b" },
  { key: "popopopo",     name: "포포포포",       group: "acaxia", broadcastId: "3e3781d3bd20dadc2f6f6d5d30091195" },
  { key: "violetaMone",  name: "비올레타 모네",  group: "acaxia", broadcastId: "5c897b3e639045ca6e314bbaff991f73" },
  { key: "blaireRose",   name: "블레어 로즈",    group: "acaxia", broadcastId: "dae2de8eaa005a59163f2e4c045e1aa1" },
  { key: "hasiyo",       name: "하시요",         group: "acaxia", broadcastId: "b33c957eac9335d38e4043c3dca97675" },
  { key: "ryushiho",     name: "류시호",         group: "acaxia", broadcastId: "f36320c432d9f06095ce2cfbbf681c26" },
  { key: "ziyu",         name: "지유",           group: "lymslt", broadcastId: "d49ea46669f01de0bad6dbeb197c14fd" },
  { key: "chaerin",      name: "채린",           group: "lymslt", broadcastId: "10c977b83435df8a3f216b4f81e6bf13" },
  { key: "kaya",         name: "카야",           group: "lymslt", broadcastId: "ddcb26d75f28402d77bfc943c4aed575" },
  { key: "youngyoung",   name: "영영",           group: "lymslt", broadcastId: "933988403fe8a6b724920aee3e190dfe" },
];

// 활동 멤버 — 라이브 폴링·푸시(라이브·스케줄·생일)·팔로워 기록은 이 목록만 쓴다.
const ACTIVE_MEMBERS = MEMBER_CATALOG.filter((m) => !m.graduated);

const GROUP_LABELS = {
  honeyz: "허니즈",
  acaxia: "아카시아",
  lymslt: "라임솔트",
};

/**
 * 스케줄 문서 쓰기 이벤트를 받아, schedule_image가 실제로 새로 들어왔거나
 * 바뀐 경우에만 등록 시각(schedule_updated_at)을 남기고 해당 그룹 토픽으로
 * 푸시를 보낸다.
 *
 * 발송에 실패하면 throw해 트리거의 retry로 다시 불리게 한다 — 삼키면 그 주
 * 스케줄 알림이 통째로 누락된다. 다시 불릴 때의 중복·뒤늦은 발송은 아래의 만료·
 * 최신 이미지 확인과 schedule_push_log가 막는다.
 */
async function handleScheduleWrite(group, event) {
  const beforeData = event.data.before.exists ? event.data.before.data() : null;
  const afterData = event.data.after.exists ? event.data.after.data() : null;

  // 문서 삭제는 무시
  if (!afterData) return;

  const url = afterData.schedule_image;
  // 빈 값(미등록 상태)은 알림 대상 아님
  if (!url) return;

  // schedule_image가 직전과 동일하면(다른 필드만 수정/재저장) 중복 발송 방지
  if (beforeData && beforeData.schedule_image === url) return;

  // 카탈로그에 없는 문서(탈퇴 멤버·그룹 단위로 남은 옛 문서)는 발송하지 않는다 —
  // 앱은 카탈로그 멤버의 스케줄만 보여주므로 알림을 눌러도 볼 것이 없다.
  const memberKey = event.params.memberKey;
  const member = ACTIVE_MEMBERS.find((m) => m.key === memberKey && m.group === group);
  if (!member) {
    console.warn(`schedule push skipped (unknown member): group=${group} member=${memberKey}`);
    return;
  }
  if (isExpiredScheduleEvent(event.time, Date.now())) {
    console.error(`schedule push 포기 (재시도 시간 초과): group=${group} member=${memberKey}`);
    return;
  }

  // 재시도를 기다리는 사이 이미지가 또 바뀌었거나 지워졌으면 이 이벤트는 낡았다 —
  // 새 이미지의 이벤트가 따로 발송하므로, 여기서 보내면 알림이 두 번 간다.
  const current = (await event.data.after.ref.get()).data();
  if (current?.schedule_image !== url) {
    console.log(`schedule push skipped (image changed): group=${group} member=${memberKey}`);
    return;
  }

  const memberName = member.name;
  const groupLabel = GROUP_LABELS[group];

  // 등록 시각을 문서에 남긴다 — 앱이 카드에 "11/18 등록"으로 보여 줘 지난주
  // 스케줄이 이번 주 것처럼 읽히지 않게 한다. 이 쓰기로 트리거가 다시 불리지만
  // schedule_image가 같아 위에서 바로 끝난다. 실패해도 푸시는 보낸다.
  try {
    await event.data.after.ref.update({ schedule_updated_at: FieldValue.serverTimestamp() });
  } catch (err) {
    console.error(`schedule timestamp failed: group=${group} member=${memberKey}`, err);
  }

  // 멱등 가드: Firestore 트리거는 at-least-once라 같은 쓰기 이벤트가 재전달될 수
  // 있고, 그때 before/after 비교만으로는 중복 발송을 못 막는다. 마지막으로 발송한
  // 이미지 URL을 기록해 두고 같으면 건너뛴다 (Admin 전용 컬렉션, 클라 규칙 불필요).
  const logRef = getFirestore().doc(`schedule_push_log/${group}_${memberKey}`);
  if ((await logRef.get()).data()?.lastImage === url) {
    console.log(`schedule push skipped (already sent): group=${group} member=${memberKey}`);
    return;
  }

  try {
    await getMessaging().send({
      topic: `schedule_${group}`,
      notification: {
        title: `${groupLabel} 스케줄 업데이트`,
        body: `${memberName} 이번 주 스케줄이 올라왔어요!`,
      },
      // 탭 시 앱이 이 그룹의 스케줄 탭을 연다 (NotificationTarget.fromData).
      data: { type: "schedule", group, memberKey },
      android: {
        priority: "high",
        notification: {
          channelId: "schedule_channel",
        },
      },
    });
    console.log(`schedule push sent: group=${group} member=${memberKey}`);
  } catch (err) {
    console.error(`schedule push failed: group=${group} member=${memberKey}`, err);
    throw err;
  }

  // 발송은 끝났으므로 기록 실패로 throw하지 않는다 — 재시도되면 알림이 두 번 간다.
  try {
    await logRef.set({ lastImage: url, sentAt: FieldValue.serverTimestamp() });
  } catch (err) {
    console.error(`schedule push log failed: group=${group} member=${memberKey}`, err);
  }
}

exports.onHoneyzScheduleWrite = onDocumentWritten(
  { document: "schedule/{memberKey}", region: "asia-northeast3", retry: true },
  (event) => handleScheduleWrite("honeyz", event)
);

exports.onAcaxiaScheduleWrite = onDocumentWritten(
  { document: "schedule_acaxia/{memberKey}", region: "asia-northeast3", retry: true },
  (event) => handleScheduleWrite("acaxia", event)
);

exports.onLymsltScheduleWrite = onDocumentWritten(
  { document: "schedule_lymslt/{memberKey}", region: "asia-northeast3", retry: true },
  (event) => handleScheduleWrite("lymslt", event)
);

// ─────────────────────────────────────────────────────────────────────────
// 서버측 라이브 폴링 → 아직 알림을 보내지 않은 방송(openDate 기준)이 OPEN이면
// 멤버별 토픽으로 방송 시작 푸시.
//
// 치지직은 비공식 polling 엔드포인트라, 이 함수가 유일한 백그라운드 라이브
// 감지 경로다. 클라 포그라운드 폴링(GlobalController)은 폴백으로 유지된다.
// ─────────────────────────────────────────────────────────────────────────

const CHZZK_TIMEOUT_MS = 8000;

// 푸시 유효 시간. 지정하지 않으면 FCM이 최대 4주 보관해, 꺼져 있던 폰이 켜질 때
// 이미 끝난 방송의 "방송 시작!"이나 지난 날의 "오늘은 생일!"이 뒤늦게 도착한다.
// 그 안에 연결되지 못한 기기에는 알림이 가지 않는다(의도한 동작).
// 스케줄 등록 알림과 위젯 갱신 무음 푸시는 늦게 와도 유효해 지정하지 않는다.
const LIVE_PUSH_TTL_MS = 2 * 60 * 60 * 1000;
// 생일 푸시는 KST 09:00 발송 — 15시간이면 그날 자정까지다.
const BIRTHDAY_PUSH_TTL_MS = 15 * 60 * 60 * 1000;

/**
 * 단일 멤버의 라이브 상태 조회. 실패 시 { ok: false }.
 * 타임아웃/네트워크 등 일시적 오류는 조용히 실패 처리하고, 호출부에서 직전
 * 상태를 유지해 거짓 CLOSE→OPEN 알림을 막는다.
 */
async function fetchLiveStatus(broadcastId) {
  const url = `https://api.chzzk.naver.com/polling/v2/channels/${broadcastId}/live-status`;
  const ac = new AbortController();
  const timer = setTimeout(() => ac.abort(), CHZZK_TIMEOUT_MS);
  try {
    const res = await fetch(url, {
      signal: ac.signal,
      // 클라우드 기본 UA는 봇처럼 보일 수 있어 브라우저 UA를 지정 (치지직 한정).
      headers: { "User-Agent": "Mozilla/5.0", Accept: "application/json" },
    });
    if (res.status !== 200) {
      // httpStatus는 호출부의 429/403(밴 의심) 백오프 판정에 쓰인다.
      console.warn(`chzzk live-status HTTP ${res.status}: ${broadcastId}`);
      return { ok: false, httpStatus: res.status };
    }
    // 200인데 기대 형식이 아니면(비공식 API 계약 변경 신호) 실패로 처리해 직전
    // 상태를 유지한다 — 판정은 live_logic.parseLiveContent(순수, 테스트 대상).
    const content = (await res.json()).content;
    if (content === null) {
      // 비방송으로 처리된다(parseLiveContent) — 채널 정지·삭제 가능성.
      console.warn(`chzzk live-status content null: ${broadcastId}`);
    }
    const parsed = parseLiveContent(content);
    if (!parsed) {
      console.error(`chzzk live-status 형식 변경 의심 (content.status 없음): ${broadcastId}`);
      return { ok: false };
    }
    return parsed;
  } catch (e) {
    console.warn(`chzzk fetch failed: ${broadcastId} (${e.message})`);
    return { ok: false };
  } finally {
    clearTimeout(timer);
  }
}

/**
 * 방송 썸네일 URL 조회 (비공식 live-detail). polling 응답엔 썸네일이 없어
 * 방송 시작 세션당 1회만 부른다(needsLiveImage). 보조 정보라 실패는 null.
 */
async function fetchLiveImageUrl(broadcastId) {
  const url = `https://api.chzzk.naver.com/service/v2/channels/${broadcastId}/live-detail`;
  try {
    const res = await fetch(url, {
      signal: AbortSignal.timeout(CHZZK_TIMEOUT_MS),
      headers: { "User-Agent": "Mozilla/5.0", Accept: "application/json" },
    });
    if (res.status !== 200) return null;
    return parseLiveImageUrl((await res.json()).content);
  } catch (e) {
    console.warn(`chzzk live-detail fetch failed: ${broadcastId} (${e.message})`);
    return null;
  }
}

exports.pollLiveStatus = onSchedule(
  {
    schedule: "every 1 minutes",
    timeZone: "Asia/Seoul",
    region: "asia-northeast3",
    memory: "256MiB",
    // 치지직·Firestore 응답 대기가 대부분인 I/O 작업이라 분할 vCPU(256MiB 기준
    // ~0.17)로 충분하다 — 기본 1 vCPU 대비 과금 vCPU-초가 약 1/6. 동시성은 1로 고정된다.
    cpu: "gcf_gen1",
    timeoutSeconds: 60,
    maxInstances: 1, // 겹쳐 실행되지 않게 단일 인스턴스로 제한
  },
  async () => {
    // 밤(KST 20–04시)은 2분, 심야(04–10시)는 3분 주기로 완화한다 — live_logic.isQuietHourSkip 참고.
    if (isQuietHourSkip(new Date())) return;

    const db = getFirestore();
    const ref = db.doc("live_status/current");
    const doc = (await ref.get()).data() || {};
    const prev = doc.members || {};
    // 집계가 비어 있으면(최초 배포·문서 삭제 직후) 지금 방송 중인 전원이 "방금
    // 시작"으로 보여 일괄 푸시가 나간다 — 이번 주기는 상태만 기록하고 알림은 생략.
    const firstRun = Object.keys(prev).length === 0;

    // 429/403(밴 의심) 감지 후 백오프 중이면 이번 주기는 쉰다 — 집계 문서가
    // 오래되면(5분) 클라가 직접 폴링으로 폴백하므로 화면 표시는 유지된다.
    if (typeof doc.rateLimitedUntil === "number" && doc.rateLimitedUntil > Date.now()) {
      console.warn(`chzzk 백오프 중 (~${new Date(doc.rateLimitedUntil).toISOString()}) — 주기 생략`);
      return;
    }

    const fetched = await Promise.all(
      ACTIVE_MEMBERS.map(async (m) => ({ m, r: await fetchLiveStatus(m.broadcastId) }))
    );

    // 한 멤버만 조회가 오래 실패하면 직전 OPEN을 비방송으로 만료한다
    // (live_logic.expireLongFailedLive). 이후 판정은 만료를 반영한 results로 한다.
    const anyOk = fetched.some(({ r }) => r.ok);
    const results = fetched.map(({ m, r }) => {
      const settled = expireLongFailedLive(prev[m.key], r, anyOk, Date.now());
      if (settled !== r) console.warn(`live 상태 만료 (조회 실패 지속): ${m.key}`);
      return { m, r: settled };
    });

    // 다음 상태·알림·종료 판정은 live_logic.nextMemberState(순수 함수, 테스트 대상).
    const nextMembers = {};
    const toNotify = [];
    const endedSessions = [];
    for (const { m, r } of results) {
      const { next, notify, ended } = nextMemberState(prev[m.key] || {}, r);
      // 성공 조회만 갱신 시각을 새로 찍는다 (실패는 직전 상태 그대로 유지).
      nextMembers[m.key] = r.ok
        ? { ...next, updatedAt: FieldValue.serverTimestamp() }
        : next;
      // 폴링 공백 뒤 재개 시 오래전에 시작한 방송까지 일괄 발송되지 않게 한다.
      if (notify && !firstRun && isRecentOpen(r.openDate, Date.now())) {
        toNotify.push({ m, r });
      }
      if (ended) endedSessions.push({ m, ended });
    }

    // 방송 시작 세션의 썸네일 URL을 채운다 (방송 중이고 아직 없는 멤버만 —
    // 보통 주기당 0~1건). 클라 라이브 카드가 표시한다.
    await Promise.all(
      ACTIVE_MEMBERS.filter((m) => needsLiveImage(nextMembers[m.key])).map(async (m) => {
        const imageUrl = await fetchLiveImageUrl(m.broadcastId);
        if (imageUrl) nextMembers[m.key].liveImageUrl = imageUrl;
      })
    );

    // 관측성: warn만으로는 폴링이 몇 시간 죽어도 아무도 모른다. 429/403과
    // 전원 실패 지속은 error로 승격해 Cloud Logging 알림 정책에 걸리게 한다.
    const rateLimited = fetched.some(
      ({ r }) => r.httpStatus === 429 || r.httpStatus === 403
    );
    const consecutiveAllFailures = !anyOk
      ? (doc.consecutiveAllFailures || 0) + 1
      : 0;
    if (rateLimited) {
      console.error("chzzk 429/403 감지 — 10분 백오프 진입 (밴 의심)");
    }
    if (consecutiveAllFailures >= 5) {
      console.error(
        `chzzk 폴링 전원 실패 ${consecutiveAllFailures}회 연속 — 차단/계약 변경 의심`
      );
    }

    // 발송을 집계 기록보다 먼저 수행하고, 성공한 방송만 lastNotifiedOpenDate에
    // 남긴다. 기록을 먼저 하면 발송이 한 번 실패했을 때 영영 재시도되지 않는다.
    // (기록 전에 함수가 죽으면 다음 주기에 중복 발송될 수 있으나, 누락보다 낫다.)
    for (const { m, r } of toNotify) {
      try {
        await getMessaging().send({
          topic: `live_${m.key}`,
          notification: {
            title: `${m.name} 방송 시작!`,
            body: r.liveTitle || "지금 라이브 중이에요",
          },
          data: { type: "live", broadcastId: m.broadcastId, memberKey: m.key },
          android: {
            priority: "high",
            ttl: LIVE_PUSH_TTL_MS,
            notification: { channelId: "live_channel" },
          },
        });
        console.log(`live push sent: ${m.key}`);
        nextMembers[m.key].lastNotifiedOpenDate = r.openDate;
      } catch (err) {
        console.error(`live push failed: ${m.key}`, err);
      }
    }

    // 종료된 방송 세션을 live_history/{memberKey}/sessions/{id}에 기록한다
    // (클라 멤버 프로필의 "지난 방송" 목록). 문서 ID를 openDate에서 파생해
    // 재실행돼도 같은 세션이 중복 생성되지 않는다. 베스트 에포트 — 기록이
    // 실패해도 집계 쓰기는 진행한다(다음 주기에 전이가 소진돼 그 세션만 유실).
    // 홈 "오늘 방송했어요"용 멤버별 마지막 세션 요약. 집계 문서에 함께 써서 클라가
    // 추가 읽기 없이 표시한다. 48시간 지난 항목은 정리해 문서를 작게 유지한다.
    const lastSessions = { ...(doc.lastSessions || {}) };
    for (const [key, s] of Object.entries(lastSessions)) {
      const endedMs =
        typeof s?.endedAt?.toMillis === "function" ? s.endedAt.toMillis() : 0;
      if (Date.now() - endedMs > 48 * 60 * 60 * 1000) delete lastSessions[key];
    }

    for (const { m, ended } of endedSessions) {
      const sessionId = ended.openDate.replace(/\D/g, "");
      const startedMs = parseKstOpenDate(ended.openDate);
      // 집계에서 읽은 updatedAt은 Firestore Timestamp(toMillis) — 없으면 now.
      const lastSeenMs =
        typeof ended.lastSeenLiveAt?.toMillis === "function"
          ? ended.lastSeenLiveAt.toMillis()
          : null;
      const record = {
        liveTitle: ended.liveTitle,
        liveCategoryValue: ended.liveCategoryValue,
        openDate: ended.openDate,
        // 절대 시각(Timestamp) — 클라가 기기 타임존과 무관하게 계산할 수 있게.
        startedAt: startedMs != null ? Timestamp.fromMillis(startedMs) : null,
        peakConcurrentUserCount: ended.peakConcurrentUserCount,
        // 마지막 OPEN 관측과 CLOSE 관측의 중간값 (±폴링 주기/2 오차).
        endedAt: Timestamp.fromMillis(estimateEndedAtMs(lastSeenMs, Date.now())),
      };
      lastSessions[m.key] = record;
      try {
        await db.doc(`live_history/${m.key}/sessions/${sessionId}`).set(record);
        console.log(`live session recorded: ${m.key} ${sessionId}`);
      } catch (err) {
        console.error(`live session record failed: ${m.key}`, err);
      }
    }

    // 멤버 전원의 상태를 집계 문서 1개에 한 번에 기록 (주기당 읽기1 + 쓰기1).
    // merge 없이 통째로 교체한다 — merge:true면 map이 깊은 병합되어, 카탈로그에서
    // 뺀 멤버의 옛 상태(OPEN 가능)가 문서에 영구 잔존한다.
    await ref.set({
      members: nextMembers,
      lastSessions,
      updatedAt: FieldValue.serverTimestamp(),
      consecutiveAllFailures,
      rateLimitedUntil: rateLimited ? Date.now() + 10 * 60 * 1000 : null,
    });

    // 홈 위젯 즉시 갱신: 방송 중 멤버 집합이 바뀐 주기에만 전원 구독 토픽으로
    // 무음 data 푸시를 보낸다(알림 표시 없음). 클라는 집계 문서를 다시 읽으므로
    // 반드시 위의 집계 쓰기 뒤에 보낸다. 실패해도 30분 주기 갱신이 폴백.
    //
    // 우선순위는 normal — 알림을 띄우지 않는 high 메시지가 반복되면 FCM이 앱의
    // high 메시지를 normal로 낮출 수 있어 방송 시작 알림까지 늦어진다. normal은
    // 기기가 깨어 있으면 바로 오고 Doze 중엔 깨어날 때 온다(화면이 꺼져 있으면
    // 위젯도 안 보인다). 밀린 갱신은 collapseKey로 마지막 한 건만 전달된다.
    if (liveSetChanged(prev, results)) {
      try {
        await getMessaging().send({
          topic: "live_widget",
          data: { type: "widget_refresh" },
          android: { priority: "normal", collapseKey: "widget_refresh" },
        });
        console.log("widget refresh push sent");
      } catch (err) {
        console.error("widget refresh push failed", err);
      }
    }
  }
);

// ─────────────────────────────────────────────────────────────────────────
// 생일 푸시 — 매일 KST 09:00에 Firestore 프로필의 birthday("MM-DD")가 오늘인
// 멤버를 찾아 그룹 토픽으로 발송한다.
//
// 별도 토픽/채널 없이 기존 schedule_{group} 토픽·schedule_channel 채널을
// 재사용한다 — 클라 변경 없이 현재 설치된 앱에도 즉시 동작하고, 그룹 알림을
// 끈 사용자에게는 가지 않는다(설정 일관성).
//
// 하루 1회라 일시 실패(Firestore 읽기·FCM 발송)가 그해 생일 알림 누락으로
// 이어진다 — 실패하면 throw해 Cloud Scheduler가 재시도하게 하고, 멤버별 발송
// 날짜를 birthday_push_log에 남겨 재시도 때 이미 보낸 멤버는 건너뛴다
// (Admin 전용 컬렉션, 클라 규칙 불필요).
// ─────────────────────────────────────────────────────────────────────────

exports.birthdayPush = onSchedule(
  {
    schedule: "0 9 * * *",
    timeZone: "Asia/Seoul",
    region: "asia-northeast3",
    memory: "256MiB",
    timeoutSeconds: 60,
    maxInstances: 1,
    retryCount: 3,
    minBackoffSeconds: 60,
  },
  async () => {
    const db = getFirestore();
    const now = new Date();
    const dateKey = kstDateKey(now);
    let failures = 0;

    for (const group of Object.keys(GROUP_LABELS)) {
      // 스트리머 컬렉션 이름은 그룹 이름과 동일 (firestore-data skill 참고).
      const snapshot = await db.collection(group).get();
      const profiles = {};
      snapshot.forEach((doc) => (profiles[doc.id] = doc.data()));

      for (const key of birthdayKeysOn(now, profiles)) {
        // 카탈로그에 없는 key(탈퇴/오타 문서·다른 그룹 컬렉션에 남은 문서)는
        // 발송하지 않는다.
        const member = ACTIVE_MEMBERS.find((m) => m.key === key && m.group === group);
        if (!member) continue;
        const name = member.name;

        const logRef = db.doc(`birthday_push_log/${group}_${key}`);
        if ((await logRef.get()).data()?.lastDate === dateKey) {
          console.log(`birthday push skipped (already sent): ${group}/${key}`);
          continue;
        }

        try {
          await getMessaging().send({
            topic: `schedule_${group}`,
            notification: {
              title: `오늘은 ${name} 생일! 🎂`,
              body: `${GROUP_LABELS[group]} ${name}에게 축하를 보내주세요 🎉`,
            },
            // 탭 시 앱이 이 멤버의 프로필을 연다 (NotificationTarget.fromData).
            data: { type: "birthday", group, memberKey: key },
            android: {
              priority: "high",
              ttl: BIRTHDAY_PUSH_TTL_MS,
              notification: { channelId: "schedule_channel" },
            },
          });
          console.log(`birthday push sent: ${group}/${key}`);
          await logRef.set({ lastDate: dateKey, sentAt: FieldValue.serverTimestamp() });
        } catch (err) {
          console.error(`birthday push failed: ${group}/${key}`, err);
          failures++;
        }
      }
    }

    // 한 건이라도 실패하면 재시도를 건다 — 이미 보낸 멤버는 위 기록으로 건너뛴다.
    if (failures > 0) throw new Error(`birthday push 실패 ${failures}건`);
  }
);

// ─────────────────────────────────────────────────────────────────────────
// 팔로워 수 일별 기록 — 매일 KST 09:05에 치지직 공식 Open API(Client 인증)로
// 전원 팔로워 수를 한 번에 조회해 follower_history/{memberKey}/daily/{yyyyMMdd}에
// 남긴다 (클라 멤버 프로필의 "팔로워 추이"). 공식 API라 비공식 폴링 엔드포인트와
// 달리 형식 변경 위험이 낮다. 자격 증명은 Secret Manager(CHZZK_CLIENT_ID /
// CHZZK_CLIENT_SECRET).
//
// 개발자센터 등록 앱은 90일간 "API Scope 사용량"이 0이면 삭제되는데, 위 채널 조회
// (Client 인증)는 사용량으로 집계되지 않는다. 그래서 기록을 마친 뒤 로그인 토큰으로
// 유저 정보 조회를 한 번 부른다(chzzk_app_keepalive.js). 이 함수를 내리면 앱 등록도
// 함께 사라질 수 있다.
// ─────────────────────────────────────────────────────────────────────────

const CHZZK_CLIENT_ID = defineSecret("CHZZK_CLIENT_ID");
const CHZZK_CLIENT_SECRET = defineSecret("CHZZK_CLIENT_SECRET");

exports.recordFollowerCounts = onSchedule(
  {
    schedule: "5 9 * * *",
    timeZone: "Asia/Seoul",
    region: "asia-northeast3",
    memory: "256MiB",
    timeoutSeconds: 60,
    maxInstances: 1,
    secrets: [CHZZK_CLIENT_ID, CHZZK_CLIENT_SECRET],
    // 하루 1회라 일시 실패(타임아웃·5xx)가 그날 기록 누락으로 이어진다 — 실패 시
    // Cloud Scheduler가 1·2·4분 뒤 재시도한다. 같은 날짜 문서를 덮어쓰므로 멱등.
    retryCount: 3,
    minBackoffSeconds: 60,
  },
  async () => {
    // 채널 조회는 요청당 20개까지 — 카탈로그 전원(현재 14명)이 한 번에 들어간다.
    // 멤버가 20명을 넘으면 나눠서 조회해야 한다.
    const ids = ACTIVE_MEMBERS.map((m) => m.broadcastId).join(",");
    const url = `https://openapi.chzzk.naver.com/open/v1/channels?channelIds=${ids}`;
    const res = await fetch(url, {
      headers: {
        "Client-Id": CHZZK_CLIENT_ID.value(),
        "Client-Secret": CHZZK_CLIENT_SECRET.value(),
        "Content-Type": "application/json",
      },
      signal: AbortSignal.timeout(CHZZK_TIMEOUT_MS),
    });
    if (res.status !== 200) {
      // 401/403은 자격 증명 문제, 429는 쿼터. throw해야 스케줄러 재시도가 걸린다
      // (자격 증명 문제면 재시도도 실패하지만 호출 3번 더일 뿐이다).
      throw new Error(`chzzk open api channels HTTP ${res.status}`);
    }
    const counts = followerCountsByKey(ACTIVE_MEMBERS, (await res.json())?.content?.data);
    if (Object.keys(counts).length === 0) {
      throw new Error("chzzk open api channels 응답에 유효한 followerCount 없음 (형식 변경 의심)");
    }

    // 일부 멤버만 빠지면(채널 ID 오류·채널 삭제) 그 멤버의 추이만 조용히 끊긴다 —
    // error로 남겨 알림 정책에 걸리게 한다. 나머지 멤버는 그대로 기록한다.
    const missing = ACTIVE_MEMBERS.filter((m) => !(m.key in counts)).map((m) => m.key);
    if (missing.length > 0) {
      console.error(`follower count 누락: ${missing.join(", ")} (채널 ID·채널 상태 확인)`);
    }

    const db = getFirestore();
    const dateKey = kstDateKey(new Date());
    const batch = db.batch();
    for (const [key, followerCount] of Object.entries(counts)) {
      batch.set(db.doc(`follower_history/${key}/daily/${dateKey}`), {
        followerCount,
        recordedAt: FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
    console.log(`follower counts recorded: ${dateKey} (${Object.keys(counts).length}명)`);

    // 등록 앱 유지용 호출. 실패해도 throw하지 않는다 — 재시도가 걸리면 팔로워 조회만
    // 다시 돌 뿐이고, 내일 다시 시도한다. error로 남겨 알림 정책에 걸리게 한다.
    try {
      await keepChzzkAppAlive({
        db,
        clientId: CHZZK_CLIENT_ID.value(),
        clientSecret: CHZZK_CLIENT_SECRET.value(),
      });
      console.log("chzzk app keepalive ok");
    } catch (e) {
      console.error(`chzzk app keepalive 실패 (90일 지속되면 앱 삭제): ${e.message}`);
    }
  }
);
