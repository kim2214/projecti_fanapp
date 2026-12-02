#!/usr/bin/env bash
#
# 릴리스 빌드 + Dart 심볼 보존.
#
# 릴리스(AOT) 빌드에서는 Dart 스택트레이스의 함수명이 제거되어, Crashlytics에
# 올라온 크래시가 메모리 오프셋만 보인다. --split-debug-info 로 생성한 심볼 파일이
# 있어야 `flutter symbolize` 로 원래 스택을 복원할 수 있다.
#
# 따라서 이 스크립트로 빌드하고, 출력된 심볼 폴더를 "릴리스마다 반드시 보관"한다.
# (보관하지 않으면 그 버전에서 올라온 크래시는 영영 복원할 수 없다.)
#
# 사용법:
#   scripts/build_release.sh            # appbundle (Play Store용, 기본)
#   scripts/build_release.sh apk        # apk
#
set -euo pipefail

cd "$(dirname "$0")/.."

TARGET="${1:-appbundle}"

# pubspec의 version(예: 2.2.0+11)을 폴더명으로 사용해 릴리스별로 심볼을 구분 보관.
# build/ 밖에 두어 `flutter clean`에도 심볼이 지워지지 않게 한다.
VERSION="$(grep '^version:' pubspec.yaml | awk '{print $2}')"
SYMBOLS_DIR="release-symbols/${VERSION}"
# 같은 버전 재빌드 시 이전 빌드의 심볼이 섞여 남지 않게 비우고 새로 만든다.
rm -rf "$SYMBOLS_DIR"
mkdir -p "$SYMBOLS_DIR"

# Play 업로드 키 인증서의 SHA-256 지문 (빌드 후 서명 검증에 쓴다).
UPLOAD_CERT_SHA256="26:AB:D2:47:CE:D4:C5:44:1D:73:1A:3A:0B:AB:E9:24:40:FD:53:FB:AB:71:CE:AD:45:4A:9A:1A:EF:C6:67:70"
# 이 파일보다 새로운 심볼만 이번 빌드의 것으로 본다.
BUILD_MARKER="$(mktemp)"
trap 'rm -f "$BUILD_MARKER"' EXIT

echo "▶ 릴리스 빌드: target=${TARGET}, version=${VERSION}"
echo "▶ 심볼 출력: ${SYMBOLS_DIR}"

# 증분 빌드에서는 app.so가 새로 생성돼도 --split-debug-info 심볼이 갱신되지 않는
# 경우가 있어(26.08.07, 2.3.1+13), AAB와 심볼이 서로 다른 빌드에서 나올 수 있다.
# 심볼이 어긋나면 그 버전의 크래시는 영영 복원할 수 없으므로 항상 클린 빌드한다.
echo "▶ flutter clean (AAB와 심볼이 같은 빌드에서 나오도록 보장)"
flutter clean

flutter build "$TARGET" --release \
  --obfuscate \
  --split-debug-info="$SYMBOLS_DIR"

# ── 빌드 결과 검증 ──
# 잘못된 산출물(다른 키로 서명·버전 불일치·이전 빌드의 심볼)을 업로드 전에 잡는다.
# 하나라도 어긋나면 실패로 끝낸다.
FAILED=0
fail() { echo "❌ $1" >&2; FAILED=1; }

# 심볼: 세 아키텍처 파일이 모두 있고, 이번 빌드에서 새로 만들어졌는지.
for arch in arm arm64 x64; do
  symbol="$SYMBOLS_DIR/app.android-${arch}.symbols"
  if [[ ! -s "$symbol" ]]; then
    fail "심볼 파일이 없거나 비어 있습니다: ${symbol}"
  elif [[ ! "$symbol" -nt "$BUILD_MARKER" ]]; then
    fail "심볼 파일이 이번 빌드보다 오래됐습니다: ${symbol}"
  fi
done

# 서명·버전 검사는 Play에 올리는 appbundle만 한다.
if [[ "$TARGET" == "appbundle" ]]; then
  AAB="build/app/outputs/bundle/release/app-release.aab"
  VERSION_NAME="${VERSION%%+*}"
  VERSION_CODE="${VERSION##*+}"

  if [[ ! -s "$AAB" ]]; then
    fail "AAB가 없습니다: ${AAB}"
  else
    # Play 업로드 키의 인증서 지문(공개 정보). 다른 키로 서명되면 Play가 거부한다.
    signed="$(keytool -printcert -jarfile "$AAB" 2>/dev/null | grep 'SHA256:' | awk '{print $2}' || true)"
    if [[ "$signed" != "$UPLOAD_CERT_SHA256" ]]; then
      fail "AAB 서명이 업로드 키와 다릅니다 (실제: ${signed:-서명 없음})"
    fi
    # AAB의 매니페스트는 protobuf라 문자열로 들어 있는 버전 이름만 직접 본다.
    # (grep -q로 파이프를 일찍 닫으면 pipefail 때문에 맞는 버전도 실패로 나온다.)
    manifest_strings="$(unzip -p "$AAB" base/manifest/AndroidManifest.xml | strings || true)"
    if [[ "$manifest_strings" != *"$VERSION_NAME"* ]]; then
      fail "AAB의 버전 이름이 pubspec(${VERSION_NAME})과 다릅니다"
    fi
  fi
  # 버전 코드는 Flutter가 이번 빌드에 넘긴 값(local.properties)으로 확인한다.
  built_code="$(grep '^flutter.versionCode=' android/local.properties | cut -d= -f2 || true)"
  if [[ "$built_code" != "$VERSION_CODE" ]]; then
    fail "빌드에 쓰인 버전 코드(${built_code:-없음})가 pubspec(${VERSION_CODE})과 다릅니다"
  fi
fi

if [[ "$FAILED" -ne 0 ]]; then
  echo "빌드 결과 검증 실패 — 이 산출물은 업로드하지 마세요." >&2
  exit 1
fi
echo "▶ 검증 통과: 심볼 3개 새로 생성$([[ "$TARGET" == "appbundle" ]] && echo ", 업로드 키 서명, 버전 ${VERSION}")"

echo ""
echo "✅ 빌드 완료."
echo "⚠ 심볼 폴더를 릴리스별로 백업하세요(예: 클라우드/릴리스 아티팩트): ${SYMBOLS_DIR}"
echo "   git에는 커밋되지 않으며, 잃어버리면 해당 버전 크래시는 복원 불가."
echo "   (Crashlytics 크래시 복원: scripts/symbolize.sh ${VERSION} <stack.txt>)"
