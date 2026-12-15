#!/usr/bin/env node
// 치지직 등록 애플리케이션 유지용 로그인 — Refresh Token을 서버에 넣는다.
//
// 치지직은 "최근 90일간 API Scope 사용량이 0인 애플리케이션"을 삭제한다. 서버
// (functions/chzzk_app_keepalive.js)가 매일 로그인 토큰으로 유저 정보 조회를 불러
// 사용량을 만드는데, 그 토큰 사슬의 첫 Refresh Token을 이 도구가 넣는다.
// 서버 로그에 "chzzk app keepalive 실패"가 뜨면(사슬 끊김) 다시 실행한다.
//
// 사용법:
//   node scripts/chzzk_login.mjs                     로그인 주소 출력
//   node scripts/chzzk_login.mjs '<리디렉션된 주소>'    토큰 발급 → 서버 저장 → 유저 정보 조회
//
// 로그인 주소를 브라우저에서 열어 동의하면 리디렉션 URL
// (https://localhost:8080/?code=…&state=…)로 이동하는데, 그 주소엔 서버가 없어 연결
// 오류 화면이 뜬다 — 주소창의 전체 주소를 복사해 인자로 넘겨 다시 실행한다.
//
// Client ID/Secret은 Firebase Secret Manager에서 읽고(firebase CLI 로그인 필요),
// Firestore 쓰기는 서비스 계정 키(schedule.mjs와 같은 위치)를 쓴다. 토큰은 화면에
// 찍지 않는다.

import { execFileSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { homedir } from "node:os";
import { dirname, join } from "node:path";

const API = "https://openapi.chzzk.naver.com";
const REDIRECT_URI = "https://localhost:8080"; // 개발자센터 "로그인 리디렉션 URL"과 같아야 한다
const CONFIG_DIR = join(homedir(), ".config", "projecti-fanapp");
const STATE_PATH = join(CONFIG_DIR, "chzzk-oauth-state");
const KEY_PATH = process.env.GOOGLE_APPLICATION_CREDENTIALS ?? join(CONFIG_DIR, "service-account.json");

// firebase-admin 과 저장 위치(TOKEN_DOC)는 functions/ 것을 그대로 쓴다.
const require = createRequire(new URL("../functions/", import.meta.url));
const { TOKEN_DOC } = require("./chzzk_app_keepalive");

const secret = (name) =>
  execFileSync("firebase", ["functions:secrets:access", name], { encoding: "utf8" }).trim();

/** 1단계: 로그인 주소를 출력하고 state를 저장해 둔다(2단계에서 대조). */
function printLoginUrl(clientId) {
  const state = randomBytes(8).toString("hex");
  mkdirSync(dirname(STATE_PATH), { recursive: true });
  writeFileSync(STATE_PATH, state, { mode: 0o600 });
  const url = new URL("https://chzzk.naver.com/account-interlock");
  url.search = new URLSearchParams({ clientId, redirectUri: REDIRECT_URI, state });
  console.log(`브라우저에서 아래 주소를 열어 로그인·동의하세요:\n\n${url}\n`);
  console.log("이동한 주소창의 전체 주소를 따옴표로 감싸 인자로 넘겨 다시 실행하세요:");
  console.log("  node scripts/chzzk_login.mjs 'https://localhost:8080/?code=…&state=…'");
}

/** 2단계: 리디렉션된 주소에서 code를 꺼내 토큰으로 바꾼다. */
async function exchangeCode(redirected, clientId, clientSecret) {
  const params = new URL(redirected.trim()).searchParams;
  const state = existsSync(STATE_PATH) ? readFileSync(STATE_PATH, "utf8") : null;
  if (!state || params.get("state") !== state) {
    throw new Error("state가 다릅니다 — 인자 없이 다시 실행해 새 로그인 주소부터 진행하세요.");
  }
  const code = params.get("code");
  if (!code) throw new Error("주소에 code가 없습니다.");
  const res = await fetch(`${API}/auth/v1/token`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ grantType: "authorization_code", clientId, clientSecret, code, state }),
  });
  const json = await res.json().catch(() => null);
  if (res.status !== 200 || !json?.content?.refreshToken) {
    throw new Error(`토큰 발급 실패: HTTP ${res.status} ${json?.code ?? ""} ${json?.message ?? ""}`);
  }
  return json.content;
}

const clientId = secret("CHZZK_CLIENT_ID");
const redirected = process.argv[2];
if (!redirected) {
  printLoginUrl(clientId);
  process.exit(0);
}

const token = await exchangeCode(redirected, clientId, secret("CHZZK_CLIENT_SECRET"));
console.log(`토큰 발급 성공 (scope: ${token.scope ?? "응답에 없음"})`);

const { initializeApp, cert } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
initializeApp({ credential: cert(JSON.parse(readFileSync(KEY_PATH, "utf8"))) });
await getFirestore().doc(TOKEN_DOC).set({ refreshToken: token.refreshToken, updatedAt: new Date() });
console.log(`Refresh Token 저장: Firestore ${TOKEN_DOC}`);

const me = await fetch(`${API}/open/v1/users/me`, {
  headers: { Authorization: `Bearer ${token.accessToken}`, "Content-Type": "application/json" },
});
console.log(`유저 정보 조회: HTTP ${me.status}${me.status === 200 ? " 성공" : " — 앱의 스코프 설정을 확인하세요"}`);
