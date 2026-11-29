# CLAUDE.md

@AGENTS.md

## Claude Code 向けの補足

- 常時読む共通ルールは上の短い `AGENTS.md` のみ。詳細な参照文書は普通の Markdown リンクで必要時に開く。追加の `@` インポートはしない。
- `.claude/rules/` の細則は対象パスに応じて読み込まれる。`.claude/skills/` は `.agents/skills/` と共用。初回表示・ライト／ダークを確認するときは開発版を `make run` で起動し、computer-use の `app_screenshot` を使う。終了時は共通ルールどおり片付ける。
- 検証 VM の画面操作は UTM のウィンドウ越し、コマンドは SSH で行う。ホスト側の操作は共通ルールの許可範囲に従う。
- `.claude/settings.json` の allow はビルド・テスト・読み取り系に限る。make とパッケージのビルド・テストは引数まで完全一致。末尾ワイルドカードは読み取り専用サブコマンドだけ（例: `xcodebuild -list`、`xcrun swift-format lint`、`gh pr view`）。push・merge・リリースは自動許可に加えない。
