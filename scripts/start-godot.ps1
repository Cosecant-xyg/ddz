param(
  [ValidateSet('menu', 'host', 'join', 'play', 'server')] [string]$Action = 'menu',
  [string]$Join = '',
  [string]$Port = '27960',
  [string]$Room = '',
  [string]$Name = '',
  [string]$Mode = '',
  [switch]$Test,
  [switch]$DebugLog,
  [string]$Exe = '',
  [string]$Account = '',
  [switch]$SkipImport
)

$ErrorActionPreference = 'Stop'
try {
  [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new()
  $OutputEncoding = [System.Text.UTF8Encoding]::new()
} catch {}

$repoRoot = Split-Path -Parent $PSScriptRoot
$godotDir = Join-Path $repoRoot 'godot'
$profileDir = Join-Path $env:LOCALAPPDATA 'ddz-godot'
$exeCache = Join-Path $profileDir 'godot-exe.txt'
$defaultPort = 27960

function Say([string]$text, [string]$color = 'Gray') { Write-Host $text -ForegroundColor $color }
function Ask([string]$prompt, [string]$default = '') {
  $hint = if ($default) { "（默认 $default）" } else { '' }
  $answer = Read-Host "$prompt$hint"
  if (-not $answer) { return $default }
  return $answer.Trim()
}

function Get-GodotVersion([string]$path) {
  $m = [regex]::Match([System.IO.Path]::GetFileName($path), 'Godot[_-]?v?(\d+(?:\.\d+)+)')
  if ($m.Success) { return [version]$m.Groups[1].Value }
  return [version]'0.0'
}

function Find-GodotExe {
  if ($Exe) {
    if (Test-Path -LiteralPath $Exe) { return (Resolve-Path -LiteralPath $Exe).Path }
    Say "指定的 Godot 不存在：$Exe" 'Red'
    exit 1
  }
  if ($env:GODOT_EXE -and (Test-Path -LiteralPath $env:GODOT_EXE)) { return (Resolve-Path -LiteralPath $env:GODOT_EXE).Path }
  $cached = ''
  if (Test-Path -LiteralPath $exeCache) {
    $cacheLine = (Get-Content -LiteralPath $exeCache -TotalCount 1).Trim()
    if ($cacheLine -and (Test-Path -LiteralPath $cacheLine)) { $cached = $cacheLine }
  }
  $candidates = @()
  $roots = @(
    (Join-Path $env:USERPROFILE 'godot'),
    (Join-Path $env:USERPROFILE 'Desktop'),
    (Join-Path $env:USERPROFILE 'Downloads'),
    (Join-Path $env:LOCALAPPDATA 'Programs\Godot'),
    'C:\Program Files\Godot',
    'C:\Program Files (x86)\Godot'
  )
  foreach ($root in $roots) {
    if (-not (Test-Path -LiteralPath $root)) { continue }
    $items = @(Get-ChildItem -LiteralPath $root -Filter '*odot*.exe' -File -ErrorAction SilentlyContinue |
      Where-Object { $_.Name -notmatch 'console' })
    foreach ($item in $items) { $candidates += $item.FullName }
  }
  foreach ($cmd in @('godot', 'godot4', 'Godot')) {
    $found = Get-Command $cmd -ErrorAction SilentlyContinue
    if ($found) { $candidates += $found.Source }
  }
  $candidates = @($candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -Unique)
  if ($cached) { $candidates = @($candidates | Where-Object { $_ -ne $cached }) }
  if ($candidates.Count -gt 0) {
    $best = @($candidates | Sort-Object -Property @{ Expression = { Get-GodotVersion $_ } } -Descending)[0]
    if (-not $cached -or (Get-GodotVersion $best) -ge (Get-GodotVersion $cached)) { return $best }
  }
  if ($cached) { return $cached }
  Say '没有自动找到 Godot 4 可执行文件。' 'Yellow'
  $manual = Ask '粘贴 Godot 4.x 的 Godot_v4.x-stable_win64.exe 完整路径'
  if (-not $manual -or -not (Test-Path -LiteralPath $manual)) {
    Say '路径无效。可以从 https://godotengine.org/download 下载 4.5 正式版后重新运行。' 'Red'
    exit 1
  }
  return (Resolve-Path -LiteralPath $manual).Path
}

function Get-HeadlessExe([string]$exe) {
  $dir = Split-Path -Parent $exe
  $leaf = [System.IO.Path]::GetFileNameWithoutExtension($exe) -replace '[-_]console$', ''
  $console = Join-Path $dir ($leaf + '_console.exe')
  if (Test-Path -LiteralPath $console) { return $console }
  return $exe
}

function Ensure-Import([string]$exe) {
  if ($SkipImport) { return }
  if (Test-Path -LiteralPath (Join-Path $godotDir '.godot\imported')) { return }
  Say '首次运行：正在导入美术资源（约 10~60 秒，只需一次）...' 'Yellow'
  $headless = Get-HeadlessExe $exe
  $output = & $headless --headless --path $godotDir --import 2>&1
  if (-not (Test-Path -LiteralPath (Join-Path $godotDir '.godot\imported'))) {
    Say '资源导入没有完成，游戏可能缺少牌面图片。' 'Red'
    ($output | Select-Object -Last 12) | ForEach-Object { Say "  $_" 'DarkGray' }
  } else {
    Say '资源导入完成。' 'Green'
  }
}

function Get-LanAddresses {
  $seen = @{}
  $list = New-Object System.Collections.ArrayList
  Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | ForEach-Object {
    $addr = $_.IPAddress
    if ($addr -eq '127.0.0.1') { return }
    if ($addr -like '169.254.*' -or $addr -like '198.1[89].*') { return }
    if ($seen.ContainsKey($addr)) { return }
    $seen[$addr] = $true
    [void]$list.Add($addr)
  }
  return @($list | Sort-Object @{ Expression = {
    if ($_ -like '192.168.*') { 0 } elseif ($_ -like '10.*') { 1 } elseif ($_ -like '172.*') { 2 } else { 3 }
  } })
}

function Ensure-FirewallRule([int]$port) {
  $name = "DDZ 斗地主 Godot 端口 $port (UDP-In)"
  $existing = Get-NetFirewallRule -DisplayName $name -ErrorAction SilentlyContinue
  if ($existing) { return 'exists' }
  try {
    New-NetFirewallRule -DisplayName $name -Direction Inbound -Action Allow -Protocol UDP -LocalPort $port -Profile Any -ErrorAction Stop | Out-Null
    return 'created'
  } catch {
    return 'failed'
  }
}

function New-RoomCode {
  $alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'
  -join (1..6 | ForEach-Object { $alphabet[(Get-Random -Maximum $alphabet.Length)] })
}

function Test-UdpFree([int]$port) {
  try {
    $socket = New-Object System.Net.Sockets.UdpClient $port
    $socket.Close()
    return $true
  } catch {
    return $false
  }
}

if (-not (Test-Path -LiteralPath (Join-Path $godotDir 'project.godot'))) {
  Say "未找到 Godot 工程目录：$godotDir" 'Red'
  exit 1
}

$godotExe = Find-GodotExe
if (-not (Test-Path -LiteralPath $profileDir)) { New-Item -ItemType Directory -Path $profileDir -Force | Out-Null }
if (-not (Test-Path -LiteralPath $exeCache) -or (Get-Content -LiteralPath $exeCache -TotalCount 1).Trim() -ne $godotExe) {
  Set-Content -LiteralPath $exeCache -Value $godotExe -Encoding UTF8
}
Say "使用 Godot：$godotExe" 'DarkGray'
Ensure-Import $godotExe

if ($Join) { $Action = 'join' }
if ($Action -eq 'menu') {
  Say ''
  Say ' 斗地主 Godot 版 —— 一键联机' 'Green'
  Say '   1. 本机开服并加入（朋友加入你的 IP + 房间码）'
  Say '   2. 加入朋友已开的房间'
  Say '   3. 只打开游戏，自己在大厅里填'
  Say '   4. 开专用服务器（只跑服务器，不开游戏窗口）'
  $choice = Ask '请选择' '1'
  switch ($choice) {
    '2' { $Action = 'join' }
    '3' { $Action = 'play' }
    '4' { $Action = 'server' }
    default { $Action = 'host' }
  }
}

$userArgs = @()
$intPort = $defaultPort
if (-not [int]::TryParse($Port, [ref]$intPort) -or $intPort -lt 1 -or $intPort -gt 65535) {
  Say "端口无效：$Port" 'Red'
  exit 1
}

if ($Action -eq 'server') {
  if (-not (Test-UdpFree $intPort)) {
    Say "端口 $intPort 已被占用，换一个或先关掉占用它的程序。" 'Red'
    exit 1
  }
  $fw = Ensure-FirewallRule $intPort
  if ($fw -eq 'created') { Say "已添加防火墙入站规则（UDP $intPort）。" 'Green' }
  else {
    $ips = @(Get-LanAddresses)
    if ($ips.Count -gt 0) { Say "局域网地址：$($ips[0]):$intPort" 'Green' }
    if ($fw -eq 'failed') { Say '未能自动添加防火墙规则（需要管理员权限），局域网外可能连不进来。' 'Yellow' }
  }
  Say '专用服务器模式：所有玩家各自在游戏里建房/加入，房间码由建房玩家决定。' 'Gray'
  Say '按 Ctrl+C 或关闭窗口停止服务器。' 'Gray'
  $consoleExe = Get-HeadlessExe $godotExe
  & $consoleExe --headless --path $godotDir -- "--server=$intPort"
  exit $LASTEXITCODE
}

if ($Action -eq 'host') {
  if (-not (Test-UdpFree $intPort)) {
    Say "端口 $intPort 已被占用（可能本机已开着一个房间）。" 'Yellow'
    $alt = Ask "换端口（回车继续用 $intPort，输入数字则改用该端口）" ''
    if ($alt) {
      if (-not [int]::TryParse($alt, [ref]$intPort)) { Say "端口无效：$alt" 'Red'; exit 1 }
      if (-not (Test-UdpFree $intPort)) { Say "端口 $intPort 仍然不可用。" 'Red'; exit 1 }
    } else {
      Say '继续用这个端口，游戏内开服可能失败；届时请在游戏大厅改端口，或先关掉另一个房间。' 'Yellow'
    }
  }
  if (-not $Room) { $Room = Ask '房间码（回车随机生成，朋友需要报这个码）' (New-RoomCode) }
  $Room = $Room.ToUpper()
  $fw = Ensure-FirewallRule $intPort
  if ($fw -eq 'created') { Say "已添加防火墙入站规则（UDP $intPort）。" 'Green' }
  elseif ($fw -eq 'failed') {
    Say '未能自动添加防火墙规则（需要管理员权限），局域网外可能连不进来。' 'Yellow'
    Say "  以管理员运行 PowerShell 执行：New-NetFirewallRule -DisplayName 'DDZ 斗地主 Godot 端口 $intPort (UDP-In)' -Direction Inbound -Action Allow -Protocol UDP -LocalPort $intPort" 'Yellow'
  }
  $ips = @(Get-LanAddresses)
  Say ''
  Say '================ 把这段发给朋友 ================' 'Green'
  Say "  房间码：$Room" 'Green'
  if ($ips.Count -gt 0) {
    Say "  地址（局域网）：$($ips[0]):$intPort" 'Green'
    foreach ($ip in $ips) { Say "    - $ip" 'DarkGray' }
  } else {
    Say '  没有检测到局域网 IPv4 地址，朋友暂时连不进来（本机自娱自乐可以选 127.0.0.1）。' 'Yellow'
  }
  Say '  朋友操作：双击「启动Godot联机.cmd」选 2，填上面的地址和房间码。' 'Gray'
  Say "  公网联机还需在路由器把 UDP $intPort 转发到本机。" 'DarkGray'
  Say '===============================================' 'Green'
  $userArgs += "--host=$intPort"
  if ($Room) { $userArgs += "--room=$Room" }
}

if ($Action -eq 'join') {
  if (-not $Join) { $Join = Ask '主机地址（IP 或域名，可带 :端口）' '' }
  if (-not $Join) { Say '没有填地址，无法加入。' 'Red'; exit 1 }
  if ($Join -notmatch ':\d+$') { $Join = "${Join}:$intPort" }
  if (-not $Room) { $Room = Ask '房间码（朋友开服时显示的那串）' '' }
  if (-not $Account -and $Join -match '^(127\.0\.0\.1|localhost)') {
    $Account = 'local2'
    Say '检测到你在本机连本机，已自动用第二身份，避免和主机抢同一个座位。' 'Yellow'
  }
  Say "正在加入 $Join 房间 ${Room}..." 'Yellow'
  $userArgs += "--join=$Join"
  if ($Room) { $userArgs += "--room=$Room" }
}

if ($Action -ne 'play') {
  if (-not $Name) { $Name = Ask '昵称（回车使用上次的）' '' }
  if ($Name) { $userArgs += "--name=$Name" }
  if (-not $Mode -and $Action -eq 'host') {
    $Mode = Ask '玩法 classic3/five2/six3/twelve6（回车经典 3 人）' 'classic3'
  }
  if ($Mode) { $userArgs += "--mode=$Mode" }
  if ($Test) { $userArgs += '--test' }
  if ($DebugLog) { $userArgs += '--debug' }
}

if ($Account) {
  $userArgs += "--account=$Account"
  Say "使用独立身份：$Account（同一台电脑多开不会互抢座位）" 'DarkGray'
}
$engineArgs = @('--path', "`"$godotDir`"")

$allArgs = @($engineArgs + @('--') + $userArgs)
Say "启动命令：`"$godotExe`" $($allArgs -join ' ')" 'DarkGray'
Start-Process -FilePath $godotExe -ArgumentList $allArgs -WorkingDirectory $godotDir
Say '游戏窗口已打开，祝你玩得开心。' 'Green'
