# ---------------------------------------------------------------------------
# Machines: picker, Send to machine and the Machines window
# ---------------------------------------------------------------------------
function Update-MachineList {
    $script:UpdatingMachines = $true
    try {
        $ui.CmbMachine.Items.Clear()
        $all = @(@{ Name = 'This PC'; Tag = ''; Tip = 'Docker on this PC' }) + @($script:Settings.Machines | ForEach-Object { @{ Name = $_.Name; Tag = $_.Name; Tip = "$($_.Login):$($_.Folder)" } })
        foreach ($x in $all) {
            $item = New-Object Windows.Controls.ComboBoxItem
            $item.Content = $x.Name
            $item.Tag = $x.Tag
            $item.ToolTip = $x.Tip
            [void]$ui.CmbMachine.Items.Add($item)
            if ($x.Tag -eq [string]$script:Settings.Machine) { $ui.CmbMachine.SelectedItem = $item }
        }
        $edit = New-Object Windows.Controls.ComboBoxItem
        $edit.Content = 'Machines...'
        $edit.Tag = '*edit*'
        $edit.FontStyle = 'Italic'
        $edit.ToolTip = 'Add, change or remove machines'
        [void]$ui.CmbMachine.Items.Add($edit)
        $ui.BtnSend.Visibility = if (Get-Machine) { 'Visible' } else { 'Collapsed' }
        $ui.BtnSend.ToolTip = if (Get-Machine) { "Copy the compose file and $(if ((Get-Machine).EnvFile) { (Get-Machine).EnvFile + ' (as .env)' } else { 'nothing else' }) to $(Get-MachineName)" } else { '' }
    } finally {
        $script:UpdatingMachines = $false
    }
}

function Set-Machine([string]$Name) {
    if ($script:CurrentJob -or $script:JobQueue.Count) {
        [void]$script:MsgBox.InvokeReturnAsIs($window, "Docker is still working on: $($script:CurrentJob.Label)`n`nSwitch machines when it has finished.", $script:AppName, 'OK', 'Information')
        Update-MachineList
        return
    }
    $script:Settings.Machine = $Name
    # Switch to the compose file this machine was last used with.
    $pick = Get-Machine
    $want = if ($pick) { [string]$pick.ComposeFile } else { [string]$script:Settings.ComposeFile }
    if ($want -and $want -ne $script:ComposePath -and (Test-Path -LiteralPath $want)) {
        foreach ($job in @($script:JobQueue.ToArray())) { Write-Activity "Cancelled (compose file changed): $($job.Label)" }
        $script:JobQueue.Clear()
        $script:ComposePath = $want
        $script:ComposeDir = Split-Path -Parent $want
        $script:Settings.RecentFiles = @(@($want) + @($script:Settings.RecentFiles | Where-Object { $_ -and $_ -ne $want }) | Select-Object -First 8)
        Write-Activity "Compose file: $want"
    } elseif ($pick -and -not $pick.ComposeFile -and $script:ComposePath) {
        $pick.ComposeFile = $script:ComposePath
    }
    Save-Settings
    Update-MachineList
    $script:ConfigGen++
    $script:ProjectName = ''
    $script:ConfigLoaded = $false
    $script:ConfigError = ''
    $script:ConfigTimedOut = $false
    $script:RemoteError = ''
    $script:OldCompose = $false
    $script:EnvCheckWanted = $true
    $script:EnvMissing = $null
    if ($script:EnvCheckForm) { $script:EnvCheckForm.Window.Close() }
    $script:DockerState = if (Test-DockerReady) { 'unknown' } else { 'missing' }
    $script:Rows.Clear()
    $script:RowIndex = @{}
    $script:LocalDigests = @{}
    $script:FileStamp = Get-FileStamp
    $script:NextPoll = [DateTime]::MinValue
    $m = Get-Machine
    Write-Activity $(if ($m) { "Machine: $($m.Name) ($($m.Login), folder $($m.Folder))" } else { 'Machine: This PC' })
    if ($script:ComposePath) { $ui.TxtSubtitle.Text = Get-ComposeDisplay; $ui.TxtSubtitle.ToolTip = $ui.TxtSubtitle.Text; $ui.TxtProject.Text = '' }
    Update-EnvFileBox
    Update-RecentList
    Update-Banner
    Update-Groups
    Update-View -Refilter
    Update-HeaderFit
    Request-ConfigLoad
    if ($script:DiskForm) { Update-DiskWindow }
}

# A copy of a file with Unix line endings and no BOM, for sending to Linux.
function New-SendCopy([string]$Path) {
    $dir = Join-Path ([IO.Path]::GetTempPath()) 'Docker Container Manager'
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Get-ChildItem -LiteralPath $dir -Filter '*.send' -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-1) } | Remove-Item -Force -ErrorAction SilentlyContinue
    $text = [IO.File]::ReadAllText($Path)
    if ($text.Length -and $text[0] -eq [char]0xFEFF) { $text = $text.Substring(1) }
    $text = $text -replace "`r`n", "`n"
    $target = Join-Path $dir ([guid]::NewGuid().ToString('N') + '.send')
    [IO.File]::WriteAllText($target, $text, (New-Object Text.UTF8Encoding($false)))
    return $target
}

# Steps that back up the files on the machine, then copy the compose file and
# the machine's Env_ file (as .env) there. Returns nothing if a file is missing.
function Get-SendSteps($Machine) {
    if (-not $script:ComposePath -or -not (Test-Path -LiteralPath $script:ComposePath)) { return $null }
    $envPath = $null
    if ($Machine.EnvFile) {
        $envPath = Join-Path $script:ComposeDir $Machine.EnvFile
        if (-not (Test-Path -LiteralPath $envPath)) {
            [void]$script:MsgBox.InvokeReturnAsIs($window, "$($Machine.EnvFile) isn't next to the compose file, so nothing was sent.`n`nCreate it, or pick another Env_ file for $($Machine.Name) in Machines.", $script:AppName, 'OK', 'Warning')
            return $null
        }
    }
    $name = [IO.Path]::GetFileName($script:ComposePath)
    $folder = ConvertTo-ShQuote $Machine.Folder
    $remoteCompose = ConvertTo-ShQuote ($Machine.Folder + '/' + $name)
    $tmpCompose = ConvertTo-ShQuote ($Machine.Folder + '/.' + $name + '.dcm-new')
    $backup = 'mkdir -p ' + $folder + ' && cd ' + $folder + ' && stamp=$(date +%Y-%m-%d_%H%M%S) && for f in ' + (ConvertTo-ShQuote $name) + ' .env; do if [ -f "$f" ]; then cp -p "$f" "$f.$stamp.bak"; fi; done'
    $steps = @(New-SshStep $Machine $backup "back up $name and .env in $($Machine.Folder)" $null)
    $steps += New-SshStep $Machine ('cat > ' + $tmpCompose + ' && mv ' + $tmpCompose + ' ' + $remoteCompose) "copy $name to $($Machine.Name)" (New-SendCopy $script:ComposePath)
    if ($envPath) {
        $remoteEnv = ConvertTo-ShQuote ($Machine.Folder + '/.env')
        $tmpEnv = ConvertTo-ShQuote ($Machine.Folder + '/.env.dcm-new')
        $steps += New-SshStep $Machine ('cat > ' + $tmpEnv + ' && mv ' + $tmpEnv + ' ' + $remoteEnv) "copy $($Machine.EnvFile) to $($Machine.Name) as .env" (New-SendCopy $envPath)
    }
    return $steps
}

function Invoke-SendToMachine {
    $m = Get-Machine
    if (-not $m) { return }
    $name = [IO.Path]::GetFileName($script:ComposePath)
    $lines = @("$name  ->  $($m.Folder)/$name")
    if ($m.EnvFile) { $lines += "$($m.EnvFile)  ->  $($m.Folder)/.env" }
    $msg = "Copy these to $($m.Name) ($($m.Login))?`n`n  " + ($lines -join "`n  ") + "`n`nThe files there now are kept as dated .bak copies first. Nothing is restarted: containers whose settings changed show Changed afterwards, and Apply changes recreates them."
    if (-not (Confirm-Action $msg)) { return }
    $steps = Get-SendSteps $m
    if (-not $steps) { return }
    Add-Job "Send to $($m.Name)" $steps -Reload -OnSuccess { $script:EnvCheckWanted = $true }
}

# ---------------------------------------------------------------------------
# Missing .env values on another machine. Before the app reads a machine's
# compose file, it reads that file and the .env beside it over SSH and lists
# the ${NAME} variables the compose file needs that the .env doesn't set (ones
# with a default, such as ${NAME:-x}, are fine). Values typed in are added to
# the end of that machine's .env: nothing already in it is changed, and this
# PC's own .env (with its Windows paths) is never sent.
# ---------------------------------------------------------------------------
$script:EnvMark      = '@@DCM-ENV-7d41@@'
$script:EnvShellMark = '@@DCM-SHELL-7d41@@'
$script:EnvNoFile    = '@@DCM-NO-ENV-7d41@@'

# NAME -> first line it's used on, for each variable the compose text needs a value for.
function Get-ComposeVarUses([string]$Text) {
    $uses = New-Object Collections.Specialized.OrderedDictionary([StringComparer]::Ordinal)
    $lines = $Text -split "`r?`n"
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if (-not (Test-ContentLine $lines[$i])) { continue }
        $body = Remove-YamlComment $lines[$i]
        foreach ($m in [regex]::Matches($body, '(?<!\$)\$\{([A-Za-z_][A-Za-z0-9_]*)(:?[-?+][^}]*)?\}|(?<!\$)\$([A-Za-z_][A-Za-z0-9_]*)')) {
            # ${NAME:-x} / ${NAME-x} have a default, ${NAME:+x} is empty when unset: neither needs a value.
            if ($m.Groups[2].Value -match '^:?[-+]') { continue }
            $n = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[3].Value }
            if (-not $uses.Contains($n)) { $uses[$n] = $i + 1 }
        }
    }
    return $uses
}

# The names set in .env-style text (or a list of names, one per line), matched the way Compose does: capitals count.
function Get-EnvTextNames([string]$Text) {
    $set = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($l in ($Text -split "`r?`n")) {
        if ($l -match '^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*(=|$)') { [void]$set.Add($Matches[1]) }
    }
    return , $set
}

function Test-WindowsPathValue([string]$Value) {
    return ($Value -match '^[A-Za-z]:([\\/]|$)' -or $Value -match '^\\\\' -or $Value.Contains('\'))
}

# One SSH command: the compose file, a marker, the .env (or a no-.env marker), a marker, the names in ssh's own environment.
function Get-EnvCheckCommand($Machine) {
    $name = ConvertTo-ShQuote ([IO.Path]::GetFileName($script:ComposePath))
    return 'cd ' + (ConvertTo-ShQuote $Machine.Folder) + ' 2>/dev/null || exit 3; [ -f ' + $name + ' ] || exit 4; cat ' + $name +
    "; echo; echo '$script:EnvMark'; if [ -f .env ]; then cat .env; echo; else echo '$script:EnvNoFile'; fi; echo '$script:EnvShellMark'; env | cut -d= -f1"
}

function Start-RemoteEnvCheck($Machine) {
    $ssh = Find-Ssh
    $tag = @{ Machine = $Machine.Name; Gen = $script:ConfigGen }
    $fail = { param($Text) [pscustomobject]@{ ExitCode = -1; Output = ''; Error = $Text } }
    if (-not $ssh) { Complete-RemoteEnvCheck (& $fail "ssh.exe wasn't found.") $tag; return }
    try {
        $runner = New-Object Dcm.Runner($ssh, [string[]](@(Get-SshArguments $Machine) + @(Get-EnvCheckCommand $Machine)), $script:ComposeDir, $true)
        $runner.CommandLine = "check .env on $($Machine.Name)"
        [void]$script:Calls.Add(@{ Runner = $runner; OnDone = { param($res, $t) Complete-RemoteEnvCheck $res $t }; Started = [DateTime]::Now; Tag = $tag })
    } catch {
        Complete-RemoteEnvCheck (& $fail $_.Exception.Message) $tag
    }
}

function Complete-RemoteEnvCheck($Res, $Tag) {
    # The compose file is read next, whatever the check found.
    $script:ConfigLoading = $false
    Request-ConfigLoad
    $m = Get-Machine
    if (-not $m -or $m.Name -ne $Tag.Machine -or $Tag.Gen -ne $script:ConfigGen) { return }
    if ($Res.ExitCode -eq 3 -or $Res.ExitCode -eq 4) {
        $what = if ($Res.ExitCode -eq 3) { "The folder $($m.Folder)" } else { "The compose file" }
        Write-Activity "$what isn't on $($m.Name) yet, so its .env wasn't checked. Send copies the compose file there."
        Set-MissingEnv $null
        return
    }
    if ($Res.ExitCode -ne 0) {
        $why = Get-FirstLines $Res.Error 2
        Write-Activity "Couldn't check the .env on $($m.Name)$(if ($why) { ": $why" } else { " (exit code $($Res.ExitCode))" })"
        return
    }
    $out = [string]$Res.Output
    $a = $out.IndexOf($script:EnvMark)
    $b = $out.IndexOf($script:EnvShellMark)
    if ($a -lt 0 -or $b -lt $a) { Write-Activity "Couldn't check the .env on $($m.Name): its answer wasn't complete."; return }
    $composeText = $out.Substring(0, $a)
    $envText = $out.Substring($a + $script:EnvMark.Length, $b - $a - $script:EnvMark.Length)
    $noEnv = $envText.Contains($script:EnvNoFile)
    $have = Get-EnvTextNames $envText
    $script:RemoteEnv[$m.Name] = if ($noEnv) { @{} } else { ConvertFrom-EnvLines ($envText -split "`r?`n") }
    foreach ($n in (Get-EnvTextNames $out.Substring($b + $script:EnvShellMark.Length))) { [void]$have.Add($n) }
    $uses = Get-ComposeVarUses $composeText
    $missing = @($uses.Keys | Where-Object { -not $have.Contains([string]$_) })
    if (-not $missing.Count) {
        Write-Activity "The .env on $($m.Name) sets every variable its compose file uses ($($uses.Count))."
        Set-MissingEnv $null
        return
    }
    $lines = @{}
    foreach ($n in $missing) { $lines[$n] = $uses[$n] }
    Write-Activity ("{0} variable(s) in the compose file on {1} aren't in its .env{2}: {3}" -f $missing.Count, $m.Name, $(if ($noEnv) { ' (there is no .env there)' } else { '' }), ($missing -join ', '))
    Set-MissingEnv @{ Machine = $m.Name; Names = $missing; Lines = $lines; NoEnv = $noEnv }
    # Opens on its own only when a name turns up that hasn't been shown yet; after Not now, the banner keeps it a click away.
    $new = @($missing | Where-Object { -not $script:EnvShown.ContainsKey($m.Name + '|' + $_) })
    if ($window.IsVisible -and $new.Count) {
        foreach ($n in $missing) { $script:EnvShown[$m.Name + '|' + $n] = $true }
        Show-MissingEnv
    }
}

function Set-MissingEnv($Info) {
    $script:EnvMissing = $Info
    if (-not $Info -and $script:EnvCheckForm) { $script:EnvCheckForm.Window.Close() }
    Update-Banner
}

$missingEnvXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Missing .env values" Width="760" SizeToContent="Height" ResizeMode="NoResize" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED--></Window.Resources>
    <StackPanel Margin="18">
        <TextBlock x:Name="TxtEnvTitle" FontSize="18" FontWeight="SemiBold" Margin="0,0,0,4" TextWrapping="Wrap"/>
        <TextBlock x:Name="TxtEnvIntro" Foreground="{StaticResource SoftInk}" TextWrapping="Wrap" Margin="0,0,0,12"/>
        <Border Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1" CornerRadius="8" Padding="14">
            <ScrollViewer VerticalScrollBarVisibility="Auto" MaxHeight="380">
                <Grid x:Name="GridEnv">
                    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto" MinWidth="160"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                </Grid>
            </ScrollViewer>
        </Border>
        <CheckBox x:Name="ChkEnvLocal" IsChecked="True" Margin="0,12,0,0" Foreground="{StaticResource Ink}"/>
        <TextBlock x:Name="TxtEnvNote" Foreground="{StaticResource SoftInk}" TextWrapping="Wrap" Margin="0,10,0,0"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,14,0,0">
            <Button x:Name="BtnEnvCopy" Content="Copy list" Tag="&#xE8C8;" Style="{StaticResource Btn}" ToolTip="Copy the names and where they're used"/>
            <Button x:Name="BtnEnvAdd" Content="Add to .env" Tag="&#xE710;" Style="{StaticResource PrimaryBtn}" IsDefault="True"/>
            <Button x:Name="BtnEnvLater" Content="Not now" Style="{StaticResource Btn}" IsCancel="True" Margin="0"/>
        </StackPanel>
    </StackPanel>
</Window>
'@

function Show-MissingEnv {
    $info = $script:EnvMissing
    $m = Get-Machine
    if (-not $info -or -not $m -or $m.Name -ne $info.Machine) { return }
    if ($script:EnvCheckForm) { $script:EnvCheckForm.Window.Activate(); return }
    $w = New-XamlObject $missingEnvXaml
    try { $w.Owner = $window } catch { $w.WindowStartupLocation = 'CenterScreen' }   # expected while the main window isn't shown yet: centre it instead
    if ($window.Icon) { $w.Icon = $window.Icon }
    $f = @{ Window = $w; Machine = $m.Name; Boxes = [ordered]@{} }
    foreach ($n in 'TxtEnvTitle', 'TxtEnvIntro', 'GridEnv', 'ChkEnvLocal', 'TxtEnvNote', 'BtnEnvCopy', 'BtnEnvAdd', 'BtnEnvLater') { $f[$n] = $w.FindName($n) }
    $script:EnvCheckForm = $f

    $count = $info.Names.Count
    $f.TxtEnvTitle.Text = if ($count -eq 1) { "1 value is missing from the .env on $($m.Name)" } else { "$count values are missing from the .env on $($m.Name)" }
    $where = if ($info.NoEnv) { "There's no .env in $($m.Folder) yet, so these" } else { "$($m.Folder)/.env doesn't set these, so they" }
    $f.TxtEnvIntro.Text = "The compose file on $($m.Name) uses the variables below. $where become empty, and a folder or setting that uses one can end up wrong. Type the value $($m.Name) should use (paths as $($m.Name) sees them, for example /volume1/music). Anything left empty is skipped."

    # Hints: the machine's Env_ file here is for that machine, so its values are filled in; this PC's .env is only shown.
    $machineEnv = if ($m.EnvFile) { Get-EnvFileValues (Join-Path $script:ComposeDir $m.EnvFile) } else { @{} }
    $pcEnv = Get-EnvFileValues (Join-Path $script:ComposeDir '.env')
    $soft = $w.FindResource('SoftInk')
    $field = $w.FindResource('Field')
    $row = 0
    foreach ($n in $info.Names) {
        $f.GridEnv.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition))
        $label = New-Object Windows.Controls.TextBlock
        $label.Text = $n
        $label.FontWeight = [Windows.FontWeights]::SemiBold
        $label.VerticalAlignment = 'Top'
        $label.Margin = '0,6,14,10'
        $label.ToolTip = "Used on line $($info.Lines[$n]) of the compose file on $($m.Name)"
        [Windows.Controls.Grid]::SetRow($label, $row)
        [void]$f.GridEnv.Children.Add($label)

        $stack = New-Object Windows.Controls.StackPanel
        $stack.Margin = '0,0,0,10'
        $box = New-Object Windows.Controls.TextBox
        $box.Style = $field
        $notes = @("line $($info.Lines[$n])")
        if ($machineEnv.ContainsKey($n)) {
            $box.Text = [string]$machineEnv[$n].Value
            $notes += "filled in from $($m.EnvFile) on this PC"
        }
        if ($pcEnv.ContainsKey($n) -and [string]$pcEnv[$n].Value) {
            $pv = [string]$pcEnv[$n].Value
            $notes += $(if (Test-WindowsPathValue $pv) { "this PC uses $pv (a Windows path, not for $($m.Name))" } else { "this PC uses $pv" })
        }
        $stack.Children.Add($box) | Out-Null
        $hint = New-Object Windows.Controls.TextBlock
        $hint.Text = $notes -join '   ·   '
        $hint.Foreground = $soft
        $hint.FontSize = 12
        $hint.TextWrapping = 'Wrap'
        $hint.Margin = '2,3,0,0'
        $stack.Children.Add($hint) | Out-Null
        [Windows.Controls.Grid]::SetRow($stack, $row)
        [Windows.Controls.Grid]::SetColumn($stack, 1)
        [void]$f.GridEnv.Children.Add($stack)
        $f.Boxes[$n] = $box
        $row++
    }

    if ($m.EnvFile) {
        $f.ChkEnvLocal.Content = "Also add them to $($m.EnvFile) on this PC, so the next Send keeps them"
        $f.ChkEnvLocal.ToolTip = "Send copies $($m.EnvFile) to $($m.Name) as .env. Without this, the next Send would take the new values away again."
        $f.TxtEnvNote.Text = "Only new lines are added to the end of the .env on $($m.Name), after a dated .bak copy of it. Nothing already in it changes, and this PC's .env is never sent."
    } else {
        $f.ChkEnvLocal.Visibility = 'Collapsed'
        $f.TxtEnvNote.Text = "$($m.Name) keeps its own .env (Send leaves it as it is). Only new lines are added to the end of it, after a dated .bak copy. Nothing already in it changes, and this PC's .env is never sent."
    }
    $f.BtnEnvAdd.Content = "Add to .env on $($m.Name)"

    $f.BtnEnvCopy.Add_Click({
            $info = $script:EnvMissing
            if (-not $info) { return }
            $text = ($info.Names | ForEach-Object { "{0}`tline {1}" -f $_, $info.Lines[$_] }) -join "`r`n"
            try { [Windows.Clipboard]::SetText($text) } catch { Write-Activity "Couldn't copy the names to the clipboard: $($_.Exception.Message)" }
        })
    $f.BtnEnvAdd.Add_Click({ Save-MissingEnv })
    $f.BtnEnvLater.Add_Click({ $script:EnvCheckForm.Window.Close() })
    $w.Add_Closed({ $script:EnvCheckForm = $null })
    $w.Add_KeyDown({ param($src, $e) if ($e.Key -eq 'Escape') { $src.Close() } })
    $w.Add_ContentRendered({
            $f = $script:EnvCheckForm
            if (-not $f) { return }
            $first = @($f.Boxes.Values | Where-Object { -not $_.Text } | Select-Object -First 1)
            if (-not $first.Count) { $first = @($f.Boxes.Values | Select-Object -First 1) }
            if ($first.Count) { [void]$first[0].Focus() }
        })
    $w.Show()
}

function Save-MissingEnv {
    $f = $script:EnvCheckForm
    if (-not $f) { return }
    $m = Get-Machine
    if (-not $m -or $m.Name -ne $f.Machine) { $f.Window.Close(); return }
    $pairs = @(foreach ($n in $f.Boxes.Keys) {
            $v = $f.Boxes[$n].Text.Trim()
            if ($v -ne '') { [pscustomobject]@{ Name = [string]$n; Value = $v } }
        })
    if (-not $pairs.Count) {
        [void]$script:MsgBox.InvokeReturnAsIs($f.Window, 'Type a value for at least one of them first.', 'Missing .env values', 'OK', 'Information')
        return
    }
    $win = @($pairs | Where-Object { Test-WindowsPathValue $_.Value })
    if ($win.Count) {
        $list = ($win | ForEach-Object { "  $($_.Name)=$($_.Value)" }) -join "`n"
        $ask = "These look like Windows paths, which $($m.Name) can't use:`n`n$list`n`nAdd them anyway?"
        if ($script:MsgBox.InvokeReturnAsIs($f.Window, $ask, 'Missing .env values', 'YesNo', 'Warning') -ne 'Yes') { return }
    }
    $lines = @($pairs | ForEach-Object { '{0}={1}' -f $_.Name, (Format-EnvFileValue $_.Value) })
    $tmp = Join-Path ([IO.Path]::GetTempPath()) 'Docker Container Manager'
    if (-not (Test-Path -LiteralPath $tmp)) { New-Item -ItemType Directory -Path $tmp -Force | Out-Null }
    $tmp = Join-Path $tmp ([guid]::NewGuid().ToString('N') + '.send')
    [IO.File]::WriteAllText($tmp, (($lines -join "`n") + "`n"), (New-Object Text.UTF8Encoding($false)))
    # Back up .env, make sure it ends with a new line, then add each line whose name isn't in it yet.
    $cmd = 'cd ' + (ConvertTo-ShQuote $m.Folder) + ' && stamp=$(date +%Y-%m-%d_%H%M%S) && if [ -f .env ]; then cp -p .env ".env.$stamp.bak"; fi && touch .env && ' +
    'if [ -s .env ] && [ -n "$(tail -c 1 .env)" ]; then echo >> .env; fi && ' +
    'while IFS= read -r line; do n=${line%%=*}; if grep -Eq "^[[:space:]]*(export[[:space:]]+)?$n[[:space:]]*=" .env; then echo "$n is already in .env, left as it is"; else printf ''%s\n'' "$line" >> .env; echo "added $n"; fi; done'
    $names = ($pairs | ForEach-Object { $_.Name }) -join ', '
    $script:EnvAddPending = @{ Machine = $m.Name; Pairs = $pairs; Local = ($m.EnvFile -and [bool]$f.ChkEnvLocal.IsChecked) }
    $f.Window.Close()
    Add-Job "Add $names to .env on $($m.Name)" @(New-SshStep $m $cmd "add $names to $($m.Folder)/.env on $($m.Name)" $tmp) -Reload -OnSuccess { Complete-MissingEnvAdd }
}

function Complete-MissingEnvAdd {
    $add = $script:EnvAddPending
    $script:EnvAddPending = $null
    $script:EnvCheckWanted = $true
    $m = Get-Machine
    if (-not $add -or -not $add.Local -or -not $m -or $m.Name -ne $add.Machine -or -not $m.EnvFile) { return }
    $path = Join-Path $script:ComposeDir $m.EnvFile
    if (-not (Test-Path -LiteralPath $path)) { Write-Activity "$($m.EnvFile) isn't next to the compose file, so it wasn't changed."; return }
    try {
        $have = Get-EnvFileValues $path
        $new = @($add.Pairs | Where-Object { -not $have.ContainsKey($_.Name) })
        if (-not $new.Count) { Write-Activity "$($m.EnvFile) on this PC already has them."; return }
        [void](Backup-ConfigFile $path)
        $file = Read-TextFile $path
        foreach ($p in $new) { Set-EnvFileValue $file $p.Name $p.Value }
        Write-TextFile $file
        Write-Activity "Added $(($new | ForEach-Object { $_.Name }) -join ', ') to $($m.EnvFile) on this PC."
    } catch {
        Write-Activity "Couldn't add them to $($m.EnvFile): $($_.Exception.Message)"
    }
}

$machinesXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Machines" Width="760" SizeToContent="Height" ResizeMode="NoResize" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED--></Window.Resources>
    <StackPanel Margin="18">
        <TextBlock Text="Machines" FontSize="18" FontWeight="SemiBold" Margin="0,0,0,4"/>
        <TextBlock Foreground="{StaticResource SoftInk}" TextWrapping="Wrap" Margin="0,0,0,12"
                   Text="Other computers that run your compose file, such as a Linux laptop, a VM or a Synology NAS. The app reaches them with SSH and runs docker there. The compose file on this PC is the master: Send copies it, with the machine's Env_ file as .env, to the machine's folder."/>
        <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="200"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <DockPanel Margin="0,0,14,0">
                <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" Margin="0,8,0,0">
                    <Button x:Name="BtnAddMachine" Content="Add" Tag="&#xE710;" Style="{StaticResource Btn}"/>
                    <Button x:Name="BtnRemoveMachine" Content="Remove" Tag="&#xE74D;" Style="{StaticResource Btn}" Margin="0"/>
                </StackPanel>
                <ListBox x:Name="LstMachines" MinHeight="250" Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" Foreground="{StaticResource Ink}"/>
            </DockPanel>
            <Border Grid.Column="1" Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1" CornerRadius="8" Padding="14">
                <Grid x:Name="MachineForm">
                    <Grid.ColumnDefinitions><ColumnDefinition Width="130"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>
                    <TextBlock Text="Name" VerticalAlignment="Center" Margin="0,0,0,8"/>
                    <TextBox x:Name="TxtMName" Grid.Column="1" Style="{StaticResource Field}" Margin="0,0,0,8" ToolTip="Shown in the list at the top, for example NAS"/>
                    <TextBlock Grid.Row="1" Text="SSH login" VerticalAlignment="Center" Margin="0,0,0,8"/>
                    <Grid Grid.Row="1" Grid.Column="1" Margin="0,0,0,8">
                        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="70"/></Grid.ColumnDefinitions>
                        <TextBox x:Name="TxtMLogin" Style="{StaticResource Field}" ToolTip="user@address, for example admin@192.168.0.10"/>
                        <TextBlock Grid.Column="1" Text="port" VerticalAlignment="Center" Margin="8,0,6,0" Foreground="{StaticResource SoftInk}"/>
                        <TextBox x:Name="TxtMPort" Grid.Column="2" Style="{StaticResource Field}" ToolTip="Leave empty for 22"/>
                    </Grid>
                    <TextBlock Grid.Row="2" Text="Compose folder" VerticalAlignment="Center" Margin="0,0,0,8"/>
                    <TextBox x:Name="TxtMFolder" Grid.Row="2" Grid.Column="1" Style="{StaticResource Field}" Margin="0,0,0,8"
                             ToolTip="The full path of the folder on that machine that holds the compose file and .env, for example /volume1/docker"/>
                    <TextBlock Grid.Row="3" Text=".env comes from" VerticalAlignment="Center" Margin="0,0,0,8"/>
                    <Grid Grid.Row="3" Grid.Column="1" Margin="0,0,0,8">
                        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="120"/></Grid.ColumnDefinitions>
                        <ComboBox x:Name="CmbMEnv" VerticalContentAlignment="Center"
                                  ToolTip="The Env_ file next to your compose file that Send copies to the machine as .env"/>
                        <TextBlock Grid.Column="1" Text="project" VerticalAlignment="Center" Margin="8,0,6,0" Foreground="{StaticResource SoftInk}"/>
                        <TextBox x:Name="TxtMProject" Grid.Column="2" Style="{StaticResource Field}"
                                 ToolTip="The compose project name the containers were started with there (Test connection lists them). Empty uses the folder's name"/>
                    </Grid>
                    <TextBlock Grid.Row="4" Text="Docker command" VerticalAlignment="Center" Margin="0,0,0,8"/>
                    <TextBox x:Name="TxtMDocker" Grid.Row="4" Grid.Column="1" Style="{StaticResource Field}" Margin="0,0,0,8"
                             ToolTip="Usually docker (the app also looks in /usr/local/bin, where Synology keeps it)"/>
                    <TextBlock Grid.Row="5" Text="Web pages on" VerticalAlignment="Center" Margin="0,0,0,8"/>
                    <TextBox x:Name="TxtMWeb" Grid.Row="5" Grid.Column="1" Style="{StaticResource Field}" Margin="0,0,0,8"
                             ToolTip="The address used instead of localhost for web pages. Leave empty to use the SSH address"/>
                    <TextBlock Grid.Row="6" Text="Portainer data" VerticalAlignment="Center" Margin="0,0,0,8"/>
                    <TextBox x:Name="TxtMPortainer" Grid.Row="6" Grid.Column="1" Style="{StaticResource Field}" Margin="0,0,0,8"
                             ToolTip="The folder on that machine where Portainer keeps its data (mounted as /data), for example /volume1/docker/portainer. Asked for the first time you install Portainer there"/>
                    <StackPanel Grid.Row="7" Grid.ColumnSpan="2" Orientation="Horizontal" Margin="0,4,0,0">
                        <Button x:Name="BtnTestMachine" Content="Test connection" Tag="&#xE703;" Style="{StaticResource Btn}"/>
                        <Button x:Name="BtnKeyHelp" Content="SSH key help" Tag="&#xE8D7;" Style="{StaticResource Btn}" Margin="0"/>
                    </StackPanel>
                    <TextBlock x:Name="TxtMTest" Grid.Row="8" Grid.ColumnSpan="2" TextWrapping="Wrap" Margin="0,10,0,0" Foreground="{StaticResource SoftInk}"/>
                </Grid>
            </Border>
        </Grid>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,14,0,0">
            <Button x:Name="BtnSaveMachines" Content="Save" Tag="&#xE74E;" Style="{StaticResource PrimaryBtn}" IsDefault="True"/>
            <Button x:Name="BtnCancelMachines" Content="Cancel" Style="{StaticResource Btn}" IsCancel="True" Margin="0"/>
        </StackPanel>
    </StackPanel>
</Window>
'@

function Get-MachineFormValues {
    $f = $script:MachinesForm
    return [ordered]@{
        Name = $f.TxtMName.Text.Trim(); Login = $f.TxtMLogin.Text.Trim(); Port = $f.TxtMPort.Text.Trim()
        Folder = $f.TxtMFolder.Text.Trim().TrimEnd('/'); Project = $f.TxtMProject.Text.Trim().ToLowerInvariant(); EnvFile = $(if ($f.CmbMEnv.SelectedIndex -gt 0) { [string]$f.CmbMEnv.SelectedItem } else { '' })
        Docker = $(if ($f.TxtMDocker.Text.Trim()) { $f.TxtMDocker.Text.Trim() } else { 'docker' }); WebHost = $f.TxtMWeb.Text.Trim()
        Portainer = $f.TxtMPortainer.Text.Trim().TrimEnd('/')
    }
}

# Copies the form into the selected machine (the list keeps working copies until Save).
function Save-MachineForm {
    $f = $script:MachinesForm
    if ($f.Loading -or $f.Current -lt 0 -or $f.Current -ge $f.List.Count) { return }
    $keep = $f.List[$f.Current].ComposeFile
    $f.List[$f.Current] = Get-MachineFormValues
    $f.List[$f.Current].ComposeFile = [string]$keep
    $label = if ($f.List[$f.Current].Name) { $f.List[$f.Current].Name } else { '(new machine)' }
    if ([string]$f.LstMachines.Items[$f.Current] -ne $label) {
        $sel = $f.LstMachines.SelectedIndex
        $f.Loading = $true
        $f.LstMachines.Items[$f.Current] = $label
        $f.LstMachines.SelectedIndex = $sel
        $f.Loading = $false
    }
}

function Show-MachineForm {
    $f = $script:MachinesForm
    $f.Loading = $true
    $i = $f.LstMachines.SelectedIndex
    $f.Current = $i
    $has = ($i -ge 0)
    $f.MachineForm.IsEnabled = $has
    $f.BtnRemoveMachine.IsEnabled = $has
    $m = if ($has) { $f.List[$i] } else { [ordered]@{ Name = ''; Login = ''; Port = ''; Folder = ''; Project = ''; EnvFile = ''; Docker = 'docker'; WebHost = '' } }
    $f.TxtMName.Text = $m.Name; $f.TxtMLogin.Text = $m.Login; $f.TxtMPort.Text = $m.Port; $f.TxtMFolder.Text = $m.Folder; $f.TxtMProject.Text = [string]$m.Project
    $f.TxtMDocker.Text = $m.Docker; $f.TxtMWeb.Text = $m.WebHost; $f.TxtMPortainer.Text = [string]$m.Portainer
    $f.CmbMEnv.SelectedIndex = 0
    if ($m.EnvFile) {
        if (-not $f.CmbMEnv.Items.Contains($m.EnvFile)) { [void]$f.CmbMEnv.Items.Add($m.EnvFile) }
        $f.CmbMEnv.SelectedItem = $m.EnvFile
    }
    $f.TxtMTest.Text = ''
    $f.Loading = $false
}

function Test-MachineValues($m, [object[]]$All) {
    if (-not $m.Name) { return 'Give each machine a name.' }
    if ($m.Name -eq 'This PC') { return "'This PC' is taken. Pick another name." }
    if (@($All | Where-Object { $_.Name -eq $m.Name }).Count -gt 1) { return "Two machines are called $($m.Name)." }
    if ($m.Login -notmatch '^[^\s@]+@[^\s@]+$') { return "$($m.Name): SSH login should look like user@address." }
    if ($m.Port -and ($m.Port -notmatch '^\d+$' -or [int]$m.Port -lt 1 -or [int]$m.Port -gt 65535)) { return "$($m.Name): the port is a number from 1 to 65535." }
    if ($m.Folder -notmatch '^/') { return "$($m.Name): Compose folder is the full path on that machine, starting with /, for example /volume1/docker." }
    if ($m.Project -and $m.Project -notmatch '^[a-z0-9][a-z0-9_-]*$') { return "$($m.Name): the project name uses lower-case letters, numbers, - and _." }
    if ($m.Docker -match '[;&|`$<>]') { return "$($m.Name): Docker command should be a program path such as /usr/local/bin/docker." }
    if ($m.Portainer -and ($m.Portainer -notmatch '^/' -or $m.Portainer -match '[;&|`$<>"'']')) { return "$($m.Name): Portainer data is the full path of a folder on that machine, starting with /, for example /volume1/docker/portainer." }
    return ''
}

# ---------------------------------------------------------------------------
# Master folder: shown by .env when the folder keeps Env_ templates and no .env.
# Lists each template, which machines use it, and an Edit button for each.
# ---------------------------------------------------------------------------
$masterFolderXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Master folder" Width="540" SizeToContent="Height" ResizeMode="NoResize" WindowStartupLocation="CenterOwner" ShowInTaskbar="False"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED--></Window.Resources>
    <StackPanel Margin="18,16,18,16">
        <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <TextBlock FontFamily="Segoe MDL2 Assets" FontSize="20" Text="&#xE8B7;" Foreground="{StaticResource Accent}"
                       VerticalAlignment="Center" Margin="0,0,10,0"/>
            <StackPanel Grid.Column="1">
                <TextBlock Text="This is a master folder" FontSize="16" FontWeight="SemiBold"/>
                <TextBlock x:Name="MfFolder" Foreground="{StaticResource SoftInk}" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
            </StackPanel>
        </Grid>
        <TextBlock TextWrapping="Wrap" Margin="0,12,0,10"
                   Text="It keeps Env_ templates and no .env, and doesn't need one. Each machine gets its .env from one of the templates when you press Send. To change a machine's values, edit its template."/>
        <Border Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1" CornerRadius="8" Padding="12,6">
            <StackPanel x:Name="MfList"/>
        </Border>
        <TextBlock x:Name="MfThisPc" Foreground="{StaticResource SoftInk}" TextWrapping="Wrap" Margin="0,8,0,0"/>
        <Grid Margin="0,16,0,0">
            <Button x:Name="MfOpenFolder" Content="Open folder" Tag="&#xE838;" Style="{StaticResource Btn}" HorizontalAlignment="Left"/>
            <Button x:Name="MfClose" Content="Close" Style="{StaticResource PrimaryBtn}" HorizontalAlignment="Right" MinWidth="80" IsDefault="True" IsCancel="True"/>
        </Grid>
    </StackPanel>
</Window>
'@

function Show-MasterFolder($Owner) {
    $w = New-XamlObject $masterFolderXaml
    $w.Owner = $Owner
    if ($window.Icon) { $w.Icon = $window.Icon }
    $m = @{ Window = $w }
    foreach ($n in 'MfFolder', 'MfList', 'MfThisPc', 'MfOpenFolder', 'MfClose') { $m[$n] = $w.FindName($n) }
    $m.MfFolder.Text = $script:ComposeDir
    $m.MfFolder.ToolTip = $script:ComposeDir
    $templates = @(Get-ChildItem -LiteralPath $script:ComposeDir -Filter 'Env_*' -File -ErrorAction SilentlyContinue | Sort-Object Name)
    $first = $true
    foreach ($t in $templates) {
        $row = New-Object Windows.Controls.Grid
        $row.Margin = '0,6,0,6'
        [void]$row.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition))
        [void]$row.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{ Width = [Windows.GridLength]::Auto }))
        $info = New-Object Windows.Controls.StackPanel
        $info.VerticalAlignment = 'Center'
        $name = New-Object Windows.Controls.TextBlock -Property @{ Text = $t.Name; FontWeight = 'SemiBold' }
        $users = @($script:Settings.Machines | Where-Object { $_.EnvFile -eq $t.Name } | ForEach-Object Name)
        $usedBy = if ($users.Count) { "Used by $($users -join ', ')" } else { 'No machine uses it yet' }
        $sub = New-Object Windows.Controls.TextBlock -Property @{ Text = $usedBy; TextWrapping = 'Wrap'; FontSize = 12 }
        $sub.Foreground = $w.FindResource('SoftInk')
        [void]$info.Children.Add($name)
        [void]$info.Children.Add($sub)
        $edit = New-Object Windows.Controls.Button -Property @{ Content = 'Edit'; Tag = [string][char]0xE70F; VerticalAlignment = 'Center'; Margin = '10,0,0,0' }
        $edit.Style = $w.FindResource('Btn')
        $edit.ToolTip = $t.FullName
        $edit.Add_Click({ param($src) Open-InEditor ([string]$src.ToolTip) })
        [Windows.Controls.Grid]::SetColumn($edit, 1)
        [void]$row.Children.Add($info)
        [void]$row.Children.Add($edit)
        if (-not $first) {
            $line = New-Object Windows.Controls.Border -Property @{ Height = 1; Margin = '0,0,0,0' }
            $line.Background = $w.FindResource('Edge')
            [void]$m.MfList.Children.Add($line)
        }
        [void]$m.MfList.Children.Add($row)
        $first = $false
    }
    $pc = Get-MasterEnvFile
    $m.MfThisPc.Text = if ($pc) { "On This PC, the app reads variables from $([IO.Path]::GetFileName($pc))." } else { '' }
    $m.MfOpenFolder.Add_Click({ Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$script:ComposeDir`"" })
    $m.MfClose.Add_Click({ if ($script:MasterFolderBox) { $script:MasterFolderBox.Window.Close() } })
    $script:MasterFolderBox = $m
    [void]$w.ShowDialog()
    $script:MasterFolderBox = $null
}

# ---------------------------------------------------------------------------
# SSH key help: the one-time key setup. The two commands are in read-only boxes, so they can be
# selected, and each has a Copy button.
# ---------------------------------------------------------------------------
$keyHelpXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="SSH key help" Width="620" SizeToContent="Height" ResizeMode="NoResize" WindowStartupLocation="CenterOwner" ShowInTaskbar="False"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED--></Window.Resources>
    <StackPanel Margin="18,16,18,16">
        <TextBlock Text="The app signs in with an SSH key, so it never asks for a password. Set one up once:" TextWrapping="Wrap"/>
        <TextBlock Text="1. In PowerShell on this PC, make a key (press Enter at each question):" TextWrapping="Wrap" Margin="0,12,0,4"/>
        <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBox x:Name="KhCmd1" Style="{StaticResource Field}" IsReadOnly="True" FontFamily="Consolas" TextWrapping="Wrap"/>
            <Button x:Name="KhCopy1" Grid.Column="1" Content="Copy" Tag="&#xE8C8;" Style="{StaticResource Btn}" Margin="8,0,0,0" VerticalAlignment="Top"/>
        </Grid>
        <TextBlock Text="2. Copy it to the machine (type that machine's password once):" TextWrapping="Wrap" Margin="0,12,0,4"/>
        <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBox x:Name="KhCmd2" Style="{StaticResource Field}" IsReadOnly="True" FontFamily="Consolas" TextWrapping="Wrap"/>
            <Button x:Name="KhCopy2" Grid.Column="1" Content="Copy" Tag="&#xE8C8;" Style="{StaticResource Btn}" Margin="8,0,0,0" VerticalAlignment="Top"/>
        </Grid>
        <TextBlock Text="3. Press Test connection." TextWrapping="Wrap" Margin="0,12,0,0"/>
        <TextBlock TextWrapping="Wrap" Margin="0,12,0,0" Foreground="{StaticResource SoftInk}"
                   Text="Synology: turn on SSH in Control Panel &gt; Terminal &amp; SNMP, turn on the user home service in Control Panel &gt; User &amp; Group &gt; Advanced, and use an administrator account. If Test says permission denied for docker, run once on the NAS: sudo synogroup --add docker &lt;your user&gt;, then sudo chown root:docker /var/run/docker.sock."/>
        <Grid Margin="0,16,0,0">
            <TextBlock x:Name="KhNote" Foreground="{StaticResource Ok}" VerticalAlignment="Center"/>
            <Button x:Name="KhOk" Content="OK" Style="{StaticResource PrimaryBtn}" HorizontalAlignment="Right" MinWidth="80" IsDefault="True" IsCancel="True"/>
        </Grid>
    </StackPanel>
</Window>
'@

function Show-KeyHelp($Owner, [string]$Login, [string]$Port) {
    $w = New-XamlObject $keyHelpXaml
    $w.Owner = $Owner
    if ($window.Icon) { $w.Icon = $window.Icon }
    $k = @{ Window = $w }
    foreach ($n in 'KhCmd1', 'KhCmd2', 'KhCopy1', 'KhCopy2', 'KhNote', 'KhOk') { $k[$n] = $w.FindName($n) }
    $k.KhCmd1.Text = 'ssh-keygen -t ed25519'
    $k.KhCmd2.Text = "type `$env:USERPROFILE\.ssh\id_ed25519.pub | ssh$Port $Login `"mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 700 ~/.ssh && chmod 600 ~/.ssh/authorized_keys`""
    $k.KhCopy1.Add_Click({ Copy-KeyHelpCommand 1 })
    $k.KhCopy2.Add_Click({ Copy-KeyHelpCommand 2 })
    $k.KhOk.Add_Click({ if ($script:KeyHelp) { $script:KeyHelp.Window.Close() } })
    $script:KeyHelp = $k
    [void]$w.ShowDialog()
    $script:KeyHelp = $null
}

function Copy-KeyHelpCommand([int]$Step) {
    $k = $script:KeyHelp
    if (-not $k) { return }
    $box = $k["KhCmd$Step"]
    try {
        [Windows.Clipboard]::SetText($box.Text)
        $k.KhNote.Foreground = $k.Window.FindResource('Ok')
        $k.KhNote.Text = "Step $Step command copied."
    } catch {
        $k.KhNote.Foreground = $k.Window.FindResource('Bad')
        $k.KhNote.Text = 'The clipboard is busy. Select the text and press Ctrl+C instead.'
    }
    $box.Focus() | Out-Null
    $box.SelectAll()
}

function Show-Machines {
    $w = New-XamlObject $machinesXaml
    $w.Owner = $window
    if ($window.Icon) { $w.Icon = $window.Icon }
    $f = @{ Window = $w; Loading = $false; Current = -1; List = (New-Object System.Collections.ArrayList); TestRunner = $null; TestTimer = $null }
    foreach ($n in 'LstMachines', 'BtnAddMachine', 'BtnRemoveMachine', 'MachineForm', 'TxtMName', 'TxtMLogin', 'TxtMPort', 'TxtMFolder', 'TxtMProject', 'CmbMEnv', 'TxtMDocker', 'TxtMWeb', 'TxtMPortainer',
        'BtnTestMachine', 'BtnKeyHelp', 'TxtMTest', 'BtnSaveMachines') { $f[$n] = $w.FindName($n) }
    $script:MachinesForm = $f
    [void]$f.CmbMEnv.Items.Add('(leave .env as it is)')
    if ($script:ComposeDir) { foreach ($t in @(Get-ChildItem -LiteralPath $script:ComposeDir -Filter 'Env_*' -File -ErrorAction SilentlyContinue)) { [void]$f.CmbMEnv.Items.Add($t.Name) } }
    foreach ($m in @($script:Settings.Machines)) {
        $copy = [ordered]@{}
        foreach ($k in $m.Keys) { $copy[$k] = $m[$k] }
        [void]$f.List.Add($copy)
        [void]$f.LstMachines.Items.Add($m.Name)
    }
    $f.LstMachines.Add_SelectionChanged({ $f = $script:MachinesForm; if ($f.Loading) { return }; Save-MachineForm; Show-MachineForm })
    foreach ($n in 'TxtMName', 'TxtMLogin', 'TxtMPort', 'TxtMFolder', 'TxtMProject', 'TxtMDocker', 'TxtMWeb', 'TxtMPortainer') { $f[$n].Add_TextChanged({ Save-MachineForm }) }
    $f.CmbMEnv.Add_SelectionChanged({ Save-MachineForm })
    $f.BtnAddMachine.Add_Click({
            $f = $script:MachinesForm
            Save-MachineForm
            $pick = @($f.CmbMEnv.Items | Where-Object { $_ -match '^Env_' } | Select-Object -First 1)
            [void]$f.List.Add([ordered]@{ Name = ''; Login = ''; Port = ''; Folder = ''; Project = ''; EnvFile = $(if ($pick.Count) { [string]$pick[0] } else { '' }); Docker = 'docker'; WebHost = '' })
            [void]$f.LstMachines.Items.Add('(new machine)')
            $f.LstMachines.SelectedIndex = $f.List.Count - 1
            [void]$f.TxtMName.Focus()
        })
    $f.BtnRemoveMachine.Add_Click({
            $f = $script:MachinesForm
            $i = $f.LstMachines.SelectedIndex
            if ($i -lt 0) { return }
            $f.Loading = $true
            $f.List.RemoveAt($i)
            $f.LstMachines.Items.RemoveAt($i)
            $f.Current = -1
            $f.Loading = $false
            $f.LstMachines.SelectedIndex = [Math]::Min($i, $f.List.Count - 1)
            Show-MachineForm
        })
    $f.BtnKeyHelp.Add_Click({
            $f = $script:MachinesForm
            $m = Get-MachineFormValues
            $login = if ($m.Login) { $m.Login } else { 'user@address' }
            $port = if ($m.Port) { " -p $($m.Port)" } else { '' }
            Show-KeyHelp $f.Window $login $port
        })
    $f.BtnTestMachine.Add_Click({
            $f = $script:MachinesForm
            $m = Get-MachineFormValues
            $problem = Test-MachineValues $m @($m)
            if ($problem) { $f.TxtMTest.Text = $problem; return }
            $ssh = Find-Ssh
            if (-not $ssh) { $f.TxtMTest.Text = "ssh.exe wasn't found. Turn on the OpenSSH Client in Windows Settings > System > Optional features."; return }
            if ($f.TestRunner) { $f.TestRunner.Kill() }
            $d = $m.Docker
            $file = if ($script:ComposePath) { [IO.Path]::GetFileName($script:ComposePath) } else { 'docker-compose.yml' }
            $cmd = (Get-RemotePathPrefix) + $d + " version --format 'engine {{.Server.Version}}' && " + $d + " compose version --short && if [ -f " + (ConvertTo-ShQuote ($m.Folder + '/' + $file)) + " ]; then echo 'compose file: found'; else echo 'compose file: not there yet (use Send)'; fi && if [ -f " + (ConvertTo-ShQuote ($m.Folder + '/.env')) + " ]; then echo '.env: found'; else echo '.env: not there yet'; fi" + '; echo running projects: $(' + $d + ' ps --format ''{{.Label "com.docker.compose.project"}}'' | sort | uniq -c | tr -s '' '' | tr ''\n'' '','')'
            $f.TxtMTest.Text = "Connecting to $($m.Login)..."
            try { $f.TestRunner = New-Object Dcm.Runner($ssh, [string[]](@(Get-SshArguments $m) + @($cmd)), $env:USERPROFILE, $true) }
            catch { $f.TxtMTest.Text = "Couldn't start ssh: $($_.Exception.Message)"; return }
            $f.TestStarted = [DateTime]::Now
            $f.TestLogin = [string]$m.Login
            if (-not $f.TestTimer) {
                $f.TestTimer = New-Object Windows.Threading.DispatcherTimer
                $f.TestTimer.Interval = [TimeSpan]::FromMilliseconds(250)
                $f.TestTimer.Add_Tick({
                        $f = $script:MachinesForm
                        if (-not $f -or -not $f.TestRunner) { $this.Stop(); return }
                        $r = $f.TestRunner
                        if (-not $r.IsDone) {
                            if (([DateTime]::Now - $f.TestStarted).TotalSeconds -gt 30) { $r.Kill(); $f.TestRunner = $null; $f.TxtMTest.Text = "No answer after 30 seconds. Check the machine is switched on and connected to the network, and that the SSH login and port are right$(if ((([string]$f.TestLogin) -split '@')[-1] -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { ' (an IP address is often more reliable than a name)' })." }
                            return
                        }
                        $f.TestRunner = $null
                        $out = (($r.Output -split "`r?`n") | Where-Object { $_.Trim() }) -join '   ·   '
                        if ($r.ExitCode -eq 0) { $f.TxtMTest.Text = "Connected. Docker $out" }
                        else {
                            $err = Get-FirstLines $r.Error 3
                            $hint = if ($err -match 'Permission denied \(publickey') { ' The SSH key isn''t set up for this user yet: see SSH key help.' }
                            elseif ($err -match 'permission denied.*docker\.sock') { ' This user isn''t allowed to use Docker: see SSH key help.' }
                            elseif ($err -match 'not found') { ' Docker wasn''t found: try /usr/local/bin/docker as the Docker command.' }
                            else { '' }
                            $f.TxtMTest.Text = "Didn't work (exit code $($r.ExitCode)): $err $out$hint"
                        }
                    })
            }
            $f.TestTimer.Start()
        })
    $f.BtnSaveMachines.Add_Click({
            $f = $script:MachinesForm
            Save-MachineForm
            $all = @($f.List)
            foreach ($m in $all) {
                $problem = Test-MachineValues $m $all
                if ($problem) { [void]$script:MsgBox.InvokeReturnAsIs($f.Window, $problem, 'Machines', 'OK', 'Warning'); return }
            }
            $old = Get-Machine
            $script:Settings.Machines = @(foreach ($m in $all) { ConvertTo-Machine $m })
            $now = @($script:Settings.Machines | Where-Object { $old -and $_.Name -eq $old.Name })
            $f.Saved = $true
            $f.Window.Close()
            if ($old -and -not $now.Count) { Set-Machine '' }
            elseif ($old -and (($now[0] | ConvertTo-Json -Compress) -ne ($old | ConvertTo-Json -Compress))) { Set-Machine $old.Name }
            else { Save-Settings; Update-MachineList }
        })
    if ($f.List.Count) {
        $cur = [string]$script:Settings.Machine
        $idx = 0
        for ($i = 0; $i -lt $f.List.Count; $i++) { if ($f.List[$i].Name -eq $cur) { $idx = $i } }
        $f.LstMachines.SelectedIndex = $idx
    }
    Show-MachineForm
    [void]$w.ShowDialog()
    if ($f.TestRunner) { $f.TestRunner.Kill() }
    if ($f.TestTimer) { $f.TestTimer.Stop() }
    $script:MachinesForm = $null
    Update-MachineList
}

