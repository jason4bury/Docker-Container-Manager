# ---------------------------------------------------------------------------
# Wiring up the main window
# ---------------------------------------------------------------------------
$ui.Grid.ItemsSource = $script:View
$ui.Grid.Add_PreviewMouseLeftButtonDown({
        param($s, $e)
        if ($script:Trace) { Write-Trace ("grid mouse down on {0}" -f $e.OriginalSource.GetType().Name) }
    })
$ui.LstGroups.ItemsSource = $script:Groups
foreach ($s in 'All', 'Running', 'Stopped', 'Problems', 'Changed', 'Updates available') { [void]$ui.CmbState.Items.Add($s) }
$ui.CmbState.SelectedIndex = 0
$ui.ChkActivity.IsChecked = [bool]$script:Settings.ShowActivity

$logo = Get-ImageSource 'Docker-Container-Manager.png'
if ($logo) { $ui.ImgLogo.Source = $logo; $window.Icon = $logo }
# Window and taskbar icon from the .ico: a BitmapFrame keeps every size in it, so Windows picks
# the right one. (The logo above stays as the fallback.)
$icoBytes = Get-AssetBytes 'Docker-Container-Manager.ico'
if ($icoBytes) {
    try { $window.Icon = [Windows.Media.Imaging.BitmapFrame]::Create((New-Object IO.MemoryStream (, $icoBytes)), 'None', 'OnLoad') }
    catch { Write-Verbose "Icon unreadable: $($_.Exception.Message)" }
}

# The Activity log's height, as last left by the splitter (kept within sensible bounds).
function Get-LogHeight {
    $h = 221
    try { $h = [int]$script:Settings.LogHeight } catch { $h = 221 }   # not a number in settings: use the usual height
    [Math]::Min(900, [Math]::Max(60, $h))
}

function Set-ActivityVisible([bool]$Show) {
    if ($Show) {
        $ui.LogPane.Visibility = 'Visible'; $ui.LogSplitter.Visibility = 'Visible'
        if ($ui.LogRow.Height.Value -lt 60) { $ui.LogRow.Height = New-Object Windows.GridLength((Get-LogHeight)) }
    } else {
        $ui.LogPane.Visibility = 'Collapsed'; $ui.LogSplitter.Visibility = 'Collapsed'
        $ui.LogRow.Height = New-Object Windows.GridLength(0)
    }
}
$ui.LogRow.Height = New-Object Windows.GridLength((Get-LogHeight))
Set-ActivityVisible ([bool]$script:Settings.ShowActivity)

$ui.ChkActivity.Add_Click({
        $script:Settings.ShowActivity = [bool]$ui.ChkActivity.IsChecked
        Set-ActivityVisible $script:Settings.ShowActivity
        Save-Settings
    })

$ui.BtnBrowse.Add_Click({ Select-ComposeFile })
$ui.CmbRecent.Add_SelectionChanged({
        if ($script:UpdatingRecent) { return }
        $item = $ui.CmbRecent.SelectedItem
        if ($item -and $item.Tag -eq $script:OtherComposeTag) {
            # Once the list has closed: back to the current file (nothing is saved or
            # reloaded), then the picker. Cancel leaves the current file selected.
            [void]$window.Dispatcher.BeginInvoke([Action] { Update-RecentList; Select-ComposeFile }, [Windows.Threading.DispatcherPriority]::Background)
            return
        }
        if ($item -and $item.Tag -and $item.Tag -ne $script:ComposePath) {
            if (Test-Path -LiteralPath $item.Tag) { Set-ComposeFile $item.Tag }
            else {
                [void]$script:MsgBox.InvokeReturnAsIs($window, "That compose file isn't there any more:`n$($item.Tag)", $script:AppName, 'OK', 'Warning')
                $script:Settings.RecentFiles = @($script:Settings.RecentFiles | Where-Object { $_ -ne $item.Tag })
                Save-Settings
                Update-RecentList
            }
        }
    })
$ui.BtnEditCompose.Add_Click({ Open-InEditor $script:ComposePath })
$ui.BtnEditEnv.Add_Click({
        if (-not $script:ComposeDir) { return }
        $envFile = Get-ConfigureEnvPath
        $em = Get-Machine
        if ($em -and -not $em.EnvFile -and -not (Test-Path -LiteralPath $envFile)) {
            [void]$script:MsgBox.InvokeReturnAsIs($window, "$($em.Name) keeps its own .env in $($em.Folder), and this folder has no .env to open. Change $($em.Name)'s values on the machine, or add new ones with Missing .env values.", $script:AppName, 'OK', 'Information')
            return
        }
        if ($em -and -not $em.EnvFile) {
            $ask = "$($em.Name) keeps its own .env in $($em.Folder), and this PC's .env is never sent there, so changing this PC's .env doesn't change $($em.Name).`n`nOpen this PC's .env anyway?"
            if ($script:MsgBox.InvokeReturnAsIs($window, $ask, $script:AppName, 'YesNo', 'Information') -ne 'Yes') { return }
        }
        elseif (-not (Test-Path -LiteralPath $envFile) -and (Test-MasterFolder)) {
            Show-MasterFolder $window
            return
        }
        if (-not (Test-Path -LiteralPath $envFile)) {
            if (-not (Confirm-Action "There's no .env next to the compose file. Create an empty one?")) { return }
            try { [IO.File]::WriteAllText($envFile, '') } catch { [void]$script:MsgBox.InvokeReturnAsIs($window, $_.Exception.Message, $script:AppName); return }
        }
        Open-InEditor $envFile
    })
$ui.BdEnvFile.Add_MouseLeftButtonUp({ $ui.BtnEditEnv.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent))) })
$ui.BtnFolder.Add_Click({ if ($script:ComposeDir -and (Test-Path -LiteralPath $script:ComposeDir)) { Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$script:ComposeDir`"" } })
$ui.BtnSend.Add_Click({ Invoke-SendToMachine })
$ui.CmbMachine.Add_SelectionChanged({
        if ($script:UpdatingMachines) { return }
        $item = $ui.CmbMachine.SelectedItem
        if (-not $item) { return }
        if ($item.Tag -eq '*edit*') { Update-MachineList; Show-Machines; return }
        if ([string]$item.Tag -ne [string]$script:Settings.Machine) { Set-Machine ([string]$item.Tag) }
    })
$ui.BtnCheck.Add_Click({ Show-Check })
$ui.BtnDisk.Add_Click({ Show-Disk })
$ui.BtnSettings.Add_Click({ Show-Settings })
$ui.BtnAbout.Add_Click({ Show-About })
$ui.BannerAction.Add_Click({ if ($script:BannerClick) { & $script:BannerClick } })
$ui.BannerRetry.Add_Click({
        $script:DockerExe = Find-Docker
        $script:DockerState = if (Test-DockerReady) { 'unknown' } else { 'missing' }
        Request-ConfigLoad
        $script:NextPoll = [DateTime]::MinValue
        Update-Banner
    })

$ui.LstGroups.Add_SelectionChanged({
        if ($script:UpdatingGroups) { return }
        $g = $ui.LstGroups.SelectedItem
        if (-not $g) { return }
        $script:SelectedGroupKey = $g.Key
        Write-Trace "group picked: $($g.Key)"
        (Get-ListControl).UnselectAll()
        Update-GroupBar
        Update-View -Refilter
    })
$ui.CmbState.Add_SelectionChanged({ $script:StateFilter = [string]$ui.CmbState.SelectedItem; Update-View -Refilter })
$ui.TxtSearch.Add_TextChanged({
        $script:SearchText = $ui.TxtSearch.Text.Trim()
        $ui.SearchHint.Visibility = if ($ui.TxtSearch.Text) { 'Collapsed' } else { 'Visible' }
        $ui.BtnClearSearch.IsEnabled = [bool]$ui.TxtSearch.Text
        Update-View -Refilter
    })
$ui.BtnClearSearch.Add_Click({ $ui.TxtSearch.Text = ''; [void]$ui.TxtSearch.Focus() })
# Handlers that run inside the grid's own mouse and selection handling must not
# throw: an error there can leave the grid ignoring clicks.
$ui.Grid.Add_SelectionChanged({ try { Write-Trace "grid selection: $($ui.Grid.SelectedItems.Count) selected"; Update-SelectionButtons } catch { Write-Activity "Internal error (selection): $($_.Exception.Message)" } })

$ui.BtnStart.Add_Click({ Invoke-Start (Get-SelectedRows) })
$ui.BtnStop.Add_Click({ Invoke-Stop (Get-SelectedRows) })
$ui.BtnRestart.Add_Click({ Invoke-Restart (Get-SelectedRows) })
$ui.BtnUpdate.Add_Click({ Invoke-Update (Get-SelectedRows) })
$ui.BtnConfigure.Add_Click({ $sel = Get-SelectedRows; if ($sel.Count -eq 1) { Show-Configure $sel[0] } })
$ui.BtnLogs.Add_Click({ $sel = Get-SelectedRows; if ($sel.Count -eq 1) { Show-Logs $sel[0] } })
$ui.BtnOpen.Add_Click({ $sel = Get-SelectedRows; if ($sel.Count -eq 1) { Open-Url $sel[0].Url } })
$ui.BtnApply.Add_Click({ Invoke-ApplyChanges })
$ui.BtnGroupStart.Add_Click({ Invoke-GroupAction 'start' })
$ui.BtnGroupStop.Add_Click({ Invoke-GroupAction 'stop' })
$ui.BtnGroupUpdate.Add_Click({ Invoke-GroupAction 'update' })
$ui.BtnRemoveOrphans.Add_Click({ Invoke-GroupAction 'remove' })
$ui.BtnRefresh.Add_Click({ Request-ConfigLoad; $script:NextPoll = [DateTime]::MinValue })
$ui.BtnCheckUpdates.Add_Click({ Start-UpdateCheck })
$ui.BtnPortainer.Add_Click({ Invoke-Portainer })
$ui.BtnAutoGroup.Add_Click({ Show-AutoGroup })
$script:PortainerMenu = New-Object Windows.Controls.ContextMenu
foreach ($x in @(@('Open Portainer', 'open'), @('Update Portainer...', 'update'), @('Change data folder...', 'folder'))) {
    $mi = New-Object Windows.Controls.MenuItem
    $mi.Header = $x[0]
    $mi.Tag = $x[1]
    $mi.Add_Click({ param($s) Invoke-Portainer ([string]$s.Tag) })
    [void]$script:PortainerMenu.Items.Add($mi)
}
$ui.BtnPortainer.ContextMenu = $script:PortainerMenu
Set-MenuTheme $script:PortainerMenu $window
$ui.BtnView.Add_Click({ Set-ViewMode $(if ($script:Settings.ViewMode -eq 'Cards') { 'List' } else { 'Cards' }); Save-Settings })
$ui.BtnCancel.Add_Click({ Stop-CurrentJob })
$ui.BtnLogClear.Add_Click({ $ui.TxtLog.Clear() })
$ui.BtnLogCopy.Add_Click({ if ($ui.TxtLog.Text) { [Windows.Clipboard]::SetText($ui.TxtLog.Text) } })

# The "web page" link in each row.
$ui.Grid.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler] {
        param($s, $e)
        $src = $e.OriginalSource
        if ($src -is [Windows.Controls.Button] -and $src.Tag) {
            $e.Handled = $true
            try { Open-Url ([string]$src.Tag) } catch { Write-Activity "Internal error (link): $($_.Exception.Message)" }
        }
    })
$ui.Grid.Add_MouseDoubleClick({
        param($s, $e)
        try {
            $dep = $e.OriginalSource
            while ($dep -and -not ($dep -is [Windows.Controls.DataGridRow])) {
                if ($dep -is [Windows.Controls.Primitives.DataGridColumnHeader] -or $dep -is [Windows.Controls.Primitives.ScrollBar]) { return }
                $dep = if ($dep -is [Windows.Media.Visual]) { [Windows.Media.VisualTreeHelper]::GetParent($dep) } else { [Windows.LogicalTreeHelper]::GetParent($dep) }
            }
            if (-not $dep) { return }
            Open-RowDefault $dep.Item
        } catch {
            Write-Activity "Internal error (double-click): $($_.Exception.Message)"
        }
    })

# Double-click: the web page, or the logs if there's no web page.
function Open-RowDefault($Row) {
    if ($Row -isnot [Dcm.Row]) { return }
    # Open after the click has finished, so the list isn't mid-click when a window opens.
    $script:PendingOpen = $Row
    [void]$window.Dispatcher.BeginInvoke([Action] {
            $r = $script:PendingOpen; $script:PendingOpen = $null
            if (-not $r) { return }
            if ($r.HasUrl) { Open-Url $r.Url } elseif ($r.HasContainer) { Show-Logs $r }
        }, [Windows.Threading.DispatcherPriority]::Background)
}

# Cards: the buttons on each card, selection and double-click.
$ui.Cards.Add_SelectionChanged({ try { Update-SelectionButtons } catch { Write-Activity "Internal error (selection): $($_.Exception.Message)" } })
$ui.Cards.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler] {
        param($s, $e)
        $src = $e.OriginalSource
        if ($src -isnot [Windows.Controls.Button]) { return }
        $e.Handled = $true
        try {
            $row = $src.DataContext
            if ($row -isnot [Dcm.Row]) { return }
            switch ([string]$src.CommandParameter) {
                'start'     { Invoke-Start @($row) }
                'stop'      { Invoke-Stop @($row) }
                'logs'      { Show-Logs $row }
                'configure' { Show-Configure $row }
                default     { if ($src.Tag) { Open-Url ([string]$src.Tag) } }
            }
        } catch { Write-Activity "Internal error (card): $($_.Exception.Message)" }
    })
$ui.Cards.Add_MouseDoubleClick({
        param($s, $e)
        try {
            $dep = $e.OriginalSource
            while ($dep -and -not ($dep -is [Windows.Controls.ListBoxItem])) {
                if ($dep -is [Windows.Controls.Primitives.ButtonBase] -or $dep -is [Windows.Controls.Primitives.ScrollBar]) { return }
                $dep = if ($dep -is [Windows.Media.Visual]) { [Windows.Media.VisualTreeHelper]::GetParent($dep) } else { [Windows.LogicalTreeHelper]::GetParent($dep) }
            }
            if ($dep) { Open-RowDefault $dep.DataContext }
        } catch { Write-Activity "Internal error (double-click): $($_.Exception.Message)" }
    })

# Context menu: enable what makes sense for the selection.
$ui.RowMenu.Add_Opened({
        $sel = Get-SelectedRows
        $ui.MnuStart.IsEnabled = ($sel.Count -gt 0)
        $ui.MnuStop.IsEnabled = (@($sel | Where-Object IsRunning).Count -gt 0)
        $ui.MnuRestart.IsEnabled = (@($sel | Where-Object HasContainer).Count -gt 0)
        $ui.MnuUpdate.IsEnabled = (@($sel | Where-Object InCompose).Count -gt 0)
        $ui.MnuRecreate.IsEnabled = (@($sel | Where-Object { $_.InCompose -and $_.HasContainer }).Count -gt 0)
        $ui.MnuConfigure.IsEnabled = ($sel.Count -eq 1 -and $sel[0].InCompose)
        $ui.MnuLogs.IsEnabled = ($sel.Count -eq 1 -and $sel[0].HasContainer)
        $ui.MnuOpen.IsEnabled = ($sel.Count -eq 1 -and $sel[0].HasUrl)
        $ui.MnuSource.IsEnabled = ($sel.Count -eq 1)
        $ui.MnuSource.ToolTip = if ($sel.Count -eq 1) { Get-SourceHint $sel[0] } else { $null }
        $ui.MnuCopy.IsEnabled = ($sel.Count -gt 0)
        $ui.MnuRemove.IsEnabled = (@($sel | Where-Object HasContainer).Count -gt 0)
    })
$ui.MnuStart.Add_Click({ Invoke-Start (Get-SelectedRows) })
$ui.MnuStop.Add_Click({ Invoke-Stop (Get-SelectedRows) })
$ui.MnuRestart.Add_Click({ Invoke-Restart (Get-SelectedRows) })
$ui.MnuUpdate.Add_Click({ Invoke-Update (Get-SelectedRows) })
$ui.MnuRecreate.Add_Click({ Invoke-Recreate (Get-SelectedRows) })
$ui.MnuConfigure.Add_Click({ $sel = Get-SelectedRows; if ($sel.Count -eq 1) { Show-Configure $sel[0] } })
$ui.MnuLogs.Add_Click({ $sel = Get-SelectedRows; if ($sel.Count -eq 1) { Show-Logs $sel[0] } })
$ui.MnuOpen.Add_Click({ $sel = Get-SelectedRows; if ($sel.Count -eq 1) { Open-Url $sel[0].Url } })
$ui.MnuCopy.Add_Click({ $names = @(Get-SelectedRows | ForEach-Object Service); if ($names.Count) { [Windows.Clipboard]::SetText($names -join "`r`n") } })
$ui.MnuRemove.Add_Click({ Invoke-Remove (Get-SelectedRows) })
$ui.MnuSource.Add_Click({ $sel = Get-SelectedRows; if ($sel.Count -eq 1) { Open-SourcePage $sel[0] } })
$ui.MnuSourceList.Add_Click({ Edit-SourceList })
$ui.BtnSource.Add_Click({ $sel = Get-SelectedRows; if ($sel.Count -eq 1) { Open-SourcePage $sel[0] } })
$ui.BtnExport.Add_Click({ Export-List })
$ui.BtnHelp.Add_Click({ Show-Help })

$window.Add_PreviewKeyDown({
        param($s, $e)
        $ctrl = ([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Control)
        if ($e.Key -eq 'F5') { Request-ConfigLoad; $script:NextPoll = [DateTime]::MinValue; $e.Handled = $true }
        elseif ($e.Key -eq 'F1') { Show-Help; $e.Handled = $true }
        elseif ($ctrl -and $e.Key -eq 'F') { [void]$ui.TxtSearch.Focus(); $ui.TxtSearch.SelectAll(); $e.Handled = $true }
        elseif ($ctrl -and $e.Key -eq 'E') { $sel = Get-SelectedRows; if ($sel.Count -eq 1) { Show-Configure $sel[0] }; $e.Handled = $true }
        elseif ($ctrl -and $e.Key -eq 'L') { $sel = Get-SelectedRows; if ($sel.Count -eq 1) { Show-Logs $sel[0] }; $e.Handled = $true }
        elseif ($ctrl -and $e.Key -eq 'T') { $ui.BtnView.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent))); $e.Handled = $true }
        elseif ($e.Key -eq 'Escape' -and $ui.TxtSearch.IsKeyboardFocusWithin) { $ui.TxtSearch.Clear(); [void](Get-ListControl).Focus(); $e.Handled = $true }
        elseif ($e.Key -eq 'Return' -and (Get-ListControl).IsKeyboardFocusWithin) { $sel = Get-SelectedRows; if ($sel.Count -eq 1) { Open-Url $sel[0].Url }; $e.Handled = $true }
    })

$window.Add_StateChanged({
        if ($window.WindowState -eq 'Minimized' -and $script:Settings.MinimiseToTray -and $script:Tray) { $window.Hide() }
        elseif ($window.WindowState -ne 'Minimized') { $script:Settings.WindowMaximised = ($window.WindowState -eq 'Maximized') }
    })

$window.Add_Closing({
        param($s, $e)
        if ($script:CurrentJob -or $script:JobQueue.Count) {
            $answer = $script:MsgBox.InvokeReturnAsIs($window, "Docker is still working on: $($script:CurrentJob.Label)`n`nClose anyway? The command is stopped part way.", $script:AppName, 'YesNo', 'Warning')
            if ($answer -ne 'Yes') { $e.Cancel = $true; return }
            Stop-CurrentJob
        }
        $script:Closing = $true
        if ($window.WindowState -eq 'Normal') {
            $script:Settings.WindowWidth = [int]$window.Width
            $script:Settings.WindowHeight = [int]$window.Height
        }
        $script:Settings.WindowMaximised = ($window.WindowState -eq 'Maximized')
        if ($ui.LogPane.Visibility -eq 'Visible' -and $ui.LogRow.ActualHeight -ge 60) { $script:Settings.LogHeight = [int]$ui.LogRow.ActualHeight }
        Save-Settings
        foreach ($lw in @($script:LogWindows)) { try { $lw.Window.Close() } catch { Write-Verbose 'Log window already closed.' } }
        foreach ($c in @($script:Calls)) { $c.Runner.Kill() }
        Stop-Background
    })

# DataGrid can squeeze its fixed columns if it is first measured before the
# window has its final size, and it never widens them again. Set them once
# the window is on screen.
$script:ColumnWidths = @($ui.Grid.Columns | ForEach-Object { $_.Width })
function Update-HeaderFit {
    # Wide enough for the header buttons on one line. The subtitle can grow after start-up (the compose
    # path arrives later), so this runs again whenever the title changes size. Each part is measured
    # unconstrained, because a wrapped WrapPanel reports the wrapped (narrower) size.
    try {
        $inf = New-Object Windows.Size([double]::PositiveInfinity, [double]::PositiveInfinity)
        $ui.CmbRecent.Width = 230
        $buttons = 0.0
        foreach ($c in $ui.HeaderButtons.Children) {
            if ($c.Visibility -ne 'Visible') { continue }
            $c.Measure($inf)
            $buttons += $c.DesiredSize.Width + $c.Margin.Left + $c.Margin.Right
        }
        $ui.HeaderTitle.Measure($inf)
        $ui.ImgLogo.Measure($inf)
        $title = $ui.HeaderTitle.DesiredSize.Width + $ui.HeaderTitle.Margin.Right
        $logo = $ui.ImgLogo.DesiredSize.Width + $ui.ImgLogo.Margin.Right
        $content = ([Windows.FrameworkElement]$window.Content).ActualWidth
        $chrome = if ($content -gt 0) { $window.ActualWidth - $content } else { 16 }
        $need = [Math]::Ceiling($logo + $title + $buttons + 32 + 8 + $chrome)
        $work = [Windows.SystemParameters]::WorkArea
        if ($need -gt $work.Width) {
            # Screen too narrow: give up some of the recent-files box before letting the buttons wrap.
            $cut = [Math]::Min($need - $work.Width, 230 - 130)
            $ui.CmbRecent.Width = 230 - $cut
            $need -= $cut
        }
        $window.MinWidth = [Math]::Min($need, $work.Width)
        if ($window.WindowState -eq 'Normal' -and $window.Width -lt $window.MinWidth) {
            $window.Width = $window.MinWidth
            if ($window.Left + $window.Width -gt $work.Right) { $window.Left = [Math]::Max($work.Left, $work.Right - $window.Width) }
        }
    } catch { Write-Verbose "Header width: $($_.Exception.Message)" }
}

$script:HeaderTitleWidth = 0.0
$ui.HeaderTitle.Add_SizeChanged({
        param($s, $e)
        if ([Math]::Abs($e.NewSize.Width - $script:HeaderTitleWidth) -lt 1) { return }
        $script:HeaderTitleWidth = $e.NewSize.Width
        if ($window.IsLoaded) { Update-HeaderFit }
    })

$window.Add_ContentRendered({
        Update-HeaderFit
    })

# Set the column widths again once the first rows are on screen. Before that the DataGrid
# leaves every column at its MinWidth and the * column (Image) never takes the spare width.
$script:ColumnsSet = $false
$ui.Grid.ItemContainerGenerator.Add_StatusChanged({
        if ($script:ColumnsSet -or $ui.Grid.Items.Count -eq 0) { return }
        if ($ui.Grid.ItemContainerGenerator.Status -ne [Windows.Controls.Primitives.GeneratorStatus]::ContainersGenerated) { return }
        $script:ColumnsSet = $true
        [void]$window.Dispatcher.BeginInvoke([Action] {
                for ($i = 0; $i -lt $ui.Grid.Columns.Count; $i++) {
                    $w = $script:ColumnWidths[$i]
                    $ui.Grid.Columns[$i].Width = New-Object Windows.Controls.DataGridLength($w.Value, $w.UnitType)
                }
            }, [Windows.Threading.DispatcherPriority]::ContextIdle)
    })

$window.Add_Closed({
        $script:Timer.Stop()
        if ($script:Tray) { $script:Tray.Visible = $false; $script:Tray.Dispose() }
    })

# ---------------------------------------------------------------------------
# The heartbeat: one timer drives queries, jobs, logs and file watching.
# ---------------------------------------------------------------------------
$script:Timer = New-Object Windows.Threading.DispatcherTimer
$script:Timer.Interval = [TimeSpan]::FromMilliseconds(250)
$script:LastStampCheck = [DateTime]::MinValue
$script:Timer.Add_Tick({
        if ($script:Closing) { return }
        try {
            Update-Calls
            Update-Background
            Update-Jobs
            Update-ProgressWindow
            Update-FinishedWindow
            Update-LogWindows
            $now = [DateTime]::Now
            # The compose file or .env saved? Wait a moment for the editor to finish, then re-read.
            if ($script:ComposePath -and ($now - $script:LastStampCheck).TotalSeconds -ge 2) {
                $script:LastStampCheck = $now
                $stamp = Get-FileStamp
                if ($stamp -ne $script:FileStamp) {
                    $script:FileStamp = $stamp
                    $script:FileChangedAt = $now
                }
                if ($script:FileChangedAt -ne [DateTime]::MinValue -and ($now - $script:FileChangedAt).TotalSeconds -ge 1) {
                    $script:FileChangedAt = [DateTime]::MinValue
                    Write-Activity 'The compose file or .env changed. Reading it again.'
                    Request-ConfigLoad
                }
            }
            if ($script:ConfigWanted -and -not $script:ConfigLoading) { Start-ConfigLoad }
            if ($now -ge $script:NextPoll -and -not $script:PollRunning) {
                if ($script:ConfigLoaded) { Start-Poll }
                else { $script:NextPoll = $now.AddSeconds(5) }
            }
            # Tick fast only while something is running; idle ticks cost CPU on the UI thread.
            $active = ($script:CurrentJob -or $script:JobQueue.Count -or $script:Calls.Count -or $script:LogWindows.Count -or $script:ConfigWanted -or $script:BgTasks.Count)
            $ms = if ($active) { 200 } else { 1000 }
            if ($script:Timer.Interval.TotalMilliseconds -ne $ms) { $script:Timer.Interval = [TimeSpan]::FromMilliseconds($ms) }
        } catch {
            Write-Activity "Internal error: $($_.Exception.Message)"
        }
    })

