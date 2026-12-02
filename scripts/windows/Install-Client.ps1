# Installs Prism Launcher (if needed), imports the LoriColtonCraft instance, and adds a desktop shortcut
# Windows PowerShell 5.1:  powershell -ExecutionPolicy Bypass -File .\Install-Client.ps1
# Optional: -ServerAddress host:port makes the shortcut join the server automatically
param(
    [string]$Repo = 'paulziv/lori-colton-mc-pack',
    [string]$ServerAddress = '',
    [switch]$Launch
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ProgressPreference = 'SilentlyContinue'

function Find-Prism {
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\PrismLauncher\prismlauncher.exe'),
        (Join-Path $env:ProgramFiles 'PrismLauncher\prismlauncher.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'PrismLauncher\prismlauncher.exe')
    )
    foreach ($path in $candidates) {
        if (Test-Path -LiteralPath $path) {
            return $path
        }
    }
    $cmd = Get-Command prismlauncher.exe -ErrorAction SilentlyContinue
    if ($null -ne $cmd) {
        return $cmd.Source
    }
    return $null
}

# 1) Prism Launcher
$prism = Find-Prism
if ($null -eq $prism) {
    if ($null -eq (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-Output 'Prism Launcher is not installed and winget is not available. Install Prism from https://prismlauncher.org and run this script again.'
        return
    }
    Write-Output 'Installing Prism Launcher with winget.'
    & winget install --id PrismLauncher.PrismLauncher -e --silent --accept-package-agreements --accept-source-agreements
    $prism = Find-Prism
    if ($null -eq $prism) {
        Write-Output 'Prism Launcher was installed but could not be found. Open it once, then run this script again.'
        return
    }
}
Write-Output "Prism Launcher: $($prism)"

# 2) Server address: parameter, then the repo's server-address.txt, then optional prompt
if ([string]::IsNullOrWhiteSpace($ServerAddress)) {
    try {
        $remote = Invoke-RestMethod -Uri "https://raw.githubusercontent.com/$($Repo)/main/server-address.txt" -UseBasicParsing
        $ServerAddress = ([string]$remote).Trim()
    }
    catch {
        $ServerAddress = ''
    }
}
if ([string]::IsNullOrWhiteSpace($ServerAddress)) {
    $ServerAddress = (Read-Host 'Server address to auto-join (press Enter to skip)').Trim()
}

# 3) Import the instance unless it already exists (it updates itself on launch)
# Prism can keep its data in several places (installed, portable, or a custom instances folder), so check them all.
function Get-InstanceDirs {
    $dataDirs = @(
        (Join-Path $env:APPDATA 'PrismLauncher'),
        (Join-Path $env:LOCALAPPDATA 'PrismLauncher'),
        (Split-Path -Path $prism -Parent)
    )
    $found = @()
    foreach ($data in $dataDirs) {
        if (-not (Test-Path -LiteralPath $data)) {
            continue
        }
        $found += (Join-Path $data 'instances')
        $cfg = Join-Path $data 'prismlauncher.cfg'
        if (Test-Path -LiteralPath $cfg) {
            $line = Get-Content -LiteralPath $cfg | Where-Object { $_ -match '^InstanceDir=(.+)$' } | Select-Object -First 1
            if ($null -ne $line) {
                $value = ($line -replace '^InstanceDir=', '').Trim()
                if (-not [System.IO.Path]::IsPathRooted($value)) {
                    $value = Join-Path $data $value
                }
                $found += $value
            }
        }
    }
    return ($found | Select-Object -Unique | Where-Object { Test-Path -LiteralPath $_ })
}

function Find-LoriInstance {
    foreach ($dir in (Get-InstanceDirs)) {
        foreach ($sub in (Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue)) {
            $cfgFile = Join-Path $sub.FullName 'instance.cfg'
            $isOurs = $sub.Name -like 'LoriColton*'
            if ((-not $isOurs) -and (Test-Path -LiteralPath $cfgFile)) {
                $isOurs = $null -ne (Select-String -LiteralPath $cfgFile -Pattern '^name=LoriColton' -Quiet)
            }
            if ($isOurs) {
                return $sub
            }
        }
    }
    return $null
}

$existing = Find-LoriInstance
if ($null -eq $existing) {
    $release = Invoke-RestMethod -Uri "https://api.github.com/repos/$($Repo)/releases/latest" -Headers @{ 'User-Agent' = 'mc-pack-install' }
    $asset = $release.assets | Where-Object { $_.name -like '*Prism.zip' } | Select-Object -First 1
    if ($null -eq $asset) {
        Write-Output 'No Prism instance zip found in the latest release.'
        return
    }
    $zip = Join-Path $env:TEMP $asset.name
    Write-Output "Downloading $($asset.name) from release $($release.tag_name)."
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -UseBasicParsing

    Write-Output 'Importing the instance into Prism Launcher. If Prism shows an import window, click OK in it.'
    Start-Process -FilePath $prism -ArgumentList @('--import', "`"$($zip)`"")

    # Wait for Prism to create the instance folder
    for ($i = 1; $i -le 90; $i++) {
        Start-Sleep -Seconds 2
        $existing = Find-LoriInstance
        if ($null -ne $existing) {
            break
        }
    }
    if ($null -eq $existing) {
        Write-Output 'The instance was not found automatically. Folders checked:'
        foreach ($dir in (Get-InstanceDirs)) {
            Write-Output "  $($dir)"
        }
        Write-Output "In Prism: Add Instance, Import from zip, and choose: $($zip)"
        Write-Output 'Then right-click the new instance and choose Create Shortcut.'
        return
    }
}
$instanceId = $existing.Name
Write-Output "Instance ready: $($instanceId)"

# 4) Desktop shortcut that launches the instance (and joins the server when an address is known)
$arguments = "-l $($instanceId)"
if (-not [string]::IsNullOrWhiteSpace($ServerAddress)) {
    $arguments = "$($arguments) -s $($ServerAddress)"
}
$desktop = [Environment]::GetFolderPath('Desktop')
$shortcutPath = Join-Path $desktop 'LoriColtonCraft.lnk'
$shell = New-Object -ComObject WScript.Shell
$shortcut = $shell.CreateShortcut($shortcutPath)
$shortcut.TargetPath = $prism
$shortcut.Arguments = $arguments
$shortcut.IconLocation = "$($prism),0"
$shortcut.Save()
Write-Output "Desktop shortcut created: $($shortcutPath)"

Write-Output 'One manual step: open Prism, click the profile icon, Manage Accounts, and sign in with your Microsoft account once.'
Write-Output 'After that, the desktop shortcut starts the game. The first launch downloads all mods and takes a few minutes.'

if ($Launch) {
    Start-Process -FilePath $prism -ArgumentList $arguments
}
