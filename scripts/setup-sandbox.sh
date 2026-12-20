#!/usr/bin/env bash
# 手元（ホストPC）で一度だけ実行し、AI の作業場所（Docker Sandbox）を用意する。
# 途中で止まっても、直してからもう一度実行すれば続きから進む。
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

name="${SANDBOX_NAME:-orca}"
die() { echo "ERROR: $*" >&2; exit 1; }
step() { printf '\n== %s\n' "$*"; }

for c in sbx ssh git; do
  command -v "$c" >/dev/null || die "$c が見つかりません。README の「準備」を見てください。"
done

step "sbx を確認する"
sbx version
sandboxes="$(sbx ls -q)" || die "sbx を使えません。先に sbx login を実行してください。"

# 通信ルールが未設定だと、Sandbox の作成が 412 エラーで止まる
sbx policy ls >/dev/null 2>&1 || die "通信ルールが未設定のようです。sbx policy init balanced を実行してから、やり直してください。"

# 名前とメールは全コミットに残る。public リポジトリでは公開されるので、渡す前に確かめてもらう
git_name="$(git config --get user.name || true)"
git_email="$(git config --get user.email || true)"
step "コミットに使う名前とメールを確かめる"
echo "user.name  = ${git_name:-（未設定）}"
echo "user.email = ${git_email:-（未設定）}"
read -r -p "AI のコミットにこの名前とメールを使いますか？ (y/N) " answer || answer=""
case "$answer" in
  y|Y) ;;
  *)
    echo "このフォルダだけの設定を変えてから、もう一度実行してください:"
    echo '  git config user.name "<名前>"'
    echo '  git config user.email "<メール>"     # 公開用は https://github.com/settings/emails'
    exit 1
    ;;
esac

step "Sandbox「${name}」を作る"
if grep -qxF -- "$name" <<<"$sandboxes"; then
  echo "もうあるので、そのまま使います（作り直すには README の「片付ける」）。"
else
  files=(sbxenv.yaml)
  if [ -f kits/internal-ca/internal-ca.crt ]; then
    echo "CA を見つけたので、Sandbox に登録します。"
    files+=(sbxenv.internal-ca.yaml)
  fi
  # 計画が表示されるので、内容を読んで承認する
  sbx env create --name "$name" "${files[@]}"
fi

step "Node.js を入れる（Dockerfile と同じバージョン）"
node_image="$(sed -n 's/^FROM \(node:[^ ]*\).*/\1/p' Dockerfile | head -n 1)"
sbx exec -i "$name" -- bash -s -- "$node_image" <scripts/install-node.sh

step "コミットに使う名前とメールを渡す"
[ -z "$git_name" ]  || sbx exec "$name" -- git config --global user.name "$git_name"
[ -z "$git_email" ] || sbx exec "$name" -- git config --global user.email "$git_email"
echo "渡しました。"

# github と copilot は別の登録。github だけだと、Copilot の接続先に認証が付かず
# 「Authorization header is badly formatted」や 401 になる
register() {
  local service="$1" token="$2" secrets
  step "トークンを登録する: ${service}（この Sandbox だけ）"
  secrets="$(sbx secret ls --sandbox "$name" --service "$service" -q 2>/dev/null || true)"
  if grep -qw -- "$service" <<<"$secrets"; then
    echo "登録済みです。"
  else
    echo "GitHub で作った ${token} の値を貼り付けてください（README の「GitHub のトークン」）。"
    sbx secret set "$service" --sandbox "$name"
  fi
}
register github orca-sandbox
register copilot orca-copilot

step "SSH の設定を書く"
sbx setup ssh

step "点検する"
SANDBOX_NAME="$name" ./scripts/check-sandbox.sh

cat <<MSG

準備ができました。Orca の Settings → SSH → Add Target に次を入力します。
  Host: ${name}.sbx
  User: _default_user_
  Port は既定のまま、Identity file は空にします。

Copilot が動くかは、次で確かめられます（利用枠を少し使います）。
  ssh ${name}.sbx 'copilot -p "こんにちはとだけ返して"'
MSG
