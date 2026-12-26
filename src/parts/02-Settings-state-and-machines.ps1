# ---------------------------------------------------------------------------
# Settings (%APPDATA%\Docker Container Manager\settings.json)
# ---------------------------------------------------------------------------
$script:SettingsDir  = Join-Path ([Environment]::GetFolderPath('ApplicationData')) $script:AppName
$script:SettingsPath = Join-Path $script:SettingsDir 'settings.json'

function Get-DefaultSettings {
    [ordered]@{
        ComposeFile       = ''
        RecentFiles       = @()
        LabelPrefix       = 'home'
        RefreshSeconds    = 15
        PruneAfterUpdate  = $true
        ConfirmGroupStop  = $true
        MinimiseToTray    = $false
        Editor            = 'C:\Program Files\Microsoft VS Code\code.exe'
        ShowActivity      = $true
        ViewMode          = 'List'
        Theme             = 'System'
        DownloadIcons     = $true
        CheckUpdatesOnStart = $true
        WindowWidth       = 1650
        WindowHeight      = 1080
        WindowMaximised   = $false
        LogHeight         = 221
        Machines          = @()
        Machine           = ''
        ShowProgress      = $true
        PortainerFolder   = ''
        ShowFinished      = $true
    }
}

# One other Docker machine, reached over SSH (see Get-MachineRunnerArgs).
function ConvertTo-Machine($Item) {
    if ($null -eq $Item) { return $null }
    $get = { param($k) $v = if ($Item -is [Collections.IDictionary]) { $Item[$k] } else { $p = $Item.PSObject.Properties[$k]; if ($p) { $p.Value } }; if ($null -eq $v) { '' } else { ([string]$v).Trim() } }
    $m = [ordered]@{
        Name    = & $get 'Name'
        Login   = & $get 'Login'
        Port    = & $get 'Port'
        Folder  = (& $get 'Folder').TrimEnd('/')
        Project = (& $get 'Project').ToLowerInvariant()
        EnvFile = & $get 'EnvFile'
        Docker  = & $get 'Docker'
        WebHost = & $get 'WebHost'
        ComposeFile = & $get 'ComposeFile'
        Portainer = (& $get 'Portainer').TrimEnd('/')
    }
    if (-not $m.Name -or -not $m.Login) { return $null }
    if (-not $m.Docker) { $m.Docker = 'docker' }
    return $m
}

function Read-Settings {
    $s = Get-DefaultSettings
    if (Test-Path -LiteralPath $script:SettingsPath) {
        try {
            $saved = [IO.File]::ReadAllText($script:SettingsPath) | ConvertFrom-Json
            foreach ($p in $saved.PSObject.Properties) {
                if ($s.Contains($p.Name)) { $s[$p.Name] = $p.Value }
            }
        } catch {
            Write-Verbose "Settings file unreadable, using defaults: $($_.Exception.Message)"
        }
    }
    $s.RecentFiles = @($s.RecentFiles | Where-Object { $_ })
    $refresh = 5
    if ([int]::TryParse([string]$s.RefreshSeconds, [ref]$refresh)) { $s.RefreshSeconds = [Math]::Min(300, [Math]::Max(2, $refresh)) }
    else { $s.RefreshSeconds = 15 }
    if (-not ([string]$s.LabelPrefix).Trim()) { $s.LabelPrefix = 'home' }
    if ($s.ViewMode -notin 'List', 'Cards') { $s.ViewMode = 'List' }
    if ($s.Theme -notin 'System', 'Light', 'Dark') { $s.Theme = 'System' }
    $s.Machines = @(foreach ($m in @($s.Machines)) { $n = ConvertTo-Machine $m; if ($n) { $n } })
    if (-not @($s.Machines | Where-Object { $_.Name -eq $s.Machine }).Count) { $s.Machine = '' }
    return $s
}

function Save-Settings {
    try {
        if (-not (Test-Path -LiteralPath $script:SettingsDir)) { New-Item -ItemType Directory -Path $script:SettingsDir -Force | Out-Null }
        $json = [pscustomobject]$script:Settings | ConvertTo-Json -Depth 4
        [IO.File]::WriteAllText($script:SettingsPath, $json, (New-Object Text.UTF8Encoding($false)))
    } catch {
        Write-Activity "Couldn't save settings: $($_.Exception.Message)"
    }
}

$script:Settings = Read-Settings

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------
$script:DockerExe      = $null
$script:DockerState    = 'unknown'   # unknown | ok | down | missing
$script:RemoteError    = ''
$script:OldCompose     = $false
$script:UpdatingMachines = $false
$script:ComposePath    = ''
$script:ComposeDir     = ''
$script:ProjectName    = ''
$script:ConfigError    = ''
$script:ConfigTimedOut = $false
$script:ConfigLoaded   = $false
$script:ConfigLoading  = $false
$script:ConfigWanted   = $false
$script:EnvCheckWanted = $false   # check the machine's .env before its compose file is next read
$script:EnvMissing     = $null    # @{ Machine; Names; Lines; NoEnv } from the last check
$script:EnvShown       = @{}      # 'machine|NAME' already shown, so the window doesn't open again for them
$script:LastEnvShown   = ''       # last 'Variables:' line written to the Activity log
$script:RemoteEnv      = @{}      # machine name -> its .env values (Name -> @{ Value; Line }) from the last check, for Configure
$script:EnvCheckForm   = $null
$script:EnvAddPending  = $null
$script:ConfigGen      = 0
$script:LoadingGen     = 0
$script:PendingConfig  = $null
$script:PollProject    = ''
$script:BannerClick    = $null
$script:BannerKind     = ''
$script:UpdatingRecent = $false
$script:UpdatingGroups = $false
$script:Tray           = $null
$script:SettingsForm   = $null
$script:AboutDockerText = $null
$script:LastStatusSig  = ''
$script:LastFullStatus = [DateTime]::MinValue
$script:PollRunning    = $false
$script:NextPoll       = [DateTime]::MinValue
$script:FileStamp      = ''
$script:FileChangedAt  = [DateTime]::MinValue
$script:Calls          = New-Object System.Collections.ArrayList
$script:JobQueue       = New-Object System.Collections.Queue
$script:CurrentJob     = $null
$script:Rows           = New-Object 'System.Collections.ObjectModel.ObservableCollection[Dcm.Row]'
$script:RowIndex       = @{}
$script:Groups         = New-Object 'System.Collections.ObjectModel.ObservableCollection[Dcm.GroupEntry]'
$script:LogWindows     = New-Object System.Collections.ArrayList
$script:ConfigureWindows = New-Object System.Collections.ArrayList
$script:ServiceConfigs = @{}
$script:Closing        = $false
$script:UngroupedName  = 'Ungrouped'
$script:OrphanName     = 'Not in compose file'
$script:FinishedJobs   = New-Object System.Collections.ArrayList
$script:FinishedForm   = $null
$script:SaveGroupsBox  = $null   # the "Saving groups" box while Save groups runs
$script:SaveGroupsNext = $null

# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------
# A file the app ships with: assets\<Name> (icon, logo) or, with -Top, <Name> itself
# (my-groups.txt), beside the script in a release folder or one up in the repo.
function Get-AssetBytes([string]$Name, [switch]$Top) {
    foreach ($dir in $script:AppDirs) {
        $p = if ($Top) { Join-Path $dir $Name } else { Join-Path $dir "assets\$Name" }
        if (Test-Path -LiteralPath $p -PathType Leaf) { return [IO.File]::ReadAllBytes($p) }
    }
    return $null
}

function Get-ImageSource([string]$Name) {
    $bytes = Get-AssetBytes $Name
    if (-not $bytes) { return $null }
    $bmp = New-Object Windows.Media.Imaging.BitmapImage
    $bmp.BeginInit()
    $bmp.StreamSource = New-Object IO.MemoryStream(, $bytes)
    $bmp.CacheOption = [Windows.Media.Imaging.BitmapCacheOption]::OnLoad
    $bmp.EndInit()
    $bmp.Freeze()
    return $bmp
}

function Get-TrayIcon {
    $bytes = Get-AssetBytes 'Docker-Container-Manager.ico'
    if ($bytes) {
        try { return New-Object Drawing.Icon((New-Object IO.MemoryStream(, $bytes)), 16, 16) } catch { Write-Verbose 'Icon bytes unreadable.' }
    }
    return [Drawing.SystemIcons]::Application
}

function Find-Docker {
    $cmd = Get-Command docker.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    foreach ($p in @(
            (Join-Path $env:ProgramFiles 'Docker\Docker\resources\bin\docker.exe'),
            (Join-Path $env:ProgramData 'DockerDesktop\version-bin\docker.exe'))) {
        if ($p -and (Test-Path -LiteralPath $p)) { return $p }
    }
    return $null
}

function Find-DockerDesktop {
    foreach ($p in @(
            (Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe'),
            (Join-Path $env:LOCALAPPDATA 'Docker\Docker Desktop.exe'))) {
        if ($p -and (Test-Path -LiteralPath $p)) { return $p }
    }
    return $null
}

# ---------------------------------------------------------------------------
# Machines: "This PC" runs docker.exe here. Any other machine (a Linux laptop,
# a VM, a Synology NAS) is reached with Windows' own ssh.exe: each docker
# command runs there, against the compose file and .env in that machine's
# folder. The compose file on this PC is the master; Send to machine copies it
# (with that machine's Env_ file as .env) across.
# ---------------------------------------------------------------------------
function Get-Machine {
    $name = [string]$script:Settings.Machine
    if (-not $name) { return $null }
    $m = @($script:Settings.Machines | Where-Object { $_.Name -eq $name })
    if ($m.Count) { return $m[0] } else { return $null }
}

function Get-MachineName { $m = Get-Machine; if ($m) { return $m.Name } else { return 'This PC' } }

function Find-Ssh([string]$Name = 'ssh.exe') {
    foreach ($dir in @((Join-Path $env:SystemRoot 'Sysnative\OpenSSH'), (Join-Path $env:SystemRoot 'System32\OpenSSH'))) {
        $p = Join-Path $dir $Name
        if (Test-Path -LiteralPath $p) { return $p }
    }
    $cmd = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    return $null
}

# Docker can be used: docker.exe here, or ssh.exe for another machine.
function Test-DockerReady {
    if (Get-Machine) { return [bool](Find-Ssh) }
    return [bool]$script:DockerExe
}

# Quotes one word for the remote (POSIX) shell.
function ConvertTo-ShQuote([string]$Text) {
    if ($Text -match '^[A-Za-z0-9_./:=@%+,-]+$') { return $Text }
    return "'" + $Text.Replace("'", "'\''") + "'"
}

# SSH commands don't read the login profile, so Synology's /usr/local/bin isn't on PATH.
function Get-RemotePathPrefix { return 'PATH="$PATH:/usr/local/bin:/usr/bin:/bin"; ' }

function Get-SshArguments($Machine, [switch]$Tty) {
    $a = @('-o', 'BatchMode=yes', '-o', 'ConnectTimeout=8', '-o', 'StrictHostKeyChecking=accept-new', '-o', 'ServerAliveInterval=20')
    if ($Machine.Port) { $a += @('-p', [string]$Machine.Port) }
    if ($Tty) { $a += '-t' }
    return $a + @([string]$Machine.Login)
}

function Get-MachineHost($Machine) {
    if ($Machine.WebHost) { return $Machine.WebHost }
    return (([string]$Machine.Login -split '@')[-1])
}

function Get-RemoteComposePath($Machine) {
    return ('{0}/{1}' -f $Machine.Folder, [IO.Path]::GetFileName($script:ComposePath))
}

function Get-ComposeArguments([switch]$Local) {
    $m = if ($Local) { $null } else { Get-Machine }
    if ($m) {
        $a = @('compose', '--ansi', 'never', '--progress', 'plain', '-f', (Get-RemoteComposePath $m), '--project-directory', $m.Folder)
        # The stack may have been started under another name (Synology Container Manager uses the project's name).
        if ($m.Project) { $a += @('-p', $m.Project) }
        return $a
    }
    $a = @('compose', '--ansi', 'never', '--progress', 'plain', '-f', $script:ComposePath, '--project-directory', $script:ComposeDir)
    # A master folder has no .env, so on This PC its variables come from its Windows template (read only).
    $tpl = Get-MasterEnvFile
    if ($tpl) { $a += @('--env-file', $tpl) }
    return $a
}

# Starts docker here, or over ssh on the chosen machine. CommandLine always
# reads "docker ..." so the Activity log looks the same either way.
function New-DockerRunner([string[]]$Arguments, [bool]$Capture, [switch]$Local) {
    $m = if ($Local) { $null } else { Get-Machine }
    if (-not $m) {
        if (-not $script:DockerExe) { throw 'docker.exe was not found.' }
        return New-Object Dcm.Runner($script:DockerExe, [string[]]$Arguments, $script:ComposeDir, $Capture)
    }
    $ssh = Find-Ssh
    if (-not $ssh) { throw "ssh.exe wasn't found. Turn on the OpenSSH Client in Windows Settings > Apps > Optional features." }
    $remote = (Get-RemotePathPrefix) + $m.Docker + ' ' + (($Arguments | ForEach-Object { ConvertTo-ShQuote ([string]$_) }) -join ' ')
    $r = New-Object Dcm.Runner($ssh, [string[]](@(Get-SshArguments $m) + @($remote)), $script:ComposeDir, $Capture)
    $r.CommandLine = 'docker ' + [Dcm.Runner]::Join([string[]]$Arguments)
    return $r
}

# Runs a shell command on the machine (not docker), optionally feeding a file to it.
function New-SshStep($Machine, [string]$Command, [string]$Display, [string]$Stdin) {
    return @{ Exe = 'ssh'; Args = @(Get-SshArguments $Machine) + @($Command); Display = $Display; Stdin = $Stdin; AllowFail = $false }
}

function Test-DockerDownMessage([string]$Text) {
    return ($Text -match 'error during connect|Cannot connect to the Docker daemon|docker daemon is not running|dockerDesktopLinuxEngine|docker_engine|The system cannot find the file specified|failed to connect to the docker API|ssh: |Connection refused|Connection timed out|Could not resolve hostname|Permission denied|Host key verification failed|No route to host|ssh.exe wasn')
}

function Get-FirstLines([string]$Text, [int]$Count = 3) {
    $lines = @(($Text -split "`r?`n") | Where-Object { $_.Trim() } | Select-Object -First $Count)
    return ($lines -join ' ').Trim()
}

# Starts a quick docker query. $OnDone gets an object with ExitCode, Output and
# Error once docker has finished (or straight away if docker can't be started).
function Start-DockerCall {
    param([string[]]$Arguments, [scriptblock]$OnDone, [switch]$Compose, [switch]$Local, [object]$Tag)
    $full = if ($Compose) { @(Get-ComposeArguments -Local:$Local) + $Arguments } else { $Arguments }
    try {
        $runner = New-DockerRunner $full $true -Local:$Local
        [void]$script:Calls.Add(@{ Runner = $runner; OnDone = $OnDone; Started = [DateTime]::Now; Tag = $Tag })
    } catch {
        $fail = [pscustomobject]@{ ExitCode = -1; Output = ''; Error = $_.Exception.Message; TimedOut = $false }
        & $OnDone $fail $Tag
    }
}

# What to say when a docker call gets no answer: where to look, not the docker command.
function Get-TimeoutMessage {
    $m = Get-Machine
    if ($m) {
        $tip = if ((([string]$m.Login -split '@')[-1]) -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { ' An IP address (such as 192.168.1.10) is often more reliable than a name.' } else { '' }
        return "Can't reach $($m.Name): it didn't answer within 2 minutes. Check it's switched on and connected to the network, and that its SSH login is right in Machines.$tip"
    }
    return "Docker didn't answer within 2 minutes. Check Docker Desktop is running, then press Try again."
}

function Update-Calls {
    if ($script:Calls.Count -eq 0) { return }
    foreach ($call in @($script:Calls)) {
        $r = $call.Runner
        $timedOut = (([DateTime]::Now - $call.Started).TotalSeconds -gt 120)
        if (-not $r.IsDone -and -not $timedOut) { continue }
        $script:Calls.Remove($call)
        if ($timedOut -and -not $r.IsDone) {
            $r.Kill()
            # The raw command only goes to the Activity log; banners and the status line get plain English.
            Write-Activity "Timed out after 2 minutes on $(Get-MachineName): $($r.CommandLine)"
            $res = [pscustomobject]@{ ExitCode = -1; Output = ''; Error = (Get-TimeoutMessage); TimedOut = $true }
        } else {
            $res = [pscustomobject]@{ ExitCode = $r.ExitCode; Output = $r.Output; Error = $r.Error; TimedOut = $false }
        }
        # Tag is whatever the caller passed in (for example the row a lookup is for).
        try { & $call.OnDone $res $call.Tag } catch { Write-Activity "Internal error: $($_.Exception.Message)" }
    }
}

# ---------------------------------------------------------------------------
# Theme: light or dark colours. "System" follows the Windows app setting.
# A change applies the next time the app starts.
# ---------------------------------------------------------------------------
$script:Palettes = @{
    Light = @{
        Ink = '#1B2A3D'; SoftInk = '#5B6B80'; Page = '#F2F5F9'; Card = '#FFFFFF'; Edge = '#D9E1EA'; Accent = '#1769C2'
        AccentSoft = '#E3EFFC'; Navy = '#0E2238'; Ok = '#2DA44E'; Warn = '#D99A06'; Bad = '#CF2F3F'; Off = '#97A3B3'; ScrollThumbFill = '#7E8C9E'
        Orphan = '#8250DF'; Hover = '#F3F7FC'; GroupHover = '#F0F4F9'; Selected = '#B6D4F7'; NoteInk = '#B07A00'
        HeadA = '#0E2238'; HeadB = '#1769C2'; BadgeBg = '#DDF4E4'; BadgeInk = '#1A7F37'
        InfoBg = '#E3EFFC'; InfoEdge = '#9CC3F0'; WarnBg = '#FFF4D6'; WarnEdge = '#E8C66A'; ErrorBg = '#FDE3E6'; ErrorEdge = '#EBA2AA'
    }
    Dark = @{
        Ink = '#E6EDF3'; SoftInk = '#9AA8B8'; Page = '#161B22'; Card = '#1F2630'; Edge = '#333D4A'; Accent = '#4C9BEA'
        AccentSoft = '#23364D'; Navy = '#0B1220'; Ok = '#3FB950'; Warn = '#D8A31A'; Bad = '#F0626E'; Off = '#6E7B8B'; ScrollThumbFill = '#6E7B8B'
        Orphan = '#A27BEA'; Hover = '#26303C'; GroupHover = '#26303C'; Selected = '#335F93'; NoteInk = '#E3B341'
        HeadA = '#0B1220'; HeadB = '#1A4F8A'; BadgeBg = '#1F3A28'; BadgeInk = '#56D364'
        InfoBg = '#1D3350'; InfoEdge = '#3B6A9E'; WarnBg = '#3A2F12'; WarnEdge = '#8A6D1E'; ErrorBg = '#3D1E24'; ErrorEdge = '#8F3A45'
    }
}

function Get-ThemeName {
    $t = [string]$script:Settings.Theme
    if ($t -eq 'Light' -or $t -eq 'Dark') { return $t }
    try {
        $v = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name AppsUseLightTheme -ErrorAction Stop
        if ($v.AppsUseLightTheme -eq 0) { return 'Dark' }
    } catch { Write-Verbose 'No Windows app theme setting, so light.' }
    return 'Light'
}

$script:Theme = Get-ThemeName
$script:Pal = $script:Palettes[$script:Theme]

# Group colours, given out in name order. A home.color label on any service of a
# group picks its own colour instead.
$script:GroupPalette = @('#1769C2', '#2DA44E', '#D9822B', '#8250DF', '#CF2F3F', '#0E8A8A', '#B5508A', '#6E7B1E', '#4E5BD1', '#A86B32', '#1F9AD6', '#7A6A58')

