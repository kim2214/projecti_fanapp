#!/usr/bin/env node
// 주간 스케줄 등록 도구 — Firebase 콘솔에서 문서를 찾아 고치는 일을 명령 한 줄로 줄인다.
//
// 앱은 `schedule/{멤버key}`(허니즈)·`schedule_acaxia/{멤버key}`(아카시아)·
// `schedule_lymslt/{멤버key}`(라임솔트) 문서의
// `schedule_image`(이미지 URL)만 읽는다. 이 값이 바뀌면 서버 트리거
// (functions/index.js handleScheduleWrite)가 등록 시각을 남기고 **그룹 구독자
// 전원에게 푸시를 보낸다** — 그래서 쓰기 전에 항상 바뀔 내용을 보여 주고 확인을 받는다.
//
// 사용법:
//   node scripts/schedule.mjs list                       현재 스케줄 (자격 증명 불필요)
//   node scripts/schedule.mjs set <멤버> <URL> [<멤버> <URL> …]   스케줄 등록 → 푸시 발송
//   node scripts/schedule.mjs clear <멤버|그룹|all>      "스케줄 등록 전"으로 되돌림
//
//   <멤버>  key(honeychurros) 또는 이름(허니츄러스)
//   <URL>   이미지 주소, 또는 X 게시글 주소(https://x.com/…/status/…)
//   옵션    --dry-run  쓰지 않고 바뀔 내용만 출력 (자격 증명 불필요)
//           --yes      확인 질문 생략
//           --image N  X 게시글에 이미지가 여러 장일 때 N번째(1부터, 한 명 등록할 때만)
//           --older-than N  clear 에서 등록한 지 N일 넘은 스케줄만 비움 (지난 주 것 정리)
//
// 쓰기에는 관리자 자격 증명이 필요하다: 서비스 계정 키 파일 경로를
// GOOGLE_APPLICATION_CREDENTIALS 로 주거나, 아래 DEFAULT_KEY_PATH 에 둔다.
// 키 파일은 저장소에 넣지 않는다.

import { existsSync, readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { homedir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline/promises";
import { fileURLToPath } from "node:url";

const PROJECT_ID = "honeyzfanapp";
const REST_BASE =
  `https://firestore.googleapis.com/v1/projects/${PROJECT_ID}/databases/(default)/documents`;
const DEFAULT_KEY_PATH = join(homedir(), ".config", "projecti-fanapp", "service-account.json");
const FUNCTIONS_INDEX = new URL("../functions/index.js", import.meta.url);

/** 그룹 → 스케줄 컬렉션. functions/index.js 의 트리거 대상과 같아야 한다. */
export const SCHEDULE_COLLECTIONS = { honeyz: "schedule", acaxia: "schedule_acaxia", lymslt: "schedule_lymslt" };
const GROUP_IDS = Object.keys(SCHEDULE_COLLECTIONS);

// ── 순수 로직 (scripts/test/schedule.test.mjs 에서 검증) ──

/**
 * functions/index.js 의 MEMBER_CATALOG 를 파싱한다 (test/member_catalog_sync_test.dart
 * 와 같은 방식). index.js 를 require 하면 Functions 초기화가 돌기 때문에 글자로 읽는다.
 * 졸업 멤버(graduated: true)는 스케줄 대상이 아니라 넣지 않는다.
 */
export function parseMemberCatalog(source) {
  const block = /const\s+MEMBER_CATALOG\s*=\s*\[(.*?)\];/s.exec(source);
  if (!block) throw new Error("functions/index.js에서 MEMBER_CATALOG를 찾지 못했습니다.");
  const members = [];
  for (const obj of block[1].matchAll(/\{(.*?)\}/gs)) {
    const fields = Object.fromEntries(
      [...obj[1].matchAll(/(\w+)\s*:\s*"([^"]*)"/g)].map((m) => [m[1], m[2]]),
    );
    if (/graduated\s*:\s*true/.test(obj[1])) continue;
    if (fields.key) members.push({ key: fields.key, name: fields.name ?? "", group: fields.group ?? "" });
  }
  return members;
}

/** key(대소문자 무시) 또는 이름(공백 무시)으로 멤버를 찾는다. 없으면 null. */
export function findMember(catalog, query) {
  const q = query.trim();
  const squash = (s) => s.replace(/\s+/g, "");
  return (
    catalog.find((m) => m.key.toLowerCase() === q.toLowerCase()) ??
    catalog.find((m) => squash(m.name) === squash(q)) ??
    null
  );
}

/** clear 대상: 멤버 하나, 그룹 전체, 또는 all. 해당이 없으면 빈 배열. */
export function resolveTargets(catalog, query) {
  if (query === "all") return [...catalog];
  if (query in SCHEDULE_COLLECTIONS) return catalog.filter((m) => m.group === query);
  const member = findMember(catalog, query);
  return member ? [member] : [];
}

/** set 인자 "멤버 URL 멤버 URL …"을 쌍으로 묶는다. 같은 멤버가 두 번 나오면 오류. */
export function pairSetArgs(catalog, args) {
  if (args.length === 0 || args.length % 2 !== 0) {
    throw new Error("set 은 <멤버> <URL> 을 짝지어 줘야 합니다.");
  }
  const pairs = [];
  for (let i = 0; i < args.length; i += 2) {
    const member = findMember(catalog, args[i]);
    if (!member) {
      throw new Error(`멤버를 찾지 못했습니다: ${args[i]}\n  가능한 값: ${catalog.map((m) => m.key).join(", ")}`);
    }
    if (pairs.some((p) => p.member.key === member.key)) {
      throw new Error(`같은 멤버가 두 번 들어 있습니다: ${member.name}`);
    }
    pairs.push({ member, input: args[i + 1] });
  }
  return pairs;
}

/**
 * 등록한 지 [days]일이 넘었는지. 등록 시각이 없는 스케줄(시각을 남기기 전에 올린 것)은
 * 그만큼 오래된 것이라 넘은 것으로 본다.
 */
export function isOlderThan(updatedAtIso, days, nowMs) {
  if (!updatedAtIso) return true;
  return nowMs - new Date(updatedAtIso).getTime() > days * 24 * 3600 * 1000;
}

export function docPath(member) {
  const collection = SCHEDULE_COLLECTIONS[member.group];
  if (!collection) throw new Error(`스케줄 컬렉션이 없는 그룹입니다: ${member.group}`);
  return `${collection}/${member.key}`;
}

/** X 게시글 주소면 게시글 id, 아니면 null. */
export function tweetIdOf(url) {
  const m = /^https?:\/\/(?:www\.|mobile\.)?(?:x|twitter)\.com\/[^/]+\/status\/(\d+)/.exec(url);
  return m ? m[1] : null;
}

/**
 * X 이미지 주소(pbs.twimg.com/media)는 크기 지정이 없거나 작으면 큰 것으로 바꾼다 —
 * 스케줄 표는 글자가 작아 small/medium 이면 앱에서 확대해도 읽기 어렵다.
 * 다른 주소는 그대로 둔다.
 */
export function normalizeImageUrl(raw) {
  const url = new URL(raw);
  if (url.protocol !== "https:") throw new Error("https 주소만 등록할 수 있습니다.");
  if (url.hostname !== "pbs.twimg.com" || !url.pathname.startsWith("/media/")) return url.toString();
  // "…/media/ID.jpg" 형태는 format 쿼리로 옮긴다 (name 과 함께 쓰려면 필요).
  const ext = /\.(jpg|jpeg|png|webp)$/i.exec(url.pathname);
  if (ext) {
    url.pathname = url.pathname.slice(0, -ext[0].length);
    if (!url.searchParams.has("format")) url.searchParams.set("format", ext[1].toLowerCase());
  }
  if (!url.searchParams.has("format")) url.searchParams.set("format", "jpg");
  const size = url.searchParams.get("name");
  if (!size || ["thumb", "small", "medium", "360x360", "900x900"].includes(size)) {
    url.searchParams.set("name", "large");
  }
  return url.toString();
}

/** X 게시글 조회 응답에서 사진 주소 목록을 뽑는다 (동영상·GIF 는 제외). */
export function photosOfTweet(tweet) {
  const fromDetails = (tweet?.mediaDetails ?? [])
    .filter((m) => m.type === "photo" && m.media_url_https)
    .map((m) => m.media_url_https);
  if (fromDetails.length > 0) return fromDetails;
  return (tweet?.photos ?? []).map((p) => p.url).filter(Boolean);
}

// ── 네트워크·Firestore ──

async function fetchTweetPhotos(id) {
  // X 가 게시글 임베드용으로 여는 조회 경로 (로그인 불필요). 형식이 바뀌면 이미지
  // 주소를 직접 주면 된다.
  const token = ((Number(id) / 1e15) * Math.PI).toString(36).replace(/(0+|\.)/g, "");
  const res = await fetch(`https://cdn.syndication.twimg.com/tweet-result?id=${id}&token=${token}`, {
    headers: { "User-Agent": "Mozilla/5.0" },
    signal: AbortSignal.timeout(15000),
  });
  if (!res.ok) throw new Error(`X 게시글을 읽지 못했습니다 (HTTP ${res.status}). 이미지 주소를 직접 넣어 주세요.`);
  return photosOfTweet(await res.json());
}

async function resolveImageUrl(input, imageIndex) {
  const tweetId = tweetIdOf(input);
  if (!tweetId) return normalizeImageUrl(input);
  const photos = await fetchTweetPhotos(tweetId);
  if (photos.length === 0) throw new Error("이 게시글에서 사진을 찾지 못했습니다. 이미지 주소를 직접 넣어 주세요.");
  if (photos.length > 1 && imageIndex == null) {
    const list = photos.map((p, i) => `  ${i + 1}. ${p}`).join("\n");
    throw new Error(`사진이 ${photos.length}장입니다. --image N 으로 고르세요.\n${list}`);
  }
  const picked = photos[(imageIndex ?? 1) - 1];
  if (!picked) throw new Error(`--image 는 1~${photos.length} 사이여야 합니다.`);
  return normalizeImageUrl(picked);
}

/** 주소가 실제로 이미지를 돌려주는지 확인한다 — 콘솔에서는 오타가 그대로 저장됐다. */
async function assertIsImage(url) {
  const res = await fetch(url, { signal: AbortSignal.timeout(15000) });
  await res.body?.cancel();
  const type = res.headers.get("content-type") ?? "";
  if (!res.ok) throw new Error(`이미지 주소가 응답하지 않습니다 (HTTP ${res.status}): ${url}`);
  if (!type.startsWith("image/")) throw new Error(`이미지가 아닙니다 (content-type: ${type || "없음"}): ${url}`);
}

/** 공개 읽기(REST)로 현재 스케줄을 읽는다 — firestore.rules 가 read: true 라 자격 증명이 필요 없다. */
async function readSchedule(member) {
  const res = await fetch(`${REST_BASE}/${docPath(member)}`, { signal: AbortSignal.timeout(15000) });
  if (res.status === 404) return { image: "", updatedAt: null };
  if (!res.ok) throw new Error(`${docPath(member)}: HTTP ${res.status}`);
  const fields = (await res.json()).fields ?? {};
  return {
    image: fields.schedule_image?.stringValue ?? "",
    updatedAt: fields.schedule_updated_at?.timestampValue ?? null,
  };
}

function adminFirestore() {
  const keyPath = process.env.GOOGLE_APPLICATION_CREDENTIALS ?? DEFAULT_KEY_PATH;
  if (!existsSync(keyPath)) {
    throw new Error(
      "쓰기에는 서비스 계정 키가 필요합니다.\n" +
        "  Firebase 콘솔 → 프로젝트 설정 → 서비스 계정 → 새 비공개 키 생성 후\n" +
        `  ${DEFAULT_KEY_PATH} 에 두거나 GOOGLE_APPLICATION_CREDENTIALS 로 경로를 주세요.\n` +
        "  (키 파일은 저장소에 넣지 않습니다.)",
    );
  }
  // firebase-admin 은 functions/ 에 이미 설치돼 있다 — 따로 설치하지 않고 그걸 쓴다.
  const require = createRequire(new URL("../functions/", import.meta.url));
  const { initializeApp, cert } = require("firebase-admin/app");
  const { getFirestore } = require("firebase-admin/firestore");
  const key = JSON.parse(readFileSync(keyPath, "utf8"));
  if (key.project_id !== PROJECT_ID) {
    throw new Error(`키 파일의 프로젝트(${key.project_id})가 ${PROJECT_ID}가 아닙니다: ${keyPath}`);
  }
  initializeApp({ credential: cert(key) });
  return getFirestore();
}

async function confirm(question) {
  const rl = createInterface({ input: process.stdin, output: process.stdout });
  try {
    return /^y(es)?$/i.test((await rl.question(`${question} [y/N] `)).trim());
  } finally {
    rl.close();
  }
}

const kstDate = (iso) =>
  iso ? new Date(new Date(iso).getTime() + 9 * 3600 * 1000).toISOString().slice(5, 10).replace("-", "/") : "";

// ── 명령 ──

async function cmdList(catalog, groupFilter) {
  const members = groupFilter ? catalog.filter((m) => m.group === groupFilter) : catalog;
  if (members.length === 0) throw new Error(`알 수 없는 그룹입니다: ${groupFilter}`);
  const rows = await Promise.all(members.map(async (m) => ({ m, s: await readSchedule(m) })));
  for (const { m, s } of rows) {
    const state = s.image ? `${kstDate(s.updatedAt) || "날짜 없음"} 등록  ${s.image}` : "등록 전";
    console.log(`${m.group.padEnd(7)} ${m.key.padEnd(13)} ${m.name}  —  ${state}`);
  }
}

async function cmdSet(catalog, args, opts) {
  const pairs = pairSetArgs(catalog, args);
  if (pairs.length > 1 && opts.image != null) {
    throw new Error("--image 는 한 명만 등록할 때 쓸 수 있습니다.");
  }
  // 하나라도 잘못되면 아무것도 쓰지 않도록, 전부 확인한 뒤에 쓴다.
  const rows = [];
  for (const { member, input } of pairs) {
    const url = await resolveImageUrl(input, opts.image);
    await assertIsImage(url);
    rows.push({ member, url, current: await readSchedule(member) });
  }

  for (const { member, url, current } of rows) {
    console.log(`대상  ${member.name} (${docPath(member)})`);
    console.log(`현재  ${current.image || "(등록 전)"}`);
    console.log(current.image === url ? "변경  없음 (이미 같은 이미지)" : `변경  ${url}`);
  }
  const changed = rows.filter(({ url, current }) => current.image !== url);
  if (changed.length === 0) return console.log("바꿀 것이 없습니다.");

  const groups = [...new Set(changed.map(({ member }) => member.group))].join("·");
  console.log(`※ 등록하면 ${groups} 스케줄 알림 구독자 전원에게 푸시가 ${changed.length}건 나갑니다.`);
  if (opts.dryRun) return console.log("(--dry-run: 쓰지 않았습니다)");
  if (!opts.yes && !(await confirm(`${changed.length}명을 등록할까요?`))) return console.log("취소했습니다.");

  const db = adminFirestore();
  const batch = db.batch();
  for (const { member, url } of changed) batch.set(db.doc(docPath(member)), { schedule_image: url }, { merge: true });
  await batch.commit();
  console.log(`${changed.length}명을 등록했습니다.`);
}

async function cmdClear(catalog, targetQuery, opts) {
  const targets = resolveTargets(catalog, targetQuery);
  if (targets.length === 0) throw new Error(`대상을 찾지 못했습니다: ${targetQuery} (멤버, ${GROUP_IDS.join(", ")}, all)`);
  const rows = await Promise.all(targets.map(async (m) => ({ m, s: await readSchedule(m) })));
  const days = opts.olderThan;
  const now = Date.now();
  const filled = rows.filter(({ s }) => s.image && (days == null || isOlderThan(s.updatedAt, days, now)));
  if (filled.length === 0) {
    return console.log(days == null ? "비울 스케줄이 없습니다 (모두 등록 전)." : `등록한 지 ${days}일 넘은 스케줄이 없습니다.`);
  }

  for (const { m, s } of rows) {
    if (!s.image) continue;
    const mark = filled.some((f) => f.m.key === m.key) ? "비움" : "유지";
    console.log(`${mark}  ${m.name} (${docPath(m)})  ${kstDate(s.updatedAt) || "날짜 없음"} 등록`);
  }
  console.log("※ 비우는 것은 푸시가 나가지 않습니다.");
  if (opts.dryRun) return console.log("(--dry-run: 쓰지 않았습니다)");
  if (!opts.yes && !(await confirm(`${filled.length}명의 스케줄을 비울까요?`))) return console.log("취소했습니다.");

  const db = adminFirestore();
  const batch = db.batch();
  for (const { m } of filled) batch.set(db.doc(docPath(m)), { schedule_image: "" }, { merge: true });
  await batch.commit();
  console.log(`${filled.length}명의 스케줄을 비웠습니다.`);
}

export function parseArgs(argv) {
  const opts = { dryRun: false, yes: false, image: null, olderThan: null };
  const positional = [];
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--dry-run") opts.dryRun = true;
    else if (arg === "--yes" || arg === "-y") opts.yes = true;
    else if (arg === "--image") {
      opts.image = Number(argv[++i]);
      if (!Number.isInteger(opts.image) || opts.image < 1) throw new Error("--image 뒤에는 1 이상의 숫자가 와야 합니다.");
    } else if (arg === "--older-than") {
      opts.olderThan = Number(argv[++i]);
      if (!Number.isInteger(opts.olderThan) || opts.olderThan < 0) throw new Error("--older-than 뒤에는 0 이상의 날짜 수가 와야 합니다.");
    } else if (arg.startsWith("--")) throw new Error(`알 수 없는 옵션입니다: ${arg}`);
    else positional.push(arg);
  }
  return { positional, opts };
}

const USAGE = `사용법:
  node scripts/schedule.mjs list [${GROUP_IDS.join("|")}]
  node scripts/schedule.mjs set <멤버> <이미지 URL | X 게시글 URL> [<멤버> <URL> …] [--image N] [--dry-run] [--yes]
  node scripts/schedule.mjs clear <멤버|${GROUP_IDS.join("|")}|all> [--older-than N] [--dry-run] [--yes]`;

async function main() {
  const { positional, opts } = parseArgs(process.argv.slice(2));
  const [command, ...args] = positional;
  const catalog = parseMemberCatalog(readFileSync(FUNCTIONS_INDEX, "utf8"));

  if (opts.olderThan != null && command !== "clear") throw new Error("--older-than 은 clear 에서만 씁니다.");
  if (command === "list" && args.length <= 1) return cmdList(catalog, args[0]);
  if (command === "set" && args.length >= 2) return cmdSet(catalog, args, opts);
  if (command === "clear" && args.length === 1) return cmdClear(catalog, args[0], opts);
  console.log(USAGE);
  process.exitCode = command ? 1 : 0;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  main().catch((err) => {
    console.error(`오류: ${err.message}`);
    process.exitCode = 1;
  });
}
