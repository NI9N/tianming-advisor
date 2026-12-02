#!/usr/bin/env bash
# 安装 天命顾问 到 ~/.claude/skills/tianming-advisor/
set -euo pipefail

# 先确认 node / npm 在：缺了就明确报错退出，不要装到一半或假报成功
command -v node >/dev/null 2>&1 || { echo "未找到 node，请先安装 Node.js 18+" >&2; exit 1; }
command -v npm  >/dev/null 2>&1 || { echo "未找到 npm" >&2; exit 1; }

# 取物理路径（-P）：通过软链接进入本包时，也能和 dst 正确比对
src="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"   # 就是 tianming-advisor/ 目录本身
dst="$HOME/.claude/skills/tianming-advisor"
bak="$HOME/.claude/skills/tianming-advisor.config.yaml.bak"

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

# 在已安装目录里重跑会先删掉自己：两边都解析成物理路径再比，软链接绕过也拦得住
dst_real=""
if [[ -d "$dst" ]]; then
  dst_real="$(cd -P "$dst" 2>/dev/null && pwd -P || true)"
fi
if [[ -n "$dst_real" && "$src" == "$dst_real" ]]; then
  echo "请在本包解压目录内执行安装，不要在已安装目录里重跑" >&2
  exit 1
fi

# 重装会整删旧目录：先备份用户已填好的 config.yaml（出生信息 / 人格基线都在里面）
if [[ -f "$dst/config.yaml" ]]; then
  if [[ -f "$bak" ]]; then
    bak="$bak.$(date +%Y%m%d-%H%M%S)"   # 已有备份就另存一份，不覆盖上一次的
  fi
  cp "$dst/config.yaml" "$bak"
  echo "检测到旧 config.yaml，已备份为 $bak"
fi

# 复制整个 skill 目录到目标（失败即报错退出，不留半成品）
rm -rf "$dst"
mkdir -p "$(dirname "$dst")"
if ! cp -R "$src" "$dst"; then
  echo "部署失败" >&2
  exit 1
fi

# 包内没有 config.yaml 而备份在 → 自动回填，用户不用再手动拷
if [[ ! -f "$dst/config.yaml" && -f "$bak" ]]; then
  cp "$bak" "$dst/config.yaml"
  echo "已从备份回填 config.yaml：$dst/config.yaml（备份 $bak 可自行删除）"
fi

# 根依赖（astronomia + js-yaml + iztro + lunar-javascript）
# 逐个校验，而不是只看 node_modules 目录在不在：
# 若上次装到一半中断，目录还在但包不全，此时跳过安装会导致运行时「找不到模块」
missing=()
missing_count=0
while IFS= read -r dep; do
  [[ -d "$dst/node_modules/$dep" ]] || { missing+=("$dep"); missing_count=$((missing_count + 1)); }
done < <(node -e 'const p = require(process.argv[1]); Object.keys(p.dependencies || {}).forEach(d => console.log(d))' "$dst/package.json")

# 用计数值而不是 ${#missing[@]}：macOS 自带 bash 3.2 在 set -u 下对空数组取长度会报 unbound variable
if (( missing_count > 0 )); then
  echo "检测到缺失依赖：${missing[*]} —— 开始安装"
  npm_install "$dst"
fi
echo "已安装到 $dst"
