# ---------------------------------------------------------------------------
# Activity log, status bar and banner
# ---------------------------------------------------------------------------
$script:LogLimit = 400000
function Write-Activity([string]$Text, [switch]$Plain) {
    if (-not $ui -or -not $ui.TxtLog) { return }
    $line = if ($Plain) { $Text } else { '[{0}] {1}' -f (Get-Date).ToString('HH:mm:ss'), $Text }
    $box = $ui.TxtLog
    $atEnd = ($box.VerticalOffset + $box.ViewportHeight) -ge ($box.ExtentHeight - 4)
    $box.AppendText($line + "`r`n")
    if ($box.Text.Length -gt $script:LogLimit) { $box.Text = $box.Text.Substring($box.Text.Length - [int]($script:LogLimit * 0.75)) }
    if ($atEnd) { $box.ScrollToEnd() }
}

function Set-Status([string]$Text) { $ui.TxtStatus.Text = $Text }

# Set DCM_TRACE=1 before starting the app to log what the list is doing.
$script:Trace = [bool]$env:DCM_TRACE
function Write-Trace([string]$Text) { if ($script:Trace) { Write-Activity "trace: $Text" } }

# Kind: info | warn | error. Action: $null or @{ Text; Glyph; Click = scriptblock }
function Show-Banner {
    param([string]$Kind, [string]$Text, [hashtable]$Action)
    $p = $script:Pal
    $colours = @{ info = @($p.InfoBg, $p.InfoEdge, [char]0xE946); warn = @($p.WarnBg, $p.WarnEdge, [char]0xE7BA); error = @($p.ErrorBg, $p.ErrorEdge, [char]0xEA39) }
    $c = $colours[$Kind]
    $ui.Banner.Background = [Windows.Media.BrushConverter]::new().ConvertFromString($c[0])
    $ui.Banner.BorderBrush = [Windows.Media.BrushConverter]::new().ConvertFromString($c[1])
    $ui.BannerGlyph.Text = [string]$c[2]
    $ui.BannerText.Text = $Text
    $script:BannerClick = $null
    if ($Action) {
        $ui.BannerAction.Content = $Action.Text
        $ui.BannerAction.Tag = $Action.Glyph
        $script:BannerClick = $Action.Click
        $ui.BannerAction.Visibility = 'Visible'
    } else {
        $ui.BannerAction.Visibility = 'Collapsed'
    }
    $ui.Banner.Visibility = 'Visible'
}

function Hide-Banner { $ui.Banner.Visibility = 'Collapsed'; $script:BannerKind = '' }

# A master folder holds Env_ templates and no .env, for example the folder whose files are copied to
# each machine (where one Env_ file is renamed to .env). It never needs a .env of its own, so the app
# doesn't ask for one, make one or warn that it's missing.
function Test-MasterFolder([string]$Dir = $script:ComposeDir) {
    if (-not $Dir -or (Test-Path -LiteralPath (Join-Path $Dir '.env'))) { return $false }
    return (@(Get-ChildItem -LiteralPath $Dir -Filter 'Env_*' -File -ErrorAction SilentlyContinue).Count -gt 0)
}

# Why .env values can't be changed from this PC, or '' when they can. They can when the picked
# machine gets an Env_ file (it's saved there and Send copies it), or on This PC in a folder with
# a real .env. A machine that keeps its own .env never gets one from here, and a master folder has none.
function Get-NoEnvTargetReason {
    $m = Get-Machine
    if ($m -and $m.EnvFile) { return '' }
    if ($m) { return "$($m.Name) keeps its own .env (Send doesn't copy one there), so its .env values can't be changed from here. Missing .env values adds new ones to it." }
    if (Test-MasterFolder) { return "This is a master folder (Env_ templates, no .env), so .env values can't be changed here. Pick a machine that gets an Env_ file, or open the compose file in the folder that has the real .env." }
    return ''
}

function Test-NoEnvTarget { return [bool](Get-NoEnvTargetReason) }

# The Env_ file This PC reads a master folder's variables from: Env_Windows if there is one, otherwise
# the first Env_ file by name. '' when the folder isn't a master folder. Only read, never copied to .env.
function Get-MasterEnvFile([string]$Dir = $script:ComposeDir) {
    if (-not (Test-MasterFolder $Dir)) { return '' }
    $t = @(Get-ChildItem -LiteralPath $Dir -Filter 'Env_*' -File -ErrorAction SilentlyContinue | Sort-Object Name)
    $win = @($t | Where-Object Name -eq 'Env_Windows')
    return $(if ($win.Count) { $win[0].FullName } else { $t[0].FullName })
}

# One place decides which banner shows, most important first.
function Update-Banner {
    $m = Get-Machine
    if ($m -and $script:ComposePath -and (Test-Path -LiteralPath $script:ComposePath)) {
        if (-not (Find-Ssh)) {
            Show-Banner -Kind error -Text "ssh.exe wasn't found, so $($m.Name) can't be reached. Turn on the OpenSSH Client in Windows Settings > System > Optional features."
            return
        }
        if ($script:DockerState -eq 'down') {
            $why = if ($script:RemoteError -like "Can't reach *") { "$script:RemoteError The status below may be out of date." } else { "$($m.Name) can't be reached over SSH, or Docker isn't running there, so the status below may be out of date. $script:RemoteError" }
            Show-Banner -Kind warn -Text $why `
                -Action @{ Text = 'Machines...'; Glyph = [string][char]0xE713; Click = { Show-Machines } }
            return
        }
        if ($script:ConfigError -and $script:ConfigTimedOut) {
            Show-Banner -Kind warn -Text ($script:ConfigError + ' The list shows the last version that worked.') `
                -Action @{ Text = 'Machines...'; Glyph = [string][char]0xE713; Click = { Show-Machines } }
            return
        }
        if ($script:ConfigError) {
            Show-Banner -Kind error -Text ("$($m.Name) couldn't read its compose file, so the list shows the last version that worked. Docker says: " + $script:ConfigError + " Send to machine copies the compose file and .env there.") `
                -Action @{ Text = 'Send to machine...'; Glyph = [string][char]0xE898; Click = { Invoke-SendToMachine } }
            return
        }
        $em = $script:EnvMissing
        if ($em -and $em.Machine -eq $m.Name -and $em.Names.Count) {
            $names = (@($em.Names | Select-Object -First 4) -join ', ') + $(if ($em.Names.Count -gt 4) { ' and {0} more' -f ($em.Names.Count - 4) } else { '' })
            Show-Banner -Kind warn -Text ("The compose file on $($m.Name) uses variables its .env doesn't set, so they're empty: $names.") `
                -Action @{ Text = 'Add values...'; Glyph = [string][char]0xE710; Click = { Show-MissingEnv } }
            return
        }
        Hide-Banner
        return
    }
    if ($script:DockerState -eq 'missing') {
        Show-Banner -Kind error -Text "Docker isn't installed (docker.exe wasn't found). Install Docker Desktop, then press Try again."
        return
    }
    if (-not $script:ComposePath) {
        Show-Banner -Kind info -Text 'Choose the docker-compose.yml you want to manage. You can switch between compose files later from the list at the top.' `
            -Action @{ Text = 'Choose compose file...'; Glyph = [string][char]0xE8E5; Click = { Select-ComposeFile } }
        return
    }
    if (-not (Test-Path -LiteralPath $script:ComposePath)) {
        Show-Banner -Kind error -Text "The compose file isn't there any more: $script:ComposePath" `
            -Action @{ Text = 'Choose compose file...'; Glyph = [string][char]0xE8E5; Click = { Select-ComposeFile } }
        return
    }
    if ($script:DockerState -eq 'down') {
        $desktop = Find-DockerDesktop
        $action = if ($desktop) { @{ Text = 'Start Docker Desktop'; Glyph = [string][char]0xE768; Click = { Start-DockerDesktop } } } else { $null }
        Show-Banner -Kind warn -Text "Docker isn't running, so the status below may be out of date. Start Docker, and the list catches up on its own." -Action $action
        return
    }
    if ($script:ConfigError) {
        $extra = if (Test-MasterFolder) { " This is a master folder (Env_ templates, no .env), so on This PC its variables are read from $([IO.Path]::GetFileName((Get-MasterEnvFile)))." } else { '' }
        Show-Banner -Kind error -Text ("The compose file has a problem, so the list shows the last version that worked. Docker says: " + $script:ConfigError + $extra) `
            -Action @{ Text = 'Edit compose file'; Glyph = [string][char]0xE70F; Click = { Open-InEditor $script:ComposePath } }
        return
    }
    Hide-Banner
}

function Start-DockerDesktop {
    $desktop = Find-DockerDesktop
    if (-not $desktop) { return }
    try {
        Start-Process -FilePath $desktop
        Write-Activity 'Starting Docker Desktop...'
        Set-Status 'Starting Docker Desktop. This can take a minute.'
    } catch {
        Write-Activity "Couldn't start Docker Desktop: $($_.Exception.Message)"
    }
}

function Open-InEditor([string]$Path, [int]$Line = 0) {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) {
        [void]$script:MsgBox.InvokeReturnAsIs($window, "There's no file at $Path yet.", $script:AppName, 'OK', 'Information')
        return
    }
    $editor = Resolve-EditorPath $script:Settings.Editor
    try {
        if ($editor -and (Test-Path -LiteralPath $editor -PathType Leaf)) {
            $exe = [IO.Path]::GetFileName($editor).ToLowerInvariant()
            $editorArgs = "`"$Path`""
            if ($Line -gt 0) {
                if ($exe -eq 'code.exe' -or $exe -eq 'code - insiders.exe' -or $exe -eq 'vscodium.exe') { $editorArgs = "-g `"$($Path):$Line`"" }
                elseif ($exe -eq 'notepad++.exe') { $editorArgs = "-n$Line `"$Path`"" }
                elseif ($exe -eq 'sublime_text.exe' -or $exe -eq 'subl.exe') { $editorArgs = "`"$($Path):$Line`"" }
            }
            Start-Process -FilePath $editor -ArgumentList $editorArgs
        }
        else { Start-Process -FilePath 'notepad.exe' -ArgumentList "`"$Path`"" }
    } catch {
        [void]$script:MsgBox.InvokeReturnAsIs($window, "Couldn't open the editor: $($_.Exception.Message)", $script:AppName, 'OK', 'Error')
    }
}

# ---------------------------------------------------------------------------
# Compose file check. Reads the file as text (no Docker needed, so it also works
# when Docker rejects the file) and reports spacing, ${...} variables, ports,
# names, depends_on, folders, groups, image versions and passwords in the file.
# ---------------------------------------------------------------------------
$script:KnownServiceKeys = @{}
foreach ($k in ('image container_name restart ports volumes environment env_file labels depends_on networks command entrypoint ' +
        'devices cap_add cap_drop extra_hosts dns dns_opt dns_search healthcheck deploy build user working_dir hostname domainname ' +
        'privileged security_opt shm_size tmpfs ulimits logging network_mode stdin_open tty init read_only mem_limit ' +
        'mem_reservation memswap_limit mem_swappiness cpus cpu_shares cpu_count cpu_percent cpu_period cpu_quota cpu_rt_runtime ' +
        'cpu_rt_period cpuset platform pull_policy profiles expose links external_links sysctls group_add stop_grace_period ' +
        'stop_signal ipc pid runtime device_cgroup_rules gpus mac_address oom_score_adj oom_kill_disable pids_limit userns_mode ' +
        'cgroup cgroup_parent configs secrets blkio_config storage_opt isolation credential_spec annotations attach develop ' +
        'label_file post_start pre_stop scale volumes_from extends use_api_socket models provider uts').Split(' ')) {
    $script:KnownServiceKeys[$k] = $true
}
# Settings whose contents are a plain list or name=value pairs, so a service
# setting indented inside one of them is a spacing mistake.
$script:FlatKeys = @{}
foreach ($k in 'environment labels ports volumes depends_on env_file command entrypoint devices cap_add cap_drop extra_hosts dns tmpfs expose links security_opt group_add profiles sysctls'.Split(' ')) {
    $script:FlatKeys[$k] = $true
}

function Read-EnvFile([string]$Path) {
    $vars = @{}
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $null }
    foreach ($l in [IO.File]::ReadAllLines($Path)) {
        if ($l -match '^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$') {
            $v = $Matches[2].Trim()
            if ($v.Length -ge 2 -and $v[0] -eq $v[-1] -and ($v[0] -eq '"' -or $v[0] -eq "'")) { $v = $v.Substring(1, $v.Length - 2) }
            $vars[$Matches[1]] = $v
        }
    }
    return $vars
}

function Resolve-ComposeVars([string]$Text, [hashtable]$Vars) {
    $script:CheckVars = $Vars
    return [regex]::Replace($Text, '\$\{([A-Za-z_][A-Za-z0-9_]*)(:?[-?][^}]*)?\}|\$([A-Za-z_][A-Za-z0-9_]*)', {
            param($m)
            $n = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[3].Value }
            if ($script:CheckVars -and $script:CheckVars.ContainsKey($n)) { return $script:CheckVars[$n] }
            $e = [Environment]::GetEnvironmentVariable($n)
            if ($null -ne $e) { return $e }
            if ($m.Groups[2].Success) { return ($m.Groups[2].Value -replace '^:?[-?]', '') }
            return ''
        })
}

function Remove-YamlComment([string]$Text) {
    $q = [char]0
    for ($i = 0; $i -lt $Text.Length; $i++) {
        $c = $Text[$i]
        if ($q -ne [char]0) { if ($c -eq $q) { $q = [char]0 } }
        elseif ($c -eq '"' -or $c -eq "'") { $q = $c }
        elseif ($c -eq '#' -and ($i -eq 0 -or $Text[$i - 1] -eq ' ')) { return $Text.Substring(0, $i).TrimEnd() }
    }
    return $Text
}

function Get-Unquoted([string]$Text) {
    $t = $Text.Trim()
    if ($t.Length -ge 2 -and $t[0] -eq $t[-1] -and ($t[0] -eq '"' -or $t[0] -eq "'")) { return $t.Substring(1, $t.Length - 2) }
    return $t
}

function New-ServiceInfo([string]$Name, [int]$Line) {
    return @{
        Name = $Name; Line = $Line; Image = $null; ImageLine = 0; ContainerName = $null; NameLine = 0; Build = $false
        Ports = New-Object System.Collections.ArrayList; Deps = New-Object System.Collections.ArrayList
        Volumes = New-Object System.Collections.ArrayList; Labels = @{}
    }
}

function Test-ComposeFile([string]$Path, [string]$Prefix = 'home') {
    $found = New-Object System.Collections.Generic.List[Dcm.Finding]
    $add = {
        param([string]$Sev, [int]$Ln, [string]$Svc, [string]$Check, [string]$Msg)
        $f = New-Object Dcm.Finding
        $f.Severity = $Sev; $f.Line = $Ln; $f.Service = $Svc; $f.Check = $Check; $f.Message = $Msg
        $found.Add($f)
    }
    $envPath = Join-Path (Split-Path -Parent $Path) '.env'
    $vars = Read-EnvFile $envPath
    $hasEnv = $null -ne $vars
    if (-not $hasEnv) { $vars = @{} }
    # A master folder has no .env, so its variables are checked against each Env_ template instead.
    $templates = [ordered]@{}
    if (-not $hasEnv -and (Test-MasterFolder (Split-Path -Parent $Path))) {
        foreach ($t in @(Get-ChildItem -LiteralPath (Split-Path -Parent $Path) -Filter 'Env_*' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
            $tv = Read-EnvFile $t.FullName
            $templates[$t.Name] = if ($tv) { $tv } else { @{} }
        }
    }
    $templateSeen = @{}
    $groupLabel = "$Prefix.group"
    $lines = [IO.File]::ReadAllLines($Path)

    $all = New-Object System.Collections.ArrayList      # every service block, duplicates too
    $byName = @{}
    $svc = ''; $info = $null
    $inServices = $false; $servicesIndent = -1; $keyIndent = -1; $curKey = ''
    $seenKeys = @{}
    $stack = New-Object System.Collections.ArrayList    # @(indent, key)

    for ($n = 0; $n -lt $lines.Length; $n++) {
        $i = $n + 1
        $raw = $lines[$n]
        if ($raw.Trim() -eq '') { continue }
        $lead = ([regex]::Match($raw, '^[ \t]*')).Value
        if ($lead.Contains("`t")) {
            & $add 'Error' $i $svc 'Spacing' 'Tab used for indenting. YAML only allows spaces here.'
            continue
        }
        $isComment = $raw.TrimStart().StartsWith('#')
        if ($raw.Contains("`t") -and -not $isComment) {
            & $add 'Warning' $i $svc 'Spacing' 'Tab in the line. Use spaces so every tool reads it the same way.'
        }
        if ($raw -ne $raw.TrimEnd()) { & $add 'Info' $i $svc 'Spacing' 'Spaces at the end of the line.' }
        if ($isComment) { continue }
        $line = Remove-YamlComment ($raw.Replace("`t", '  ').TrimEnd())
        if ($line.Trim() -eq '') { continue }
        $ind = $line.Length - $line.TrimStart(' ').Length
        $body = $line.Trim()
        if ($ind % 2 -eq 1) {
            & $add 'Warning' $i $svc 'Spacing' ("Indented by {0} spaces, not a multiple of 2. Check it lines up with the lines around it." -f $ind)
        }

        # --- ${...} variables ---
        foreach ($m in [regex]::Matches($body, '\$\{([^}]*)(\}|$)')) {
            $inner = $m.Groups[1].Value
            if ($m.Groups[2].Value -eq '') { & $add 'Error' $i $svc 'Variables' ("'`${{{0}' has no closing '}}'." -f $inner) }
            elseif ($inner.Trim() -eq '') { & $add 'Error' $i $svc 'Variables' "Empty '`${}'." }
            elseif ($inner -notmatch '^[A-Za-z_][A-Za-z0-9_]*(:?[-?+].*)?$') { & $add 'Error' $i $svc 'Variables' ("'`${{{0}}}' isn't a valid variable name." -f $inner) }
        }
        foreach ($m in [regex]::Matches($body, '(?<![\$\{\w])\$([A-Za-z_][A-Za-z0-9_]*)\}')) {
            & $add 'Error' $i $svc 'Variables' ("'`${0}}}' is missing its opening '{{'. Did you mean '`${{{0}}}'?" -f $m.Groups[1].Value)
        }
        foreach ($m in [regex]::Matches($body, '(?<![\$\w])\{([A-Z_][A-Z0-9_]*)\}')) {
            & $add 'Error' $i $svc 'Variables' ("'{{{0}}}' is missing its '`$'. Did you mean '`${{{0}}}'?" -f $m.Groups[1].Value)
        }
        if ($hasEnv) {
            foreach ($m in [regex]::Matches($body, '(?<!\$)\$\{([A-Za-z_][A-Za-z0-9_]*)(:?[-?+][^}]*)?\}|(?<!\$)\$([A-Za-z_][A-Za-z0-9_]*)')) {
                $vn = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[3].Value }
                if (-not $m.Groups[2].Success -and -not $vars.ContainsKey($vn) -and $null -eq [Environment]::GetEnvironmentVariable($vn)) {
                    & $add 'Warning' $i $svc 'Variables' ("'{0}' isn't set in .env, so it becomes empty." -f $vn)
                }
            }
        } elseif ($templates.Count) {
            foreach ($m in [regex]::Matches($body, '(?<!\$)\$\{([A-Za-z_][A-Za-z0-9_]*)(:?[-?+][^}]*)?\}|(?<!\$)\$([A-Za-z_][A-Za-z0-9_]*)')) {
                $vn = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[3].Value }
                if ($m.Groups[2].Success -or $templateSeen.ContainsKey($vn)) { continue }
                $templateSeen[$vn] = $true
                $lacking = @($templates.Keys | Where-Object { -not $templates[$_].ContainsKey($vn) })
                if ($lacking.Count -eq $templates.Count) {
                    & $add 'Warning' $i $svc 'Variables' ("'{0}' isn't in any Env_ template, so it's empty on every machine that gets its .env from one." -f $vn)
                } elseif ($lacking.Count) {
                    & $add 'Warning' $i $svc 'Variables' ("'{0}' isn't set in {1}, so it's empty on the machine that gets its .env from it." -f $vn, ($lacking -join ', '))
                }
            }
        }

        # --- missing space after '-' or ':' ---
        if ($body -match '^-[^\s-]') { & $add 'Warning' $i $svc 'Spacing' "No space after '-'. YAML reads this as text, not a list item." }
        $km = [regex]::Match($body, '^(-\s+)?([A-Za-z_][\w.\-]*):(\S)')
        if ($km.Success -and $body -notmatch '^(-\s+)?[A-Za-z_][\w.\-]*:\d' -and $km.Groups[3].Value -ne '/') {
            $insideList = $script:FlatKeys.ContainsKey($curKey) -and $ind -gt $keyIndent
            if (-not $km.Groups[1].Success -and -not $insideList) {
                & $add 'Warning' $i $svc 'Spacing' ("No space after '{0}:'. YAML reads the whole line as text." -f $km.Groups[2].Value)
            }
        }

        # --- structure ---
        $m = [regex]::Match($body, '^(-\s+)?([^\s:#][^:#]*?|"[^"]*"|''[^'']*''):(\s|$)')
        $isKey = $m.Success -and -not $m.Groups[1].Success
        $key = if ($isKey) { Get-Unquoted $m.Groups[2].Value } else { '' }
        while ($stack.Count -and $stack[$stack.Count - 1][0] -ge $ind) { $stack.RemoveAt($stack.Count - 1) }
        $parent = if ($stack.Count) { $stack[$stack.Count - 1][1] } else { '' }
        if ($ind -eq 0) {
            $inServices = $key -eq 'services'
            $svc = ''; $info = $null; $curKey = ''
            if ($isKey) { [void]$stack.Add(@($ind, $key)) }
            continue
        }
        if (-not $inServices) { if ($isKey) { [void]$stack.Add(@($ind, $key)) }; continue }
        if ($servicesIndent -lt 0 -and $isKey) { $servicesIndent = $ind }
        if ($isKey -and $ind -eq $servicesIndent) {
            $svc = $key; $keyIndent = -1; $curKey = ''; $seenKeys = @{}
            if ($byName.ContainsKey($svc)) {
                & $add 'Error' $i $svc 'Services' ("Service '{0}' is defined twice (first on line {1})." -f $svc, $byName[$svc].Line)
            }
            $info = New-ServiceInfo $svc $i
            [void]$all.Add($info)
            if (-not $byName.ContainsKey($svc)) { $byName[$svc] = $info }
            [void]$stack.Add(@($ind, $key))
            continue
        }
        if ($ind -lt $servicesIndent) {
            if ($isKey) { & $add 'Error' $i $svc 'Spacing' ("'{0}:' is indented less than the services. Check its spacing." -f $key) }
            continue
        }
        if (-not $info) { continue }
        if ($keyIndent -lt 0 -and $isKey) { $keyIndent = $ind }
        if ($keyIndent -ge 0 -and $ind -lt $keyIndent) {
            & $add 'Error' $i $svc 'Spacing' ("Indented less than the other settings of '{0}'." -f $svc)
        }
        if ($isKey -and $ind -eq $keyIndent) {
            $curKey = $key
            if ($seenKeys.ContainsKey($key)) {
                & $add 'Error' $i $svc 'Services' ("'{0}:' appears twice in '{1}' (also line {2}). Only the last one counts." -f $key, $svc, $seenKeys[$key])
            }
            $seenKeys[$key] = $i
            $val = Get-Unquoted $body.Substring($m.Length)
            switch ($key) {
                'image' { $info.Image = $val; $info.ImageLine = $i }
                'container_name' { $info.ContainerName = $val; $info.NameLine = $i }
                'build' { $info.Build = $true }
                default {
                    if (-not $script:KnownServiceKeys.ContainsKey($key) -and -not $key.StartsWith('x-')) {
                        & $add 'Warning' $i $svc 'Services' ("'{0}:' isn't a setting Docker Compose knows. Check the spelling." -f $key)
                    }
                }
            }
            [void]$stack.Add(@($ind, $key))
            continue
        }
        if ($isKey -and $ind -gt $keyIndent -and $script:KnownServiceKeys.ContainsKey($key) -and $script:FlatKeys.ContainsKey($parent) -and $key -ne 'environment') {
            & $add 'Error' $i $svc 'Spacing' ("'{0}:' is indented under '{1}:', so Docker treats it as part of {1}. Line it up with '{1}:'." -f $key, $parent)
        }
        if ($isKey) { [void]$stack.Add(@($ind, $key)) }

        # --- collect what the later checks need ---
        $item = $null
        $lm = [regex]::Match($body, '^-\s*(.*)$')
        if ($lm.Success) { $item = Get-Unquoted $lm.Groups[1].Value }
        switch ($curKey) {
            'ports' {
                if ($null -ne $item -and $item -notmatch '^(target|published|protocol|mode|host_ip|name|app_protocol)\s*:') { [void]$info.Ports.Add(@($item, $i)) }
                if ($body -match '^(-\s+)?published\s*:\s*(.+)$') { [void]$info.Ports.Add(@(((Get-Unquoted $Matches[2]) + ':0'), $i)) }
            }
            'depends_on' {
                if ($null -ne $item) { [void]$info.Deps.Add(@($item, $i)) }
                elseif ($isKey -and $ind -eq $keyIndent + 2) { [void]$info.Deps.Add(@($key, $i)) }
            }
            'volumes' {
                if ($null -ne $item -and $item.Contains(':')) { [void]$info.Volumes.Add(@($item, $i)) }
                if ($body -match '^(-\s+)?source\s*:\s*(.+)$') { [void]$info.Volumes.Add(@(((Get-Unquoted $Matches[2]) + ':/x'), $i)) }
            }
            'labels' {
                if ($null -ne $item) { $info.Labels[$item.Split('=')[0].Trim()] = $true }
                elseif ($isKey) { $info.Labels[$key] = $true }
            }
            'environment' {
                $ev = $null
                if ($null -ne $item -and $item.Contains('=')) { $ev = $item.Split('=', 2) }
                elseif ($isKey -and $ind -gt $keyIndent) { $ev = @($key, (Get-Unquoted $body.Substring($m.Length))) }
                if ($ev) {
                    $evName = $ev[0].Trim(); $evValue = $ev[1].Trim()
                    if ($evName -match '(PASSWORD|PASSWD|_PASS$|^PASS$|SECRET|TOKEN|API_?KEY|PRIVATE_KEY|CLAIM)' -and $evValue -and
                        -not $evValue.Contains('$') -and @('true', 'false', '0', '1', 'none', 'off', 'on') -notcontains $evValue.ToLower()) {
                        & $add 'Info' $i $svc 'Passwords' ("'{0}' has its value written in the file. Consider moving it to .env." -f $evName)
                    }
                }
            }
        }
    }

    # --- checks across services ---
    $ports = @{}; $names = @{}
    $composeDir = Split-Path -Parent $Path
    foreach ($s in $all) {
        $name = $s.Name
        if (-not $s.Image -and -not $s.Build) { & $add 'Error' $s.Line $name 'Services' ("'{0}' has no image: (and no build:)." -f $name) }
        if ($s.Image -and -not $s.Build) {
            $img = Resolve-ComposeVars $s.Image $vars
            $last = $img.Split('/')[-1]
            if (-not $img.Contains('@') -and (-not $last.Contains(':') -or $last.EndsWith(':latest'))) {
                & $add 'Info' $s.ImageLine $name 'Images' ("'{0}' has no fixed version, so Update always takes the newest." -f $s.Image)
            }
        }
        if ($s.ContainerName) {
            $c = $s.ContainerName
            if ($names.ContainsKey($c)) {
                & $add 'Error' $s.NameLine $name 'Services' ("container_name '{0}' is also used by '{1}' (line {2})." -f $c, $names[$c][0], $names[$c][1])
            } else { $names[$c] = @($name, $s.NameLine) }
        }
        foreach ($d in $s.Deps) {
            if (-not $byName.ContainsKey($d[0])) { & $add 'Error' $d[1] $name 'Services' ("depends_on names '{0}', but there's no service called that." -f $d[0]) }
        }
        if (-not $s.Labels.ContainsKey($groupLabel)) {
            & $add 'Info' $s.Line $name 'Groups' ("'{0}' has no {1} label, so it's listed under Ungrouped." -f $name, $groupLabel)
        }
        foreach ($p in $s.Ports) {
            $r = Resolve-ComposeVars $p[0] $vars
            $proto = 'tcp'
            $slash = $r.LastIndexOf('/')
            if ($slash -ge 0) { $proto = $r.Substring($slash + 1); $r = $r.Substring(0, $slash) }
            $parts = $r.Split(':')
            if ($parts.Length -lt 2) { continue }
            $hostPart = $parts[$parts.Length - 2]
            $ip = if ($parts.Length -ge 3) { $parts[$parts.Length - 3] } else { '0.0.0.0' }
            if (-not $hostPart) { continue }
            $range = $hostPart.Split('-')
            $lo = 0; $hi = 0
            if (-not [int]::TryParse($range[0], [ref]$lo) -or -not [int]::TryParse($range[-1], [ref]$hi)) {
                & $add 'Warning' $p[1] $name 'Ports' ("Port '{0}' doesn't look like host:container." -f $p[0]); continue
            }
            if ($hi - $lo -gt 1000) { $hi = $lo + 1000 }
            for ($hp = $lo; $hp -le $hi; $hp++) {
                $k = '{0}|{1}|{2}' -f $ip, $hp, $proto
                if ($ports.ContainsKey($k) -and $ports[$k][0] -ne $name) {
                    & $add 'Error' $p[1] $name 'Ports' ("Host port {0}/{1} is also used by '{2}' (line {3}). Only one of them can run." -f $hp, $proto, $ports[$k][0], $ports[$k][1])
                    break
                } elseif (-not $ports.ContainsKey($k)) { $ports[$k] = @($name, $p[1]) }
            }
        }
        foreach ($v in $s.Volumes) {
            if ($v[0] -notmatch '^([A-Za-z]:[\\/]|\.{1,2}[\\/]|\$)') { continue }
            $rv = Resolve-ComposeVars $v[0] $vars
            $hm = [regex]::Match($rv, '^([A-Za-z]:[\\/][^:]*|[^:]*)')
            $hostPath = $hm.Groups[1].Value
            if (-not $hostPath -or $hostPath.StartsWith('/') -or $hostPath -notmatch '^([A-Za-z]:[\\/]|\.{1,2}[\\/])') { continue }
            $full = if ($hostPath -match '^[A-Za-z]:') { $hostPath } else { Join-Path $composeDir $hostPath }
            if (-not (Test-Path -LiteralPath $full)) {
                & $add 'Info' $v[1] $name 'Folders' ("'{0}' doesn't exist on this PC. Docker creates it as an empty folder." -f $hostPath)
            }
        }
    }
    if (-not $hasEnv) {
        if (Test-MasterFolder (Split-Path -Parent $Path)) {
            & $add 'Info' 0 '' 'Variables' ("This is a master folder (Env_ templates and no .env, which is fine), so variables were checked against each template: {0}." -f (@($templates.Keys) -join ', '))
        } else {
            & $add 'Info' 0 '' 'Variables' "There's no .env next to the compose file, so variables weren't checked."
        }
    }

    $order = @{ Error = 0; Warning = 1; Info = 2 }
    return @($found | Sort-Object @{ Expression = { $order[$_.Severity] } }, Line)
}

# ---------------------------------------------------------------------------
# Container settings: reading and changing one service's environment.
# The compose file and .env are edited as text, line by line, so comments,
# order and spacing elsewhere stay exactly as they were.
# ---------------------------------------------------------------------------
$script:SecretNamePattern = '(PASSWORD|PASSWD|_PASS$|^PASS$|SECRET|TOKEN|API_?KEY|APIKEY|PRIVATE_KEY|CLAIM|CREDENTIAL)'

function Read-TextFile([string]$Path) {
    # Returns the lines plus what's needed to write the file back the same way.
    $bytes = [IO.File]::ReadAllBytes($Path)
    $bom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
    $text = (New-Object System.Text.UTF8Encoding($false)).GetString($bytes)
    if ($bom) { $text = $text.Substring(1) }
    $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $endsWithNewline = $text.EndsWith("`n")
    if ($endsWithNewline) { $text = $text.Substring(0, $text.Length - $nl.Length) }
    $lines = New-Object System.Collections.Generic.List[string]
    if ($text.Length) { $lines.AddRange([string[]]($text -split "`r?`n")) }
    return @{ Path = $Path; Lines = $lines; Bom = $bom; NewLine = $nl; EndsWithNewline = $endsWithNewline }
}

function Write-TextFile($File) {
    $text = ($File.Lines.ToArray() -join $File.NewLine)
    if ($File.EndsWithNewline -or $File.Lines.Count -eq 0) { $text += $File.NewLine }
    $tmp = $File.Path + '.dcm-tmp'
    [IO.File]::WriteAllText($tmp, $text, (New-Object System.Text.UTF8Encoding($File.Bom)))
    Move-Item -LiteralPath $tmp -Destination $File.Path -Force
}

function Get-LineIndent([string]$Line) { return $Line.Length - $Line.TrimStart(' ').Length }

function Test-ContentLine([string]$Line) {
    $t = $Line.Trim()
    return ($t -ne '' -and -not $t.StartsWith('#'))
}

function Find-ServiceEnv($Lines, [string]$Service) {
    # Finds the service block and its environment: section in the compose text.
    $res = @{ Found = $false; Start = -1; End = -1; KeyIndent = -1; EnvLine = -1; Form = ''; ItemIndent = -1; Entries = @(); EnvFiles = @() }
    $inServices = $false; $svcIndent = -1
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        $l = $Lines[$i]
        if (-not (Test-ContentLine $l)) { continue }
        $ind = Get-LineIndent $l
        if ($ind -eq 0) {
            if ($res.Found -and $res.End -lt 0) { $res.End = $i - 1; break }
            $inServices = ($l -match '^services\s*:')
            continue
        }
        if (-not $inServices) { continue }
        if ($svcIndent -lt 0) { $svcIndent = $ind }
        if ($ind -eq $svcIndent) {
            if ($res.Found) { $res.End = $i - 1; break }
            $m = [regex]::Match($l.Trim(), '^("([^"]+)"|''([^'']+)''|([^\s:#]+))\s*:\s*$')
            if ($m.Success) {
                $name = @($m.Groups[2].Value, $m.Groups[3].Value, $m.Groups[4].Value) | Where-Object { $_ } | Select-Object -First 1
                if ($name -eq $Service) { $res.Found = $true; $res.Start = $i }
            }
        }
    }
    if (-not $res.Found) { return $res }
    if ($res.End -lt 0) { $res.End = $Lines.Count - 1 }
    # Trim trailing blank/comment lines that belong between services.
    while ($res.End -gt $res.Start -and -not (Test-ContentLine $Lines[$res.End])) { $res.End-- }

    for ($i = $res.Start + 1; $i -le $res.End; $i++) {
        if (Test-ContentLine $Lines[$i]) { $res.KeyIndent = Get-LineIndent $Lines[$i]; break }
    }
    if ($res.KeyIndent -lt 0) { return $res }

    $entries = New-Object System.Collections.ArrayList
    $envFiles = New-Object System.Collections.ArrayList
    $section = ''
    for ($i = $res.Start + 1; $i -le $res.End; $i++) {
        $l = $Lines[$i]
        if (-not (Test-ContentLine $l)) { continue }
        $ind = Get-LineIndent $l
        $t = $l.Trim()
        if ($ind -eq $res.KeyIndent) {
            $section = ''
            if ($t -match '^environment\s*:\s*$') { $section = 'environment'; $res.EnvLine = $i }
            elseif ($t -match '^env_file\s*:\s*(.*)$') {
                $section = 'env_file'
                $v = (Remove-YamlComment $Matches[1]).Trim()
                if ($v) { [void]$envFiles.Add((Get-Unquoted $v)) }
            }
            continue
        }
        if ($ind -lt $res.KeyIndent) { continue }
        if ($section -eq 'env_file') {
            if ($t -match '^-\s*(.+)$') { [void]$envFiles.Add((Get-Unquoted (Remove-YamlComment $Matches[1]))) }
            elseif ($t -match '^path\s*:\s*(.+)$') { [void]$envFiles.Add((Get-Unquoted (Remove-YamlComment $Matches[1]))) }
            continue
        }
        if ($section -ne 'environment') { continue }
        if ($res.ItemIndent -lt 0) { $res.ItemIndent = $ind }
        if ($ind -ne $res.ItemIndent) { continue }
        $body = Remove-YamlComment $t
        if ($body -match '^-\s*(.*)$') {
            if (-not $res.Form) { $res.Form = 'list' }
            $item = $Matches[1]
            $quote = ''
            if ($item.Length -ge 2 -and ($item[0] -eq '"' -or $item[0] -eq "'") -and $item[-1] -eq $item[0]) { $quote = [string]$item[0]; $item = $item.Substring(1, $item.Length - 2) }
            $eq = $item.IndexOf('=')
            $n = if ($eq -ge 0) { $item.Substring(0, $eq).Trim() } else { $item.Trim() }
            $v = if ($eq -ge 0) { $item.Substring($eq + 1) } else { $null }
            [void]$entries.Add(@{ Name = $n; Raw = $v; Line = $i; Form = 'list'; Quote = $quote })
        } elseif ($body -match '^("([^"]+)"|''([^'']+)''|([^\s:#]+))\s*:\s*(.*)$') {
            if (-not $res.Form) { $res.Form = 'map' }
            $n = @($Matches[2], $Matches[3], $Matches[4]) | Where-Object { $_ } | Select-Object -First 1
            $rawValue = $Matches[5]
            $quote = ''
            if ($rawValue.Length -ge 2 -and ($rawValue[0] -eq '"' -or $rawValue[0] -eq "'") -and $rawValue[-1] -eq $rawValue[0]) {
                $quote = [string]$rawValue[0]; $rawValue = $rawValue.Substring(1, $rawValue.Length - 2)
            }
            if ($rawValue -eq '' -and -not $quote) { $rawValue = $null }
            [void]$entries.Add(@{ Name = $n; Raw = $rawValue; Line = $i; Form = 'map'; Quote = $quote })
        }
    }
    $res.Entries = @($entries)
    $res.EnvFiles = @($envFiles)
    return $res
}

function Get-EnvFileValues([string]$Path) {
    # Name -> @{ Value; Line } for a .env-style file (keeps the first definition, like Compose).
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return @{} }
    return (ConvertFrom-EnvLines @((Read-TextFile $Path).Lines))
}

function ConvertFrom-EnvLines([string[]]$Lines) {
    $map = @{}
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        if ($Lines[$i] -match '^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$') {
            if ($map.ContainsKey($Matches[1])) { continue }
            $v = $Matches[2].Trim()
            if ($v.Length -ge 2 -and $v[0] -eq "'" -and $v[-1] -eq "'") { $v = $v.Substring(1, $v.Length - 2) }
            elseif ($v.Length -ge 2 -and $v[0] -eq '"' -and $v[-1] -eq '"') { $v = $v.Substring(1, $v.Length - 2).Replace('\"', '"').Replace('\\', '\') }
            else { $v = ($v -replace '\s+#.*$', '') }
            $map[$Matches[1]] = @{ Value = $v; Line = $i }
        }
    }
    return $map
}

function Format-EnvFileValue([string]$Value) {
    if ($Value -match '^[A-Za-z0-9_./:@+,=%-]*$') { return $Value }
    if (-not $Value.Contains("'")) { return "'$Value'" }
    return '"' + $Value.Replace('\', '\\').Replace('"', '\"').Replace('$', '$$') + '"'
}

function Set-EnvFileValue($File, [string]$Name, [string]$Value) {
    # Changes NAME=... in place, or adds it at the end.
    $line = '{0}={1}' -f $Name, (Format-EnvFileValue $Value)
    for ($i = 0; $i -lt $File.Lines.Count; $i++) {
        if ($File.Lines[$i] -match ('^\s*(?:export\s+)?' + [regex]::Escape($Name) + '\s*=')) { $File.Lines[$i] = $line; return }
    }
    while ($File.Lines.Count -and $File.Lines[$File.Lines.Count - 1].Trim() -eq '') { $File.Lines.RemoveAt($File.Lines.Count - 1) }
    $File.Lines.Add($line)
    $File.EndsWithNewline = $true
}

function Format-ComposeEnvLine([int]$Indent, [string]$Form, [string]$Name, [string]$Value) {
    # $Value is written as-is (callers escape a literal '$' as '$$').
    $pad = ' ' * $Indent
    $plain = '^[A-Za-z0-9_./:@+,=%${}-]*$'
    if ($Form -eq 'map') {
        if ($Value -match $plain -and $Value -ne '') { return '{0}{1}: {2}' -f $pad, $Name, $Value }
        return "{0}{1}: '{2}'" -f $pad, $Name, $Value.Replace("'", "''")
    }
    $item = '{0}={1}' -f $Name, $Value
    if ($Value -match $plain) { return '{0}- {1}' -f $pad, $item }
    return "{0}- '{1}'" -f $pad, $item.Replace("'", "''")
}

function Get-EnvVarReference([string]$Raw) {
    # '${NAME}' or '${NAME:-default}' as the whole value -> NAME, otherwise ''.
    if ($null -eq $Raw) { return '' }
    $m = [regex]::Match($Raw.Trim(), '^\$\{([A-Za-z_][A-Za-z0-9_]*)(:?[-?][^}]*)?\}$')
    if ($m.Success) { return $m.Groups[1].Value }
    $m = [regex]::Match($Raw.Trim(), '^\$([A-Za-z_][A-Za-z0-9_]*)$')
    if ($m.Success) { return $m.Groups[1].Value }
    return ''
}

function Get-VarUseCount($Lines, [string]$Var) {
    $n = 0
    $pattern = '\$\{' + [regex]::Escape($Var) + '([:?}-])|\$' + [regex]::Escape($Var) + '(?![A-Za-z0-9_])'
    foreach ($l in $Lines) { if ((Test-ContentLine $l) -and $l -match $pattern) { $n++ } }
    return $n
}

function New-EnvVarName([string]$Service, [string]$Name, [hashtable]$Existing, [string]$Value) {
    $svc = ($Service.ToUpperInvariant() -replace '[^A-Z0-9]+', '_').Trim('_')
    $base = ($Name.ToUpperInvariant() -replace '[^A-Z0-9_]+', '_').Trim('_')
    if (-not $base) { $base = 'VALUE' }
    if (-not $base.StartsWith($svc + '_') -and $base -ne $svc) { $base = '{0}_{1}' -f $svc, $base }
    if ($base -match '^[0-9]') { $base = '_' + $base }
    $candidate = $base; $n = 2
    while ($Existing.ContainsKey($candidate) -and $Existing[$candidate].Value -ne $Value) { $candidate = '{0}_{1}' -f $base, $n; $n++ }
    return $candidate
}

