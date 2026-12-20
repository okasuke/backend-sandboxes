#!/usr/bin/env bash
# worktree ごとに app を動かす（Docker Sandbox の中で使う）。
#
# 既定では、Sandbox の Node.js で直接動かす。build もコンテナも要らない。
# --docker を付けると、人間と同じ compose.yaml のコンテナで動かす（PR 前の最終確認用）。
# どちらもポートを worktree ごとに変えるので、複数の worktree で同時に動かせる。
set -euo pipefail

usage() {
  cat <<'USAGE'
使い方: ./scripts/worktree-app.sh <コマンド> [--docker]
  up      開発サーバーを起動し、ログを表示する（Ctrl+C で止まる）
  start   開発サーバーを裏で起動し、応答するまで待つ
  build   型チェックとビルド（npm run build）
  url     起動中の app の URL
  logs    裏で起動した app のログを表示する
  down    この worktree の app を止める（コンテナと volume も消す）

--docker を付けると、compose.yaml のコンテナで動かす
USAGE
}

die() { echo "ERROR: $*" >&2; exit 1; }

cmd="${1:-}"
case "$cmd" in
  up|start|build|url|logs|down) ;;
  -h|--help|help) usage; exit 0 ;;
  *) usage >&2; exit 2 ;;
esac
mode=node
case "${2:-}" in
  '') ;;
  --docker) mode=docker ;;
  *) usage >&2; exit 2 ;;
esac

# AI のコードを手元の PC で動かさないための確認。/home/agent は Docker 提供の Sandbox のホーム
[ -d /home/agent ] || [ "${ALLOW_OUTSIDE_SANDBOX:-}" = 1 ] ||
  die "Docker Sandbox の中で使うスクリプトです。手元では docker compose up を使ってください。"

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$root"

# 名前は「worktree のフォルダ名 + パスのハッシュ」。同じフォルダ名の worktree があってもぶつからない
hash="$(printf '%s' "$root" | cksum | cut -d' ' -f1)"
slug="$(basename "$root" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9' '-' | sed 's/--*/-/g; s/^-//; s/-$//' | cut -c1-30)"
project="wt-${slug:-app}-${hash}"

# 起動中の情報は worktree の外に置く（git の差分に出さない）
state="$HOME/.local/state/worktree-app/$project"

port_in_use() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }
pick_port() {
  local i p
  for i in $(seq 0 99); do
    p=$((8100 + (hash + i) % 800))
    port_in_use "$p" || { echo "$p"; return; }
  done
  die "空いているポートが見つかりません。"
}
wait_for() { # URL、動いているかを調べる関数
  local _
  for _ in $(seq 1 90); do
    curl -fsS -o /dev/null "$1/" 2>/dev/null && return 0
    "$2" || return 1
    sleep 1
  done
  return 1
}

# --- Node.js で直接動かす ---
node_pid() {
  local pid
  pid="$(cat "$state/pid" 2>/dev/null)" && kill -0 "$pid" 2>/dev/null && echo "$pid"
}
node_alive() { node_pid >/dev/null; }
node_port() { node_alive && cat "$state/port"; }
kill_tree() {
  local child
  for child in $(pgrep -P "$1" || true); do kill_tree "$child"; done
  kill "$1" 2>/dev/null || true
}
node_prepare() {
  local want have
  command -v node >/dev/null || die "Sandbox に Node.js がありません。./scripts/install-node.sh を実行してください（--docker を付けて動かすこともできます）。"
  want="$(sed -n 's/^FROM node:\([0-9][0-9]*\).*/\1/p' Dockerfile | head -n 1)"
  have="$(node -p 'process.versions.node.split(".")[0]')"
  [ "$want" = "$have" ] ||
    echo "WARN: Node.js ${have} で動かします（人間の環境と本番は ${want}）。最後に --docker でも確かめてください。" >&2
  # lock ファイルか package.json が新しくなったときだけ入れ直す
  if [ ! -f node_modules/.package-lock.json ] ||
     [ package-lock.json -nt node_modules/.package-lock.json ] ||
     [ package.json -nt node_modules/.package-lock.json ]; then
    # 直接動かすときは、パッケージからも gh や git と同じ通信（トークン付き）ができてしまう。
    # 悪意のあるパッケージが入れた瞬間に動くのを防ぐため、インストール時のスクリプトは動かさない
    npm install --ignore-scripts
    touch node_modules/.package-lock.json
  fi
}

# --- compose.yaml のコンテナで動かす ---
# Dockerfile の中身をイメージの名前に入れる。変えた worktree だけが build し直し、ほかには影響しない
IMAGE_TAG="$(cksum <Dockerfile | cut -d' ' -f1)"
export IMAGE_TAG
docker_prepare() {
  mkdir -p node_modules   # 先に作らないと、Docker が root の持ち物として作る
  docker volume create sandbox_shared_npm_cache >/dev/null
  docker image inspect "backend-api-dev:${IMAGE_TAG}" >/dev/null 2>&1 || APP_PORT=0 compose build app
}
compose() { docker compose -f compose.yaml -f compose.sandbox.yaml -p "$project" "$@"; }
docker_alive() { [ -n "$(APP_PORT=0 compose ps -q --status running app 2>/dev/null)" ]; }
docker_port() {
  local out
  out="$(APP_PORT=0 compose port app 3000 2>/dev/null)" || return 1
  out="${out##*:}"
  [ -n "$out" ] && [ "$out" != 0 ] && echo "$out"
}

running_port() { node_port || docker_port; }

if [ "$cmd" = up ] || [ "$cmd" = start ]; then
  if port="$(running_port)"; then
    echo "もう起動しています。app: http://localhost:${port}  （止めるには down）"
    exit 0
  fi
  APP_PORT="$(pick_port)"
  export APP_PORT
  url="http://localhost:${APP_PORT}"
fi

case "$cmd:$mode" in
  up:node)
    node_prepare
    mkdir -p "$state"
    echo "$APP_PORT" >"$state/port"
    echo $$ >"$state/pid"
    echo "app: ${url}  （Orca の Ports タブから転送して開く）"
    PORT="$APP_PORT" exec npm run dev
    ;;
  start:node)
    node_prepare
    mkdir -p "$state"
    PORT="$APP_PORT" nohup npm run dev >"$state/log" 2>&1 </dev/null &
    echo $! >"$state/pid"
    echo "$APP_PORT" >"$state/port"
    if wait_for "$url" node_alive; then echo "app: ${url}"; exit 0; fi
    tail -n 50 "$state/log" >&2
    if pid="$(node_pid)"; then kill_tree "$pid"; fi
    die "app が応答しません（${url}）。"
    ;;
  build:node)
    node_prepare
    npm run build
    ;;
  up:docker)
    docker_prepare
    echo "app: ${url}  （Orca の Ports タブから転送して開く）"
    compose up
    ;;
  start:docker)
    docker_prepare
    compose up -d
    if wait_for "$url" docker_alive; then echo "app: ${url}"; exit 0; fi
    compose logs --tail 50 app >&2
    die "app が応答しません（${url}）。"
    ;;
  build:docker)
    docker_prepare
    APP_PORT=0 compose run --rm --no-deps app sh -c 'npm install && npm run build'
    ;;
  url:*)
    port="$(running_port)" || die "app は起動していません（./scripts/worktree-app.sh start）。"
    echo "http://localhost:${port}"
    ;;
  logs:node)
    [ -f "$state/log" ] || die "裏で起動した app のログがありません。up で起動したログは、そのターミナルに出ています。"
    tail -n 200 -f "$state/log"
    ;;
  logs:docker) APP_PORT=0 compose logs --tail 200 -f app ;;
  down:*)
    if pid="$(node_pid)"; then kill_tree "$pid"; fi
    rm -rf "$state"
    # この worktree のコンテナか volume があるときだけ片付ける
    if [ -n "$(docker ps -aq --filter "label=com.docker.compose.project=$project" 2>/dev/null)" ] ||
       [ -n "$(docker volume ls -q --filter "label=com.docker.compose.project=$project" 2>/dev/null)" ]; then
      APP_PORT=0 compose down -v --remove-orphans
    fi
    echo "止めました。"
    ;;
esac
