# 安装 天命顾问 到 ~/.claude/skills/tianming-advisor/
$src = $PSScriptRoot          # 就是 tianming-advisor/ 目录本身
$dst = Join-Path "$HOME\.claude\skills" "tianming-advisor"
$bak = Join-Path "$HOME\.claude\skills" "tianming-advisor.config.yaml.bak"

# 先确认 npm 在：缺了就明确报错退出，不要装到一半或假报成功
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
  Write-Error "包不完整：未找到自研排盘链（应有 run-chart.js + lib\bazi\index.js）。请重新解压完整包后再安装。"
  exit 1
}

# 在已安装目录里重跑会先删掉自己：两边都解析成绝对路径再比（不分大小写）
# 用 Get-Item 的 FullName 而不是 Resolve-Path：后者会保留 8.3 短名（如 ADMINI~1），
# 而 $src 是长名，两者字串不等，守卫会被绕过
if (Test-Path $dst) {
  $dstReal = (Get-Item -LiteralPath $dst).FullName.TrimEnd('\', '/')
  $srcReal = [System.IO.Path]::GetFullPath($src).TrimEnd('\', '/')
  if ($srcReal -ieq $dstReal) {
    Write-Error "请在本包解压目录内执行安装，不要在已安装目录里重跑"
    exit 1
  }
}

# 重装会整删旧目录：先备份用户已填好的 config.yaml（出生信息 / 人格基线都在里面）
$dstConfig = Join-Path $dst "config.yaml"
if (Test-Path $dstConfig) {
  if (Test-Path $bak) { $bak = "$bak." + (Get-Date -Format "yyyyMMdd-HHmmss") }  # 已有备份就另存，不覆盖上一次的
  Copy-Item $dstConfig $bak -Force
  Write-Host "检测到旧 config.yaml，已备份为 $bak"
}

# 复制整个 skill 目录到目标（失败即报错退出，不留半成品）
try {
  if (Test-Path $dst) { Remove-Item -Recurse -Force $dst -Confirm:$false }
  Copy-Item -Recurse -Force $src $dst
} catch {
  Write-Error "部署失败：$($_.Exception.Message)"
  exit 1
}

# 包内没有 config.yaml 而备份在 → 自动回填，用户不用再手动拷
if ((-not (Test-Path $dstConfig)) -and (Test-Path $bak)) {
  Copy-Item $bak $dstConfig -Force
  Write-Host "已从备份回填 config.yaml：$dstConfig（备份 $bak 可自行删除）"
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
  Write-Host "检测到缺失依赖：$($missing -join ', ') —— 开始安装"
  Invoke-NpmInstall $dst
}
Write-Host "已安装到 $dst"
