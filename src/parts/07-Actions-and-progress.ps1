# ---------------------------------------------------------------------------
# Actions. Each job is a list of docker commands run one after another; jobs
# queue up and run one at a time, with their output in the activity log.
# ---------------------------------------------------------------------------
function Add-Job([string]$Label, [object[]]$Steps, [switch]$Reload, [scriptblock]$OnSuccess) {
    $steps = @($Steps | Where-Object { $_ })
    if (-not $steps.Count) { return }
    if (-not (Test-DockerReady)) {
        $what = if (Get-Machine) { "ssh.exe wasn't found" } else { "docker.exe wasn't found" }
        [void]$script:MsgBox.InvokeReturnAsIs($window, "$what, so nothing can be started.", $script:AppName, 'OK', 'Warning'); return
    }
    $script:JobQueue.Enqueue(@{ Label = $Label; Steps = $steps; Index = 0; Runner = $null; Failed = $false; Reload = [bool]$Reload; OnSuccess = $OnSuccess })
    $script:Timer.Interval = [TimeSpan]::FromMilliseconds(200)
    Update-BusyState
    Update-Jobs
}

function New-ComposeStep([string[]]$Arguments, [switch]$AllowFail) {
    return @{ Args = @(Get-ComposeArguments) + $Arguments; AllowFail = [bool]$AllowFail }
}

function New-DockerStep([string[]]$Arguments, [switch]$AllowFail) {
    return @{ Args = $Arguments; AllowFail = [bool]$AllowFail }
}

function Update-Jobs {
    $job = $script:CurrentJob
    if ($job) {
        $r = $job.Runner
        $line = $null
        $n = 0
        while ($n -lt 400 -and $r.Lines.TryDequeue([ref]$line)) { Write-Activity ('    ' + $line) -Plain; Add-ProgressLine $line; if ($line.Trim() -and $null -ne $job.StepLines -and $job.StepLines.Count -lt 200) { [void]$job.StepLines.Add($line.Trim()) }; $n++ }
        if (-not $r.IsDone -or -not $r.Lines.IsEmpty) { return }
        $step = $job.Steps[$job.Index]
        if ($r.ExitCode -ne 0 -and -not $step.AllowFail) {
            $job.Failed = $true
            Write-Activity "Failed (exit code $($r.ExitCode)): $($job.Label)"
            Complete-Job $job
            return
        }
        $job.Index++
        if ($job.Index -ge $job.Steps.Count) { Write-Activity "Done: $($job.Label)"; Complete-Job $job; return }
        Start-JobStep $job
        return
    }
    if ($script:JobQueue.Count -gt 0) {
        $job = $script:JobQueue.Dequeue()
        $script:CurrentJob = $job
        Write-Activity "$($job.Label)..."
        Show-JobProgress $job
        Start-JobStep $job
        Update-BusyState
    }
}

function Start-JobStep($Job) {
    $step = $Job.Steps[$Job.Index]
    $Job.StepLines = New-Object System.Collections.ArrayList
    try {
        if ($step.Exe -eq 'ssh') {
            $ssh = Find-Ssh
            if (-not $ssh) { throw "ssh.exe wasn't found." }
            $Job.Runner = New-Object Dcm.Runner($ssh, [string[]]$step.Args, $script:ComposeDir, $false, [string]$step.Stdin)
            $Job.Runner.CommandLine = $step.Display
        } else {
            $Job.Runner = New-DockerRunner ([string[]]$step.Args) $false
        }
        Write-Activity ('  > ' + (Get-ShortCommand $Job.Runner.CommandLine)) -Plain
        Update-JobProgress $Job
    } catch {
        $Job.Failed = $true
        Write-Activity "Couldn't start docker: $($_.Exception.Message)"
        $Job.StartError = "Couldn't start docker: $($_.Exception.Message)"
        Complete-Job $Job
    }
}

# Hides the -f/--project-directory noise in the log.
function Get-ShortCommand([string]$CommandLine) {
    return ($CommandLine -replace ' --ansi never --progress plain', '' -replace ' -f ("[^"]+"|\S+) --project-directory ("[^"]+"|\S+)( -p \S+)?', '')
}

function Complete-Job($Job) {
    Complete-JobProgress $Job
    $script:CurrentJob = $null
    Update-BusyState
    $script:NextPoll = [DateTime]::MinValue
    if ($Job.Reload) { Request-ConfigLoad }
    if (-not $Job.Failed -and $Job.OnSuccess) {
        try { & $Job.OnSuccess } catch { Write-Activity "Internal error: $($_.Exception.Message)" }
    }
    if (-not $script:JobQueue.Count) {
        Start-LocalDigestScan
        if ($script:DiskForm) { Update-DiskWindow }
    }
    [void]$script:FinishedJobs.Add(@{ Label = $Job.Label; Failed = [bool]$Job.Failed; Cancelled = [bool]$Job.Cancelled; Error = (Get-JobErrorLine $Job) })
    if (-not $script:JobQueue.Count) {
        $done = @($script:FinishedJobs)
        $script:FinishedJobs.Clear()
        Show-Finished $done
    }
    if (-not $window.IsVisible -and $script:Tray) {
        $icon = if ($Job.Failed) { [Windows.Forms.ToolTipIcon]::Error } else { [Windows.Forms.ToolTipIcon]::Info }
        $text = if ($Job.Failed) { "Failed: $($Job.Label)" } else { "Done: $($Job.Label)" }
        $script:Tray.ShowBalloonTip(4000, $script:AppName, $text, $icon)
    }
}

function Stop-CurrentJob {
    $job = $script:CurrentJob
    if (-not $job) { return }
    $job.Runner.Kill()
    $job.Index = $job.Steps.Count
    Write-Activity "Cancelled: $($job.Label)"
    $job.Failed = $true
    $job.Cancelled = $true
    Complete-Job $job
    foreach ($q in @($script:JobQueue.ToArray())) { Write-Activity "Cancelled: $($q.Label)" }
    $script:JobQueue.Clear()
}

# ---------------------------------------------------------------------------
# Progress window: shows the running job (start, stop, update, send...) with
# Docker's output as it arrives. It closes itself a few seconds after a job
# succeeds, and stays open when one fails.
# ---------------------------------------------------------------------------
$progressXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Working" Width="760" Height="420" MinWidth="460" MinHeight="260" WindowStartupLocation="CenterOwner" ShowInTaskbar="False"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED--></Window.Resources>
    <DockPanel Margin="16">
        <StackPanel DockPanel.Dock="Top">
            <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <TextBlock x:Name="PrgGlyph" FontFamily="Segoe MDL2 Assets" FontSize="20" Text="&#xE895;" Foreground="{StaticResource Accent}"
                           VerticalAlignment="Center" Margin="0,0,10,0"/>
                <StackPanel Grid.Column="1">
                    <TextBlock x:Name="PrgTitle" FontSize="16" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
                    <TextBlock x:Name="PrgStep" Foreground="{StaticResource SoftInk}" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
                </StackPanel>
            </Grid>
            <ProgressBar x:Name="PrgBar" Height="8" Margin="0,12,0,4" Minimum="0" Maximum="1"
                         Foreground="{StaticResource Accent}" Background="{StaticResource AccentSoft}" BorderThickness="0"/>
            <ProgressBar x:Name="PrgBusyBar" Height="3" Margin="0,0,0,10" IsIndeterminate="True"
                         Foreground="{StaticResource Accent}" Background="Transparent" BorderThickness="0"/>
        </StackPanel>
        <Grid DockPanel.Dock="Bottom" Margin="0,12,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBlock x:Name="PrgNote" Foreground="{StaticResource SoftInk}" VerticalAlignment="Center" TextWrapping="Wrap"/>
            <StackPanel Grid.Column="1" Orientation="Horizontal">
                <Button x:Name="PrgCancel" Content="Cancel" Tag="&#xE711;" Style="{StaticResource Btn}"
                        ToolTip="Stop what Docker is doing now, and anything waiting"/>
                <Button x:Name="PrgClose" Content="Hide" Style="{StaticResource PrimaryBtn}" Margin="0"
                        ToolTip="Close this window. The work carries on, and the Activity log keeps the details."/>
            </StackPanel>
        </Grid>
        <TextBox x:Name="PrgOutput" IsReadOnly="True" FontFamily="Consolas" FontSize="12" TextWrapping="NoWrap"
                 VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto"
                 Background="{StaticResource Card}" Foreground="{StaticResource Ink}" BorderBrush="{StaticResource Edge}"/>
    </DockPanel>
</Window>
'@

$script:ProgressForm = $null

function Show-JobProgress($Job) {
    if (-not $script:Settings.ShowProgress -or -not $window.IsVisible) { return }
    $p = $script:ProgressForm
    if (-not $p) {
        $w = New-XamlObject $progressXaml
        $w.Owner = $window
        if ($window.Icon) { $w.Icon = $window.Icon }
        $p = @{ Window = $w; CloseAt = $null; Lines = 0 }
        foreach ($n in 'PrgGlyph', 'PrgTitle', 'PrgStep', 'PrgBar', 'PrgBusyBar', 'PrgNote', 'PrgCancel', 'PrgClose', 'PrgOutput') { $p[$n] = $w.FindName($n) }
        $p.PrgCancel.Add_Click({
                if ($script:CurrentJob -and (Confirm-Action "Stop $($script:CurrentJob.Label)?`n`nThe docker command is stopped part way, and anything waiting is cancelled.")) { Stop-CurrentJob }
            })
        $p.PrgClose.Add_Click({ if ($script:ProgressForm) { $script:ProgressForm.Window.Close() } })
        $w.Add_Closed({ $script:ProgressForm = $null })
        $script:ProgressForm = $p
        $w.Show()
    }
    $p.CloseAt = $null
    if ($p.Lines) { $p.PrgOutput.AppendText("`r`n") }
    $p.PrgOutput.AppendText("== $($Job.Label) ==`r`n")
    $p.Lines++
    $p.Window.Title = 'Working - ' + (Get-MachineName)
    $p.PrgTitle.Text = $Job.Label
    $p.PrgGlyph.Text = [string][char]0xE895
    $p.PrgGlyph.Foreground = $p.Window.FindResource('Accent')
    $p.PrgBar.Value = 0
    $p.PrgBusyBar.Visibility = 'Visible'
    $p.PrgCancel.Visibility = 'Visible'
    $p.PrgClose.Content = 'Hide'
    Update-JobProgressNote
}

function Update-JobProgressNote {
    $p = $script:ProgressForm
    if (-not $p) { return }
    $waiting = $script:JobQueue.Count
    $p.PrgNote.Text = if ($waiting) { "$waiting more waiting after this." } else { 'Hide closes this window; the work carries on.' }
}

function Update-JobProgress($Job) {
    $p = $script:ProgressForm
    if (-not $p -or -not $Job.Runner) { return }
    $n = $Job.Steps.Count
    $p.PrgStep.Text = ('Step {0} of {1}:  {2}' -f ($Job.Index + 1), $n, (Get-ShortCommand $Job.Runner.CommandLine))
    $p.PrgBar.Value = $Job.Index / [Math]::Max(1, $n)
    $p.PrgOutput.AppendText('> ' + (Get-ShortCommand $Job.Runner.CommandLine) + "`r`n")
    $p.PrgOutput.ScrollToEnd()
    Update-JobProgressNote
}

function Add-ProgressLine([string]$Line) {
    $p = $script:ProgressForm
    if (-not $p) { return }
    # Keep the box light: after 3000 lines, drop the oldest half.
    if ($p.PrgOutput.LineCount -gt 3000) { $t = $p.PrgOutput.Text; $p.PrgOutput.Text = $t.Substring([Math]::Min($t.Length, [int]($t.Length / 2))) }
    $p.PrgOutput.AppendText('  ' + $Line + "`r`n")
    $p.PrgOutput.ScrollToEnd()
}

function Complete-JobProgress($Job) {
    $p = $script:ProgressForm
    if (-not $p) { return }
    $more = ($script:JobQueue.Count -gt 0)
    if ($more) { return }
    $p.PrgBusyBar.Visibility = 'Collapsed'
    $p.PrgCancel.Visibility = 'Collapsed'
    $p.PrgClose.Content = 'Close'
    if ($Job.Failed) {
        $p.PrgBar.Value = $Job.Index / [Math]::Max(1, $Job.Steps.Count)
        $p.PrgGlyph.Text = [string][char]0xEA39
        $p.PrgGlyph.Foreground = $p.Window.FindResource('Bad')
        $p.PrgStep.Text = 'Failed. The lines above say what Docker reported.'
        $p.PrgNote.Text = ''
        $p.PrgOutput.AppendText("Failed.`r`n")
        $p.CloseAt = $null
    } else {
        $p.PrgBar.Value = 1
        $p.PrgGlyph.Text = [string][char]0xE930
        $p.PrgGlyph.Foreground = $p.Window.FindResource('Ok')
        $p.PrgStep.Text = 'Done.'
        $p.PrgNote.Text = ''
        $p.PrgOutput.AppendText("Done.`r`n")
        $p.CloseAt = [DateTime]::Now.AddSeconds(10)
        $p.PrgClose.Content = 'Close (10)'
    }
    $p.PrgOutput.ScrollToEnd()
}

# ---------------------------------------------------------------------------
# Finished box: when Docker has finished what it was asked to do and the
# progress window isn't showing (Hide was pressed, or it's turned off), a small
# box in the bottom-right corner of the screen says how it went. It stays on
# top without taking the focus. Success closes itself after 10 seconds; a
# failure stays until it's closed. Jobs finishing close together share one box.
# ---------------------------------------------------------------------------
$finishedXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Finished" Width="440" SizeToContent="Height" ResizeMode="NoResize" WindowStartupLocation="Manual" ShowInTaskbar="False"
        Topmost="True" ShowActivated="False" WindowStyle="ToolWindow"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED--></Window.Resources>
    <StackPanel Margin="16">
        <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <TextBlock x:Name="FinGlyph" FontFamily="Segoe MDL2 Assets" FontSize="20" VerticalAlignment="Center" Margin="0,0,10,0"/>
            <TextBlock x:Name="FinTitle" Grid.Column="1" FontSize="16" FontWeight="SemiBold" VerticalAlignment="Center"/>
        </Grid>
        <TextBlock x:Name="FinList" TextWrapping="Wrap" Margin="0,8,0,0" LineHeight="20"/>
        <TextBlock x:Name="FinError" Foreground="{StaticResource SoftInk}" TextWrapping="Wrap" Margin="0,8,0,0" FontSize="12"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,12,0,0">
            <Button x:Name="FinLog" Content="Show log" Tag="&#xE9F9;" Style="{StaticResource Btn}"/>
            <Button x:Name="FinClose" Content="Close" Style="{StaticResource PrimaryBtn}" IsCancel="True" Margin="0"/>
        </StackPanel>
    </StackPanel>
</Window>
'@

# Bottom-right corner of the screen the main window is on (in WPF units).
function Set-FinishedPosition {
    $f = $script:FinishedForm
    if (-not $f) { return }
    $w = $f.Window
    try {
        $hwnd = (New-Object Windows.Interop.WindowInteropHelper($window)).Handle
        $area = [Windows.Forms.Screen]::FromHandle($hwnd).WorkingArea
        $src = [Windows.PresentationSource]::FromVisual($window)
        $m = if ($src) { $src.CompositionTarget.TransformFromDevice } else { [Windows.Media.Matrix]::Identity }
        $br = $m.Transform((New-Object Windows.Point($area.Right, $area.Bottom)))
    } catch {
        # Expected before the main window has a handle: use the main screen's work area instead.
        $wa = [Windows.SystemParameters]::WorkArea
        $br = New-Object Windows.Point($wa.Right, $wa.Bottom)
    }
    $w.Left = $br.X - $w.ActualWidth - 16
    $w.Top = $br.Y - $w.ActualHeight - 16
}

# The line most likely to say what went wrong in the step that failed.
function Get-JobErrorLine($Job) {
    if ($Job.StartError) { return [string]$Job.StartError }
    $lines = @($Job.StepLines)
    $hit = @($lines | Where-Object { $_ -match '(?i)error|denied|not found|unknown|no such|failed|cannot|refused|invalid' } | Select-Object -First 1)
    if ($hit.Count) { return [string]$hit[0] }
    if ($lines.Count) { return [string]$lines[-1] }
    return ''
}

function Show-Finished([object[]]$Jobs) {
    if (-not $Jobs.Count -or -not $script:Settings.ShowFinished) { return }
    if ($script:ProgressForm -and $script:ProgressForm.Window.IsVisible) { return }
    $f = $script:FinishedForm
    if (-not $f) {
        $w = New-XamlObject $finishedXaml
        if ($window.Icon) { $w.Icon = $window.Icon }
        $f = @{ Window = $w; Items = (New-Object System.Collections.ArrayList); CloseAt = $null }
        foreach ($n in 'FinGlyph', 'FinTitle', 'FinList', 'FinError', 'FinLog', 'FinClose') { $f[$n] = $w.FindName($n) }
        $f.FinClose.Add_Click({ if ($script:FinishedForm) { $script:FinishedForm.Window.Close() } })
        $f.FinLog.Add_Click({
                Show-MainWindow
                Set-ActivityVisible $true
                $ui.ChkActivity.IsChecked = $true
                $ui.TxtLog.ScrollToEnd()
                if ($script:FinishedForm) { $script:FinishedForm.Window.Close() }
            })
        $w.Add_SizeChanged({ Set-FinishedPosition })
        $w.Add_Closed({ $script:FinishedForm = $null })
        $script:FinishedForm = $f
    }
    foreach ($j in $Jobs) { [void]$f.Items.Add($j) }
    $failed = @($f.Items | Where-Object { $_.Failed -and -not $_.Cancelled })
    $f.Window.Title = 'Docker Container Manager - ' + (Get-MachineName)
    if ($failed.Count) {
        $f.FinTitle.Text = "Didn't work"
        $f.FinGlyph.Text = [string][char]0xEA39
        $f.FinGlyph.Foreground = $f.Window.FindResource('Bad')
        $err = [string]$failed[-1].Error
        $f.FinError.Text = if ($err) { "Docker said: $err" } else { 'The Activity log shows what Docker said.' }
        $f.FinError.Visibility = 'Visible'
        $f.FinLog.Visibility = 'Visible'
        $f.CloseAt = $null
        $f.FinClose.Content = 'Close'
    } else {
        $allCancelled = (@($f.Items | Where-Object { $_.Cancelled }).Count -eq $f.Items.Count)
        $f.FinTitle.Text = if ($allCancelled) { 'Cancelled' } else { 'Done' }
        $f.FinGlyph.Text = if ($allCancelled) { [string][char]0xE711 } else { [string][char]0xE930 }
        $f.FinGlyph.Foreground = $f.Window.FindResource($(if ($allCancelled) { 'SoftInk' } else { 'Ok' }))
        $f.FinError.Visibility = 'Collapsed'
        $f.FinLog.Visibility = 'Collapsed'
        $f.CloseAt = [DateTime]::Now.AddSeconds(10)
        $f.FinClose.Content = 'Close (10)'
    }
    $lines = foreach ($j in @($f.Items | Select-Object -Last 5)) {
        $what = if ($j.Cancelled) { 'Cancelled' } elseif ($j.Failed) { 'Failed' } else { 'Done' }
        '{0}:  {1}' -f $what, $j.Label
    }
    if ($f.Items.Count -gt 5) { $lines = @("... and $($f.Items.Count - 5) earlier") + @($lines) }
    $f.FinList.Text = ($lines -join "`n")
    if (-not $f.Window.IsVisible) { $f.Window.Show() }
    Set-FinishedPosition
}

# Called by the heartbeat: counts down on the Close button after a success.
function Update-FinishedWindow {
    $f = $script:FinishedForm
    if (-not $f -or -not $f.CloseAt) { return }
    $left = [int][Math]::Ceiling(($f.CloseAt - [DateTime]::Now).TotalSeconds)
    if ($left -le 0) { $f.Window.Close(); return }
    $f.FinClose.Content = "Close ($left)"
}

# Called by the heartbeat: counts down on the Close button and closes the window 10 seconds after a success.
function Update-ProgressWindow {
    $p = $script:ProgressForm
    if (-not $p -or -not $p.CloseAt) { return }
    $left = [int][Math]::Ceiling(($p.CloseAt - [DateTime]::Now).TotalSeconds)
    if ($left -le 0) { $p.Window.Close(); return }
    $p.PrgClose.Content = "Close ($left)"
}

function Update-BusyState {
    $busy = ($null -ne $script:CurrentJob)
    $ui.PrgBusy.Visibility = if ($busy) { 'Visible' } else { 'Collapsed' }
    $ui.BtnCancel.Visibility = if ($busy) { 'Visible' } else { 'Collapsed' }
    $waiting = $script:JobQueue.Count
    $ui.TxtBusy.Text = if ($busy) { $script:CurrentJob.Label + $(if ($waiting) { "  (+$waiting waiting)" } else { '' }) } else { '' }
}

function Format-Names([object[]]$Rows, [int]$Max = 4) {
    $names = @($Rows | ForEach-Object Service)
    if ($names.Count -le $Max) { return ($names -join ', ') }
    return ('{0} and {1} more' -f (($names | Select-Object -First $Max) -join ', '), ($names.Count - $Max))
}

function Confirm-Action([string]$Text) {
    return ($script:MsgBox.InvokeReturnAsIs($window, $Text, $script:AppName, 'YesNo', 'Question') -eq 'Yes')
}

function Invoke-Start([object[]]$Rows, [string]$Label) {
    $svc = @($Rows | Where-Object InCompose | ForEach-Object Service)
    $orph = @($Rows | Where-Object { -not $_.InCompose -and $_.HasContainer -and -not $_.IsRunning } | ForEach-Object ContainerName)
    if (-not $Label) { $Label = 'Start ' + (Format-Names $Rows) }
    $steps = @()
    if ($svc.Count) { $steps += New-ComposeStep (@('up', '-d') + $svc) }
    if ($orph.Count) { $steps += New-DockerStep (@('start') + $orph) }
    Add-Job $Label $steps
}

function Invoke-Stop([object[]]$Rows, [string]$Label) {
    $running = @($Rows | Where-Object IsRunning)
    if (-not $running.Count) { return }
    $svc = @($running | Where-Object InCompose | ForEach-Object Service)
    $orph = @($running | Where-Object { -not $_.InCompose } | ForEach-Object ContainerName)
    if (-not $Label) { $Label = 'Stop ' + (Format-Names $running) }
    $steps = @()
    if ($svc.Count) { $steps += New-ComposeStep (@('stop') + $svc) }
    if ($orph.Count) { $steps += New-DockerStep (@('stop') + $orph) }
    Add-Job $Label $steps
}

function Invoke-Restart([object[]]$Rows) {
    $have = @($Rows | Where-Object HasContainer)
    if (-not $have.Count) { return }
    $svc = @($have | Where-Object InCompose | ForEach-Object Service)
    $orph = @($have | Where-Object { -not $_.InCompose } | ForEach-Object ContainerName)
    $steps = @()
    if ($svc.Count) { $steps += New-ComposeStep (@('restart') + $svc) }
    if ($orph.Count) { $steps += New-DockerStep (@('restart') + $orph) }
    Add-Job ('Restart ' + (Format-Names $have)) $steps
}

# Recreates services without changing whether they run: running ones with
# "up -d", the rest with "up --no-start" (made fresh, left stopped).
function Get-RecreateSteps([object[]]$Rows, [switch]$Force) {
    $extra = if ($Force) { @('--force-recreate') } else { @() }
    $run = @($Rows | Where-Object { $_.InCompose -and $_.IsRunning } | ForEach-Object Service)
    $idle = @($Rows | Where-Object { $_.InCompose -and -not $_.IsRunning -and $_.HasContainer } | ForEach-Object Service)
    $steps = @()
    if ($run.Count) { $steps += New-ComposeStep (@('up', '-d', '--no-deps') + $extra + $run) }
    if ($idle.Count) { $steps += New-ComposeStep (@('up', '--no-start', '--no-deps') + $extra + $idle) }
    return $steps
}

function Invoke-Update([object[]]$Rows, [string]$Label) {
    $rows = @($Rows | Where-Object InCompose)
    if (-not $rows.Count) { return }
    if (-not $Label) { $Label = 'Update ' + (Format-Names $rows) }
    $steps = @(New-ComposeStep (@('pull', '--ignore-buildable') + @($rows | ForEach-Object Service)))
    $steps += Get-RecreateSteps $rows
    if ($script:Settings.PruneAfterUpdate) { $steps += New-DockerStep @('image', 'prune', '-f') -AllowFail }
    Add-Job $Label $steps
}

function Invoke-Recreate([object[]]$Rows) {
    $rows = @($Rows | Where-Object { $_.InCompose -and $_.HasContainer })
    if (-not $rows.Count) { return }
    if (-not (Confirm-Action ("Recreate {0}?`n`nEach container is removed and made again from the compose file. Data in volumes and host folders is kept." -f (Format-Names $rows 8)))) { return }
    Add-Job ('Recreate ' + (Format-Names $rows)) (Get-RecreateSteps $rows -Force)
}

function Invoke-ApplyChanges {
    $rows = @($script:Rows | Where-Object Changed)
    if (-not $rows.Count) { return }
    $msg = "Recreate {0} container(s) so they pick up the changes in the compose file?`n`n{1}`n`nRunning ones are restarted; stopped ones stay stopped. Data in volumes and host folders is kept." -f $rows.Count, (Format-Names $rows 12)
    if (-not (Confirm-Action $msg)) { return }
    Add-Job ("Apply changes to " + (Format-Names $rows)) (Get-RecreateSteps $rows)
}

function Invoke-Remove([object[]]$Rows) {
    $rows = @($Rows | Where-Object HasContainer)
    if (-not $rows.Count) { return }
    $msg = "Remove {0}?`n`nThe container is stopped and deleted. Its image, volumes and data folders are kept" -f (Format-Names $rows 8)
    if (@($rows | Where-Object InCompose).Count) { $msg += ', and Start makes it again from the compose file' }
    if (-not (Confirm-Action ($msg + '.'))) { return }
    Add-Job ('Remove ' + (Format-Names $rows)) @(New-DockerStep (@('rm', '-f') + @($rows | ForEach-Object ContainerName)))
}

function Invoke-GroupAction([string]$What) {
    $key = $script:SelectedGroupKey
    $rows = Get-GroupRows $key
    $entry = @($script:Groups | Where-Object Key -eq $key)
    $name = if ($key -eq '*') { 'all containers' } elseif ($entry.Count) { $entry[0].Name } else { 'group' }
    switch ($What) {
        'start' {
            $todo = @($rows | Where-Object { -not $_.IsRunning })
            if (-not $todo.Count) { Set-Status "Everything in $name is already running."; return }
            if ($key -eq '*' -and -not (Confirm-Action "Start all $($todo.Count) containers that aren't running?")) { return }
            Invoke-Start $todo "Start $name"
        }
        'stop' {
            $todo = @($rows | Where-Object IsRunning)
            if (-not $todo.Count) { return }
            if (($script:Settings.ConfirmGroupStop -or $key -eq '*') -and -not (Confirm-Action "Stop the $($todo.Count) running container(s) in $($name)?")) { return }
            Invoke-Stop $todo "Stop $name"
        }
        'update' {
            $todo = @($rows | Where-Object InCompose)
            if (-not $todo.Count) { return }
            if (-not (Confirm-Action "Pull the newest images for the $($todo.Count) container(s) in $name and recreate the ones that changed?`n`nRunning ones are restarted on the new image; stopped ones stay stopped.")) { return }
            Invoke-Update $todo "Update $name"
        }
        'remove' { Invoke-Remove $rows }
    }
}

function Open-Url([string]$Url) {
    if (-not $Url) { return }
    if ($Url -notmatch '^(?i)https?://') { Set-Status "Not a web address: $Url"; return }
    # Ports published on another machine are on that machine, not on this PC.
    $m = Get-Machine
    if ($m) { $Url = $Url -replace '^(?i)(https?://)(localhost|127\.0\.0\.1)(?=[:/]|$)', ('${1}' + (Get-MachineHost $m)) }
    try { Start-Process -FilePath $Url } catch { Set-Status "Couldn't open $Url" }
}

# ---------------------------------------------------------------------------
# Background work (web requests) in a small pool of runspaces, so the window
# never waits on the network. The heartbeat collects the results.
# ---------------------------------------------------------------------------
$script:BgPool  = $null
$script:BgTasks = New-Object System.Collections.ArrayList

function Start-Background([scriptblock]$Work, [object[]]$Arguments, [scriptblock]$OnDone) {
    try {
        if (-not $script:BgPool) {
            $script:BgPool = [RunspaceFactory]::CreateRunspacePool(1, 4)
            $script:BgPool.Open()
        }
        $ps = [PowerShell]::Create()
        $ps.RunspacePool = $script:BgPool
        [void]$ps.AddScript($Work.ToString())
        foreach ($a in $Arguments) { [void]$ps.AddArgument($a) }
        $handle = $ps.BeginInvoke()
        [void]$script:BgTasks.Add(@{ PS = $ps; Handle = $handle; OnDone = $OnDone; Started = [DateTime]::Now })
        return $true
    } catch {
        Write-Activity "Couldn't start background work: $($_.Exception.Message)"
        return $false
    }
}

function Update-Background {
    if ($script:BgTasks.Count -eq 0) { return }
    foreach ($t in @($script:BgTasks)) {
        $timedOut = (([DateTime]::Now - $t.Started).TotalMinutes -gt 5)
        if (-not $t.Handle.IsCompleted -and -not $timedOut) { continue }
        $script:BgTasks.Remove($t)
        $out = @()
        $err = ''
        if (-not $t.Handle.IsCompleted) {
            $err = 'Timed out.'
            try { [void]$t.PS.BeginStop($null, $null) } catch { Write-Verbose 'Background task already ending.' }
        } else {
            try { $out = @($t.PS.EndInvoke($t.Handle)) } catch { $err = $_.Exception.Message }
            if (-not $err -and $t.PS.Streams.Error.Count) { $err = [string]$t.PS.Streams.Error[0] }
            $t.PS.Dispose()
        }
        try { & $t.OnDone $out $err } catch { Write-Activity "Internal error: $($_.Exception.Message)" }
    }
}

function Stop-Background {
    foreach ($t in @($script:BgTasks)) { try { [void]$t.PS.BeginStop($null, $null) } catch { Write-Verbose 'Background task already ending.' } }
    $script:BgTasks.Clear()
    if ($script:BgPool) { try { [void]$script:BgPool.BeginClose($null, $null) } catch { Write-Verbose 'Runspace pool already closed.' } }
}

