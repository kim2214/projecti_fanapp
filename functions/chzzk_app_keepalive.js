// 치지직 등록 애플리케이션 유지 — 스코프 API를 하루 한 번 호출한다.
//
// 치지직은 "최근 90일간 API Scope 사용량이 0인 애플리케이션"을 삭제한다. 팔로워
// 기록이 쓰는 채널 정보 조회(Client 인증)는 사용량으로 집계되지 않으므로(26.12
// 고객센터 답변), 계정 로그인으로 받은 토큰으로 "유저 정보 조회"를 불러야 한다.
//
// Access Token은 1일, Refresh Token은 30일·일회용이다 — 갱신할 때마다 새 Refresh
// Token으로 바뀌므로 받는 즉시 Firestore(TOKEN_DOC, Admin 전용)에 저장한다. 사슬이
// 끊기면(30일 넘게 미실행·저장 실패·스코프 변경) scripts/chzzk_login.mjs로
// 다시 로그인해 새 Refresh Token을 넣는다.
//
// 유저 정보 조회까지 성공하면 STATUS_DOC(공개 읽기, 시각만 담는다)에 성공 시각을 남긴다.
// scripts/health_check.mjs가 자격 증명 없이 이 시각의 신선도를 본다.
//
// index.js(recordFollowerCounts)에서 호출하고 test/chzzk_app_keepalive.test.js로 검증한다.

const API = "https://openapi.chzzk.naver.com";
const TOKEN_DOC = "server_secrets/chzzk_oauth";
const STATUS_DOC = "server_status/chzzk_app";
const TIMEOUT_MS = 8000;

async function keepChzzkAppAlive({ db, clientId, clientSecret, fetchImpl = fetch }) {
  const ref = db.doc(TOKEN_DOC);
  const refreshToken = (await ref.get()).data()?.refreshToken;
  if (!refreshToken) {
    throw new Error(`${TOKEN_DOC}에 refreshToken 없음 — scripts/chzzk_login.mjs로 로그인 필요`);
  }

  const tokenRes = await fetchImpl(`${API}/auth/v1/token`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ grantType: "refresh_token", refreshToken, clientId, clientSecret }),
    signal: AbortSignal.timeout(TIMEOUT_MS),
  });
  const token = (await tokenRes.json().catch(() => null))?.content;
  if (tokenRes.status !== 200 || !token?.accessToken || !token?.refreshToken) {
    // 401이면 Refresh Token 만료·무효 — 다시 로그인해야 한다.
    throw new Error(`chzzk 토큰 갱신 HTTP ${tokenRes.status} — 401이면 scripts/chzzk_login.mjs로 재로그인`);
  }
  // 옛 Refresh Token은 이제 못 쓴다 — 다른 일보다 먼저 새 값을 저장한다.
  await ref.set({ refreshToken: token.refreshToken, updatedAt: new Date() });

  const meRes = await fetchImpl(`${API}/open/v1/users/me`, {
    headers: { Authorization: `Bearer ${token.accessToken}`, "Content-Type": "application/json" },
    signal: AbortSignal.timeout(TIMEOUT_MS),
  });
  if (meRes.status !== 200) {
    // 403이면 앱에서 "유저 정보 조회" 스코프가 빠진 것.
    throw new Error(`chzzk 유저 정보 조회 HTTP ${meRes.status}`);
  }
  await db.doc(STATUS_DOC).set({ keepaliveAt: new Date() });
}

module.exports = { keepChzzkAppAlive, TOKEN_DOC, STATUS_DOC };
