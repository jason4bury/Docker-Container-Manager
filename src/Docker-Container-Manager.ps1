<#
.SYNOPSIS
    Docker Container Manager - a PowerShell/WPF window for running and organising
    the containers in a Docker Compose file.

.DESCRIPTION
    Reads a docker-compose.yml (through "docker compose config", so .env values,
    anchors and overrides are all applied the way Docker applies them), lists every
    service with its live status, and starts, stops, restarts, updates and recreates
    one container, a selection, a group or everything.

    Groups come from a label on each service (home.group by default), so they live
    in the compose file and travel with it to every machine. Services without one
    are shown under "Ungrouped". The file is read again whenever it (or .env) is
    saved, so new, removed and edited services show up on their own:
      - a new service appears straight away,
      - a removed service that still has a container is listed under
        "Not in compose file", ready to stop or remove,
      - an edited service is marked "Changed" until it is recreated.

    The app only edits the compose file or .env when you save changes in a
    Configure window or use Tidy spacing, and keeps a backup copy in %APPDATA% first.

.PARAMETER ComposeFile
    Open this compose file instead of the last one used.

.EXAMPLE
    powershell -STA -ExecutionPolicy Bypass -File .\Docker-Container-Manager.ps1
    Opens the window with the last compose file used.

.EXAMPLE
    powershell -STA -ExecutionPolicy Bypass -File .\Docker-Container-Manager.ps1 -ComposeFile "D:\Docker\docker-compose.yml"
    Opens that compose file.

.NOTES
    Version:   1.25 (keep in step with CHANGELOG.md)
    Author:    Jason Rhodes
    Licence:   MIT - see LICENSE
    Settings:  %APPDATA%\Docker Container Manager\settings.json
    Layout:    from the repo the script is in Source\src\, with assets\ and my-groups.txt in Source\.
               In a release folder (Builds\Docker Container Manager v<version>\) they sit beside the script.
               There is no exe: "Docker Container Manager.cmd" makes a shortcut that starts this script.
#>
param(
    [string]$ComposeFile
)

$ErrorActionPreference = 'Stop'

$script:AppName    = 'Docker Container Manager'
$script:AppVersion = '1.25'
$script:RepoUrl    = 'https://github.com/jason4bury/Docker-Container-Manager'
$script:AppId      = 'jason4bury.Docker-Container-Manager'   # taskbar ID, the same as the shortcut's

# Where the icon, logo and built-in my-groups.txt are. In a release folder they sit beside
# this script (assets\ and my-groups.txt); in the repo the script is in src\ and they're one up.
$script:ProgramDir = if ($PSCommandPath) { Split-Path -Parent $PSCommandPath } else { (Get-Location).Path }
$script:AppDirs    = @($script:ProgramDir, (Split-Path -Parent $script:ProgramDir)) | Where-Object { $_ }

# ---------------------------------------------------------------------------
# WPF needs an STA thread. Started any other way, restart in Windows PowerShell.
# ---------------------------------------------------------------------------
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA' -and $PSCommandPath) {
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $relaunch = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', "`"$PSCommandPath`"")
    if ($ComposeFile) { $relaunch += @('-ComposeFile', "`"$ComposeFile`"") }
    Start-Process -FilePath $ps -ArgumentList $relaunch
    return
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

# One taskbar button with the app's own icon (not PowerShell's), and pinning it pins the app.
try {
    Add-Type -Namespace 'Dcm' -Name 'Shell' -MemberDefinition '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string appId);'
    [void][Dcm.Shell]::SetCurrentProcessExplicitAppUserModelID($script:AppId)
} catch { Write-Verbose "No taskbar ID: $($_.Exception.Message)" }

# The app is split into parts in src\parts (parts\ beside this script in a release folder),
# loaded here, in this order, into this script's own scope.
$script:PartsDir = Join-Path $script:ProgramDir 'parts'
. (Join-Path $script:PartsDir '01-Helper-classes.ps1')
. (Join-Path $script:PartsDir '02-Settings-state-and-machines.ps1')
. (Join-Path $script:PartsDir '03-Shared-look-and-message-boxes.ps1')
. (Join-Path $script:PartsDir '04-Main-window.ps1')
. (Join-Path $script:PartsDir '05-Activity-log-and-compose-check.ps1')
. (Join-Path $script:PartsDir '06-Compose-file-and-groups.ps1')
. (Join-Path $script:PartsDir '07-Actions-and-progress.ps1')
. (Join-Path $script:PartsDir '08-Icons-updates-and-check.ps1')
. (Join-Path $script:PartsDir '09-Disk-usage-and-Configure.ps1')
. (Join-Path $script:PartsDir '10-Logs-Settings-and-About.ps1')
. (Join-Path $script:PartsDir '11-Portainer-and-groups.ps1')
. (Join-Path $script:PartsDir '12-Source-pages-Export-Help-Tray.ps1')
. (Join-Path $script:PartsDir '13-Wiring-and-heartbeat.ps1')
. (Join-Path $script:PartsDir '14-Machines-and-SSH.ps1')
. (Join-Path $script:PartsDir '15-Log-limit-and-sheet-compare.ps1')

# ---------------------------------------------------------------------------
# Start
# ---------------------------------------------------------------------------
$window.Width = [Math]::Max(900, [int]$script:Settings.WindowWidth)
$window.Height = [Math]::Max(540, [int]$script:Settings.WindowHeight)
$work = [Windows.SystemParameters]::WorkArea
if ($window.Width -gt $work.Width) { $window.Width = $work.Width }
if ($window.Height -gt $work.Height) { $window.Height = $work.Height }
if ($script:Settings.WindowMaximised) { $window.WindowState = 'Maximized' }

$script:DockerExe = Find-Docker
if (-not (Test-DockerReady)) { $script:DockerState = 'missing' }
try { $script:Tray = New-Tray } catch { $script:Tray = $null; Write-Verbose "No tray icon: $($_.Exception.Message)" }

Write-Activity "$script:AppName v$script:AppVersion"
# No My groups list yet? Start it from the built-in one (when the exe has one).
[void](Initialize-MyGroupsFile)
if ($script:DockerExe) { Write-Activity "Using $script:DockerExe" } else { Write-Activity "docker.exe wasn't found. Install Docker Desktop, then press Try again." }

Set-ViewMode $script:Settings.ViewMode
Read-UpdateCache

$startFile = if ($ComposeFile) { $ComposeFile } elseif ((Get-Machine) -and (Get-Machine).ComposeFile) { [string](Get-Machine).ComposeFile } else { [string]$script:Settings.ComposeFile }
Update-MachineList
if (Get-Machine) { Write-Activity "Machine: $(Get-MachineName) ($((Get-Machine).Login))" }
Update-RecentList
if ($startFile -and (Test-Path -LiteralPath $startFile)) {
    Set-ComposeFile $startFile
} else {
    if ($startFile) { Write-Activity "The last compose file isn't there any more: $startFile" }
    Update-Banner
    Update-Groups
    Update-View
}

$script:Timer.Start()
$app = [Windows.Application]::Current
if (-not $app) { $app = New-Object Windows.Application; $app.ShutdownMode = 'OnMainWindowClose' }
# An error inside a click or key handler must never reach WPF's input handling:
# log it and carry on, so the window keeps responding.
$app.Add_DispatcherUnhandledException({
        param($s, $e)
        $e.Handled = $true
        try { Write-Activity "Internal error: $($e.Exception.Message)" } catch { Write-Verbose 'Activity log unavailable.' }
    })
[void]$app.Run($window)
