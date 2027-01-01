#!/bin/sh
# 배포 전 게이트: 여기서 실패하면 DeployBar 가 아카이브를 만들지 않는다.
#
# 사용법:
#   sh scripts/predeploy.sh
#
# 다국어(.xcstrings) 검사는 DeployBar 에 내장돼 있으므로 여기서 다시 하지 않는다.
# 이 스크립트는 "이 앱만의" 검사: 테스트, 금지 패턴 검사 등: 를 담는다.
#
# ⚠️ CODE_SIGNING_ALLOWED=NO 로 테스트를 빠르게 만들지 말 것.
#    entitlements 가 빠지면 CloudKit 등 실제 배포 경로에서만 터지는 문제를 놓친다.
set -e
ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$ROOT"

SCHEME="JapanTransit"
PROJECT_FLAG="-project"
PROJECT="JapanTransit.xcodeproj"

# 시험은 **이번에 새로 만든 시뮬레이터**에서 돈다. 여러 앱이 같이 쓰는 기기에는 다른 언어와 앞 시험의 상태가
# 남는다. 기종은 가장 최신 iOS 런타임의 iPhone 이고,
# 끝나면(실패해도) 만든 기기만 지운다.
PICK="$(xcrun simctl list devices available --json | python3 -c '
import json, re, sys
best = None
for runtime, devices in json.load(sys.stdin)["devices"].items():
    m = re.search(r"iOS-(\d+)-(\d+)", runtime)
    phones = [d for d in devices if "iPhone" in d.get("name", "")]
    if m and phones:
        version = (int(m.group(1)), int(m.group(2)))
        if best is None or version > best[0]:
            best = (version, phones[0]["deviceTypeIdentifier"], runtime)
print(*best[1:] if best else "")
')"
if [ -z "$PICK" ]; then
  echo "❌ 사용 가능한 iPhone 시뮬레이터가 없습니다"
  xcrun simctl list devices available | head -30
  exit 1
fi
DEST_ID="$(xcrun simctl create JapanTransit-predeploy $PICK)"
trap 'xcrun simctl shutdown "$DEST_ID" >/dev/null 2>&1 || true; xcrun simctl delete "$DEST_ID"' EXIT
DEST="platform=iOS Simulator,id=$DEST_ID"

echo "🛤  노선 데이터 확인"
python3 scripts/check_lines.py

echo "📱 시뮬레이터 준비 ($PICK)"
xcrun simctl boot "$DEST_ID"
xcrun simctl bootstatus "$DEST_ID" >/dev/null

echo "🔨 시험 빌드 ($SCHEME)"
xcodebuild build-for-testing "$PROJECT_FLAG" "$PROJECT" -scheme "$SCHEME" -destination "$DEST" -quiet

# 화면 시험이 먼저다. 단위 시험이 한 번 돌고 나면 그 시뮬레이터를 껐다 켤 때까지 접근성 점검이 모두
# "Invalid target app" (-902) 으로 죽는다 (2027-01-01, 새 기기에서 한 단계씩 돌려 확인).
for TESTS in JapanTransitUITests JapanTransitTests; do
  echo "🧪 $TESTS"
  xcodebuild test-without-building \
    "$PROJECT_FLAG" "$PROJECT" \
    -scheme "$SCHEME" \
    -destination "$DEST" \
    -parallel-testing-enabled NO \
    -only-testing:"$TESTS" \
    -quiet
done

echo ""
echo "✅ 게이트 통과: 배포 가능"
