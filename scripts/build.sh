#!/usr/bin/env bash
# build.sh —— 构建 linglong builder 镜像（替代原先三份重复的 Dockerfile）。
#
#   ./scripts/build.sh <arch> [linglong-version] [--variant base|jenkins|multica] [--push]
#
# 例：
#   ./scripts/build.sh amd64                           # 版本取 Dockerfile 里的 LINGLONG_VERSION
#   ./scripts/build.sh loong64 1.14.4-1 --variant base  # 临时指定 apt 包版本（带 debian 修订号）
#   ./scripts/build.sh arm64 --push                    # 构建完推送到镜像仓库
#
# 镜像 TAG 用去掉 debian 修订号的版本：1.14.4-1 -> 1.14.4_amd64。
# 环境变量：REGISTRY / IMAGE / ENGINE（默认自动探测 podman、docker）。
# 默认用公网源：docker hub 走毫秒镜像 docker.1ms.run，debian apt 走中科大 mirrors.ustc.edu.cn。
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
REGISTRY=${REGISTRY:-registry.cn-hangzhou.aliyuncs.com/linyaps}
IMAGE=${IMAGE:-builder}
ENGINE=${ENGINE:-$(command -v podman || command -v docker || true)}

usage() { awk 'NR>1 && /^#/ {sub(/^# ?/, ""); print; next} NR>1 {exit}' "$0"; exit 2; }

[ $# -ge 1 ] || usage
case "$1" in
  -h|--help) usage ;;
esac
arch=$1
shift

# 第二个位置参数是版本号（可选，不给就用 Dockerfile 里写死的）
version=""
if [ $# -ge 1 ] && [ "${1#--}" = "$1" ]; then
  version=$1
  shift
fi

push=0
variants="base jenkins multica"
while [ $# -gt 0 ]; do
  case "$1" in
    --push)    push=1 ;;
    --variant) variants=${2:-}; shift ;;
    -h|--help) usage ;;
    *) echo "未知参数: $1" >&2; usage ;;
  esac
  shift
done

[ -n "$ENGINE" ] || { echo "未找到 podman 或 docker" >&2; exit 1; }

# 版本没显式传就从 Dockerfile 读，保证 TAG 和镜像内容一致
if [ -z "$version" ]; then
  version=$(sed -n 's/^ARG LINGLONG_VERSION=\(.*\)$/\1/p' "$ROOT/Dockerfile" | head -1)
  [ -n "$version" ] || { echo "读不到 $ROOT/Dockerfile 里的 ARG LINGLONG_VERSION" >&2; exit 1; }
fi

# tag 用上游版本（去掉 debian 修订号）：1.14.4-1 -> 1.14.4
tag_version=${version%-*}

case "$arch" in
  amd64|arm64)
    base=docker.1ms.run/library/debian:trixie ;;
  loong64)
    base=ghcr.1ms.run/loong64/debian:sid ;;
  *)
    echo "不支持的架构: $arch（可选 amd64 / arm64 / loong64）" >&2
    exit 2 ;;
esac

tags=()
for v in $variants; do
  tag="${tag_version}_${arch}"
  [ "$v" != "base" ] && tag="${tag}_${v}"
  tags+=("$REGISTRY/$IMAGE:$tag")
  echo "==> 构建 $REGISTRY/$IMAGE:$tag（target=$v, base=$base, linglong=$version）"
  "$ENGINE" build \
    --target "$v" \
    --platform "linux/$arch" \
    --build-arg BASE_IMAGE="$base" \
    --build-arg LINGLONG_VERSION="$version" \
    -t "$REGISTRY/$IMAGE:$tag" \
    "$ROOT"
done

if [ "$push" -eq 1 ]; then
  for t in "${tags[@]}"; do
    echo "==> 推送 $t"
    "$ENGINE" push "$t"
  done
fi
