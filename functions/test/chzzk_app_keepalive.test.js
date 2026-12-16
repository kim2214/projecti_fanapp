// chzzk_app_keepalive.js 테스트 — 가짜 Firestore·fetch로 호출 순서와 실패 처리를 검증한다.
const { test } = require("node:test");
const assert = require("node:assert/strict");
const { keepChzzkAppAlive, TOKEN_DOC, STATUS_DOC } = require("../chzzk_app_keepalive");

/** 호출 순서를 남기는 가짜 Firestore 와 fetch. */
function setup({ stored = { refreshToken: "old" }, tokenStatus = 200, meStatus = 200 } = {}) {
  const log = [];
  let doc = stored;
  let status = null;
  const db = {
    doc(path) {
      if (path === STATUS_DOC) {
        return {
          set: async (value) => {
            status = value;
            log.push("status");
          },
        };
      }
      assert.equal(path, TOKEN_DOC);
      return {
        get: async () => ({ data: () => doc }),
        set: async (value) => {
          doc = value;
          log.push("set");
        },
      };
    },
  };
  const fetchImpl = async (url, init) => {
    if (url.endsWith("/auth/v1/token")) {
      log.push("token");
      assert.deepEqual(JSON.parse(init.body), {
        grantType: "refresh_token",
        refreshToken: "old",
        clientId: "id",
        clientSecret: "secret",
      });
      return {
        status: tokenStatus,
        json: async () => ({ content: { accessToken: "access", refreshToken: "new" } }),
      };
    }
    log.push("me");
    assert.equal(init.headers.Authorization, "Bearer access");
    return { status: meStatus, json: async () => ({}) };
  };
  const run = () => keepChzzkAppAlive({ db, clientId: "id", clientSecret: "secret", fetchImpl });
  return { log, run, stored: () => doc, status: () => status };
}

test("갱신 → 새 Refresh Token 저장 → 유저 정보 조회 → 성공 시각 기록 순서로 진행한다", async () => {
  const t = setup();
  await t.run();
  assert.deepEqual(t.log, ["token", "set", "me", "status"]);
  assert.equal(t.stored().refreshToken, "new");
  assert.ok(t.status().keepaliveAt instanceof Date);
  // 공개 읽기 문서 — 토큰이 섞여 들어가면 안 된다.
  assert.deepEqual(Object.keys(t.status()), ["keepaliveAt"]);
});

test("유저 정보 조회가 실패해도 새 Refresh Token은 이미 저장돼 있다", async () => {
  const t = setup({ meStatus: 403 });
  await assert.rejects(t.run(), /유저 정보 조회 HTTP 403/);
  assert.equal(t.stored().refreshToken, "new");
  assert.equal(t.status(), null); // 성공 시각은 남기지 않는다
});

test("토큰 갱신이 실패하면 저장된 값을 건드리지 않는다", async () => {
  const t = setup({ tokenStatus: 401 });
  await assert.rejects(t.run(), /토큰 갱신 HTTP 401/);
  assert.deepEqual(t.log, ["token"]);
  assert.equal(t.stored().refreshToken, "old");
});

test("저장된 Refresh Token이 없으면 아무것도 호출하지 않는다", async () => {
  const t = setup({ stored: {} });
  await assert.rejects(t.run(), /refreshToken 없음/);
  assert.deepEqual(t.log, []);
});
