// scripts/schedule.mjs 의 순수 로직 검증. 실행: node --test scripts/test/

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

import {
  docPath,
  findMember,
  isOlderThan,
  pairSetArgs,
  normalizeImageUrl,
  parseArgs,
  parseMemberCatalog,
  photosOfTweet,
  resolveTargets,
  tweetIdOf,
} from "../schedule.mjs";

const catalog = parseMemberCatalog(
  readFileSync(new URL("../../functions/index.js", import.meta.url), "utf8"),
);

test("실제 functions/index.js 카탈로그를 읽는다", () => {
  assert.equal(catalog.length, 13);
  assert.equal(findMember(catalog, "damyui"), null); // 졸업 멤버는 대상이 아니다
  assert.deepEqual(catalog[0], { key: "honeychurros", name: "허니츄러스", group: "honeyz" });
  assert.ok(catalog.every((m) => m.key && m.name && ["honeyz", "acaxia", "lymslt"].includes(m.group)));
});

test("카탈로그가 없으면 오류", () => {
  assert.throws(() => parseMemberCatalog("const X = [];"), /MEMBER_CATALOG/);
});

test("멤버는 key(대소문자 무시)나 이름(공백 무시)으로 찾는다", () => {
  assert.equal(findMember(catalog, "ohwayo").name, "오화요");
  assert.equal(findMember(catalog, "VioletaMone").key, "violetaMone");
  assert.equal(findMember(catalog, "비올레타모네").key, "violetaMone");
  assert.equal(findMember(catalog, " 블레어 로즈 ").key, "blaireRose");
  assert.equal(findMember(catalog, "없는멤버"), null);
});

test("문서 경로는 그룹별 컬렉션을 쓴다", () => {
  assert.equal(docPath(findMember(catalog, "ayauke")), "schedule/ayauke");
  assert.equal(docPath(findMember(catalog, "hasiyo")), "schedule_acaxia/hasiyo");
  assert.throws(() => docPath({ key: "x", group: "nogroup" }), /컬렉션/);
});

test("clear 대상 — 멤버·그룹·all", () => {
  assert.deepEqual(resolveTargets(catalog, "ohwayo").map((m) => m.key), ["ohwayo"]);
  assert.equal(resolveTargets(catalog, "acaxia").length, 5);
  assert.ok(resolveTargets(catalog, "acaxia").every((m) => m.group === "acaxia"));
  assert.equal(resolveTargets(catalog, "all").length, 13);
  assert.deepEqual(resolveTargets(catalog, "nobody"), []);
});

test("X 게시글 주소에서 id 를 뽑는다", () => {
  assert.equal(tweetIdOf("https://x.com/someone/status/1234567890123456789"), "1234567890123456789");
  assert.equal(tweetIdOf("https://twitter.com/someone/status/42?s=20"), "42");
  assert.equal(tweetIdOf("https://mobile.twitter.com/a/status/7/photo/1"), "7");
  assert.equal(tweetIdOf("https://pbs.twimg.com/media/ABC?format=jpg&name=large"), null);
  assert.equal(tweetIdOf("https://x.com/someone"), null);
});

test("X 이미지 주소는 큰 크기로 맞춘다", () => {
  const base = "https://pbs.twimg.com/media/ABC";
  assert.equal(normalizeImageUrl(`${base}?format=jpg&name=small`), `${base}?format=jpg&name=large`);
  assert.equal(normalizeImageUrl(`${base}?format=png`), `${base}?format=png&name=large`);
  assert.equal(normalizeImageUrl(`${base}.jpg`), `${base}?format=jpg&name=large`);
  assert.equal(normalizeImageUrl(`${base}.png`), `${base}?format=png&name=large`);
  // 이미 큰 것은 그대로 둔다.
  assert.equal(normalizeImageUrl(`${base}?format=jpg&name=4096x4096`), `${base}?format=jpg&name=4096x4096`);
  assert.equal(normalizeImageUrl(`${base}?format=jpg&name=orig`), `${base}?format=jpg&name=orig`);
});

test("다른 주소는 건드리지 않고, https 가 아니면 거부한다", () => {
  const other = "https://example.com/a/b.png?token=1&x=2";
  assert.equal(normalizeImageUrl(other), other);
  assert.throws(() => normalizeImageUrl("http://example.com/a.png"), /https/);
  assert.throws(() => normalizeImageUrl("그냥 글자"));
});

test("게시글 응답에서 사진만 뽑는다", () => {
  const tweet = {
    mediaDetails: [
      { type: "photo", media_url_https: "https://pbs.twimg.com/media/A.jpg" },
      { type: "video", media_url_https: "https://pbs.twimg.com/ext_tw_video_thumb/B.jpg" },
      { type: "photo", media_url_https: "https://pbs.twimg.com/media/C.jpg" },
    ],
  };
  assert.deepEqual(photosOfTweet(tweet), [
    "https://pbs.twimg.com/media/A.jpg",
    "https://pbs.twimg.com/media/C.jpg",
  ]);
  assert.deepEqual(photosOfTweet({ photos: [{ url: "https://pbs.twimg.com/media/D.jpg" }] }), [
    "https://pbs.twimg.com/media/D.jpg",
  ]);
  assert.deepEqual(photosOfTweet({ text: "사진 없음" }), []);
});

test("인자 해석", () => {
  assert.deepEqual(parseArgs(["set", "ohwayo", "https://a/b", "--dry-run"]), {
    positional: ["set", "ohwayo", "https://a/b"],
    opts: { dryRun: true, yes: false, image: null, olderThan: null },
  });
  assert.equal(parseArgs(["set", "a", "b", "--image", "2", "-y"]).opts.image, 2);
  assert.equal(parseArgs(["clear", "all", "--yes"]).opts.yes, true);
  assert.throws(() => parseArgs(["--image", "0"]), /--image/);
  assert.throws(() => parseArgs(["--force"]), /알 수 없는 옵션/);
  assert.equal(parseArgs(["clear", "all", "--older-than", "7"]).opts.olderThan, 7);
  assert.throws(() => parseArgs(["clear", "all", "--older-than"]), /--older-than/);
  assert.throws(() => parseArgs(["clear", "all", "--older-than", "-1"]), /--older-than/);
});

test("set 인자를 멤버·URL 쌍으로 묶는다", () => {
  const pairs = pairSetArgs(catalog, ["허니츄러스", "https://a/1", "hasiyo", "https://a/2"]);
  assert.deepEqual(
    pairs.map((p) => [p.member.key, p.input]),
    [["honeychurros", "https://a/1"], ["hasiyo", "https://a/2"]],
  );
  assert.throws(() => pairSetArgs(catalog, ["ohwayo"]), /짝지어/);
  assert.throws(() => pairSetArgs(catalog, ["ohwayo", "https://a/1", "ayauke"]), /짝지어/);
  assert.throws(() => pairSetArgs(catalog, ["nobody", "https://a/1"]), /찾지 못했습니다/);
  assert.throws(() => pairSetArgs(catalog, ["ohwayo", "https://a/1", "오화요", "https://a/2"]), /두 번/);
});

test("등록한 지 N일 넘었는지 — 시각이 없으면 넘은 것으로 본다", () => {
  const now = Date.parse("2026-12-03T06:00:00Z");
  assert.equal(isOlderThan("2026-11-27T03:00:00Z", 5, now), true);
  assert.equal(isOlderThan("2026-11-27T03:00:00Z", 7, now), false);
  assert.equal(isOlderThan("2026-12-03T05:00:00Z", 0, now), true);
  assert.equal(isOlderThan(null, 7, now), true);
});
