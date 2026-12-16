// 스케줄 푸시의 순수 판정 로직 — I/O 없이 입력→출력만 다룬다.
// index.js(handleScheduleWrite)에서 사용하고 test/schedule_logic.test.js로 검증한다.

/**
 * 이 시간이 지난 쓰기 이벤트는 재시도하지 않고 버린다. 트리거의 retry는 성공할
 * 때까지 최대 24시간 되풀이하므로, 끝을 정하지 않으면 계속 실패하는 발송이
 * 하루 종일 돌거나 한참 늦은 알림이 간다.
 */
const SCHEDULE_PUSH_MAX_AGE_MS = 60 * 60 * 1000;

/**
 * 이벤트 발생 시각(CloudEvent time, ISO 문자열)이 너무 오래됐는지.
 * 시각을 읽을 수 없으면 false — 알림을 빠뜨리는 것보다 보내는 쪽이 낫다.
 */
function isExpiredScheduleEvent(eventTime, nowMs) {
  const eventMs = Date.parse(eventTime);
  return !Number.isNaN(eventMs) && nowMs - eventMs > SCHEDULE_PUSH_MAX_AGE_MS;
}

module.exports = { SCHEDULE_PUSH_MAX_AGE_MS, isExpiredScheduleEvent };
