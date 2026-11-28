#!/usr/bin/env bash
# 生成 Android 工程骨架并打上「安徒生」配置。可重复执行。
set -euo pipefail
cd "$(dirname "$0")/.."

flutter create --org com.wokaotianshi --project-name jgcjplayer --platforms=android .skel
rm -rf android
cp -r .skel/android ./android
rm -rf .skel
python3 tools/patch_android.py
echo "android/ 已生成并配置完成"
