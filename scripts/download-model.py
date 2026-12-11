#!/usr/bin/env python3
"""Download the official PLaMo Q4_K_M model, pinned to the resolved revision."""
import hashlib
import json
import os
from pathlib import Path
import sys
import tempfile
from urllib.parse import quote
from urllib.request import Request, urlopen

REPOSITORY = 'pfnet/plamo-3-translate-0.8b-GGUF'
API = f'https://huggingface.co/api/models/{REPOSITORY}?blobs=true'
ROOT = Path(__file__).resolve().parent.parent
DEST = ROOT / 'models'
HEADERS = {'User-Agent': 'PLaMoTranslate-model-downloader/1.0'}


def open_url(url):
    return urlopen(Request(url, headers=HEADERS), timeout=60)


def main():
    with open_url(API) as response:
        info = json.load(response)
    revision = info['sha']
    candidates = [f for f in info['siblings'] if f['rfilename'].lower().endswith('.gguf') and 'q4_k_m' in f['rfilename'].lower()]
    if len(candidates) != 1:
        raise RuntimeError(f'Q4_K_Mファイルを一意に特定できません: {[f["rfilename"] for f in candidates]}')
    item = candidates[0]
    name = item['rfilename']
    lfs = item.get('lfs') or {}
    expected_hash = lfs.get('sha256')
    expected_size = item.get('size') or lfs.get('size')
    if not expected_hash or len(expected_hash) != 64 or not expected_size:
        raise RuntimeError('公式APIにSHA-256またはサイズがありません。ダウンロードを中止します。')
    if Path(name).name != name:
        raise RuntimeError('予期しないファイルパスです。')
    DEST.mkdir(exist_ok=True)
    target = DEST / name
    if target.exists():
        raise RuntimeError(f'{target} は既に存在します。上書きしません。')
    url = f'https://huggingface.co/{REPOSITORY}/resolve/{revision}/{quote(name)}'
    print(f'revision: {revision}\nfile: {name}\nsize: {expected_size} bytes\nSHA-256: {expected_hash}', flush=True)
    temp = None
    try:
        digest = hashlib.sha256()
        count = 0
        with tempfile.NamedTemporaryFile(dir=DEST, prefix='.download-', delete=False) as out:
            temp = Path(out.name)
            with open_url(url) as response:
                while True:
                    chunk = response.read(1024 * 1024)
                    if not chunk:
                        break
                    out.write(chunk)
                    digest.update(chunk)
                    count += len(chunk)
                    print(f'\r{count:,} / {expected_size:,} bytes', end='', flush=True)
        print()
        actual_hash = digest.hexdigest()
        if count != expected_size or actual_hash != expected_hash.lower():
            raise RuntimeError(f'検証失敗: size={count}, SHA-256={actual_hash}')
        # Hard linking avoids overwriting a file created during the download.
        os.link(temp, target)
        temp.unlink()
        temp = None
        print(f'検証成功: {target}')
        print('この情報をREADME等に記録してください。モデルはアプリにはまだ組み込まれません。')
    finally:
        if temp is not None:
            temp.unlink(missing_ok=True)


if __name__ == '__main__':
    try:
        main()
    except (Exception, KeyboardInterrupt) as error:
        print(f'\nエラー: {error}', file=sys.stderr)
        sys.exit(1)
