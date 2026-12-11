#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE="$ROOT/vendor/llama.cpp"
COMMIT=6122b566b0a93aac37d1c25f107333c39dd96b8a
TAG=b12249

for tool in git cmake xcodebuild xcrun; do
  command -v "$tool" >/dev/null || { echo "必要なコマンドがありません: $tool" >&2; exit 1; }
done
if [[ -e "$SOURCE" ]]; then
  echo "既存の $SOURCE を変更しません。移動または削除してから再実行してください。" >&2
  exit 1
fi
mkdir -p "$ROOT/vendor"
git clone --branch "$TAG" --depth 1 https://github.com/ggml-org/llama.cpp.git "$SOURCE"
actual="$(git -C "$SOURCE" rev-parse HEAD)"
if [[ "$actual" != "$COMMIT" ]]; then
  echo "コミットが想定と異なります: $actual" >&2
  exit 1
fi
printf '\n固定版: %s (%s)\n' "$TAG" "$actual"
printf 'iOS実機・シミュレータ用XCFrameworkをビルドします。時間がかかる場合があります。\n'
cd "$SOURCE"
./build-xcframework.sh ios-device ios-sim
printf '\nビルド完了。生成されたXCFramework:\n'
find "$SOURCE/build-apple" -maxdepth 2 -name '*.xcframework' -print
