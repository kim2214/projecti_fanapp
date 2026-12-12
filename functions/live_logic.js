// 치지직 폴링의 순수 판정 로직 — I/O(Firestore/FCM/fetch) 없이 입력→출력만 다룬다.
// index.js에서 분리해 node --test(test/live_logic.test.js)로 검증한다.

/**
 * 치지직 polling 응답의 content를 집계용 결과로 변환한다.
 *
 * 기대 형식이 아니면(비공식 API 계약 변경 신호) null — 호출부가 실패로 취급해
 * 직전 상태를 유지한다. "CLOSE"로 오해석하면 방송 중 멤버 전원이 비방송으로
 * 덮이는 무증상 실패가 된다.
 *
 * 단, content가 명시적으로 null이면(채널 정지·삭제 가능성) 비방송으로 본다 —
 * 클라(ChzzkService.fetchLiveStatus)와 같은 해석이다. 실패로 두면 방송 중이던
 * 멤버가 집계에 OPEN으로 계속 남는다. 키 자체가 없는 경우(undefined)는 형식
 * 변경 신호라 여전히 null이다.
 */
function parseLiveContent(content) {
  if (content === null) return { ...CLOSED_RESULT };
  if (!content || typeof content.status !== "string") return null;
  return {
    ok: true,
    status: content.status,
    liveTitle: content.liveTitle ?? null,
    concurrentUserCount: content.concurrentUserCount ?? null,
    // 클라 홈 대시보드 라이브 카드가 카테고리를 표시하므로 함께 집계한다.
    liveCategoryValue: content.liveCategoryValue ?? null,
    openDate: content.openDate ?? null,
  };
}

/** 비방송으로 확정할 때 쓰는 조회 결과 (parseLiveContent의 반환 형식과 같다). */
const CLOSED_RESULT = Object.freeze({
  ok: true,
  status: "CLOSE",
  liveTitle: null,
  concurrentUserCount: null,
  liveCategoryValue: null,
  openDate: null,
});

/**
 * 한 멤버만 조회가 계속 실패할 때 OPEN을 언제까지 믿을지.
 * 정상 주기(최대 3분)의 열 배 — 일시 오류로는 넘지 않는다.
 */
const LIVE_FAILURE_EXPIRY_MS = 30 * 60 * 1000;

/**
 * 조회 실패가 오래 이어진 "방송 중" 멤버를 비방송으로 만료한다 — 만료 대상이면
 * CLOSE 결과를, 아니면 [result]를 그대로 돌려준다.
 *
 * nextMemberState는 실패 시 직전 상태를 유지하는데, 만료가 없으면 한 멤버만
 * 계속 실패할 때(채널 오류 등) 끝난 방송이 집계에 영영 OPEN으로 남는다
 * (클라 직접 폴링의 mergeDirectPoll과 같은 취지).
 *
 * [anyOk]: 이번 주기에 다른 멤버는 조회에 성공했는지. 전원 실패(차단·장애·형식
 * 변경)는 치지직 전체 문제라 판단 근거가 없으므로 만료하지 않는다.
 * 마지막 성공 시각(prev.updatedAt)을 모르면 만료하지 않는다.
 *
 * 만료가 틀렸더라도(아직 방송 중) 복구는 안전하다 — 같은 openDate엔 다시
 * 알리지 않고 최고 시청자도 이어받는다(nextMemberState의 끊김 처리).
 */
function expireLongFailedLive(prev, result, anyOk, nowMs) {
  if (result.ok || !anyOk || prev?.status !== "OPEN") return result;
  const lastOkMs =
    typeof prev.updatedAt?.toMillis === "function" ? prev.updatedAt.toMillis() : null;
  if (lastOkMs == null || nowMs - lastOkMs <= LIVE_FAILURE_EXPIRY_MS) return result;
  return { ...CLOSED_RESULT };
}

/**
 * 한 멤버의 직전 상태 + 폴링 결과 → 다음 상태·알림 여부·종료된 세션.
 *
 * - 조회 실패: 직전 상태를 그대로 유지, 알림/종료 없음 (거짓 전이 방지)
 * - 같은 방송(openDate)엔 1회만 알림 — 상태 플랩에도 중복 발송 방지.
 *   lastNotifiedOpenDate는 발송 "성공" 후에만 기록되므로(index.js 발송 루프),
 *   발송이 실패한 방송은 다음 주기에 자동 재시도된다.
 * - openDate가 없으면 중복 판정이 불가능해 매 주기 재발송될 수 있으므로 생략.
 * - `ended`: OPEN이던 방송이 끝났거나(CLOSE) openDate가 바뀌면(즉시 재시작)
 *   직전 세션의 메타를 반환 — index.js가 live_history에 기록한다.
 *   openDate가 없던 세션은 식별/중복 방지가 불가능해 기록하지 않는다.
 * - `peakConcurrentUserCount`: 같은 세션(openDate) 동안의 최고 동시 시청자.
 *   새 세션이면 리셋, 종료 기록에 쓰인다.
 * - `endedOpenDate`/`endedPeak`: 직전에 끝난 세션의 openDate와 최고 시청자.
 *   치지직이 방송 중에 잠깐 CLOSE를 돌려줬다가 같은 openDate로 다시 OPEN이
 *   되면(끊김) 최고 시청자를 0부터 다시 세지 않고 이어받는다. 끊김 시점에 세션이
 *   한 번 기록되지만, 실제 종료 때 같은 문서(openDate 파생 ID)를 덮어쓴다.
 */
function nextMemberState(prev, result) {
  if (!result.ok) return { next: prev, notify: false, ended: null };

  const isLive = result.status === "OPEN";
  const wasLive = prev.status === "OPEN";
  const sameSession = isLive && wasLive && prev.openDate === result.openDate;
  const already =
    prev.lastNotifiedOpenDate && prev.lastNotifiedOpenDate === result.openDate;

  const ended =
    wasLive && !sameSession && prev.openDate
      ? {
          openDate: prev.openDate,
          liveTitle: prev.liveTitle ?? null,
          liveCategoryValue: prev.liveCategoryValue ?? null,
          // 구버전 집계(peak 미기록)와의 호환: 마지막 시청자 수로 폴백.
          peakConcurrentUserCount:
            prev.peakConcurrentUserCount ?? prev.concurrentUserCount ?? null,
          // 마지막으로 OPEN을 본 시각(집계 updatedAt) — 종료 시각 추정에 쓴다.
          lastSeenLiveAt: prev.updatedAt ?? null,
        }
      : null;

  // 방금 끝난 세션이 있으면 그 값을, 아니면 직전 값을 이어받는다(CLOSE가 이어지는 동안).
  const endedOpenDate = ended ? ended.openDate : (prev.endedOpenDate ?? null);
  const endedPeak = ended ? ended.peakConcurrentUserCount : (prev.endedPeak ?? null);
  // 같은 방송이 끊겼다 이어진 것이면 끊기기 전 최고 시청자에서 이어 센다.
  const resumedPeak =
    isLive && !sameSession && result.openDate != null && endedOpenDate === result.openDate
      ? (endedPeak ?? 0)
      : 0;

  return {
    next: {
      status: result.status,
      liveTitle: result.liveTitle,
      concurrentUserCount: result.concurrentUserCount,
      liveCategoryValue: result.liveCategoryValue,
      openDate: result.openDate,
      lastNotifiedOpenDate: prev.lastNotifiedOpenDate ?? null,
      // 썸네일 URL은 세션당 1회만 별도 조회한다 — 같은 세션이면 이어받고,
      // 새 세션·종료면 비운다 (채움 여부는 needsLiveImage → index.js).
      liveImageUrl: sameSession ? (prev.liveImageUrl ?? null) : null,
      peakConcurrentUserCount: isLive
        ? Math.max(
            sameSession ? (prev.peakConcurrentUserCount ?? 0) : resumedPeak,
            result.concurrentUserCount ?? 0
          )
        : null,
      endedOpenDate,
      endedPeak,
    },
    notify: Boolean(isLive && !already && result.openDate != null),
    ended,
  };
}

/**
 * 1분 스케줄 중 이번 분을 건너뛸지 — 시간대별로 실제 폴링 주기를 늦춘다.
 *
 * - 심야(KST 04:00–09:59): 3분 주기 — 시청이 드문 시간대에 단일 egress IP로
 *   치지직에 10req/분을 계속 보내는 밴 리스크 완화.
 * - 밤(KST 20:00–03:59): 2분 주기 — 방송 중인 멤버는 많아도 새로 시작하는 방송은
 *   적어(26.08.28–10.11 세션 260건 중 10%) 시작 푸시 지연이 드물다. 실행 비용 절감.
 * - 그 외(KST 10:00–19:59, 시작의 82%): 매분.
 *
 * 최대 주기 3분은 클라의 집계 stale 판정(5분)보다 짧아 폴백을 유발하지 않는다.
 */
function isQuietHourSkip(date) {
  const kstHour = (date.getUTCHours() + 9) % 24;
  const minute = date.getUTCMinutes();
  if (kstHour >= 4 && kstHour < 10) return minute % 3 !== 0;
  if (kstHour >= 20 || kstHour < 4) return minute % 2 !== 0;
  return false;
}

/**
 * 치지직 openDate("yyyy-MM-dd HH:mm:ss", KST)를 epoch ms로 변환한다.
 * 형식이 다르면 null. 클라가 문자열을 기기 로컬로 해석하면 해외 사용자에게
 * 방송 길이가 시차만큼 틀어지므로, 서버가 절대 시각(Timestamp)으로 저장한다.
 */
function parseKstOpenDate(openDate) {
  const m = /^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}):(\d{2})$/.exec(
    openDate ?? ""
  );
  if (!m) return null;
  const [, y, mo, d, h, mi, sec] = m.map(Number);
  return Date.UTC(y, mo - 1, d, h, mi, sec) - 9 * 60 * 60 * 1000;
}

/**
 * 관측 공백 허용치. 정상 주기(1분·밤 2분·심야 3분)와 429 백오프(10분)를 넘는 공백은
 * 폴링이 멈췄다 재개된 것(빌링 중단·배포 장애 등)으로 본다.
 */
const MAX_OBSERVATION_GAP_MS = 30 * 60 * 1000;

/**
 * 종료 시각 추정(epoch ms). 실제 종료는 "마지막으로 OPEN을 본 폴링"과
 * "CLOSE를 처음 본 폴링(now)" 사이 어딘가이므로 중간값을 쓴다 — 오차가
 * 폴링 주기의 절반(±30초, 밤 ±60초, 심야 ±90초)으로 줄어든다. 직전 시각이 없으면 now.
 *
 * 공백이 허용치를 넘으면(폴링 중단 후 재개) 중간값은 수일짜리 가짜 방송이 되므로
 * 마지막 OPEN 관측 시각을 쓴다 — "적어도 그때까지는 방송했다"는 확실한 하한이고,
 * 홈 "오늘 방송했어요"(오늘 종료만 표시)에도 옛 방송이 끼지 않는다.
 */
function estimateEndedAtMs(lastSeenLiveMs, nowMs) {
  if (typeof lastSeenLiveMs !== "number" || lastSeenLiveMs > nowMs) return nowMs;
  if (nowMs - lastSeenLiveMs > MAX_OBSERVATION_GAP_MS) return lastSeenLiveMs;
  return Math.round((lastSeenLiveMs + nowMs) / 2);
}

/** 방송 시작 푸시를 보낼 수 있는 시작 후 경과 시간 상한. */
const LIVE_NOTIFY_WINDOW_MS = 15 * 60 * 1000;

/**
 * 방송 시작 푸시를 보내기에 아직 "방금 시작"인가. 폴링이 멈췄다 재개되면
 * 공백 동안 시작된 방송이 전부 미알림 상태라, 몇 시간 전에 시작한 방송까지
 * "방송 시작!"이 한꺼번에 나간다(firstRun 가드는 빈 집계만 막는다).
 *
 * 창(15분)은 발송 실패 재시도·429 백오프(10분)를 덮을 만큼 둔다. openDate
 * 형식이 바뀌어 해석할 수 없으면 true — 알림이 조용히 전부 끊기는 것보다 낫다.
 */
function isRecentOpen(openDate, nowMs) {
  const startedMs = parseKstOpenDate(openDate);
  if (startedMs == null) return true;
  return nowMs - startedMs <= LIVE_NOTIFY_WINDOW_MS;
}

/**
 * 이번 주기에 "방송 중 멤버 집합"이 바뀌었는지(OPEN↔CLOSE 전이가 하나라도).
 * 조회 실패 멤버는 판정에서 제외한다. 홈 위젯 즉시 갱신용 무음 푸시의 발송 조건 —
 * 시청자 수 변화까지 포함하면 매 분 푸시가 나가므로 집합 변화만 본다.
 */
function liveSetChanged(prevMembers, results) {
  return results.some(({ m, r }) => {
    if (!r.ok) return false;
    const wasLive = (prevMembers[m.key] || {}).status === "OPEN";
    return wasLive !== (r.status === "OPEN");
  });
}

/**
 * 이 주기에 썸네일 URL을 조회해야 하는가 — 방송 중인데 아직 URL이 없을 때만.
 * (조회는 비공식 live-detail 엔드포인트라 최소 호출: 세션당 1회, 실패해도
 *  다음 주기에 다시 시도되며 없으면 카드가 썸네일 없이 그려진다.)
 */
function needsLiveImage(next) {
  return next.status === "OPEN" && !next.liveImageUrl;
}

/**
 * live-detail 응답 content에서 썸네일 URL 템플릿을 꺼낸다. 형식이 다르면 null.
 * URL엔 `{type}` 크기 자리표시자가 들어 있다 — 치환은 클라(LiveCheckModel)가 한다.
 */
function parseLiveImageUrl(content) {
  const url = content?.liveImageUrl;
  return typeof url === "string" && url.startsWith("https://") ? url : null;
}

module.exports = {
  parseLiveContent,
  needsLiveImage,
  parseLiveImageUrl,
  expireLongFailedLive,
  nextMemberState,
  isQuietHourSkip,
  parseKstOpenDate,
  estimateEndedAtMs,
  isRecentOpen,
  liveSetChanged,
};
