#Requires -Version 5.1

<#
.SYNOPSIS
Builds the Windows x86_64 release folder, a Linux AppImage, or both.

.DESCRIPTION
Windows uses the local Godot editor and its matching export templates.
Linux and all run package-godot.sh inside the selected WSL distribution.
They use the Linux installations of Godot and appimagetool.

.EXAMPLE
.\scripts\package-godot.ps1 windows

.EXAMPLE
.\scripts\package-godot.ps1 all 'C:\Builds\MFL DDZ' -WslDistribution Ubuntu
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('windows', 'linux', 'all')]
    [string]$Target = 'windows',

    [Parameter(Position = 1)]
    [string]$OutputDirectory,

    [string]$GodotBin = $env:GODOT_BIN,

    [string]$WslDistribution
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $OutputDirectory) {
    $OutputDirectory = Join-Path $repoRoot 'dist'
}
$outputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)

if ($Target -ne 'windows') {
    $wsl = Get-Command wsl.exe -CommandType Application -ErrorAction SilentlyContinue
    if (-not $wsl) {
        throw 'Install WSL and a Linux distribution to build the AppImage from Windows.'
    }
    $wslArgs = @()
    if ($WslDistribution) {
        $wslArgs += @('--distribution', $WslDistribution)
    }
    $wslArgs += @('--cd', $repoRoot, '--exec', 'bash', './scripts/package-godot.sh', $Target)

    # WSL translates the absolute output path, including drive letters and spaces.
    $previousWslEnv = $env:WSLENV
    $previousOutput = $env:MFL_PACKAGE_OUTPUT
    try {
        $entries = @($previousWslEnv -split ':' | Where-Object { $_ -and $_ -notmatch '^MFL_PACKAGE_OUTPUT(/|$)' })
        $env:WSLENV = ($entries + 'MFL_PACKAGE_OUTPUT/p') -join ':'
        $env:MFL_PACKAGE_OUTPUT = $outputPath
        & $wsl.Source @wslArgs
        if ($LASTEXITCODE -ne 0) {
            throw "WSL packaging failed (exit $LASTEXITCODE). Check Godot, export templates and appimagetool inside WSL."
        }
    }
    finally {
        $env:MFL_PACKAGE_OUTPUT = $previousOutput
        $env:WSLENV = $previousWslEnv
    }
    return
}

if (-not $GodotBin) {
    $GodotBin = 'godot'
}
$godot = Get-Command $GodotBin -CommandType Application -ErrorAction SilentlyContinue
if (-not $godot) {
    throw 'Godot editor not found. Set GODOT_BIN or pass -GodotBin with the path to the editor executable.'
}

$projectPath = Join-Path $repoRoot 'godot'
$windowsName = 'MFL-DDZ-windows-x86_64'
$destination = Join-Path $outputPath $windowsName
if (Test-Path -LiteralPath $destination) {
    throw "Output already exists: $destination. Choose a new output directory."
}

$stagePath = Join-Path $outputPath ('.mfl-package.' + [Guid]::NewGuid().ToString('N'))
$windowsPath = Join-Path $stagePath $windowsName
New-Item -ItemType Directory -Path $windowsPath -Force | Out-Null
try {
    & $godot.Source --headless --path $projectPath --import
    if ($LASTEXITCODE -ne 0) {
        throw "Godot import failed (exit $LASTEXITCODE)."
    }

    $exePath = Join-Path $windowsPath 'MFL-DDZ.exe'
    & $godot.Source --headless --path $projectPath --export-release 'Windows x86_64' $exePath
    if ($LASTEXITCODE -ne 0) {
        throw "Godot export failed (exit $LASTEXITCODE). Check that matching Windows export templates are installed."
    }
    foreach ($name in @('MFL-DDZ.exe', 'MFL-DDZ.pck')) {
        $item = Get-Item -LiteralPath (Join-Path $windowsPath $name) -ErrorAction SilentlyContinue
        if (-not $item -or $item.PSIsContainer -or $item.Length -le 0) {
            throw "Godot export did not generate $name. Check that matching Windows export templates are installed."
        }
    }

    Copy-Item -LiteralPath (Join-Path $repoRoot 'NOTICE.md') -Destination $windowsPath
    Copy-Item -LiteralPath (Join-Path $repoRoot 'docs/licenses/Godot.txt') -Destination (Join-Path $windowsPath 'Godot-LICENSE.txt')
    [IO.Directory]::Move($windowsPath, $destination)
    Write-Output $destination
}
finally {
    Remove-Item -LiteralPath $stagePath -Recurse -Force
}
