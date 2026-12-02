#!/usr/bin/env bash
# 安装 天命顾问（Agent Skill，开放标准）到所选 agent 的 skills 目录
# 用法：bash install.sh [目标 ...]
#   目标：agents | claude | codex | cursor | gemini | all
#   不带参数默认装 agents + claude：
#     agents → ~/.agents/skills/（公共目录，Codex / Copilot 读）
#     claude → ~/.claude/skills/（Claude Code 只读自己的目录）
set -euo pipefail

# 取物理路径（-P）：通过软链接进入本包时，也能和 dst 正确比对
src="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"   # 就是 tianming-advisor/ 目录本身

# 目标名 → skills 父目录
dir_for() {
  case "$1" in
    agents) echo "$HOME/.agents/skills" ;;
    claude) echo "$HOME/.claude/skills" ;;
    codex)  echo "$HOME/.codex/skills" ;;
    cursor) echo "$HOME/.cursor/skills" ;;
    gemini) echo "$HOME/.gemini/skills" ;;
    *) return 1 ;;
  esac
}

# 解析目标：未知目标先报错（不依赖 node，装错名字不该先报缺 node）；
# all 与其他参数一起给时取并集，不会像以前那样互相覆盖
raw=()
raw_count=0
if (( $# == 0 )); then
  raw=(agents claude)
  raw_count=2
else
  for a in "$@"; do
    case "$a" in
      all)
        for x in agents claude codex cursor gemini; do raw[$raw_count]="$x"; raw_count=$((raw_count + 1)); done
        ;;
      agents|claude|codex|cursor|gemini)
        raw[$raw_count]="$a"; raw_count=$((raw_count + 1))
        ;;
      *)
        echo "未知目标：$a（可用：agents claude codex cursor gemini all）" >&2
        exit 1
        ;;
    esac
  done
fi

# 去重：bash 3.2 没有关联数组，用手写下标循环（也不依赖 ${#arr[@]} 的 set -u 行为）
targets=()
target_count=0
for a in "${raw[@]}"; do
  seen=0
  i=0
  while (( i < target_count )); do
    if [[ "${targets[$i]}" == "$a" ]]; then seen=1; break; fi
    i=$((i + 1))
  done
  if (( seen == 0 )); then targets[$target_count]="$a"; target_count=$((target_count + 1)); fi
done

# 确认 node / npm 在：缺了就明确报错退出，不要装到一半或假报成功
command -v node >/dev/null 2>&1 || { echo "未找到 node，请先安装 Node.js 18+" >&2; exit 1; }
command -v npm  >/dev/null 2>&1 || { echo "未找到 npm" >&2; exit 1; }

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

# 第一遍先对全部目标做守卫检查：在已安装目录里重跑会先删掉自己，
# 任何一个目标命中就整体退出，不装一半。两边都解析成物理路径再比，软链接绕过也拦得住
i=0
while (( i < target_count )); do
  t="${targets[$i]}"
  d="$(dir_for "$t")/tianming-advisor"
  if [[ -d "$d" ]]; then
    d_real="$(cd -P "$d" 2>/dev/null && pwd -P || true)"
    if [[ -n "$d_real" && "$src" == "$d_real" ]]; then
      echo "请在本包解压目录内执行安装，不要在已安装目录里重跑" >&2
      exit 1
    fi
  fi
  i=$((i + 1))
done

install_one() {
  local t="$1"
  local base dst bak
  base="$(dir_for "$t")"
  dst="$base/tianming-advisor"
  bak="$base/tianming-advisor.config.yaml.bak"

  # 重装会整删旧目录：先备份用户已填好的 config.yaml（出生信息 / 人格基线都在里面）
  if [[ -f "$dst/config.yaml" ]]; then
    if [[ -f "$bak" ]]; then
      bak="$bak.$(date +%Y%m%d-%H%M%S)"   # 已有备份就另存一份，不覆盖上一次的
    fi
    cp "$dst/config.yaml" "$bak"
    echo "[$t] 检测到旧 config.yaml，已备份为 $bak"
  fi

  # 复制整个 skill 目录到目标（失败即报错退出，不留半成品）
  rm -rf "$dst"
  mkdir -p "$base"
  if ! cp -R "$src" "$dst"; then
    echo "[$t] 部署失败" >&2
    exit 1
  fi

  # 包内没有 config.yaml 而备份在 → 自动回填，用户不用再手动拷
  if [[ ! -f "$dst/config.yaml" && -f "$bak" ]]; then
    cp "$bak" "$dst/config.yaml"
    echo "[$t] 已从备份回填 config.yaml：$dst/config.yaml（备份 $bak 可自行删除）"
  fi

  # 根依赖（astronomia + js-yaml + iztro + lunar-javascript）
  # 逐个校验，而不是只看 node_modules 目录在不在：
  # 若上次装到一半中断，目录还在但包不全，此时跳过安装会导致运行时「找不到模块」
  local missing=()
  local missing_count=0
  local dep
  while IFS= read -r dep; do
    [[ -d "$dst/node_modules/$dep" ]] || { missing+=("$dep"); missing_count=$((missing_count + 1)); }
  done < <(node -e 'const p = require(process.argv[1]); Object.keys(p.dependencies || {}).forEach(d => console.log(d))' "$dst/package.json")

  # 用计数值而不是 ${#missing[@]}：macOS 自带 bash 3.2 在 set -u 下对空数组取长度会报 unbound variable
  if (( missing_count > 0 )); then
    echo "[$t] 检测到缺失依赖：${missing[*]} —— 开始安装"
    npm_install "$dst"
  fi
  echo "[$t] 已安装到 $dst"
}

i=0
while (( i < target_count )); do
  install_one "${targets[$i]}"
  i=$((i + 1))
done

# 多目标共用一份 config：任一目标里有 config.yaml 就补给缺的那些。
# 否则默认装 agents + claude 时只有原来那份被回填，换到另一个宿主跑排盘会直接报出生信息缺失。
config_src=""
i=0
while (( i < target_count )); do
  c="$(dir_for "${targets[$i]}")/tianming-advisor/config.yaml"
  if [[ -f "$c" ]]; then config_src="$c"; break; fi
  i=$((i + 1))
done
if [[ -n "$config_src" ]]; then
  i=0
  while (( i < target_count )); do
    t="${targets[$i]}"
    d="$(dir_for "$t")/tianming-advisor"
    if [[ -d "$d" && ! -f "$d/config.yaml" ]]; then
      cp "$config_src" "$d/config.yaml"
      echo "[$t] 已同步 config.yaml：$d/config.yaml"
    fi
    i=$((i + 1))
  done
fi
