# Uploads the newest server mods from the latest GitHub release to the Godlike server over SFTP
# Windows PowerShell 5.1:
#   powershell -ExecutionPolicy Bypass -File .\Deploy-ServerMods.ps1 -SftpHost <host> -SftpPort <port> -SftpUser <user>
# Get host, port and user from the Godlike panel (Settings, Launch SFTP). The password is your panel password,
# and it is typed into a local prompt only. Add -DryRun to download and list without touching the server.
param(
    [Parameter(Mandatory = $true)][string]$SftpHost,
    [Parameter(Mandatory = $true)][string]$SftpUser,
    [int]$SftpPort = 22,
    [string]$Repo = 'paulziv/lori-colton-mc-pack',
    [string]$RemoteRoot = '/',
    [switch]$DryRun,
    [switch]$AssumeServerStopped
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ProgressPreference = 'SilentlyContinue'

# 1) Latest release and its server mods zip
$release = Invoke-RestMethod -Uri "https://api.github.com/repos/$($Repo)/releases/latest" -Headers @{ 'User-Agent' = 'mc-pack-deploy' }
$asset = $release.assets | Where-Object { $_.name -like '*server-mods.zip' } | Select-Object -First 1
if ($null -eq $asset) {
    Write-Output 'No server mods zip found in the latest release.'
    return
}
Write-Output "Release $($release.tag_name): $($asset.name) ($([math]::Round($asset.size / 1MB)) MB)"
Write-Output (($release.body -split "`n")[0])

$work = Join-Path $env:TEMP "mcpack-$($release.tag_name)"
$zip = Join-Path $work $asset.name
$stage = Join-Path $work 'server'
if (-not (Test-Path -LiteralPath $work)) {
    New-Item -ItemType Directory -Path $work | Out-Null
}
if (-not (Test-Path -LiteralPath $zip)) {
    Write-Output 'Downloading...'
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -UseBasicParsing
}
if (Test-Path -LiteralPath $stage) {
    Remove-Item -LiteralPath $stage -Recurse -Force
}
Expand-Archive -LiteralPath $zip -DestinationPath $stage

$files = Get-ChildItem -LiteralPath $stage -Recurse -File
Write-Output "Files to upload: $($files.Count)"

if ($DryRun) {
    foreach ($file in $files) {
        Write-Output "  would upload: $($file.FullName.Substring($stage.Length).TrimStart('\'))"
    }
    Write-Output 'Dry run only. Nothing was changed on the server.'
    return
}

if (-not $AssumeServerStopped) {
    $answer = Read-Host 'Is the server STOPPED in the Godlike panel? (y/N)'
    if ($answer -ne 'y') {
        Write-Output 'Stop the server in the panel first, then run this again.'
        return
    }
}

# 2) Posh-SSH provides the SFTP cmdlets
if ($null -eq (Get-Module -ListAvailable -Name Posh-SSH)) {
    Write-Output 'Installing the Posh-SSH module for the current user.'
    Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Scope CurrentUser -Force | Out-Null
    Install-Module -Name Posh-SSH -Scope CurrentUser -Force -AllowClobber
}
Import-Module Posh-SSH

function Initialize-RemoteDir {
    param([int]$SessionId, [string]$Path)
    $current = ''
    foreach ($part in ($Path -split '/')) {
        if ([string]::IsNullOrEmpty($part)) {
            continue
        }
        $current = "$($current)/$($part)"
        if (-not (Test-SFTPPath -SessionId $SessionId -Path $current)) {
            New-SFTPItem -SessionId $SessionId -Path $current -ItemType Directory -ErrorAction Stop | Out-Null
        }
    }
}

$cred = Get-Credential -UserName $SftpUser -Message 'Godlike panel password (used for SFTP)'
$session = New-SFTPSession -ComputerName $SftpHost -Port $SftpPort -Credential $cred -AcceptKey
$sid = $session.SessionId
$root = $RemoteRoot.TrimEnd('/')

try {
    # Safety check: make sure this really is the server folder
    if (-not (Test-SFTPPath -SessionId $sid -Path "$($root)/server.properties")) {
        Write-Output "server.properties was not found at '$($root)/'. Wrong folder? Start the server once from the panel, or pass -RemoteRoot."
        return
    }
    if (Test-SFTPPath -SessionId $sid -Path "$($root)/libraries/net/neoforged/neoforge") {
        Write-Output 'NeoForge libraries found on the server.'
    }
    else {
        Write-Output 'NeoForge does not look installed yet. In the Godlike panel, open Versions, choose NeoForge for 1.21.1, and install it.'
    }

    # Keep the old mods folder as a dated backup instead of deleting it.
    # Rename-SFTPFile only works on files, so use the underlying SFTP client, which also renames folders.
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $oldMods = "$($root)/mods"
    $backupMods = "$($root)/mods-backup-$($stamp)"
    if (Test-SFTPPath -SessionId $sid -Path $oldMods) {
        $client = (Get-SFTPSession -SessionId $sid).Session
        $client.RenameFile($oldMods, $backupMods)
        if ((Test-SFTPPath -SessionId $sid -Path $oldMods) -or -not (Test-SFTPPath -SessionId $sid -Path $backupMods)) {
            throw "Could not move the old mods folder aside. In the Godlike Files tab, rename 'mods' to 'mods-old', then run this script again."
        }
        Write-Output "Old mods folder renamed to mods-backup-$($stamp)"
    }

    # Upload everything; existing config files are never overwritten
    $count = 0
    foreach ($file in $files) {
        $rel = $file.FullName.Substring($stage.Length).TrimStart('\')
        $relDir = (Split-Path -Path $rel -Parent).Replace('\', '/')
        # $root is empty when the server folder is '/', so files at the top level go to '/'
        $remoteDir = if ([string]::IsNullOrEmpty($root)) { '/' } else { $root }
        if (-not [string]::IsNullOrEmpty($relDir)) {
            $remoteDir = "$($root)/$($relDir)"
        }
        $remoteFile = "$($remoteDir)/$($file.Name)"
        if ($rel.StartsWith('config\') -and (Test-SFTPPath -SessionId $sid -Path $remoteFile)) {
            Write-Output "  kept existing: $($rel)"
            continue
        }
        Initialize-RemoteDir -SessionId $sid -Path $remoteDir
        Set-SFTPItem -SessionId $sid -Path $file.FullName -Destination $remoteDir -Force -ErrorAction Stop
        $count++
        Write-Output "  uploaded ($($count)): $($rel)"
    }
    Write-Output "Done. $($count) files uploaded. Start the server from the Godlike panel and watch the console."
}
finally {
    Remove-SFTPSession -SessionId $sid | Out-Null
}
