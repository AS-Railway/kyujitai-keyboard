# 版とハッシュを決めた xcodegen の完成品で、Xcode用の組み立て情報を作る
set -e
curl -fsSL --retry 3 -o /tmp/xcodegen.zip https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip
echo "85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b  /tmp/xcodegen.zip" | shasum -a 256 -c -
unzip -qo /tmp/xcodegen.zip -d /tmp/xg
/tmp/xg/xcodegen/bin/xcodegen
