// schedule_logic.js 순수 판정 로직 테스트 — `npm test`(node --test)로 실행.
const { test } = require("node:test");
const assert = require("node:assert/strict");
const { SCHEDULE_PUSH_MAX_AGE_MS, isExpiredScheduleEvent } = require("../schedule_logic");

const EVENT_TIME = "2026-12-16T01:00:00.123456Z";
const eventMs = Date.parse(EVENT_TIME);

test("isExpiredScheduleEvent: 상한까지는 재시도하고 넘으면 버린다", () => {
  assert.equal(isExpiredScheduleEvent(EVENT_TIME, eventMs), false);
  assert.equal(isExpiredScheduleEvent(EVENT_TIME, eventMs + SCHEDULE_PUSH_MAX_AGE_MS), false);
  assert.equal(isExpiredScheduleEvent(EVENT_TIME, eventMs + SCHEDULE_PUSH_MAX_AGE_MS + 1), true);
});

test("isExpiredScheduleEvent: 시각을 읽을 수 없으면 버리지 않는다", () => {
  assert.equal(isExpiredScheduleEvent(undefined, eventMs), false);
  assert.equal(isExpiredScheduleEvent("", eventMs), false);
});
