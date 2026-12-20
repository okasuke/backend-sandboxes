#!/usr/bin/env bash
# 手元（ホストPC）で実行し、Sandbox が意図どおりかを確かめる。何も変更しない。
# Orca と同じ経路（SSH）で中に入って調べる。
set -uo pipefail

name="${SANDBOX_NAME:-orca}"
ng=0
ok()   { echo "OK    $*"; }
warn() { echo "WARN  $*"; }
bad()  { echo "NG    $*"; ng=1; }
# shellcheck disable=SC2029  # コマンドは Sandbox の中で展開させる
in_sbx() { ssh -o BatchMode=yes "${name}.sbx" "$1" </dev/null 2>/dev/null; }

if ! in_sbx true; then
  bad "ssh ${name}.sbx で入れない → sbx login と sbx setup ssh を確かめる"
  exit 1
fi
ok "SSH で入れる"

# --- 動くために要るもの ---
for c in git gh copilot docker node npm; do
  if in_sbx "command -v $c >/dev/null"; then ok "$c がある"; else bad "$c が見つからない"; fi
done
if in_sbx 'docker compose version >/dev/null && docker info >/dev/null'; then
  ok "Sandbox 専用の Docker が動いている"
else
  bad "Sandbox の中の Docker が動いていない"
fi
if in_sbx 'command -v make >/dev/null && command -v g++ >/dev/null && command -v python3 >/dev/null'; then
  ok "Orca のターミナルのビルドに要る道具がある"
else
  warn "make / g++ / python3 のどれかがない（Orca のターミナルが開かないときは README の「困ったとき」）"
fi
login="$(in_sbx 'gh api user --jq .login')"
if [ -n "$login" ]; then
  ok "GitHub に ${login} としてつながる"
else
  bad "gh が認証されない → sbx secret ls --sandbox ${name} と sbx policy log ${name} を見る"
fi

secrets="$(sbx secret ls --sandbox "$name" --service copilot -q 2>/dev/null || true)"
if grep -qw copilot <<<"$secrets"; then
  ok "Copilot 用のトークンが登録されている"
else
  bad "Copilot 用のトークンがない → sbx secret set copilot --sandbox ${name}"
fi

# --- 見えてはいけないもの ---
leaked="$(in_sbx 'env | grep -Ec "=(gh[a-z]_|github_pat_)[A-Za-z0-9_]{16,}"')"
if [ "${leaked:-0}" = 0 ]; then
  ok "環境変数に本物の GitHub トークンがない"
else
  bad "環境変数に本物らしいトークンがある → sbx secret で登録し直す"
fi
# shellcheck disable=SC2016
if [ -z "$(in_sbx 'printf %s "${SSH_AUTH_SOCK:-}"')" ]; then
  ok "手元の SSH agent は渡っていない"
else
  bad "手元の SSH agent が渡っている → sbx settings set ssh.agentForwardingEnabled false && sbx daemon restart"
fi
if in_sbx 'test ! -e /run/sandbox/source'; then
  ok "手元のリポジトリは見えない"
else
  warn "手元のリポジトリが読み取り専用で見える（clone モード）。.env などの中身も読める"
fi

exit "$ng"
