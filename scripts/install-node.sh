#!/usr/bin/env bash
# Sandbox に Node.js と npm を入れる（Docker Sandbox の中で使う）。
#
# 引数のイメージから取り出すので、人間の app コンテナや本番と同じバージョンになる。
# 引数がなければ、Dockerfile の最初の FROM node:... を使う。
set -euo pipefail
die() { echo "ERROR: $*" >&2; exit 1; }

[ -d /home/agent ] || [ "${ALLOW_OUTSIDE_SANDBOX:-}" = 1 ] ||
  die "Docker Sandbox の中で使うスクリプトです。"

image="${1:-}"
if [ -z "$image" ]; then
  dockerfile="$(dirname "${BASH_SOURCE[0]}")/../Dockerfile"
  image="$(sed -n 's/^FROM \(node:[^ ]*\).*/\1/p' "$dockerfile" | head -n 1)"
fi
[[ "$image" =~ ^node:[A-Za-z0-9._-]+$ ]] || die "Node.js のイメージ名が分かりません: ${image:-（空）}"
prefix="${PREFIX:-/usr/local}"

echo "${image} から Node.js を取り出します。"
tmp="$(mktemp -d)"
cid="$(docker create "$image")"
trap 'docker rm -f "$cid" >/dev/null; rm -rf "$tmp"' EXIT
docker cp -q "$cid:/usr/local/bin/node" "$tmp/node"
docker cp -q "$cid:/usr/local/lib/node_modules/npm" "$tmp/npm"

sudo mkdir -p "$prefix/bin" "$prefix/lib/node_modules"
sudo install -m 0755 "$tmp/node" "$prefix/bin/node"
sudo rm -rf "$prefix/lib/node_modules/npm"
sudo cp -r "$tmp/npm" "$prefix/lib/node_modules/npm"
sudo chmod -R a+rX "$prefix/lib/node_modules/npm"
sudo ln -sfn ../lib/node_modules/npm/bin/npm-cli.js "$prefix/bin/npm"
sudo ln -sfn ../lib/node_modules/npm/bin/npx-cli.js "$prefix/bin/npx"
echo "node $("$prefix/bin/node" -v) / npm $(PATH="$prefix/bin:$PATH" "$prefix/bin/npm" -v) を入れました。"
