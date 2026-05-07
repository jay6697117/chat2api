#!/usr/bin/env bash
set -euo pipefail

TOKEN_FILE="${TOKEN_FILE:-/Users/zhangjinhui/Desktop/chat2api/token.json}"
BASE_URL="${BASE_URL:-http://127.0.0.1:5005}"
API_PREFIX="${API_PREFIX:-}"
MODEL="${MODEL:-gpt-5.4}"
PROMPT="${1:-你是什么模型。}"

TOKEN="$(python3 - "$TOKEN_FILE" <<'PY'
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
if not path.exists():
    raise SystemExit(f"token 文件不存在: {path}")

data = json.loads(path.read_text())


def find_token(value):
    if isinstance(value, dict):
        for key in ("accessToken", "refreshToken", "token", "authorization", "Authorization"):
            token = value.get(key)
            if isinstance(token, str) and token.strip():
                return token.strip()
        for item in value.values():
            token = find_token(item)
            if token:
                return token
    elif isinstance(value, list):
        for item in value:
            token = find_token(item)
            if token:
                return token
    return None


token = find_token(data)
if not token:
    raise SystemExit("token.json 中没有找到 accessToken / refreshToken / token 字段")

print(token)
PY
)"

if [[ -n "$API_PREFIX" ]]; then
    API_URL="${BASE_URL%/}/${API_PREFIX#/}/v1/chat/completions"
else
    API_URL="${BASE_URL%/}/v1/chat/completions"
fi

TMP_RESPONSE="$(mktemp)"
trap 'rm -f "$TMP_RESPONSE"' EXIT

HTTP_CODE="$(python3 - "$MODEL" "$PROMPT" <<'PY' | curl -sS -o "$TMP_RESPONSE" -w '%{http_code}' \
    "$API_URL" \
    -H 'Content-Type: application/json' \
    -H "Authorization: Bearer ${TOKEN}" \
    --data-binary @-
import json
import sys

model = sys.argv[1]
prompt = sys.argv[2]

payload = {
    "model": model,
    "stream": False,
    "messages": [
        {"role": "user", "content": prompt}
    ]
}

print(json.dumps(payload, ensure_ascii=False))
PY
)"

if [[ ! "$HTTP_CODE" =~ ^2 ]]; then
    echo "请求失败，HTTP 状态码: $HTTP_CODE" >&2
    python3 - "$TMP_RESPONSE" <<'PY' >&2
import json
import sys
from pathlib import Path

text = Path(sys.argv[1]).read_text()
try:
    data = json.loads(text)
    print(json.dumps(data, ensure_ascii=False, indent=2))
except Exception:
    print(text)
PY
    exit 1
fi

python3 - "$TMP_RESPONSE" <<'PY'
import json
import sys
from pathlib import Path

text = Path(sys.argv[1]).read_text()
try:
    data = json.loads(text)
except Exception:
    print(text)
    raise SystemExit(0)

if "error" in data:
    print(json.dumps(data["error"], ensure_ascii=False, indent=2))
    raise SystemExit(1)

choices = data.get("choices") or []
if not choices:
    print(json.dumps(data, ensure_ascii=False, indent=2))
    raise SystemExit(1)

message = choices[0].get("message") or {}
content = message.get("content")

if isinstance(content, str):
    print(content)
elif isinstance(content, list):
    parts = []
    for item in content:
        if isinstance(item, dict):
            value = item.get("text") or item.get("content")
            if isinstance(value, str):
                parts.append(value)
        elif isinstance(item, str):
            parts.append(item)
    print("\n".join(parts))
else:
    print(json.dumps(data, ensure_ascii=False, indent=2))
PY
