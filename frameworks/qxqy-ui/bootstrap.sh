#!/usr/bin/env bash
# qxqy-ui bootstrap：把框架装进一个新工程
#   ./bootstrap.sh /path/to/new-game [--force]
# 产出：<目标>/lua/qxqy_ui/*.lua、<目标>/tests/*.lua（全部测试 + run_all）、<目标>/tooling/（构建/出图工具）
#       （不覆盖已存在的文件，除非 --force）
set -eo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
DST="$1"
FORCE="$2"
if [ -z "$DST" ]; then
  echo "用法: bootstrap.sh <新工程目录> [--force]"
  exit 2
fi

mkdir -p "$DST/lua/qxqy_ui" "$DST/tests"

copy() {
  if [ -e "$2" ] && [ "$FORCE" != "--force" ]; then
    echo "skip  $2（已存在；--force 覆盖）"
  else
    cp "$1" "$2"
    echo "write $2"
  fi
}

for f in platform view_layers view_node render scenes app view_kit; do
  copy "$SRC/lua/qxqy_ui/$f.lua" "$DST/lua/qxqy_ui/$f.lua"
done
# 2026-12-02 修（S1 审计）：原来只复制 4 个测试文件，而 run_all.lua 要跑 6 个
# （platform/view_node_lint/view_node_cover 三项缺失）=> 新工程永远达不到 146 断言。
for f in "$SRC"/tests/*.lua; do
  copy "$f" "$DST/tests/$(basename "$f")"
done
# 工具链（build/runner/shots/paths）：新工程要能 build 与出图，不能只拿框架 lua。
if [ -d "$SRC/tooling" ]; then
  if [ -e "$DST/tooling" ] && [ "$FORCE" != "--force" ]; then
    echo "skip  $DST/tooling（已存在；--force 覆盖）"
  else
    rm -rf "$DST/tooling"
    cp -r "$SRC/tooling" "$DST/tooling"
    echo "write $DST/tooling/（$(find "$SRC/tooling" -type f | wc -l) 个文件）"
  fi
fi

echo
echo "下一步（在新工程目录里）："
echo "  1) lua53 tests/run_all.lua    # 期望 == qxqy_ui framework: ALL GREEN ==（146 断言）"
echo "  2) 把 README.md 第 3 节的模块接进你的构建（按平铺文件扫描 lua/ 的项目，"
echo "     需要让构建脚本也扫 lua/qxqy_ui，或把文件平铺拷到你的模块目录）"
echo "  3) node tooling/build.mjs --project .（先写 lua/main.lua 与 tooling 配置）"
echo "  4) 先写一个 view_*，用 view_node.lint 断言，再谈真机"
