# backend-sandboxes

Hono で `Hello World!` を返すアプリ（`backend-api`）を、次の分担で開発する環境です。

- **AI**：Docker Sandbox（専用の VM）の中で、worktree ごとにコードを書く
- **人間**：Orca から SSH でつなぎ、指示、動作確認、レビューをする。手元で書きたいときだけ、app コンテナ（任意）を使う

アプリ、`compose.yaml` のサービス定義、本番イメージの中身は `backend-api` のときと同じです。

| ファイル | 役割 |
| --- | --- |
| `src/`、`package.json`、`Dockerfile`、`compose.yaml` | アプリと人間用の app コンテナ。`Dockerfile` の `orca` ステージは不要なので外した |
| `sbxenv.yaml` | AI の作業場所（Docker Sandbox）の定義 |
| `compose.sandbox.yaml` | `--docker` のときだけ `compose.yaml` に重ね、ポート、証明書、共有キャッシュを整える |
| `orca.yaml` | Orca で worktree を作ると、その worktree の app を起動する |
| `AGENTS.md` | AI への決まり（確かめ方、PR の出し方、してはいけないこと） |
| `scripts/setup-sandbox.sh` | 手元で一度だけ実行し、Sandbox を用意する |
| `scripts/install-node.sh` | Sandbox に `Dockerfile` と同じバージョンの Node.js を入れる（`setup-sandbox.sh` が呼ぶ） |
| `scripts/check-sandbox.sh` | 手元で実行し、Sandbox が意図どおりかを点検する |
| `scripts/worktree-app.sh` | Sandbox の中で、worktree ごとに app を動かす（普段は Node.js で直接、`--docker` でコンテナ） |
| `kits/internal-ca/`、`sbxenv.internal-ca.yaml` | CA を使う環境だけで使う |

## 準備

一度作った環境をやり直す場合は、「最初からやり直す」を見てください。

### 1. 入れるもの

[Orca](https://github.com/stablyai/orca) と `sbx` を入れます。
手元の app コンテナも使うなら、Docker Desktop など、VS Code と Dev Containers 拡張も入れます（任意）。

```bash
# macOS 14 以降（Apple silicon）
brew trust docker/tap && brew install docker/tap/sbx
# Windows 11
winget install -h Docker.sbx
# Ubuntu 24.04 以降
curl -fsSL https://get.docker.com | sudo SBX=1 sh
```

```bash
sbx login
sbx policy init balanced                              # 通信は許可リスト方式。未設定だと Sandbox を作れない
sbx settings set ssh.agentForwardingEnabled false     # 手元の SSH 鍵で署名や認証をさせない
sbx daemon restart
```

この2つの設定（通信と SSH agent）は、この Sandbox だけでなく手元の `sbx` 全体に効きます。

`scripts/` は bash のスクリプトです。Windows では Git Bash などで実行します。

### 2. コードを GitHub に置く

[github.com/new](https://github.com/new) で `backend-sandboxes` リポジトリを、README などを追加せずに作ります。

public リポジトリでは、コミットの名前とメールアドレスも公開されます。会社のアドレスなどを出したくないときは、
[GitHub のメール設定](https://github.com/settings/emails)にある `...@users.noreply.github.com` を、このフォルダだけに設定します。

```bash
git init -b main
git config user.name "<名前>"
git config user.email "<メール>"
```

Sandbox からは手元のファイルが見えないので、GitHub を通して渡します。

```bash
ls -A                # .gitignore と .devcontainer があることを確認
git add . && git commit -m "init"
git remote add origin https://github.com/<あなたのアカウント>/backend-sandboxes.git
git push -u origin main
```

push できたら、GitHub 側で次を設定します。

- main を Rulesets で守る（PR 必須、force push と削除の禁止）。**Bypass list は空にする**。
  承認してくれる人がいれば承認数を1以上に、一人で使うなら0にする（自分の PR は自分で承認できない）
- PR や作業ブランチで動く CI に、AWS の認証情報や本番の Secrets を渡さない
- public リポジトリなら、AI が push した内容は作業ブランチでもすぐ公開される。秘密の情報を入れない
- 個人プランの Copilot なら、`https://github.com/settings/copilot/features` で学習への利用の設定を確かめる

### 3. GitHub のトークン

[fine-grained token](https://github.com/settings/personal-access-tokens/new) を2つ作ります。
トークンの値は Sandbox の中に入らず、外のプロキシが通信に付けます。
ただし AI は、そのトークンで許された操作はできます。権限は最小限にしてください。

| 名前 | 登録先 | 所有者 | Repository access | 権限 |
| --- | --- | --- | --- | --- |
| `orca-sandbox` | `github` | リポジトリの所有者（個人、または組織） | このリポジトリだけ | Contents と Pull requests を Read and write |
| `orca-copilot` | `copilot` | **自分の個人アカウント** | Public repositories（読み取りだけ） | Account permissions の Copilot Requests を Read-only |

`github` だけを登録すると、gh は動いても Copilot CLI は認証エラーになります。

**Workflows は付けません**。期限は30日など短めにします。

### 4. Sandbox を作る

```bash
./scripts/setup-sandbox.sh
```

手元の Mac で実行します。コミットに使う名前とメールを確かめたあと、作成の計画が表示されるので、読んで承認します。
Node.js も、`Dockerfile` と同じバージョンがここで入ります。
トークンは `github`、`copilot` の順に2回聞かれます。最後の点検に `NG` が出たら、右に書かれた対処をして `./scripts/check-sandbox.sh` で確かめます。

最後に Copilot CLI を確かめます。

```bash
ssh orca.sbx 'copilot -p "こんにちはとだけ返して"'
```

### 5. Sandbox にコードを入れる

`ssh orca.sbx` のあとは、Sandbox の中で実行します。

```bash
ssh orca.sbx
gh repo clone <あなたのアカウント>/backend-sandboxes ~/workspace/backend-sandboxes

# push できるか、テスト用のブランチで確かめる
cd ~/workspace/backend-sandboxes
git switch -c push-test && git push -u origin push-test
git push origin --delete push-test && git switch main && git branch -D push-test
exit
```

### 6. Orca に登録する

1. **Settings → SSH → Add Target** で、Host に `orca.sbx`、User に `_default_user_` を入力する
   （Port は既定のまま、Identity file は空。設定ファイルからの選択肢には出ないので手で入力する）
2. **Test** で確かめて **Save**
3. `/home/agent/workspace/backend-sandboxes` をリポジトリとして追加する

worktree を作るときは、**Run on を Local にしないでください**。AI が Sandbox の外、手元の PC で直接動きます。

## 毎日の使い方

### AI に任せる（Orca）

1. worktree を作る。**Run on** で `orca.sbx`、エージェントで GitHub Copilot を選ぶ
2. 初回は `orca.yaml` のコマンドを実行してよいか聞かれるので、内容を見て許可する
3. `app` タブでその worktree の app が起動する。上のほうに出る `app: http://localhost:8xxx` の番号を、
   **Ports** タブから転送してブラウザで開く（ログに出る `localhost:3000` はコンテナの中の番号）
4. diff を読み、行にコメントを付けて AI に戻す
5. よければ PR を作る（Orca の画面からでも、AI に頼んでもよい）

`app` タブが起動しないときは、worktree のターミナルで `./scripts/worktree-app.sh up` を実行します。

app は Sandbox の Node.js で直接動くので、worktree を作っても Docker の build は走りません。
人間の app コンテナと同じ環境で確かめたいときだけ、`--docker` を付けます（PR 前、`Dockerfile` や依存パッケージを変えたとき）。

```bash
./scripts/worktree-app.sh down
./scripts/worktree-app.sh up --docker
```

イメージは `Dockerfile` の中身ごとに1つ作り、同じ中身の worktree で使い回します。`Dockerfile` を変えた worktree だけが build し直します。
npm のキャッシュは全 worktree で共有し、`down` しても残ります。

Node.js で直接動かすときは、パッケージのインストール時のスクリプト（`postinstall` など）を動かしません。
ネイティブのビルドが要るパッケージは、中身を確かめてから `npm rebuild <パッケージ名>` を実行するか、`--docker` で動かします。

### 人間が開発する（VS Code）

コマンドパレットの **Dev Containers: Reopen in Container**、または `docker compose up -d --build` で起動し、
http://localhost:8080 を開きます。元の `backend-api` とは同じポートなので、同時には起動できません。

### AI のブランチを手元の app で確かめる

ここからは AI のコードが手元の PC で動きます。切り替える前に、次の差分を読みます。

```bash
git fetch origin
git diff main...origin/agent-a -- package.json package-lock.json Dockerfile 'compose*.yaml' \
  'sbxenv*.yaml' orca.yaml scripts kits .devcontainer .vscode .github
git switch agent-a
docker compose exec app npm install     # 依存パッケージが増えていたら
```

## push を人間だけが行う場合

AI に GitHub への書き込みをさせたくないときは、手元のリポジトリを読み取り専用で渡し、push と PR は人間が行います。
このときの `orca-sandbox` は、Contents と Pull requests を Read-only にします。

```bash
sbx create --clone --name orca --cpus 4 --memory 8g --skills off copilot .
./scripts/setup-sandbox.sh      # もうある Sandbox に、残りの設定をする
```

- 準備の手順 5 は不要です。Orca に登録する場所は `sbx exec orca -- pwd` で確かめます
- **`.gitignore` に入れた `.env` なども含め、フォルダの中身はすべて AI から読めます**。秘密は先に外へ移します
- AI がコミットしたら、Sandbox を動かしたまま手元で取り込みます

```bash
git fetch sandbox-orca
git switch -c agent-a sandbox-orca/agent-a
git push -u origin agent-a && gh pr create --fill --draft
```

## CAを使う環境

プロキシが HTTPS を検査する環境では、証明書（PEM 形式、`.crt`）を `kits/internal-ca/internal-ca.crt` に置いてから
`setup-sandbox.sh` を実行します。Sandbox と、その中の app コンテナの両方が信頼するようになります。秘密鍵は置かないでください。

作成済みの Sandbox に足す場合:

```bash
sbx cp ./kits/internal-ca/internal-ca.crt orca:/tmp/internal-ca.crt
sbx exec orca -- sudo install -m 0644 /tmp/internal-ca.crt /usr/local/share/ca-certificates/internal-ca.crt
sbx exec orca -- sudo update-ca-certificates
```

## 困ったとき

| 症状 | 対処 |
| --- | --- |
| `sbx env` が使えない、`sbxenv.yaml` が読めない | `sbx` を更新する。`sbx env` は試験的な機能なので、だめなら `sbx create --name orca --cpus 4 --memory 8g --skills off copilot` で作り、`setup-sandbox.sh` を実行する |
| 通信が止まる | `sbx policy log orca` で宛先を見て、必要なら `sbx policy allow network --sandbox orca "<ホスト名>"` |
| Copilot が `Authorization header is badly formatted` や 401 になる | `sbx secret set copilot --sandbox orca` で `orca-copilot` を登録する。`sbx policy log orca` で `api.*.githubcopilot.com` が `forward` になれば認証が付いている。`/login` は使わない |
| Copilot が `Personal Access Tokens are not supported for this endpoint` になる | 2つのトークンを入れ違えている。`copilot` に `orca-copilot`、`github` に `orca-sandbox` を登録し直す |
| 作成が `412 ... policy has not been initialized` で止まる | `sbx policy init balanced` |
| `Sandbox に Node.js がありません` と出る、バージョンが違うと警告が出る | worktree のターミナルで `./scripts/install-node.sh` |
| gh が認証されない | `sbx secret set github --sandbox orca` で登録し直す。Sandbox の中で `gh auth login` はしない |
| 昨日までつながった SSH が切れる | `sbx login` のあとに `sbx setup ssh` |
| Orca のターミナルが開かない | `sbx exec orca -- sudo apt-get update` のあと `sbx exec orca -- sudo DEBIAN_FRONTEND=noninteractive apt-get install -y build-essential python3` |
| Orca に AI が作った worktree が出ない | Non-Orca worktrees の **Show** を押す |

## 最初からやり直す

作り直すのは Sandbox だけで足ります。`sbx` の設定、GitHub のリポジトリ、Rulesets、Orca の接続先はそのまま使えます。

**Sandbox を消すと、push していない worktree、コミット、Copilot の履歴も消えます。** 残したいものは先に push します。

```bash
# 手元の PC で
git switch main && git pull     # Sandbox は main から clone するので、先に最新にする
sbx stop orca
sbx rm orca
./scripts/setup-sandbox.sh
```

`sbx` に登録したトークンは Sandbox と一緒に消えるので、2つとも貼り付け直します。値が分からなければ、
[トークンの一覧](https://github.com/settings/personal-access-tokens)で **Regenerate token** を押すと新しい値が出ます。

そのあと、準備の手順 5 から続けます。Orca の接続先は残っているので、接続し直し、古い worktree の表示が残っていれば消します。

## 片付ける

Sandbox を消すと、中の clone と push していない作業も消えます。先に push してください。

```bash
sbx stop orca                        # 止めるだけ。次につなぐと自動で起動する
sbx env rm --name orca sbxenv.yaml   # 登録したトークンごと消す。CA を使った場合は sbxenv.internal-ca.yaml も後ろに付ける
                                     # sbx create で作った場合は sbx rm orca
```

## 本番（ECS）

今までどおり `--target` なしでビルドします。

```bash
docker build -t backend-api .
docker run --rm -p 3000:3000 backend-api     # http://localhost:3000 → Hello World!
```
