# 旧字体キーボード（iPhone）

地球儀キーで切り替えて使うキーボード。かな漢字変換の候補が旧字体で出て、右から左の並びで入力できる。

- `Shared/Engine.swift` 変換・旧字体・並べ替え
- `Keyboard/` キーボード本体
- `App/` 設定の案内とためし書き
- mainに入れるとGitHub Actionsが署名なしの `Kyujitai.ipa` を作り、Releasesに置く

変換辞書はMozcのデータを加工したもの。`LICENSE-DICTIONARY.txt` を参照。
