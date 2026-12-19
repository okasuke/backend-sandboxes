# エージェント向けの決まり

あなたは Docker Sandbox（専用の VM）の中の git worktree で作業しています。

## 動作を確かめる

普段は Sandbox の Node.js で直接動かします。依存パッケージの `npm install` は、必要なときにスクリプトが実行します。
次のコマンドは、今いる worktree だけに効きます。

```bash
./scripts/worktree-app.sh build   # 型チェックとビルド
./scripts/worktree-app.sh start   # 開発サーバーを裏で起動し、応答するまで待って URL を出す
./scripts/worktree-app.sh url     # 起動中の app の URL
./scripts/worktree-app.sh logs    # ログ
```

- 変更したら `build` を通し、`start` で起動して `curl` で応答を確かめてからコミットする
- `Dockerfile`、`compose.yaml`、依存パッケージを変えたときは、`down` してから `--docker` を付けて同じ確認をする
- パッケージを足すときは `npm install --ignore-scripts <名前>` を使う
- `npm run dev` や `docker compose` を直接使わない（ほかの worktree とポートや名前がぶつかる）

## Git と PR

- 1つのタスクは、1つの worktree と1つのブランチで行う。main に直接コミットしない
- PR は `gh pr create --fill --draft` で、ドラフトとして作る
- **マージしない**（`gh pr merge` を使わない）。レビューとマージは人間が行う
- `gh auth login` や `copilot login` を実行しない。認証は Sandbox の外のプロキシが付ける。
  認証エラーが出たら、直そうとせずに人間に伝える

## 変更したら PR の本文に理由を書くファイル

人間の PC や CI で実行されるものです。

`package.json`、`package-lock.json`、`Dockerfile`、`compose*.yaml`、`sbxenv*.yaml`、`orca.yaml`、
`scripts/`、`kits/`、`.devcontainer/`、`.vscode/`、`.github/`
