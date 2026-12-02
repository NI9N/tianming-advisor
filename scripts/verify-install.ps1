# scripts/verify-install.ps1 —— install.ps1 自检（Windows）
# 直接装到当前用户 ~/.claude/skills（CI runner 是一次性的，本地跑会覆盖已有安装）。
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$dst = Join-Path "$HOME\.claude\skills" "tianming-advisor"
$bak = Join-Path "$HOME\.claude\skills" "tianming-advisor.config.yaml.bak"
$dstAgents = Join-Path "$HOME\.agents\skills" "tianming-advisor"
$dstCursor = Join-Path "$HOME\.cursor\skills" "tianming-advisor"

# 从干净状态开始
Remove-Item -Recurse -Force $dst -ErrorAction SilentlyContinue
Remove-Item -Recurse -Force $dstAgents -ErrorAction SilentlyContinue
Remove-Item -Recurse -Force $dstCursor -ErrorAction SilentlyContinue
Remove-Item -Force "$bak*" -ErrorAction SilentlyContinue

function Invoke-Install([string]$dir, [string[]]$targets) {
  $args = @('-NoProfile', '-File', (Join-Path $dir 'install.ps1'))
  if ($targets) { $args += $targets }
  $out = pwsh @args 2>&1
  return @{ code = $LASTEXITCODE; output = ($out | Out-String) }
}

Write-Host '[1/4] 全新安装（默认目标 agents + claude 两处都要部署）'
$r = Invoke-Install $root
if ($r.code -ne 0) { Write-Host $r.output; throw 'FAIL：全新安装返回非 0' }
if (-not (Test-Path (Join-Path $dst 'README.md'))) { throw 'FAIL：没有部署到目标目录' }
if (-not (Test-Path (Join-Path $dst 'node_modules\astronomia') -PathType Container)) { throw 'FAIL：依赖没装上' }
if (-not (Test-Path (Join-Path $dstAgents 'README.md'))) { throw 'FAIL：默认目标 agents 没有部署' }
if (-not (Test-Path (Join-Path $dstAgents 'node_modules\astronomia') -PathType Container)) { throw 'FAIL：agents 目标依赖没装上' }
Write-Host '   OK：已部署且依赖齐全（默认目标 agents + claude 两处）'

Write-Host '[2/4] 在已安装目录内重跑必须被拦住'
$r2 = Invoke-Install $dst
if ($r2.code -eq 0) { throw 'FAIL：原地重跑没有报错退出' }
if (-not (Test-Path (Join-Path $dst 'README.md'))) { throw 'FAIL：守卫失败，安装目录已被删' }
Write-Host ('   OK：退出码 ' + $r2.code)

Write-Host '[3/4] 重装要备份并回填 config.yaml，且要同步到同批的其他目标'
Set-Content -LiteralPath (Join-Path $dst 'config.yaml') -Value "birth:`n  year: 1990`n  hour: 9" -Encoding UTF8
$r3 = Invoke-Install $root
if ($r3.code -ne 0) { Write-Host $r3.output; throw 'FAIL：重装返回非 0' }
if (-not (Test-Path $bak)) { throw 'FAIL：没有备份 config.yaml' }
if (-not (Select-String -LiteralPath (Join-Path $dst 'config.yaml') -Pattern 'year: 1990' -Quiet)) {
  throw 'FAIL：config.yaml 没有回填'
}
# 多目标共用一个 config：agents 这份原本没有，必须被同步补上，否则换宿主跑排盘会报出生信息缺失
if (-not (Select-String -LiteralPath (Join-Path $dstAgents 'config.yaml') -Pattern 'year: 1990' -Quiet)) {
  throw 'FAIL：config.yaml 没有同步到 agents 目标'
}
Write-Host '   OK：备份已生成、已回填，并同步到 agents 目标'

Write-Host '[4/4] 指定单个目标只装该目标；未知目标必须报错'
$r4 = Invoke-Install $root @('cursor')
if ($r4.code -ne 0) { Write-Host $r4.output; throw 'FAIL：指定 cursor 返回非 0' }
if (-not (Test-Path (Join-Path $dstCursor 'README.md'))) { throw 'FAIL：指定 cursor 没有部署到 ~/.cursor/skills' }
$r5 = Invoke-Install $root @('nope')
if ($r5.code -eq 0) { throw 'FAIL：未知目标没有报错退出' }
Write-Host ('   OK：单目标部署成功，未知目标退出码 ' + $r5.code)

Write-Host "安装脚本自检全部通过（PowerShell $($PSVersionTable.PSVersion)）"
