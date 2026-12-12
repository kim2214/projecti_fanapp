// live_logic.js 순수 판정 로직 테스트 — `npm test`(node --test)로 실행.
// I/O가 없으므로 emulator·네트워크 없이 돈다 (`npm test`).
const { test } = require("node:test");
const assert = require("node:assert/strict");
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
} = require("../live_logic");

test("parseLiveContent: 정상 content를 집계 결과로 변환", () => {
  const r = parseLiveContent({
    status: "OPEN",
    liveTitle: "제목",
    concurrentUserCount: 1234,
    liveCategoryValue: "Just Chatting",
    openDate: "2026-08-24 20:00:00",
  });
  assert.deepEqual(r, {
    ok: true,
    status: "OPEN",
    liveTitle: "제목",
    concurrentUserCount: 1234,
    liveCategoryValue: "Just Chatting",
    openDate: "2026-08-24 20:00:00",
  });
});

test("parseLiveContent: content 누락/형식 변경이면 null — CLOSE로 오해석 금지", () => {
  assert.equal(parseLiveContent(undefined), null);
  assert.equal(parseLiveContent({}), null);
  assert.equal(parseLiveContent({ status: 123 }), null);
});

test("parseLiveContent: content가 명시적 null이면 비방송 (채널 정지·삭제 — 클라와 같은 해석)", () => {
  assert.deepEqual(parseLiveContent(null), {
    ok: true,
    status: "CLOSE",
    liveTitle: null,
    concurrentUserCount: null,
    liveCategoryValue: null,
    openDate: null,
  });
});

test("expireLongFailedLive: 한 멤버만 30분 넘게 실패하면 OPEN을 비방송으로 만료", () => {
  const min = 60 * 1000;
  const now = Date.UTC(2026, 11, 12, 3, 0);
  const openSince = (ms) => ({ status: "OPEN", openDate: "d1", updatedAt: { toMillis: () => ms } });
  const failed = { ok: false };

  const expired = expireLongFailedLive(openSince(now - 31 * min), failed, true, now);
  assert.equal(expired.ok, true);
  assert.equal(expired.status, "CLOSE");
  // 만료 결과를 nextMemberState에 넣으면 세션이 종료로 기록된다.
  const prev = openSince(now - 31 * min);
  assert.equal(nextMemberState(prev, expired).ended.openDate, "d1");

  // 경계: 정확히 30분까지는 직전 상태 유지
  assert.equal(expireLongFailedLive(openSince(now - 30 * min), failed, true, now), failed);
});

test("expireLongFailedLive: 만료하지 않는 경우", () => {
  const min = 60 * 1000;
  const now = Date.UTC(2026, 11, 12, 3, 0);
  const old = { toMillis: () => now - 120 * min };
  const failed = { ok: false, httpStatus: 500 };
  // 전원 실패(차단·장애)는 판단 근거가 없다
  assert.equal(expireLongFailedLive({ status: "OPEN", updatedAt: old }, failed, false, now), failed);
  // 비방송이던 멤버는 만료할 것이 없다
  assert.equal(expireLongFailedLive({ status: "CLOSE", updatedAt: old }, failed, true, now), failed);
  // 마지막 성공 시각을 모르면 유지
  assert.equal(expireLongFailedLive({ status: "OPEN" }, failed, true, now), failed);
  // 첫 관측(직전 상태 없음)
  assert.equal(expireLongFailedLive(undefined, failed, true, now), failed);
  // 성공 결과는 그대로
  const ok = { ok: true, status: "OPEN", openDate: "d1" };
  assert.equal(expireLongFailedLive({ status: "OPEN", updatedAt: old }, ok, true, now), ok);
});

test("nextMemberState: 조회 실패면 직전 상태 유지 + 알림 없음", () => {
  const prev = { status: "OPEN", openDate: "d1", lastNotifiedOpenDate: "d1" };
  const { next, notify } = nextMemberState(prev, { ok: false });
  assert.equal(next, prev);
  assert.equal(notify, false);
});

test("nextMemberState: 새 방송(미알림 openDate)이면 알림", () => {
  const { next, notify } = nextMemberState(
    { status: "CLOSE", lastNotifiedOpenDate: "old" },
    { ok: true, status: "OPEN", openDate: "d2", liveTitle: "t" }
  );
  assert.equal(notify, true);
  // 기록은 발송 성공 후에만 index.js가 한다 — 여기선 직전 값을 그대로 넘긴다.
  assert.equal(next.lastNotifiedOpenDate, "old");
  assert.equal(next.status, "OPEN");
});

test("nextMemberState: 같은 방송(openDate)엔 재알림 없음 — 플랩/재기록 방지", () => {
  const { notify } = nextMemberState(
    { status: "CLOSE", lastNotifiedOpenDate: "d1" },
    { ok: true, status: "OPEN", openDate: "d1" }
  );
  assert.equal(notify, false);
});

test("nextMemberState: 발송 실패로 기록이 안 됐으면 다음 주기에 재시도", () => {
  // 직전 주기에 OPEN으로 기록됐지만 발송 실패 → lastNotifiedOpenDate는 null.
  const { notify } = nextMemberState(
    { status: "OPEN", openDate: "d1", lastNotifiedOpenDate: null },
    { ok: true, status: "OPEN", openDate: "d1" }
  );
  assert.equal(notify, true);
});

test("nextMemberState: openDate 없으면 알림 생략 (매 주기 재발송 방지)", () => {
  const { notify } = nextMemberState(
    {},
    { ok: true, status: "OPEN", openDate: null }
  );
  assert.equal(notify, false);
});

test("nextMemberState: CLOSE 결과는 알림 없음", () => {
  const { next, notify } = nextMemberState(
    { status: "OPEN", openDate: "d1", lastNotifiedOpenDate: "d1" },
    { ok: true, status: "CLOSE", openDate: null }
  );
  assert.equal(notify, false);
  assert.equal(next.status, "CLOSE");
  assert.equal(next.lastNotifiedOpenDate, "d1");
});

test("nextMemberState: OPEN→CLOSE면 직전 세션을 ended로 반환", () => {
  const { next, ended } = nextMemberState(
    {
      status: "OPEN",
      openDate: "d1",
      liveTitle: "제목",
      liveCategoryValue: "cat",
      peakConcurrentUserCount: 500,
    },
    { ok: true, status: "CLOSE", openDate: null }
  );
  assert.deepEqual(ended, {
    openDate: "d1",
    liveTitle: "제목",
    liveCategoryValue: "cat",
    peakConcurrentUserCount: 500,
    lastSeenLiveAt: null, // 집계에 updatedAt이 없으면 null (index.js가 now로 대체)
  });
  assert.equal(next.peakConcurrentUserCount, null);
});

test("nextMemberState: OPEN인 채 openDate가 바뀌면(즉시 재시작) 직전 세션 종료 + 새 세션 알림", () => {
  const { ended, notify, next } = nextMemberState(
    { status: "OPEN", openDate: "d1", lastNotifiedOpenDate: "d1", peakConcurrentUserCount: 300 },
    { ok: true, status: "OPEN", openDate: "d2", concurrentUserCount: 10 }
  );
  assert.equal(ended.openDate, "d1");
  assert.equal(notify, true);
  // 새 세션이므로 peak는 리셋되어 현재 시청자 수부터 다시 센다.
  assert.equal(next.peakConcurrentUserCount, 10);
});

test("nextMemberState: 같은 세션이면 peak는 누적 최대", () => {
  const { next, ended } = nextMemberState(
    { status: "OPEN", openDate: "d1", peakConcurrentUserCount: 500 },
    { ok: true, status: "OPEN", openDate: "d1", concurrentUserCount: 300 }
  );
  assert.equal(next.peakConcurrentUserCount, 500);
  assert.equal(ended, null);
});

test("nextMemberState: openDate 없던 세션은 종료돼도 기록하지 않음", () => {
  const { ended } = nextMemberState(
    { status: "OPEN", openDate: null },
    { ok: true, status: "CLOSE", openDate: null }
  );
  assert.equal(ended, null);
});

test("nextMemberState: peak 미기록(구버전 집계) 세션은 마지막 시청자 수로 폴백", () => {
  const { ended } = nextMemberState(
    { status: "OPEN", openDate: "d1", concurrentUserCount: 42 },
    { ok: true, status: "CLOSE", openDate: null }
  );
  assert.equal(ended.peakConcurrentUserCount, 42);
});

test("nextMemberState: 조회 실패 시엔 종료로 판정하지 않음", () => {
  const { ended } = nextMemberState(
    { status: "OPEN", openDate: "d1" },
    { ok: false }
  );
  assert.equal(ended, null);
});

test("isQuietHourSkip: 심야(KST 04–10시)는 3분 배수 분에만 폴링", () => {
  // UTC 20:01 = KST 05:01 → 심야, 분%3!=0 → skip
  assert.equal(isQuietHourSkip(new Date(Date.UTC(2026, 0, 1, 20, 1))), true);
  // UTC 20:03 = KST 05:03 → 심야지만 분%3==0 → 폴링
  assert.equal(isQuietHourSkip(new Date(Date.UTC(2026, 0, 1, 20, 3))), false);
  // 경계: KST 04:01 → skip, KST 10:01(심야 종료 후) → 폴링
  assert.equal(isQuietHourSkip(new Date(Date.UTC(2026, 0, 1, 19, 1))), true);
  assert.equal(isQuietHourSkip(new Date(Date.UTC(2026, 0, 2, 1, 1))), false);
});

test("isQuietHourSkip: 밤(KST 20–04시)은 짝수 분에만 폴링", () => {
  // UTC 11:01 = KST 20:01 → skip, UTC 11:02 = KST 20:02 → 폴링
  assert.equal(isQuietHourSkip(new Date(Date.UTC(2026, 0, 1, 11, 1))), true);
  assert.equal(isQuietHourSkip(new Date(Date.UTC(2026, 0, 1, 11, 2))), false);
  // 자정 넘어 KST 03:59 → skip(홀수), KST 03:58 → 폴링
  assert.equal(isQuietHourSkip(new Date(Date.UTC(2026, 0, 1, 18, 59))), true);
  assert.equal(isQuietHourSkip(new Date(Date.UTC(2026, 0, 1, 18, 58))), false);
  // 경계: KST 19:59(밤 시작 전)는 홀수 분이어도 폴링
  assert.equal(isQuietHourSkip(new Date(Date.UTC(2026, 0, 1, 10, 59))), false);
});

test("isQuietHourSkip: 주간(KST 14시)은 항상 폴링", () => {
  assert.equal(isQuietHourSkip(new Date(Date.UTC(2026, 0, 1, 5, 1))), false);
  assert.equal(isQuietHourSkip(new Date(Date.UTC(2026, 0, 1, 5, 3))), false);
});

test("nextMemberState: ended에 마지막 OPEN 관측 시각(updatedAt)을 넘긴다", () => {
  const seen = { toMillis: () => 123 };
  const { ended } = nextMemberState(
    { status: "OPEN", openDate: "d1", updatedAt: seen },
    { ok: true, status: "CLOSE", openDate: null }
  );
  assert.equal(ended.lastSeenLiveAt, seen);
});

test("parseKstOpenDate: KST 문자열을 UTC epoch ms로 (KST 20:00 = UTC 11:00)", () => {
  assert.equal(
    parseKstOpenDate("2026-08-24 20:00:00"),
    Date.UTC(2026, 7, 24, 11, 0, 0)
  );
  // KST 자정 직후는 UTC 전날
  assert.equal(
    parseKstOpenDate("2026-08-25 00:30:00"),
    Date.UTC(2026, 7, 24, 15, 30, 0)
  );
});

test("parseKstOpenDate: 형식이 다르면 null", () => {
  assert.equal(parseKstOpenDate(null), null);
  assert.equal(parseKstOpenDate(""), null);
  assert.equal(parseKstOpenDate("2026-08-24T20:00:00"), null);
  assert.equal(parseKstOpenDate("2026-08-24"), null);
});

test("estimateEndedAtMs: 마지막 OPEN 관측과 now의 중간값, 없으면 now", () => {
  assert.equal(estimateEndedAtMs(1000, 3000), 2000);
  assert.equal(estimateEndedAtMs(null, 3000), 3000);
  assert.equal(estimateEndedAtMs(undefined, 3000), 3000);
  // 시계 역행(직전 시각이 미래)이면 now로 안전 처리
  assert.equal(estimateEndedAtMs(5000, 3000), 3000);
});

test("estimateEndedAtMs: 관측 공백이 30분을 넘으면(폴링 중단 후 재개) 마지막 OPEN 관측 시각", () => {
  const min = 60 * 1000;
  const seen = Date.UTC(2026, 8, 18, 11, 51);
  // 12일 공백 — 중간값(약 6일 뒤)이 아니라 마지막으로 본 시각
  assert.equal(estimateEndedAtMs(seen, seen + 12 * 24 * 60 * min), seen);
  // 429 백오프(10분) 수준의 공백은 여전히 중간값
  assert.equal(estimateEndedAtMs(seen, seen + 11 * min), seen + 5.5 * min);
  // 경계: 정확히 30분은 중간값
  assert.equal(estimateEndedAtMs(seen, seen + 30 * min), seen + 15 * min);
});

test("isRecentOpen: 시작 15분 이내만 방송 시작 푸시 대상", () => {
  const open = "2026-09-30 20:00:00"; // KST = UTC 11:00
  const startedMs = Date.UTC(2026, 8, 30, 11, 0, 0);
  const min = 60 * 1000;
  assert.equal(isRecentOpen(open, startedMs + 1 * min), true);
  assert.equal(isRecentOpen(open, startedMs + 15 * min), true);
  // 폴링 공백 뒤 재개 — 몇 시간 전 시작한 방송엔 "방송 시작!"을 보내지 않는다
  assert.equal(isRecentOpen(open, startedMs + 16 * min), false);
  assert.equal(isRecentOpen(open, startedMs + 3 * 60 * min), false);
  // 서버 시계가 약간 느려 시작 시각이 미래로 보여도 발송
  assert.equal(isRecentOpen(open, startedMs - 1 * min), true);
});

test("isRecentOpen: openDate 형식을 해석할 수 없으면 true — 알림이 조용히 끊기지 않게", () => {
  assert.equal(isRecentOpen("2026-09-30T20:00:00", Date.now()), true);
  assert.equal(isRecentOpen(null, Date.now()), true);
});

test("liveSetChanged: OPEN↔CLOSE 전이가 하나라도 있으면 true", () => {
  const prev = { a: { status: "OPEN" }, b: { status: "CLOSE" } };
  const same = [
    { m: { key: "a" }, r: { ok: true, status: "OPEN", concurrentUserCount: 999 } },
    { m: { key: "b" }, r: { ok: true, status: "CLOSE" } },
  ];
  assert.equal(liveSetChanged(prev, same), false); // 시청자 수 변화는 무시
  const ended = [{ m: { key: "a" }, r: { ok: true, status: "CLOSE" } }];
  assert.equal(liveSetChanged(prev, ended), true);
  const started = [{ m: { key: "b" }, r: { ok: true, status: "OPEN" } }];
  assert.equal(liveSetChanged(prev, started), true);
});

test("liveSetChanged: 조회 실패·미기록 멤버 처리", () => {
  // 실패는 전이로 보지 않는다
  assert.equal(liveSetChanged({ a: { status: "OPEN" } }, [{ m: { key: "a" }, r: { ok: false } }]), false);
  // 미기록(첫 관측) 멤버가 OPEN이면 전이
  assert.equal(liveSetChanged({}, [{ m: { key: "c" }, r: { ok: true, status: "OPEN" } }]), true);
  assert.equal(liveSetChanged({}, [{ m: { key: "c" }, r: { ok: true, status: "CLOSE" } }]), false);
});

test("nextMemberState: 썸네일 URL은 같은 세션에서만 이어받고 새 세션·종료면 비운다", () => {
  const prev = { status: "OPEN", openDate: "2026-09-14 10:00:00", liveImageUrl: "https://img/{type}.jpg" };
  const same = nextMemberState(prev, { ok: true, status: "OPEN", openDate: "2026-09-14 10:00:00" });
  assert.equal(same.next.liveImageUrl, "https://img/{type}.jpg");
  const restarted = nextMemberState(prev, { ok: true, status: "OPEN", openDate: "2026-09-14 11:00:00" });
  assert.equal(restarted.next.liveImageUrl, null);
  const closed = nextMemberState(prev, { ok: true, status: "CLOSE", openDate: null });
  assert.equal(closed.next.liveImageUrl, null);
});

test("needsLiveImage: 방송 중이고 URL이 없을 때만 true", () => {
  assert.equal(needsLiveImage({ status: "OPEN" }), true);
  assert.equal(needsLiveImage({ status: "OPEN", liveImageUrl: "https://x/{type}.jpg" }), false);
  assert.equal(needsLiveImage({ status: "CLOSE" }), false);
  assert.equal(needsLiveImage({}), false);
});

test("parseLiveImageUrl: https 문자열만 통과, 그 외(형식 변경)는 null", () => {
  assert.equal(parseLiveImageUrl({ liveImageUrl: "https://a/b/image_{type}.jpg" }), "https://a/b/image_{type}.jpg");
  assert.equal(parseLiveImageUrl({ liveImageUrl: null }), null);
  assert.equal(parseLiveImageUrl({ liveImageUrl: 123 }), null);
  assert.equal(parseLiveImageUrl(undefined), null);
});

test("nextMemberState: 같은 방송이 끊겼다 이어지면 최고 시청자를 이어받는다", () => {
  const live = { status: "OPEN", openDate: "d1", lastNotifiedOpenDate: "d1", peakConcurrentUserCount: 500 };
  // 끊김: CLOSE 관측 → 세션이 한 번 기록되고, 끝난 세션 정보가 상태에 남는다.
  const closed = nextMemberState(live, { ok: true, status: "CLOSE", openDate: null });
  assert.equal(closed.ended.peakConcurrentUserCount, 500);
  assert.equal(closed.next.endedOpenDate, "d1");
  assert.equal(closed.next.endedPeak, 500);
  // CLOSE가 이어져도 유지된다.
  const stillClosed = nextMemberState(closed.next, { ok: true, status: "CLOSE", openDate: null });
  assert.equal(stillClosed.next.endedPeak, 500);
  // 같은 openDate로 재개: 0부터가 아니라 500에서 이어 센다. 알림도 다시 가지 않는다.
  const resumed = nextMemberState(stillClosed.next, {
    ok: true, status: "OPEN", openDate: "d1", concurrentUserCount: 120,
  });
  assert.equal(resumed.next.peakConcurrentUserCount, 500);
  assert.equal(resumed.notify, false);
  // 실제 종료 기록에는 끊기기 전 최고치가 남는다.
  const ended = nextMemberState(resumed.next, { ok: true, status: "CLOSE", openDate: null });
  assert.equal(ended.ended.peakConcurrentUserCount, 500);
});

test("nextMemberState: 다른 방송(openDate가 다름)은 최고 시청자를 새로 센다", () => {
  const closed = { status: "CLOSE", endedOpenDate: "d1", endedPeak: 500 };
  const { next } = nextMemberState(closed, {
    ok: true, status: "OPEN", openDate: "d2", concurrentUserCount: 30,
  });
  assert.equal(next.peakConcurrentUserCount, 30);
});
