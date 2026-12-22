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

function Resolve-GodotExePath([string]$path) {
  if ([string]::IsNullOrWhiteSpace($path)) { return '' }
  $clean = $path.Trim().Trim([char[]]@('"', "'"))
  if (-not $clean -or -not (Test-Path -LiteralPath $clean)) { return '' }
  $item = Get-Item -LiteralPath $clean -ErrorAction SilentlyContinue
  if (-not $item) { return '' }
  if (-not $item.PSIsContainer) {
    if ($item.Extension -ieq '.exe' -and $item.Name -notmatch 'console') { return $item.FullName }
    return ''
  }
  $exes = @(Get-ChildItem -LiteralPath $item.FullName -Filter '*odot*.exe' -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -notmatch 'console' })
  if ($exes.Count -eq 0) {
    foreach ($dir in @(Get-ChildItem -LiteralPath $item.FullName -Directory -ErrorAction SilentlyContinue)) {
      $exes += @(Get-ChildItem -LiteralPath $dir.FullName -Filter '*odot*.exe' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notmatch 'console' })
    }
  }
  if ($exes.Count -eq 0) { return '' }
  $best = @($exes | Sort-Object -Property @{ Expression = { Get-GodotVersion $_.FullName } } -Descending)[0]
  return $best.FullName
}

function Find-GodotExe {
  if ($Exe) {
    $resolved = Resolve-GodotExePath $Exe
    if ($resolved) { return $resolved }
    Say "指定的 Godot 路径无效（需要 .exe 文件或包含 Godot .exe 的文件夹）：$Exe" 'Red'
    exit 1
  }
  if ($env:GODOT_EXE) {
    $resolved = Resolve-GodotExePath $env:GODOT_EXE
    if ($resolved) { return $resolved }
    Say "环境变量 GODOT_EXE 未指向有效的 Godot .exe：$env:GODOT_EXE" 'Yellow'
  }
  $cached = ''
  if (Test-Path -LiteralPath $exeCache) {
    $cacheLine = (Get-Content -LiteralPath $exeCache -TotalCount 1).Trim()
    $cached = Resolve-GodotExePath $cacheLine
  }
  $candidates = @()
  $repoParent = Split-Path -Parent $repoRoot
  $repoGrandParent = Split-Path -Parent $repoParent
  $roots = @(
    $repoGrandParent,
    $repoParent,
    (Join-Path $env:USERPROFILE 'godot'),
    (Join-Path $env:USERPROFILE 'Desktop'),
    (Join-Path $env:USERPROFILE 'Downloads'),
    (Join-Path $env:LOCALAPPDATA 'Programs\Godot'),
    'C:\Program Files\Godot',
    'C:\Program Files (x86)\Godot'
  )
  foreach ($root in $roots) {
    if (-not $root -or -not (Test-Path -LiteralPath $root -PathType Container)) { continue }
    $items = @(Get-ChildItem -LiteralPath $root -Filter '*odot*.exe' -File -ErrorAction SilentlyContinue |
      Where-Object { $_.Name -notmatch 'console' })
    foreach ($item in $items) { $candidates += $item.FullName }
    foreach ($dir in @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue)) {
      $nested = @(Get-ChildItem -LiteralPath $dir.FullName -Filter '*odot*.exe' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notmatch 'console' })
      foreach ($item in $nested) { $candidates += $item.FullName }
    }
  }
  foreach ($cmd in @('godot', 'godot4', 'Godot')) {
    $found = Get-Command $cmd -ErrorAction SilentlyContinue
    if ($found) { $candidates += $found.Source }
  }
  $candidates = @($candidates | ForEach-Object { Resolve-GodotExePath $_ } | Where-Object { $_ } | Select-Object -Unique)
  if ($cached) { $candidates = @($candidates | Where-Object { $_ -ne $cached }) }
  if ($candidates.Count -gt 0) {
    $best = @($candidates | Sort-Object -Property @{ Expression = { Get-GodotVersion $_ } } -Descending)[0]
    if (-not $cached -or (Get-GodotVersion $best) -ge (Get-GodotVersion $cached)) { return $best }
  }
  if ($cached) { return $cached }
  Say '没有自动找到 Godot 4 可执行文件。' 'Yellow'
  $manual = Ask '粘贴 Godot 4.x 的 Godot_v4.x-stable_win64.exe 完整路径（也可粘贴所在文件夹）'
  $resolvedManual = Resolve-GodotExePath $manual
  if (-not $resolvedManual) {
    Say '路径无效。可以从 https://godotengine.org/download 下载 4.5 正式版后重新运行。' 'Red'
    exit 1
  }
  return $resolvedManual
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
  $items = New-Object System.Collections.ArrayList
  $nics = @([System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces())
  foreach ($nic in $nics) {
    if ($nic.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) { continue }
    if ($nic.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback) { continue }
    $props = $nic.GetIPProperties()
    $hasGateway = $false
    foreach ($gw in @($props.GatewayAddresses)) {
      if ($null -ne $gw.Address -and $gw.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork -and $gw.Address.IPAddressToString -ne '0.0.0.0') {
        $hasGateway = $true
        break
      }
    }
    $desc = ("$($nic.Name) $($nic.Description)").Trim()
    $isVpn = $desc -match 'Radmin|ZeroTier|Tailscale|WireGuard|OpenVPN|Hamachi|VPN'
    $isVirtual = $desc -match 'VMware|VirtualBox|Hyper-V|vEthernet|WSL|Oray|Sangfor|TAP-Windows|TUN|Npcap|Loopback'
    $isWifi = $desc -match 'Wi-?Fi|WLAN|Wireless|无线'
    if ($isVpn -and $hasGateway) {
      $priority = 1
      if ($desc -match 'Radmin') { $label = 'Radmin VPN / 虚拟局域网工具' }
      elseif ($desc -match 'ZeroTier') { $label = 'ZeroTier / 虚拟局域网工具' }
      elseif ($desc -match 'Tailscale') { $label = 'Tailscale / 虚拟局域网工具' }
      else { $label = 'VPN / 虚拟局域网工具' }
    } elseif ($isVirtual -and -not $isVpn) {
      $priority = 4
      $label = '虚拟网卡（朋友通常无法用它直连）'
    } elseif ($isVpn) {
      $priority = 3
      $label = 'VPN / 虚拟局域网工具'
    } elseif ($hasGateway -and $isWifi) {
      $priority = 0
      $label = 'WLAN / 同一 Wi-Fi 通常用这个'
    } elseif ($hasGateway) {
      $priority = 0
      $label = '以太网 / 同一局域网通常用这个'
    } else {
      $priority = 2
      $label = '本机网卡'
    }
    foreach ($ua in @($props.UnicastAddresses)) {
      if ($ua.Address.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) { continue }
      $addr = $ua.Address.IPAddressToString
      if ($addr -eq '127.0.0.1' -or $addr -like '169.254.*' -or $addr -like '198.18.*' -or $addr -like '198.19.*') { continue }
      if ($seen.ContainsKey($addr)) { continue }
      $seen[$addr] = $true
      [void]$items.Add([pscustomobject]@{ Address = $addr; Label = $label; Priority = $priority })
    }
  }
  return @($items | Sort-Object -Property Priority, Address)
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

function Normalize-RoomCode([string]$text) {
  $upper = ([string]$text).Trim().ToUpperInvariant()
  $clean = [regex]::Replace($upper, '[^A-Z0-9]', '')
  if ($clean.Length -gt 8) { return $clean.Substring(0, 8) }
  return $clean
}

function Write-FriendInvite([string]$inviteRoom, [int]$invitePort, [string]$lead = '') {
  $ips = @(Get-LanAddresses)
  Say ''
  if ($lead) { Say $lead 'Gray' }
  Say '================ 把这段发给朋友 ================' 'Green'
  Say "  房间码：$inviteRoom" 'Green'
  if ($ips.Count -gt 0) {
    $primary = $ips[0]
    Say "  地址（优先尝试）：$($primary.Address):$invitePort  [$($primary.Label)]" 'Green'
    Say '  本机检测到的网络地址：' 'Gray'
    foreach ($ip in $ips) { Say "    - $($ip.Address)  [$($ip.Label)]" 'DarkGray' }
  } else {
    Say '  没有检测到局域网 IPv4 地址，朋友暂时连不进来（本机自娱自乐可以选 127.0.0.1）。' 'Yellow'
  }
  Say '  朋友操作：双击「启动Godot联机.cmd」选 2，填上面的地址和房间码。' 'Gray'
  Say "  公网联机还需在路由器把 UDP $invitePort 转发到本机。" 'DarkGray'
  Say '===============================================' 'Green'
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
$resolvedExe = Resolve-GodotExePath $godotExe
if (-not $resolvedExe -or -not (Test-Path -LiteralPath $resolvedExe -PathType Leaf)) {
  Say "Godot 启动路径无效：$godotExe" 'Red'
  exit 1
}
$godotExe = $resolvedExe
try {
  if (-not (Test-Path -LiteralPath $profileDir)) { New-Item -ItemType Directory -Path $profileDir -Force | Out-Null }
  if (-not (Test-Path -LiteralPath $exeCache) -or (Get-Content -LiteralPath $exeCache -TotalCount 1).Trim() -ne $godotExe) {
    Set-Content -LiteralPath $exeCache -Value $godotExe -Encoding UTF8
  }
} catch {
  Say "无法保存 Godot 路径缓存（不影响启动）：$($_.Exception.Message)" 'DarkGray'
}
Say "使用 Godot：$godotExe" 'DarkGray'
Ensure-Import $godotExe

if ($Join) { $Action = 'join' }
if ($Action -eq 'menu') {
  Say ''
  Say ' 斗地主 Godot 版 —— 一键联机' 'Green'
  Say '   1. 本机开服并直接进入牌桌（朋友连接你的地址 + 房间码）'
  Say '   2. 加入朋友已开的房间'
  Say '   3. 打开联机登录界面（默认，推荐；自动预填房间码并在终端打印邀请信息）'
  Say '   4. 开专用服务器（只跑服务器，不开游戏窗口）'
  $choice = Ask '请选择' ''
  switch ($choice) {
    '' { $Action = 'play' }
    '1' { $Action = 'host' }
    '2' { $Action = 'join' }
    '4' { $Action = 'server' }
    default { $Action = 'play' }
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
    if ($ips.Count -gt 0) { Say "优先局域网地址：$($ips[0].Address):$intPort  [$($ips[0].Label)]" 'Green' }
    if ($fw -eq 'failed') {
      Say '未能自动添加防火墙规则（需要管理员权限）。同一局域网通常仍可连接；朋友连不上时请用管理员身份运行本脚本。' 'Yellow'
    }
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
  $Room = Normalize-RoomCode $Room
  if (-not $Room) { $Room = New-RoomCode }
  $fw = Ensure-FirewallRule $intPort
  if ($fw -eq 'created') { Say "已添加防火墙入站规则（UDP $intPort）。" 'Green' }
  elseif ($fw -eq 'failed') {
    Say '未能自动添加防火墙规则（需要管理员权限）。同一局域网通常仍可直连；若朋友连不上，右键本脚本“以管理员身份运行”再试。' 'Yellow'
    Say "  手动放行：New-NetFirewallRule -DisplayName 'DDZ 斗地主 Godot 端口 $intPort (UDP-In)' -Direction Inbound -Action Allow -Protocol UDP -LocalPort $intPort" 'Yellow'
  }
  Write-FriendInvite -inviteRoom $Room -invitePort $intPort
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

if ($Action -eq 'play') {
  $Room = Normalize-RoomCode $Room
  if (-not $Room) { $Room = New-RoomCode }
  $userArgs += "--room=$Room"
  $userArgs += "--port=$intPort"
  Write-FriendInvite -inviteRoom $Room -invitePort $intPort -lead "已在联机登录界面预填房间码 $Room；在游戏大厅点击「本机开服并加入」后，把下面内容发给朋友："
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
$launchArgs = @()
foreach ($arg in $allArgs) {
  if ($arg -match '\s' -and $arg -notmatch '^".*"$') { $launchArgs += "`"$arg`"" }
  else { $launchArgs += $arg }
}
$displayArgs = ($allArgs | ForEach-Object { if ($_ -match '\s' -and $_ -notmatch '^".*"$') { "`"$_`"" } else { $_ } }) -join ' '
Say "启动命令：`"$godotExe`" $displayArgs" 'DarkGray'
$process = Start-Process -FilePath $godotExe -ArgumentList $launchArgs -WorkingDirectory $godotDir -PassThru
Start-Sleep -Milliseconds 800
if ($process.HasExited) {
  Say "Godot 启动后立即退出（退出码 $($process.ExitCode)）。" 'Red'
  Say "请手动尝试：`"$godotExe`" $displayArgs" 'Yellow'
  exit 1
}
Say "游戏窗口已打开（PID $($process.Id)），祝你玩得开心。" 'Green'
