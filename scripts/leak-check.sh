#!/usr/bin/env bash
# 공개 저장소에 키스토어, 비밀번호, 서명 파일, 앱 소스가 올라가 있으면 실패시키는 검사.
#
# 사용법:
#   bash scripts/leak-check.sh tracked    # 깃에 올라간 파일 검사 (기본)
#   bash scripts/leak-check.sh workspace  # 빌드 후 작업 폴더에 남은 산출물 검사 (private/ 폴더 제외)
set -u

MODE="${1:-tracked}"
FAIL=0

fail() {
  echo "::error::유출 검사 실패: $1"
  FAIL=1
}

# 금지 파일 이름/확장자 (대소문자 무시)
FORBIDDEN_NAME_REGEX='(\.jks|\.keystore|\.p12|\.pfx|\.pem|\.der|\.aab|\.apk|\.kt|\.kts|\.java|\.gradle|\.pro)$|(^|/)(play\.json|google-services\.json|keystore\.properties|local\.properties|AndroidManifest\.xml|gradlew|gradlew\.bat)$'
# 금지 폴더
FORBIDDEN_DIR_REGEX='(^|/)(app|signing|secrets|src)/'

if [ "$MODE" = "tracked" ]; then
  FILES=$(git ls-files)
else
  FILES=$(find . -type f -not -path './.git/*' -not -path './private/*' | sed 's|^\./||')
fi

while IFS= read -r f; do
  [ -z "$f" ] && continue
  if echo "$f" | grep -Eiq "$FORBIDDEN_NAME_REGEX"; then
    fail "금지된 파일이 있습니다: $f"
  fi
  if echo "$f" | grep -Eiq "$FORBIDDEN_DIR_REGEX"; then
    fail "금지된 폴더의 파일이 있습니다: $f"
  fi
done <<< "$FILES"

# 내용 검사 (이 검사 스크립트 자신과 .git 은 제외)
if [ "$MODE" = "tracked" ]; then
  CONTENT_FILES=$(git ls-files | grep -v '^scripts/leak-check\.sh$' || true)
else
  CONTENT_FILES=$(echo "$FILES" | grep -v '^scripts/leak-check\.sh$' || true)
fi

PATTERNS=(
  'storePassword\s*='
  'keyPassword\s*='
  '-----BEGIN [A-Z ]*PRIVATE KEY-----'
  '"private_key"\s*:'
  'ghp_[A-Za-z0-9]{30,}'
  'github_pat_[A-Za-z0-9_]{30,}'
  'AIza[0-9A-Za-z_-]{35}'
  'ca-app-pub-[0-9]{16}[~/][0-9]{10}'
)

while IFS= read -r f; do
  [ -z "$f" ] && continue
  [ -f "$f" ] || continue
  for p in "${PATTERNS[@]}"; do
    if grep -Eq -- "$p" "$f" 2>/dev/null; then
      # 구글 공식 테스트 광고 ID(3940256099942544)는 허용
      if [ "$p" = 'ca-app-pub-[0-9]{16}[~/][0-9]{10}' ]; then
        if ! grep -E -- "$p" "$f" | grep -v '3940256099942544' | grep -Eq .; then
          continue
        fi
      fi
      fail "비밀 정보로 보이는 내용이 있습니다: $f (패턴: $p)"
    fi
  done
done <<< "$CONTENT_FILES"

if [ "$FAIL" -ne 0 ]; then
  echo "공개 저장소에 올라가면 안 되는 파일이나 내용이 발견되었습니다. 해당 파일을 지우고(깃 기록에서도 제거) 다시 실행하세요."
  exit 1
fi

echo "유출 검사 통과 ($MODE)"
