# scripts/verify-install.ps1 —— install.ps1 自检（Windows）
# 直接装到当前用户 ~/.claude/skills（CI runner 是一次性的，本地跑会覆盖已有安装）。
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$dst = Join-Path "$HOME\.claude\skills" "tianming-advisor"
$bak = Join-Path "$HOME\.claude\skills" "tianming-advisor.config.yaml.bak"
$dstAgents = Join-Path "$HOME\.agents\skills" "tianming-advisor"

# 从干净状态开始
Remove-Item -Recurse -Force $dst -ErrorAction SilentlyContinue
Remove-Item -Recurse -Force $dstAgents -ErrorAction SilentlyContinue
Remove-Item -Force "$bak*" -ErrorAction SilentlyContinue

function Invoke-Install([string]$dir) {
  $out = pwsh -NoProfile -File (Join-Path $dir 'install.ps1') 2>&1
  return @{ code = $LASTEXITCODE; output = ($out | Out-String) }
}

Write-Host '[1/3] 全新安装'
$r = Invoke-Install $root
if ($r.code -ne 0) { Write-Host $r.output; throw 'FAIL：全新安装返回非 0' }
if (-not (Test-Path (Join-Path $dst 'README.md'))) { throw 'FAIL：没有部署到目标目录' }
if (-not (Test-Path (Join-Path $dst 'node_modules\astronomia') -PathType Container)) { throw 'FAIL：依赖没装上' }
if (-not (Test-Path (Join-Path $dstAgents 'README.md'))) { throw 'FAIL：默认目标 agents 没有部署' }
Write-Host '   OK：已部署且依赖齐全（默认目标 agents + claude 两处）'

Write-Host '[2/3] 在已安装目录内重跑必须被拦住'
$r2 = Invoke-Install $dst
if ($r2.code -eq 0) { throw 'FAIL：原地重跑没有报错退出' }
if (-not (Test-Path (Join-Path $dst 'README.md'))) { throw 'FAIL：守卫失败，安装目录已被删' }
Write-Host ('   OK：退出码 ' + $r2.code)

Write-Host '[3/3] 重装要备份并回填 config.yaml'
Set-Content -LiteralPath (Join-Path $dst 'config.yaml') -Value "birth:`n  year: 1990`n  hour: 9" -Encoding UTF8
$r3 = Invoke-Install $root
if ($r3.code -ne 0) { Write-Host $r3.output; throw 'FAIL：重装返回非 0' }
if (-not (Test-Path $bak)) { throw 'FAIL：没有备份 config.yaml' }
if (-not (Select-String -LiteralPath (Join-Path $dst 'config.yaml') -Pattern 'year: 1990' -Quiet)) {
  throw 'FAIL：config.yaml 没有回填'
}
Write-Host '   OK：备份已生成且已回填'

Write-Host "安装脚本自检全部通过（PowerShell $($PSVersionTable.PSVersion)）"
