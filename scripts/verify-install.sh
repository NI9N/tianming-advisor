#!/usr/bin/env bash
# scripts/verify-install.sh —— install.sh 自检（Linux / macOS）
# 在临时 HOME 里跑，不碰真实的 ~/.claude。
set -euo pipefail

root="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
tmp_home="$(mktemp -d)"
trap 'rm -rf "$tmp_home"' EXIT
export HOME="$tmp_home"
dst="$HOME/.claude/skills/tianming-advisor"

echo "[1/4] 全新安装"
bash "$root/install.sh"
[ -f "$dst/README.md" ] || { echo "FAIL：没有部署到 $dst"; exit 1; }
[ -d "$dst/node_modules/astronomia" ] || { echo "FAIL：依赖没装上"; exit 1; }
echo "   OK：已部署且依赖齐全"

echo "[2/4] 在已安装目录内重跑必须被拦住"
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

echo "[3/4] 重装要备份并回填 config.yaml"
printf 'birth:\n  year: 1990\n  hour: 9\n' > "$dst/config.yaml"
bash "$root/install.sh" >/dev/null
[ -f "$HOME/.claude/skills/tianming-advisor.config.yaml.bak" ] || { echo "FAIL：没有备份"; exit 1; }
grep -q 'year: 1990' "$dst/config.yaml" || { echo "FAIL：config.yaml 没有回填"; exit 1; }
echo "   OK：备份已生成且已回填"

echo "[4/4] 缺 node 时必须报错退出，不能假报成功"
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
