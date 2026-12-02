# 安装 天命顾问（Agent Skill，开放标准）到所选 agent 的 skills 目录
# 用法：.\install.ps1 [-Target agents,claude,...]
#   目标：agents | claude | codex | cursor | gemini | all
#   不带参数默认装 agents + claude：
#     agents → ~/.agents/skills/（公共目录，Codex / Copilot 读）
#     claude → ~/.claude/skills/（Claude Code 只读自己的目录）
param([string[]]$Target = @('agents', 'claude'))

$src = $PSScriptRoot          # 就是 tianming-advisor/ 目录本身

# 目标名 → skills 父目录
$dirMap = @{
  agents = "$HOME\.agents\skills"
  claude = "$HOME\.claude\skills"
  codex  = "$HOME\.codex\skills"
  cursor = "$HOME\.cursor\skills"
  gemini = "$HOME\.gemini\skills"
}
# 先展开 all 再去重：all 和其他目标一起给时取并集，不再互相覆盖
$expanded = @()
foreach ($t in $Target) {
  if ($t -eq 'all') { $expanded += @('agents', 'claude', 'codex', 'cursor', 'gemini') }
  elseif ($dirMap.ContainsKey($t)) { $expanded += $t }
  else {
    Write-Error "未知目标：$t（可用：agents claude codex cursor gemini all）"
    exit 1
  }
}
$Target = @($expanded | Select-Object -Unique)

# 确认 node / npm 在：缺了就明确报错退出，不要装到一半或假报成功
if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
  Write-Error "未找到 node，请先安装 Node.js 18+（装完请重开终端）"
  exit 1
}
if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {
  Write-Error "未找到 npm，请先安装 Node.js 18+（装完请重开终端）"
  exit 1
}

# 装依赖（失败即退出，避免假成功）
function Invoke-NpmInstall([string]$dir) {
  Push-Location $dir
  npm install
  $code = $LASTEXITCODE
  Pop-Location
  if ($code -ne 0) {
    Write-Error "npm install 失败（exit $code）：$dir"
    exit 1
  }
}

# 校验自研排盘链完整性（lib/ + run-chart.js 随包内置，缺失说明包不完整）
$chainEntry = Join-Path $src "run-chart.js"
$baziCore   = Join-Path $src "lib\bazi\index.js"
if ((-not (Test-Path $chainEntry)) -or (-not (Test-Path $baziCore))) {
  Write-Error "包不完整：未找到自研排盘链（应有 run-chart.js + lib/bazi/index.js）。请重新解压完整包后再安装。"
  exit 1
}

# 第一遍先对全部目标做守卫检查：在已安装目录里重跑会先删掉自己，
# 任何一个目标命中就整体退出，不装一半。
# 两边都解析成绝对路径再比（不分大小写）：
# 用 Get-Item 的 FullName 而不是 Resolve-Path：后者会保留 8.3 短名（如 ADMINI~1），
# 而 $src 是长名，两者字串不等，守卫会被绕过
$srcReal = [System.IO.Path]::GetFullPath($src).TrimEnd('\', '/')
foreach ($t in $Target) {
  $d = Join-Path $dirMap[$t] "tianming-advisor"
  if (Test-Path $d) {
    $dReal = (Get-Item -LiteralPath $d).FullName.TrimEnd('\', '/')
    if ($srcReal -ieq $dReal) {
      Write-Error "请在本包解压目录内执行安装，不要在已安装目录里重跑"
      exit 1
    }
  }
}

function Install-One([string]$name, [string]$base) {
  $dst = Join-Path $base "tianming-advisor"
  $bak = Join-Path $base "tianming-advisor.config.yaml.bak"
  $dstConfig = Join-Path $dst "config.yaml"

  # 重装会整删旧目录：先备份用户已填好的 config.yaml（出生信息 / 人格基线都在里面）
  if (Test-Path $dstConfig) {
    if (Test-Path $bak) { $bak = "$bak." + (Get-Date -Format "yyyyMMdd-HHmmss") }  # 已有备份就另存，不覆盖上一次的
    Copy-Item $dstConfig $bak -Force
    Write-Host "[$name] 检测到旧 config.yaml，已备份为 $bak"
  }

  # 复制整个 skill 目录到目标（失败即报错退出，不留半成品）
  try {
    if (Test-Path $dst) { Remove-Item -Recurse -Force $dst -Confirm:$false }
    Copy-Item -Recurse -Force $src $dst
  } catch {
    Write-Error "[$name] 部署失败：$($_.Exception.Message)"
    exit 1
  }

  # 包内没有 config.yaml 而备份在 → 自动回填，用户不用再手动拷
  if ((-not (Test-Path $dstConfig)) -and (Test-Path $bak)) {
    Copy-Item $bak $dstConfig -Force
    Write-Host "[$name] 已从备份回填 config.yaml：$dstConfig（备份 $bak 可自行删除）"
  }

  # 根依赖（astronomia + js-yaml + iztro + lunar-javascript）
  # 逐个校验，而不是只看 node_modules 目录在不在：
  # 若上次装到一半中断，目录还在但包不全，此时跳过安装会导致运行时「找不到模块」
  $pkgJson = [System.IO.File]::ReadAllText((Join-Path $dst "package.json"), [System.Text.Encoding]::UTF8)
  $requiredDeps = ($pkgJson | ConvertFrom-Json).dependencies.PSObject.Properties.Name
  $missing = @()
  foreach ($dep in $requiredDeps) {
    if (-not (Test-Path (Join-Path $dst "node_modules\$dep") -PathType Container)) {
      $missing += $dep
    }
  }
  if ($missing.Count -gt 0) {
    Write-Host "[$name] 检测到缺失依赖：$($missing -join ', ') —— 开始安装"
    Invoke-NpmInstall $dst
  }
  Write-Host "[$name] 已安装到 $dst"
}

foreach ($t in $Target) {
  Install-One $t $dirMap[$t]
}

# 多目标共用一份 config：任一目标里有 config.yaml 就补给缺的那些。
# 否则默认装 agents + claude 时只有原来那份被回填，换到另一个宿主跑排盘会直接报出生信息缺失。
$configSrc = $null
foreach ($t in $Target) {
  $p = Join-Path (Join-Path $dirMap[$t] "tianming-advisor") "config.yaml"
  if (Test-Path $p) { $configSrc = $p; break }
}
if ($configSrc) {
  foreach ($t in $Target) {
    $d = Join-Path $dirMap[$t] "tianming-advisor"
    $p = Join-Path $d "config.yaml"
    if ((Test-Path $d) -and (-not (Test-Path $p))) {
      Copy-Item $configSrc $p -Force
      Write-Host "[$t] 已同步 config.yaml：$p"
    }
  }
}
