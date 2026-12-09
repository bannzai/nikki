#!/bin/bash
# iOS Simulator 用の Debug ビルドを tmp/DerivedData に作る。
# simulator-session.yml (セッションで動かすアプリのビルド) と simulator-build-cache.yml (ビルドキャッシュの保存) が呼ぶ。
# 同じ引数でビルドした中間成果物だけが再利用されるため、両方の workflow のビルドをこのスクリプト 1 つにしている。
# 何度実行しても同じ出力先を上書きするだけで、冪等。
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p tmp

# runner には署名用の証明書が無いため署名を省く。Simulator は未署名の .app を実行できる。
# LicenseList の BuildToolPlugin の信頼確認は -skipPackagePluginValidation で省く (Makefile と同じ理由)
xcodebuild -project Nikki.xcodeproj -scheme Nikki \
    -configuration Debug \
    -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath tmp/DerivedData \
    -skipPackagePluginValidation \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
    build > tmp/app-build.log 2>&1 || {
        echo "ビルドに失敗。ログ末尾:" >&2
        tail -n 150 tmp/app-build.log >&2
        exit 1
    }
grep -E 'warning:|\*\* BUILD' tmp/app-build.log || true
