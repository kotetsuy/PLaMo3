#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE="$ROOT/safari-extension"
OUTPUT="$ROOT/safari-generated"
if ! command -v xcrun >/dev/null 2>&1; then
  echo 'Xcodeとコマンドラインツールが必要です。' >&2
  exit 1
fi
if [[ -e "$OUTPUT" ]]; then
  echo "出力先が既に存在するため上書きしません: $OUTPUT" >&2
  exit 1
fi
mkdir -p "$OUTPUT"
if ! xcrun safari-web-extension-converter "$SOURCE" \
    --project-location "$OUTPUT" \
    --app-name PLaMoSafari \
    --bundle-identifier jp.example.PLaMoSafari \
    --swift --ios-only --copy-resources --no-open --no-prompt; then
  echo "生成に失敗しました。途中のファイルは $OUTPUT に残っています。" >&2
  exit 1
fi
printf '\n生成完了: %s\n' "$OUTPUT"
printf 'これはひな形です。翻訳エンジンへの接続はまだありません。\n'
