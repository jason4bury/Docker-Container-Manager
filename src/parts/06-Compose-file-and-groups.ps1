# ---------------------------------------------------------------------------
# Compose file choice
# ---------------------------------------------------------------------------
function Update-RecentList {
    $script:UpdatingRecent = $true
    try {
        $ui.CmbRecent.Items.Clear()
        # On another machine the list shows that machine's own compose file. The
        # file picked here is the one on this PC that Send to machine copies across.
        $m = Get-Machine
        $prefix = if ($m) { 'Send from: ' } else { '' }
        $ui.TxtRecentCaption.Text = if ($m) { "Master copy here, sent to $($m.Name)" } else { 'Compose file' }
        $ui.CmbRecent.ToolTip = if ($m) {
            "$($m.Name) uses its own copy: $(Get-RemoteComposePath $m)`nThe file picked here is on this PC and is remembered for $($m.Name). Send to machine copies it there, and Configure edits it."
        } else { "Switch to another compose file you've used on this PC" }
        foreach ($f in @($script:Settings.RecentFiles)) {
            $item = New-Object Windows.Controls.ComboBoxItem
            $item.Content = '{0}{1}  ({2})' -f $prefix, (Split-Path -Leaf (Split-Path -Parent $f)), $f
            $item.Tag = $f
            $item.ToolTip = $f
            if ($f -eq $script:ComposePath) {
                $item.FontWeight = 'SemiBold'
                # The open file can't be taken off the list, but right-click still says why.
                $menu = New-Object Windows.Controls.ContextMenu
                $rm = New-Object Windows.Controls.MenuItem -Property @{ Header = 'Remove from list (open now: switch to another file first)'; IsEnabled = $false }
                [void]$menu.Items.Add($rm)
                Set-MenuTheme $menu $window
                $item.ContextMenu = $menu
            } else {
                # Right-click: take it off this list (the file itself is never touched).
                $menu = New-Object Windows.Controls.ContextMenu
                $rm = New-Object Windows.Controls.MenuItem -Property @{ Header = 'Remove from list'; Tag = $f; ToolTip = "Takes it off this list only. The file stays where it is:`n$f" }
                $rm.Add_Click({ Remove-RecentFile ([string]$this.Tag) })
                [void]$menu.Items.Add($rm)
                Set-MenuTheme $menu $window
                $item.ContextMenu = $menu
            }
            [void]$ui.CmbRecent.Items.Add($item)
            if ($f -eq $script:ComposePath) { $ui.CmbRecent.SelectedItem = $item }
        }
        # Right-click on the closed box: say where Remove from list is.
        $hint = New-Object Windows.Controls.ContextMenu
        [void]$hint.Items.Add((New-Object Windows.Controls.MenuItem -Property @{ Header = 'To take a file off this list, open the list and right-click it'; IsEnabled = $false }))
        Set-MenuTheme $hint $window
        $ui.CmbRecent.ContextMenu = $hint
        # Last entry: pick a compose file that isn't in the list yet.
        if ($ui.CmbRecent.Items.Count) { [void]$ui.CmbRecent.Items.Add((New-Object Windows.Controls.Separator)) }
        $other = New-Object Windows.Controls.ComboBoxItem
        $other.Content = 'Other compose file...'
        $other.Tag = $script:OtherComposeTag
        $other.FontStyle = 'Italic'
        $other.ToolTip = 'Choose a compose file anywhere on this PC (the same as the Compose file... button)'
        [void]$ui.CmbRecent.Items.Add($other)
        $ui.PnlRecent.Visibility = if (@($script:Settings.RecentFiles).Count) { 'Visible' } else { 'Collapsed' }
    } finally {
        $script:UpdatingRecent = $false
    }
}

# The Tag of the "Other compose file..." entry: never a path, never saved.
$script:OtherComposeTag = '<other>'

# Takes a compose file off the list in the header (settings.json only, never the file on disk).
function Remove-RecentFile([string]$Path) {
    if (-not $Path -or $Path -eq $script:ComposePath) { return }
    $script:Settings.RecentFiles = @($script:Settings.RecentFiles | Where-Object { $_ -and $_ -ne $Path })
    Save-Settings
    Update-RecentList
    Write-Activity "Took $Path off the compose file list. The file itself wasn't touched."
}

function Select-ComposeFile {
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = 'Choose a Docker Compose file'
    $dlg.Filter = 'Compose files|docker-compose.yml;docker-compose.yaml;compose.yml;compose.yaml|YAML files (*.yml, *.yaml)|*.yml;*.yaml|All files (*.*)|*.*'
    if ($script:ComposeDir -and (Test-Path -LiteralPath $script:ComposeDir)) { $dlg.InitialDirectory = $script:ComposeDir }
    if ($dlg.ShowDialog($window)) { Set-ComposeFile $dlg.FileName }
}

function Set-ComposeFile([string]$Path) {
    if (-not $Path) { return }
    $full = [IO.Path]::GetFullPath($Path)
    foreach ($job in @($script:JobQueue.ToArray())) { Write-Activity "Cancelled (compose file changed): $($job.Label)" }
    $script:JobQueue.Clear()
    $script:ComposePath = $full
    $script:ComposeDir = Split-Path -Parent $full
    # Each machine remembers its own compose file on this PC; Settings.ComposeFile is This PC's.
    $m = Get-Machine
    if ($m) { $m.ComposeFile = $full } else { $script:Settings.ComposeFile = $full }
    $script:Settings.RecentFiles = @(@($full) + @($script:Settings.RecentFiles | Where-Object { $_ -and $_ -ne $full }) | Select-Object -First 8)
    Save-Settings
    Update-RecentList
    $script:ConfigGen++
    $script:ProjectName = ''
    $script:ConfigLoaded = $false
    $script:ConfigError = ''
    $script:ConfigTimedOut = $false
    $script:EnvCheckWanted = $true
    $script:EnvMissing = $null
    $script:Rows.Clear()
    $script:RowIndex = @{}
    $script:FileStamp = Get-FileStamp
    $ui.TxtSubtitle.Text = Get-ComposeDisplay
    $ui.TxtSubtitle.ToolTip = $ui.TxtSubtitle.Text
    $ui.TxtProject.Text = ''
    Update-EnvFileBox
    Write-Activity "Compose file: $full"
    Request-ConfigLoad
}

function Get-ComposeDisplay {
    $m = Get-Machine
    if ($m) { return ('{0}: {1}' -f $m.Name, (Get-RemoteComposePath $m)) }
    return $script:ComposePath
}

# The Variables from box next to the compose file, the .env button's tooltip and one Activity line when it changes.
function Update-EnvFileBox {
    $envShown = if ($script:ComposePath) { Get-EnvDisplay } else { '' }
    $ui.TxtEnvFile.Text = $envShown
    $ui.BdEnvFile.ToolTip = if ($envShown) { "The compose file's `${...} variables come from $envShown. Click to open it." } else { 'Choose a compose file first' }
    $ui.BtnEditEnv.ToolTip = if ($envShown) { "Open the file the variables come from: $envShown" } else { 'Open the .env file next to the compose file' }
    if ($envShown -and $envShown -ne $script:LastEnvShown) { Write-Activity "Variables: $envShown"; $script:LastEnvShown = $envShown }
}

# Which file the compose file's variables come from, for the header and the .env button.
function Get-EnvDisplay {
    $m = Get-Machine
    if ($m -and $m.EnvFile) { return "$($m.EnvFile) (sent as .env)" }
    if ($m) { return ".env on $($m.Name)" }
    $tpl = Get-MasterEnvFile
    if ($tpl) { return "$([IO.Path]::GetFileName($tpl)) (master folder)" }
    if ($script:ComposeDir -and (Test-Path -LiteralPath (Join-Path $script:ComposeDir '.env'))) { return '.env' }
    return 'no .env'
}

function Get-FileStamp {
    if (-not $script:ComposePath) { return '' }
    $parts = foreach ($f in @($script:ComposePath, (Get-ConfigureEnvPath))) {
        $i = Get-Item -LiteralPath $f -ErrorAction SilentlyContinue
        if ($i) { '{0}:{1}' -f $i.LastWriteTimeUtc.Ticks, $i.Length } else { '-' }
    }
    return ($parts -join '|')
}

# ---------------------------------------------------------------------------
# Reading the compose file
# ---------------------------------------------------------------------------
function Request-ConfigLoad {
    $script:ConfigWanted = $true
}

function Start-ConfigLoad {
    $script:ConfigWanted = $false
    if (-not $script:ComposePath -or -not (Test-Path -LiteralPath $script:ComposePath) -or -not (Test-DockerReady)) { Update-Banner; Update-View; return }
    if ($script:ConfigLoading) { $script:ConfigWanted = $true; return }
    $script:ConfigLoading = $true
    # Another machine: first list the variables its compose file uses that its .env doesn't set.
    $envMachine = Get-Machine
    if ($envMachine -and $script:EnvCheckWanted) {
        $script:EnvCheckWanted = $false
        Set-Status "Checking the .env on $($envMachine.Name)..."
        Start-RemoteEnvCheck $envMachine
        return
    }
    $script:LoadingGen = $script:ConfigGen
    Set-Status 'Reading the compose file...'
    if ($script:LogSizeCheck -and $script:LogSizeCheck.Retry) { $script:LogSizeCheck = $null }   # Docker wasn't answering last time
    if ($script:CheckForm) { Update-CheckWindow } else { Update-CheckBadge }
    # --no-env-resolution: a missing env_file on this machine shouldn't hide the whole list.
    # Compose before 2.24 (Synology ships 2.20) doesn't know --no-env-resolution.
    $cfgArgs = @('config', '--format', 'json')
    if (-not $script:OldCompose) { $cfgArgs += '--no-env-resolution' }
    Start-DockerCall -Compose -Arguments $cfgArgs -OnDone {
        param($res)
        if ($script:LoadingGen -ne $script:ConfigGen) { $script:ConfigLoading = $false; $script:ConfigWanted = $true; return }
        if ($res.ExitCode -ne 0 -and -not $script:OldCompose -and $res.Error -match 'unknown flag: --no-env-resolution') {
            $script:OldCompose = $true
            $script:ConfigLoading = $false
            Request-ConfigLoad
            return
        }
        if ($res.ExitCode -ne 0 -and $res.TimedOut) {
            $script:ConfigLoading = $false
            $script:ConfigError = $res.Error
            $script:ConfigTimedOut = $true
            Update-Banner
            Update-View
            Set-Status $(if (Get-Machine) { "$(Get-MachineName) can't be reached." } else { "Docker didn't answer." })
            return
        }
        if ($res.ExitCode -ne 0) {
            $script:ConfigLoading = $false
            # Compose prints a warning for every unset variable first; leave those out so the real error shows.
            $errText = (@(($res.Error -split "`r?`n") | Where-Object { $_ -notmatch 'variable is not set' }) -join "`n")
            $msg = Get-FirstLines $errText 4
            if (-not $msg) { $msg = Get-FirstLines $res.Error 4 }
            if (-not $msg) { $msg = "docker compose config exited with code $($res.ExitCode)." }
            if (Test-DockerDownMessage $msg) { $msg = "Docker couldn't be reached: $msg" }
            $script:ConfigError = $msg
            Write-Activity "Compose file problem: $msg"
            Update-Banner
            Update-View
            Set-Status 'The compose file has a problem.'
            return
        }
        $warnings = @(($res.Error -split "`r?`n") | Where-Object { $_ -match 'variable is not set|level=warning|WARN' } | Select-Object -Unique)
        foreach ($w in $warnings | Select-Object -First 10) { Write-Activity "Compose warning: $($w.Trim())" }
        try {
            $cfg = $res.Output | ConvertFrom-Json
        } catch {
            $script:ConfigLoading = $false
            $script:ConfigError = "Couldn't read docker compose's output: $($_.Exception.Message)"
            Update-Banner
            return
        }
        # Hashes tell which containers were made from an older version of their service.
        $script:PendingConfig = $cfg
        Start-DockerCall -Compose -Arguments @('config', '--hash', '*') -OnDone {
            param($hashRes)
            $hashes = @{}
            if ($hashRes.ExitCode -eq 0) {
                foreach ($line in ($hashRes.Output -split "`r?`n")) {
                    $p = $line.Trim() -split '\s+'
                    if ($p.Count -eq 2) { $hashes[$p[0]] = $p[1] }
                }
            }
            $script:ConfigLoading = $false
            $pending = $script:PendingConfig
            $script:PendingConfig = $null
            if ($script:LoadingGen -ne $script:ConfigGen) { $script:ConfigWanted = $true; return }
            Import-ComposeConfig $pending $hashes
            if ($script:MyGroupsAuto) { $script:MyGroupsAuto = -not (Initialize-MyGroupsFile) }
        }
    }
}

function Get-PropValue($Object, [string]$Name) {
    if ($null -eq $Object) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($p) { return $p.Value }
    return $null
}

function Get-ServiceLabels($Service) {
    $labels = @{}
    $raw = Get-PropValue $Service 'labels'
    if ($null -eq $raw) { return $labels }
    # A list with one label comes back as a plain string.
    if ($raw -is [string]) { $raw = @($raw) }
    if ($raw -is [array]) {
        foreach ($l in $raw) { $kv = ([string]$l).Split('=', 2); $labels[$kv[0]] = if ($kv.Count -gt 1) { $kv[1] } else { '' } }
    } else {
        foreach ($p in $raw.PSObject.Properties) { $labels[$p.Name] = [string]$p.Value }
    }
    return $labels
}

function Get-PortInfo($Service, [string]$UrlLabel) {
    $texts = New-Object System.Collections.Generic.List[string]
    $firstWeb = $null
    foreach ($p in @(Get-PropValue $Service 'ports')) {
        if ($null -eq $p) { continue }
        $target = [string](Get-PropValue $p 'target')
        $published = [string](Get-PropValue $p 'published')
        $proto = [string](Get-PropValue $p 'protocol')
        $suffix = if ($proto -and $proto -ne 'tcp') { "/$proto" } else { '' }
        if ($published) {
            $texts.Add("$published$suffix")
            if (-not $firstWeb -and (-not $proto -or $proto -eq 'tcp')) { $firstWeb = @{ Published = $published; Target = $target } }
        }
    }
    $url = ''
    if ($UrlLabel) {
        if ($UrlLabel -ne 'none') { $url = $UrlLabel }
    } elseif ($firstWeb) {
        $port = ($firstWeb.Published -split '-')[0]
        $scheme = if ($firstWeb.Target -eq '443' -or $port -eq '443') { 'https' } else { 'http' }
        $url = "${scheme}://localhost:$port"
    }
    $network = [string](Get-PropValue $Service 'network_mode')
    $text = if ($texts.Count) { ($texts -join ', ') } elseif ($network -eq 'host') { 'host network' } else { '' }
    if ($url -and -not $text) { $text = 'open' }
    return @{ Text = $text; Url = $url }
}

function Get-GroupSort([string]$Group) {
    if ($Group -eq $script:OrphanName) { return "2|$Group" }
    if ($Group -eq $script:UngroupedName) { return "1|$Group" }
    return "0|$Group"
}

function Import-ComposeConfig($Config, [hashtable]$Hashes) {
    $prefix = ([string]$script:Settings.LabelPrefix).Trim().TrimEnd('.')
    $oldProject = $script:ProjectName
    $script:ProjectName = [string](Get-PropValue $Config 'name')
    if ($oldProject -and $oldProject -ne $script:ProjectName) {
        $script:Rows.Clear(); $script:RowIndex = @{}
    }
    $script:ConfigError = ''
    $script:ConfigTimedOut = $false
    $services = Get-PropValue $Config 'services'
    $script:ServiceConfigs = @{}
    $seen = @{}
    $added = 0
    if ($services) {
        foreach ($prop in $services.PSObject.Properties) {
            $name = $prop.Name
            $svc = $prop.Value
            $seen[$name] = $true
            $script:ServiceConfigs[$name] = $svc
            $labels = Get-ServiceLabels $svc
            $group = if ($labels.ContainsKey("$prefix.group") -and $labels["$prefix.group"].Trim()) { $labels["$prefix.group"].Trim() } else { $script:UngroupedName }
            $ports = Get-PortInfo $svc $(if ($labels.ContainsKey("$prefix.url")) { $labels["$prefix.url"].Trim() } else { '' })
            $image = [string](Get-PropValue $svc 'image')
            if (-not $image -and (Get-PropValue $svc 'build')) { $image = '(built from source)' }
            $row = $script:RowIndex[$name]
            if (-not $row) {
                $row = New-Object Dcm.Row
                $row.Service = $name
                $row.StateKey = 'none'
                $row.StateText = 'Not created'
                $script:RowIndex[$name] = $row
                $script:Rows.Add($row)
                $added++
            }
            $cn = [string](Get-PropValue $svc 'container_name')
            if ($cn -and -not $row.HasContainer) { $row.ContainerName = $cn }
            $row.InCompose = $true
            $row.Group = $group
            $row.GroupSort = Get-GroupSort $group
            $row.Image = $image
            $row.Ports = $ports.Text
            $row.Url = $ports.Url
            $row.Description = if ($labels.ContainsKey("$prefix.description")) { $labels["$prefix.description"] } else { '' }
            $colour = if ($labels.ContainsKey("$prefix.color")) { $labels["$prefix.color"].Trim() } else { '' }
            $row.ColorLabel = if ($colour -and (Test-Colour $colour)) { $colour } else { '' }
            $row.IconLabel = if ($labels.ContainsKey("$prefix.icon")) { $labels["$prefix.icon"].Trim() } else { '' }
            $row.SourceLabel = if ($labels.ContainsKey("$prefix.source")) { $labels["$prefix.source"].Trim() } else { '' }
            $row.ConfigHash = if ($Hashes.ContainsKey($name)) { $Hashes[$name] } else { '' }
            Update-RowNote $row
        }
    }
    foreach ($row in @($script:Rows)) {
        if ($seen.ContainsKey($row.Service)) { continue }
        if ($row.HasContainer) {
            $row.InCompose = $false
            $row.Group = $script:OrphanName
            $row.GroupSort = Get-GroupSort $script:OrphanName
            $row.ConfigHash = ''
            Update-RowNote $row
        } else {
            [void]$script:Rows.Remove($row)
            $script:RowIndex.Remove($row.Service)
        }
    }
    $first = -not $script:ConfigLoaded
    $script:ConfigLoaded = $true
    $count = @($script:Rows | Where-Object InCompose).Count
    $msg = "Read $count services from the compose file (project '$script:ProjectName')."
    if (-not $first -and $added) { $msg += " $added new." }
    Write-Activity $msg
    # Path on one line and project on the next, so neither is cut off.
    $ui.TxtSubtitle.Text = Get-ComposeDisplay
    $ui.TxtSubtitle.ToolTip = $ui.TxtSubtitle.Text
    $ui.TxtProject.Text = "Project $script:ProjectName   ·   $count services"
    Update-EnvFileBox
    Update-Banner
    Update-Groups
    Update-View -Refilter
    Update-Icons
    Start-LocalDigestScan
    $script:LastStatusSig = ''
    $script:NextPoll = [DateTime]::MinValue   # status straight away
}

function Test-Colour([string]$Text) {
    try { [void][Windows.Media.ColorConverter]::ConvertFromString($Text); return $true } catch { return $false }   # a test: not a colour is the answer, not an error
}

# ---------------------------------------------------------------------------
# Live status (docker ps for this compose project)
# ---------------------------------------------------------------------------
$script:PsFormat = "{{.Label `"com.docker.compose.service`"}}`t{{.Label `"com.docker.compose.config-hash`"}}`t{{.State}}`t{{.Status}}`t{{.Names}}`t{{.Image}}`t{{.ID}}"

function Start-Poll {
    if ($script:PollRunning -or -not $script:ConfigLoaded -or -not $script:ProjectName) { return }
    $script:PollRunning = $true
    $script:PollProject = $script:ProjectName
    $script:PollMachine = [string]$script:Settings.Machine
    Start-DockerCall -Arguments @('ps', '-a', '--no-trunc', '--filter', "label=com.docker.compose.project=$script:ProjectName", '--format', $script:PsFormat) -OnDone {
        param($res)
        $script:PollRunning = $false
        $script:NextPoll = [DateTime]::Now.AddSeconds($(if ($window.IsVisible) { $script:Settings.RefreshSeconds } else { 30 }))
        # The machine was switched while docker ps was running: ignore this answer.
        if ($script:PollMachine -ne [string]$script:Settings.Machine) { $script:NextPoll = [DateTime]::MinValue; return }
        if ($res.ExitCode -ne 0) {
            $msg = if ($res.TimedOut) { $res.Error } else { Get-FirstLines $res.Error 2 }
            if ($script:DockerState -ne 'down') { Write-Activity "Docker isn't responding on $(Get-MachineName): $msg" }
            $script:DockerState = 'down'
            $script:RemoteError = $msg
            Update-Banner
            Update-Groups
            Set-Status $(if (Get-Machine) { "$(Get-MachineName) can't be reached." } else { "Docker isn't running." })
            return
        }
        # The compose file was switched while docker ps was running: ignore this answer.
        if (-not $script:ConfigLoaded -or $script:PollProject -ne $script:ProjectName) { $script:NextPoll = [DateTime]::MinValue; return }
        if ($script:DockerState -ne 'ok') {
            if ($script:DockerState -eq 'down') { Write-Activity "Docker is running again on $(Get-MachineName)." }
            $script:DockerState = 'ok'
            Update-Banner
        }
        Import-Status $res.Output
    }
}

function Get-StateInfo([string]$State, [string]$Status) {
    $since = ''
    switch ($State) {
        'running' {
            $since = ($Status -replace '^Up\s+', '') -replace '\s*\(.*\)\s*$', ''
            if ($Status -match '\(unhealthy\)') { return @{ Key = 'bad'; Text = 'Unhealthy'; Since = $since; Running = $true; Problem = $true } }
            if ($Status -match '\(health: starting\)') { return @{ Key = 'warn'; Text = 'Starting'; Since = $since; Running = $true; Problem = $false } }
            if ($Status -match '\(healthy\)') { return @{ Key = 'ok'; Text = 'Healthy'; Since = $since; Running = $true; Problem = $false } }
            return @{ Key = 'ok'; Text = 'Running'; Since = $since; Running = $true; Problem = $false }
        }
        'exited' {
            $code = if ($Status -match 'Exited \((-?\d+)\)') { [int]$Matches[1] } else { 0 }
            $since = $Status -replace '^Exited \(-?\d+\)\s*', ''
            # 0 = clean exit, 137/143 = stopped by docker stop. Anything else is a crash.
            if ($code -in 0, 137, 143) { return @{ Key = 'off'; Text = 'Stopped'; Since = $since; Running = $false; Problem = $false } }
            return @{ Key = 'bad'; Text = "Exited ($code)"; Since = $since; Running = $false; Problem = $true }
        }
        'restarting' { return @{ Key = 'bad'; Text = 'Restarting'; Since = ($Status -replace '^Restarting \(-?\d+\)\s*', ''); Running = $false; Problem = $true } }
        'paused'     { return @{ Key = 'warn'; Text = 'Paused'; Since = ''; Running = $true; Problem = $false } }
        'created'    { return @{ Key = 'off'; Text = 'Created'; Since = ''; Running = $false; Problem = $false } }
        'dead'       { return @{ Key = 'bad'; Text = 'Dead'; Since = ''; Running = $false; Problem = $true } }
        'removing'   { return @{ Key = 'warn'; Text = 'Removing'; Since = ''; Running = $false; Problem = $false } }
    }
    return @{ Key = 'off'; Text = $State; Since = ''; Running = $false; Problem = $false }
}

function Update-RowNote([Dcm.Row]$Row) {
    $Row.Changed = ($Row.InCompose -and $Row.HasContainer -and $Row.ConfigHash -and $Row.RunningHash -and $Row.ConfigHash -ne $Row.RunningHash)
    if (-not $Row.InCompose) { $Row.Note = 'Removed from compose file' }
    elseif ($Row.Changed) { $Row.Note = 'Changed: recreate to apply' }
    elseif ($Row.UpdateAvailable) { $Row.Note = 'Update available' }
    else { $Row.Note = '' }
}

# A short summary of docker ps output that ignores the ticking uptime text.
function Get-StatusSignature([string]$Output) {
    $parts = foreach ($line in ($Output -split "`r?`n")) {
        $f = $line.Split("`t")
        if ($f.Count -lt 7) { continue }
        $health = if ($f[3] -match '\((healthy|unhealthy|health: starting|Paused)\)') { $Matches[1] } else { '' }
        $code = if ($f[3] -match '^\w+ \((-?\d+)\)') { $Matches[1] } else { '' }
        '{0}|{1}|{2}|{3}|{4}|{5}' -f $f[0], $f[1], $f[2], $health, $code, $f[4]
    }
    return ($parts -join "`n")
}

function Import-Status([string]$Output) {
    # Most checks find nothing new. Then only the time in the status bar changes,
    # which keeps the window free for clicks. Uptime text is refreshed once a minute.
    $now = [DateTime]::Now
    $sig = Get-StatusSignature $Output
    if ($sig -eq $script:LastStatusSig -and ($now - $script:LastFullStatus).TotalSeconds -lt 60) {
        $ui.TxtStatus.Text = $ui.TxtStatus.Text -replace 'updated \d\d:\d\d:\d\d$', ('updated ' + $now.ToString('HH:mm:ss'))
        return
    }
    $script:LastStatusSig = $sig
    $script:LastFullStatus = $now
    $found = @{}
    $membership = $false
    $stateChanged = $false
    foreach ($line in ($Output -split "`r?`n")) {
        if (-not $line.Trim()) { continue }
        $f = $line.Split("`t")
        if ($f.Count -lt 7) { continue }
        $svc = $f[0]
        if (-not $svc -or $found.ContainsKey($svc)) { continue }   # one row per service (scaled services show the first)
        $found[$svc] = $true
        $row = $script:RowIndex[$svc]
        if (-not $row) {
            # A container from this project whose service isn't in the file any more.
            $row = New-Object Dcm.Row
            $row.Service = $svc
            $row.InCompose = $false
            $row.Group = $script:OrphanName
            $row.GroupSort = Get-GroupSort $script:OrphanName
            $row.Image = $f[5]
            $script:RowIndex[$svc] = $row
            $script:Rows.Add($row)
            $membership = $true
        }
        $info = Get-StateInfo $f[2] $f[3]
        if ($row.State -ne $f[2] -or $row.StateText -ne $info.Text) { $stateChanged = $true }
        $row.HasContainer = $true
        $row.ContainerName = $f[4]
        $row.RunningHash = $f[1]
        $row.State = $f[2]
        $row.StateKey = $info.Key
        $row.StateText = $info.Text
        $row.Since = $info.Since
        $row.IsRunning = $info.Running
        $row.Problem = $info.Problem
        Update-RowNote $row
    }
    foreach ($row in @($script:Rows)) {
        if ($found.ContainsKey($row.Service)) { continue }
        if (-not $row.InCompose) {
            [void]$script:Rows.Remove($row); $script:RowIndex.Remove($row.Service); $membership = $true; continue
        }
        if ($row.HasContainer -or $row.StateKey -ne 'none') { $stateChanged = $true }
        $row.HasContainer = $false
        $row.RunningHash = ''
        $row.State = ''
        $row.StateKey = 'none'
        $row.StateText = 'Not created'
        $row.Since = ''
        $row.IsRunning = $false
        $row.Problem = $false
        Update-RowNote $row
    }
    Update-Groups
    if ($membership) { Update-Icons }
    if ($membership -or ($stateChanged -and $script:StateFilter -ne 'All')) { Update-View -Refilter } else { Update-View }
    $running = @($script:Rows | Where-Object IsRunning).Count
    Set-Status ('{0} of {1} running  ·  updated {2}' -f $running, $script:Rows.Count, (Get-Date).ToString('HH:mm:ss'))
}

# ---------------------------------------------------------------------------
# Groups pane and the filtered, grouped list
# ---------------------------------------------------------------------------
$script:SelectedGroupKey = '*'
$script:StateFilter = 'All'
$script:SearchText = ''

# Which group key a row belongs to: g:<name>, ~ungrouped or ~orphans.
function Get-RowGroupKey([Dcm.Row]$Row) {
    if (-not $Row.InCompose) { return '~orphans' }
    if ($Row.Group -eq $script:UngroupedName) { return '~ungrouped' }
    return 'g:' + $Row.Group
}

function Get-GroupRows([string]$Key) {
    if ($Key -eq '*') { return @($script:Rows) }
    return @($script:Rows | Where-Object { (Get-RowGroupKey $_) -eq $Key })
}

function Update-Groups {
    $wanted = New-Object System.Collections.Generic.List[object]
    $wanted.Add(@{ Key = '*'; Name = 'All containers'; Special = $false })
    $names = @($script:Rows | Where-Object { $_.InCompose -and $_.Group -ne $script:UngroupedName } | ForEach-Object Group | Sort-Object -Unique)
    foreach ($n in $names) { $wanted.Add(@{ Key = "g:$n"; Name = $n; Special = $false }) }
    if (@($script:Rows | Where-Object { $_.InCompose -and $_.Group -eq $script:UngroupedName }).Count) { $wanted.Add(@{ Key = '~ungrouped'; Name = $script:UngroupedName; Special = $true }) }
    if (@($script:Rows | Where-Object { -not $_.InCompose }).Count) { $wanted.Add(@{ Key = '~orphans'; Name = $script:OrphanName; Special = $true }) }

    $same = ($wanted.Count -eq $script:Groups.Count)
    if ($same) { for ($i = 0; $i -lt $wanted.Count; $i++) { if ($script:Groups[$i].Key -ne $wanted[$i].Key) { $same = $false; break } } }
    if (-not $same) {
        $script:UpdatingGroups = $true
        Write-Trace 'groups list rebuilt'
        try {
            $script:Groups.Clear()
            foreach ($w in $wanted) {
                $g = New-Object Dcm.GroupEntry
                $g.Key = $w.Key; $g.Name = $w.Name; $g.Special = $w.Special
                $script:Groups.Add($g)
            }
            $sel = @($script:Groups | Where-Object Key -eq $script:SelectedGroupKey)
            if (-not $sel.Count) { $script:SelectedGroupKey = '*'; $sel = @($script:Groups[0]) }
            $ui.LstGroups.SelectedItem = $sel[0]
        } finally {
            $script:UpdatingGroups = $false
        }
    }
    # Colours: a home.color label wins, then the palette in name order.
    $labelColours = @{}
    foreach ($r in $script:Rows) {
        if ($r.InCompose -and $r.ColorLabel -and -not $labelColours.ContainsKey($r.Group)) { $labelColours[$r.Group] = $r.ColorLabel }
    }
    $colourOf = @{}
    for ($i = 0; $i -lt $names.Count; $i++) {
        $colourOf[$names[$i]] = if ($labelColours.ContainsKey($names[$i])) { $labelColours[$names[$i]] } else { $script:GroupPalette[$i % $script:GroupPalette.Count] }
    }
    $grey = $script:Pal.Off
    foreach ($g in $script:Groups) {
        $g.Color = if ($g.Key -eq '*') { $script:Pal.Accent } elseif ($g.Key.StartsWith('g:') -and $colourOf.ContainsKey($g.Name)) { $colourOf[$g.Name] } else { $grey }
    }
    foreach ($r in $script:Rows) {
        $r.GroupColor = if ($r.InCompose -and $colourOf.ContainsKey($r.Group)) { $colourOf[$r.Group] } else { $grey }
    }
    # Counts in one pass (this runs after every status check).
    $tally = @{}
    foreach ($g in $script:Groups) { $tally[$g.Key] = @{ Running = 0; Total = 0; Problem = $false } }
    if (-not $tally.ContainsKey('*')) { $tally['*'] = @{ Running = 0; Total = 0; Problem = $false } }
    foreach ($r in $script:Rows) {
        foreach ($k in '*', (Get-RowGroupKey $r)) {
            $t = $tally[$k]
            if (-not $t) { continue }
            $t.Total++
            if ($r.IsRunning) { $t.Running++ }
            if ($r.Problem) { $t.Problem = $true }
        }
    }
    foreach ($g in $script:Groups) {
        $t = $tally[$g.Key]
        $g.Counts = '{0}/{1}' -f $t.Running, $t.Total
        $g.Problem = $t.Problem
    }
    Update-GroupBar
}

function Update-GroupBar {
    $key = $script:SelectedGroupKey
    $entry = @($script:Groups | Where-Object Key -eq $key)
    $name = if ($entry.Count) { $entry[0].Name } else { 'All containers' }
    $rows = Get-GroupRows $key
    $running = @($rows | Where-Object IsRunning).Count
    $problems = @($rows | Where-Object Problem).Count
    $changed = @($rows | Where-Object Changed).Count
    $updates = @($rows | Where-Object UpdateAvailable).Count
    $ui.TxtGroupName.Text = $name
    if (-not $script:ComposePath) { $ui.TxtGroupInfo.Text = 'No compose file chosen yet.' }
    elseif ($key -eq '~orphans') { $ui.TxtGroupInfo.Text = "$($rows.Count) container(s) left over from services that were taken out of the compose file." }
    else {
        $info = '{0} running, {1} stopped' -f $running, ($rows.Count - $running)
        if ($problems) { $info += ", $problems need a look" }
        if ($changed) { $info += ", $changed changed in the compose file" }
        if ($updates) { $info += ", $updates with a newer image" }
        $ui.TxtGroupInfo.Text = $info
    }
    $isOrphans = ($key -eq '~orphans')
    $all = ($key -eq '*')
    $ui.BtnGroupStart.Content = if ($all) { 'Start all' } else { 'Start group' }
    $ui.BtnGroupStop.Content = if ($all) { 'Stop all' } else { 'Stop group' }
    $ui.BtnGroupUpdate.Content = if ($all) { 'Update all' } else { 'Update group' }
    foreach ($b in $ui.BtnGroupStart, $ui.BtnGroupUpdate) { $b.Visibility = if ($isOrphans) { 'Collapsed' } else { 'Visible' }; $b.IsEnabled = ($rows.Count -gt 0) }
    $ui.BtnGroupStop.IsEnabled = ($running -gt 0)
    $ui.BtnRemoveOrphans.Visibility = if ($isOrphans) { 'Visible' } else { 'Collapsed' }
    $ungrouped = @($script:Rows | Where-Object { $_.InCompose -and $_.Group -eq $script:UngroupedName }).Count
    $ui.BtnAutoGroup.Content = "Group automatically ($ungrouped)..."
    $ui.BtnAutoGroup.Visibility = if ($ungrouped -and -not $isOrphans) { 'Visible' } else { 'Collapsed' }
    $allChanged = @($script:Rows | Where-Object Changed).Count
    if ($allChanged) {
        $ui.BtnApply.Content = "Apply changes ($allChanged)"
        $ui.BtnApply.Visibility = 'Visible'
    } else {
        $ui.BtnApply.Visibility = 'Collapsed'
    }
}

$script:View = [Windows.Data.CollectionViewSource]::GetDefaultView($script:Rows)
$script:View.SortDescriptions.Add((New-Object ComponentModel.SortDescription('GroupSort', 'Ascending')))
$script:View.SortDescriptions.Add((New-Object ComponentModel.SortDescription('Service', 'Ascending')))
$script:View.Filter = [Predicate[object]] {
    param($r)
    $key = $script:SelectedGroupKey
    if ($key -ne '*' -and (Get-RowGroupKey $r) -ne $key) { return $false }
    switch ($script:StateFilter) {
        'Running'  { if (-not $r.IsRunning) { return $false } }
        'Stopped'  { if ($r.IsRunning) { return $false } }
        'Problems' { if (-not $r.Problem) { return $false } }
        'Changed'  { if (-not $r.Changed) { return $false } }
        'Updates available' { if (-not $r.UpdateAvailable) { return $false } }
    }
    $q = $script:SearchText
    if ($q) {
        $hay = '{0} {1} {2} {3} {4} {5}' -f $r.Service, $r.Image, $r.Group, $r.Ports, $r.StateText, $r.Description
        if ($hay.IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -lt 0) { return $false }
    }
    return $true
}
$script:GroupDescription = New-Object Windows.Data.PropertyGroupDescription('Group')

function Update-View([switch]$Refilter) {
    $wantGroups = ($script:SelectedGroupKey -eq '*')
    $hasGroups = ($script:View.GroupDescriptions.Count -gt 0)
    if ($wantGroups -ne $hasGroups) {
        if ($wantGroups) { $script:View.GroupDescriptions.Add($script:GroupDescription) } else { $script:View.GroupDescriptions.Clear() }
        $Refilter = $true
    }
    if ($Refilter) {
        $list = Get-ListControl
        $keep = @($list.SelectedItems)
        Write-Trace "view refresh (group $script:SelectedGroupKey, keeping $($keep.Count) selected)"
        $script:View.Refresh()
        foreach ($r in $keep) { if ($script:Rows.Contains($r) -and $script:View.Contains($r)) { [void]$list.SelectedItems.Add($r) } }
    }
    $shown = @($script:View).Count
    if (-not $script:ComposePath) {
        $ui.TxtEmpty.Text = 'Choose a docker-compose.yml to see its containers here.'
        $ui.TxtEmpty.Visibility = 'Visible'
    } elseif (-not $script:ConfigLoaded) {
        $ui.TxtEmpty.Text = if ($script:ConfigError) { 'The compose file could not be read. See the message at the top.' } else { 'Reading the compose file...' }
        $ui.TxtEmpty.Visibility = 'Visible'
    } elseif ($shown -eq 0) {
        $ui.TxtEmpty.Text = 'Nothing matches the search or filter.'
        $ui.TxtEmpty.Visibility = 'Visible'
    } else {
        $ui.TxtEmpty.Visibility = 'Collapsed'
    }
    Update-SelectionButtons
}

# The list or the cards, whichever is showing.
function Get-ListControl { if ($script:Settings.ViewMode -eq 'Cards') { return $ui.Cards } return $ui.Grid }

function Get-SelectedRows { return @((Get-ListControl).SelectedItems | Where-Object { $_ -is [Dcm.Row] }) }

function Set-ViewMode([string]$Mode) {
    $cards = ($Mode -eq 'Cards')
    $to = if ($cards) { $ui.Cards } else { $ui.Grid }
    $other = if ($cards) { $ui.Grid } else { $ui.Cards }
    $keep = @($other.SelectedItems) + @($to.SelectedItems)
    $script:Settings.ViewMode = if ($cards) { 'Cards' } else { 'List' }
    $ui.BtnView.Content = if ($cards) { 'List' } else { 'Cards' }
    $ui.BtnView.Tag = [string][char]$(if ($cards) { 0xE8FD } else { 0xF0E2 })
    # Only the one on show is bound to the list, so the hidden one costs nothing.
    $other.ContextMenu = $null
    $other.ItemsSource = $null
    $other.Visibility = 'Collapsed'
    if (-not [object]::ReferenceEquals($to.ItemsSource, $script:View)) { $to.ItemsSource = $script:View }
    $to.ContextMenu = $ui.RowMenu
    $to.Visibility = 'Visible'
    foreach ($r in $keep) { if ($script:View.Contains($r) -and -not $to.SelectedItems.Contains($r)) { [void]$to.SelectedItems.Add($r) } }
    Update-SelectionButtons
}

function Update-SelectionButtons {
    $sel = Get-SelectedRows
    $any = ($sel.Count -gt 0)
    $inCompose = @($sel | Where-Object InCompose).Count
    $withContainer = @($sel | Where-Object HasContainer).Count
    $ui.BtnStart.IsEnabled = $any
    $ui.BtnStop.IsEnabled = (@($sel | Where-Object IsRunning).Count -gt 0)
    $ui.BtnRestart.IsEnabled = ($withContainer -gt 0)
    $ui.BtnUpdate.IsEnabled = ($inCompose -gt 0)
    $ui.BtnConfigure.IsEnabled = ($sel.Count -eq 1 -and $sel[0].InCompose)
    $ui.BtnLogs.IsEnabled = ($sel.Count -eq 1 -and $sel[0].HasContainer)
    $ui.BtnOpen.IsEnabled = ($sel.Count -eq 1 -and $sel[0].HasUrl)
    $ui.BtnSource.IsEnabled = ($sel.Count -eq 1)
    $ui.BtnSource.ToolTip = Get-SourceHint $(if ($sel.Count -eq 1) { $sel[0] } else { $null })
}

