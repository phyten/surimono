---
paths:
  - ".github/workflows/**"
  - ".github/dependabot.yml"
---

# GitHub Actions の細則

- Action はコミット SHA で固定し、行末にバージョンコメントを付ける（例: `actions/checkout@<sha> # v7.0.1`）。更新は Dependabot に任せる。
- `permissions` は最小にする（CI は `contents: read`、リリースと `stats` ブランチへ書くダウンロード数の集計だけ `contents: write`）。
- **GitHub Actions はリリース専用。** 自動で起動してよいのは `release.yml`（`v*` タグ）と、リリースに続く `download-stats.yml` だけ。`ci.yml` と `bench.yml` は `workflow_dispatch` だけにし、`pull_request`・`push`・`schedule` を足さない。master の ruleset に必須のステータスチェックを置かない（マージに CI の成功を要求しない）。
- 配る SHA と手元でテストした SHA は、コミットステータス `local/macos-15`・`local/macos-26`・`local/macos-27` で結び付ける（`Tools/CI/local-status.sh`、`make verify-host`・`make record-verification`）。`release.yml` は最初にタグのコミットにこの3つの success があることを確かめ、欠けていれば止まる（`permissions` に `statuses: read`）。この確認を外さない。ステータスは必須チェックにしない。
- `ci.yml`・`bench.yml` を起動するのは、メンテナが頼んだときか、エージェントの提案をメンテナが承認したときだけ（`gh workflow run ci.yml --ref <ブランチ> [-f os=macos-15]`）。
  - 手で起動した `ci.yml` は `package`・テスト・App Store 版の確認を全部走らせる（`os=macos-15` は事前ビルドのテスト）。`build-and-test` はその run のまとめのジョブ（Linux）で、macOS のジョブをすべて `needs` に持ち、`if: always()` で必ず走る。`package` が `success` で、ほかのジョブが `success` か `skipped` のときだけ通る。ジョブを足したら `needs` にも足す。
  - macOS のジョブは、このアカウントで同時に 5 つまでしか走らない。5 つを超えて足さない（超えた分は待ち、全体が遅くなる）。
- Xcode は `DEVELOPER_DIR` で固定する。上げるときは GitHub の runner image の README で存在を確認し、[開発と検証](../../docs/agent-guide/development.md#コマンド)の CI の記述も更新する。
- `${{ }}` をシェルに直接埋め込まず、`env:` 経由で渡す。
- Secrets をログに出さない。フォークからの PR で Secrets が必要な処理を動かさない。
