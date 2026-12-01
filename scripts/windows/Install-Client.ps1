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
$instancesDir = Join-Path $env:APPDATA 'PrismLauncher\instances'
$existing = $null
if (Test-Path -LiteralPath $instancesDir) {
    $existing = Get-ChildItem -LiteralPath $instancesDir -Directory | Where-Object { $_.Name -like 'LoriColton*' } | Select-Object -First 1
}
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

    Write-Output 'Importing the instance into Prism Launcher. If Prism asks to confirm, accept the import.'
    Start-Process -FilePath $prism -ArgumentList @('--import', "`"$($zip)`"")

    # Wait for Prism to create the instance folder
    for ($i = 1; $i -le 60; $i++) {
        Start-Sleep -Seconds 2
        if (Test-Path -LiteralPath $instancesDir) {
            $existing = Get-ChildItem -LiteralPath $instancesDir -Directory | Where-Object { $_.Name -like 'LoriColton*' } | Select-Object -First 1
            if ($null -ne $existing) {
                break
            }
        }
    }
    if ($null -eq $existing) {
        Write-Output "The instance did not appear in Prism. Drag this zip into the Prism window instead: $($zip)"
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
