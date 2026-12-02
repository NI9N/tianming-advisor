#!/usr/bin/env bash
# 安装 天命顾问 到 ~/.claude/skills/tianming-advisor/
set -euo pipefail

# 先确认 node / npm 在：缺了就明确报错退出，不要装到一半或假报成功
command -v node >/dev/null 2>&1 || { echo "未找到 node，请先安装 Node.js 18+" >&2; exit 1; }
command -v npm  >/dev/null 2>&1 || { echo "未找到 npm" >&2; exit 1; }

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # 就是 tianming-advisor/ 目录本身
dst="$HOME/.claude/skills/tianming-advisor"

# 装依赖（失败即退出，避免假成功）
npm_install() {
  local dir="$1"
  if ! (cd "$dir" && npm install); then
    echo "npm install 失败：$dir" >&2
    exit 1
  fi
}

# 校验自研排盘链完整性（lib/ + run-chart.js 随包内置，缺失说明包不完整）
if [[ ! -f "$src/run-chart.js" || ! -f "$src/lib/bazi/index.js" ]]; then
  echo "包不完整：未找到自研排盘链（应有 run-chart.js + lib/bazi/index.js）。请重新解压完整包后再安装。" >&2
  exit 1
fi

# 在已安装目录里重跑会先删掉自己：src 与 dst 是同一目录时直接退出
if [[ "$src" == "$dst" ]]; then
  echo "请在本包解压目录内执行安装，不要在已安装目录里重跑" >&2
  exit 1
fi

# 重装会整删旧目录：先备份用户已填好的 config.yaml（出生信息 / 人格基线都在里面）
if [[ -f "$dst/config.yaml" ]]; then
  cp "$dst/config.yaml" "$HOME/.claude/skills/tianming-advisor.config.yaml.bak" \
    && echo "检测到旧 config.yaml，已备份为 tianming-advisor.config.yaml.bak"
fi

# 复制整个 skill 目录到目标（失败即报错退出，不留半成品）
rm -rf "$dst"
mkdir -p "$(dirname "$dst")"
if ! cp -R "$src" "$dst"; then
  echo "部署失败" >&2
  exit 1
fi

# 根依赖（astronomia + js-yaml + iztro + lunar-javascript）
# 逐个校验，而不是只看 node_modules 目录在不在：
# 若上次装到一半中断，目录还在但包不全，此时跳过安装会导致运行时「找不到模块」
missing=()
while IFS= read -r dep; do
  [[ -d "$dst/node_modules/$dep" ]] || missing+=("$dep")
done < <(node -e 'const p = require(process.argv[1]); Object.keys(p.dependencies || {}).forEach(d => console.log(d))' "$dst/package.json")

if (( ${#missing[@]} > 0 )); then
  echo "检测到缺失依赖：${missing[*]} —— 开始安装"
  npm_install "$dst"
fi
echo "已安装到 $dst"
