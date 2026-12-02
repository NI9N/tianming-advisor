#!/usr/bin/env bash
# scripts/verify-install.sh —— install.sh 自检（Linux / macOS）
# 在临时 HOME 里跑，不碰真实的 ~/.claude。
set -euo pipefail

root="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
tmp_home="$(mktemp -d)"
trap 'rm -rf "$tmp_home"' EXIT
export HOME="$tmp_home"
dst="$HOME/.claude/skills/tianming-advisor"
dst_agents="$HOME/.agents/skills/tianming-advisor"

echo "[1/5] 全新安装（默认目标 agents + claude 两处都要部署）"
bash "$root/install.sh"
[ -f "$dst/README.md" ] || { echo "FAIL：没有部署到 $dst"; exit 1; }
[ -d "$dst/node_modules/astronomia" ] || { echo "FAIL：依赖没装上"; exit 1; }
[ -f "$dst_agents/README.md" ] || { echo "FAIL：默认目标 agents 没有部署到 $dst_agents"; exit 1; }
[ -d "$dst_agents/node_modules/astronomia" ] || { echo "FAIL：agents 目标依赖没装上"; exit 1; }
echo "   OK：两处均已部署且依赖齐全"

echo "[2/5] 在已安装目录内重跑必须被拦住"
set +e
# 注意：要跑「已安装的那份」install.sh，而不是仓库里的原件
(cd "$dst" && bash ./install.sh) >/dev/null 2>&1
guard_code=$?
set -e
if [ "$guard_code" -ne 0 ]; then
  echo "   OK：退出码 $guard_code"
else
  echo "FAIL：原地重跑没有报错退出"; exit 1
fi
[ -f "$dst/README.md" ] || { echo "FAIL：守卫失败，安装目录已被删"; exit 1; }

echo "[3/5] 重装要备份并回填 config.yaml，且要同步到同批的其他目标"
printf 'birth:\n  year: 1990\n  hour: 9\n' > "$dst/config.yaml"
bash "$root/install.sh" >/dev/null
[ -f "$HOME/.claude/skills/tianming-advisor.config.yaml.bak" ] || { echo "FAIL：没有备份"; exit 1; }
grep -q 'year: 1990' "$dst/config.yaml" || { echo "FAIL：config.yaml 没有回填"; exit 1; }
# 多目标共用一个 config：agents 这份原本没有，必须被同步补上，否则换宿主跑排盘会报出生信息缺失
grep -q 'year: 1990' "$dst_agents/config.yaml" || { echo "FAIL：config.yaml 没有同步到 agents 目标"; exit 1; }
echo "   OK：备份已生成、已回填，并同步到 agents 目标"

echo "[4/5] 指定单个目标只装该目标；重复目标只装一次；未知目标必须报错"
bash "$root/install.sh" cursor >/dev/null
[ -f "$HOME/.cursor/skills/tianming-advisor/README.md" ] || { echo "FAIL：指定 cursor 没有部署"; exit 1; }
rm -rf "$HOME/.gemini"
# all 展开后再去重：重复给同一个目标只应装一次，不能把参数相互覆盖的旧行为带回来
dup_out="$(bash "$root/install.sh" all gemini 2>&1)"
dup_n="$(printf '%s\n' "$dup_out" | grep -c '已安装到')"
[ "$dup_n" -eq 5 ] || { echo "FAIL：all 与已有目标去重后应装 5 处，实际 $dup_n 处"; exit 1; }
set +e
bash "$root/install.sh" nope >/dev/null 2>&1
bad_code=$?
set -e
[ "$bad_code" -ne 0 ] || { echo "FAIL：未知目标没有报错退出"; exit 1; }
echo "   OK：单目标部署成功，去重后共 $dup_n 处，未知目标退出码 $bad_code"

echo "[5/5] 缺 node 时必须报错退出，不能假报成功"
tmp_bin="$tmp_home/bin"
mkdir -p "$tmp_bin"
for b in bash dirname pwd rm cp mkdir date; do
  ln -sf "$(command -v "$b")" "$tmp_bin/$b"
done
set +e
PATH="$tmp_bin" bash "$root/install.sh" >/dev/null 2>&1
node_code=$?
set -e
if [ "$node_code" -ne 0 ]; then
  echo "   OK：退出码 $node_code"
else
  echo "FAIL：缺 node 时仍然返回成功"; exit 1
fi

echo "安装脚本自检全部通过（bash ${BASH_VERSION}）"
