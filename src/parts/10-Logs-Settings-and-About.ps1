# ---------------------------------------------------------------------------
# Logs window (one per container; several can be open)
# ---------------------------------------------------------------------------
$logsXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="980" Height="620" MinWidth="600" MinHeight="300" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED--></Window.Resources>
    <DockPanel Margin="12">
        <Grid DockPanel.Dock="Top" Margin="0,0,0,8">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                <TextBlock Text="Last" VerticalAlignment="Center" Margin="0,0,6,0"/>
                <ComboBox x:Name="CmbTail" Width="80" Margin="0,0,12,0"/>
                <CheckBox x:Name="ChkFollow" Content="Follow" VerticalAlignment="Center" Margin="0,0,12,0" IsChecked="True"
                          ToolTip="Keep adding new lines as the container writes them"/>
                <CheckBox x:Name="ChkTimes" Content="Timestamps" VerticalAlignment="Center" Margin="0,0,12,0"/>
                <CheckBox x:Name="ChkWrap" Content="Wrap" VerticalAlignment="Center" Margin="0,0,12,0"/>
            </StackPanel>
            <StackPanel Grid.Column="1" Orientation="Horizontal" HorizontalAlignment="Left">
                <Grid Width="260">
                    <TextBox x:Name="TxtFind" Style="{StaticResource Field}" Padding="26,4,6,4" ToolTip="Show only lines containing this text (Ctrl+F)"/>
                    <TextBlock FontFamily="Segoe MDL2 Assets" Text="&#xE721;" Foreground="{StaticResource SoftInk}" Margin="8,0,0,0"
                               VerticalAlignment="Center" IsHitTestVisible="False"/>
                </Grid>
                <Button x:Name="BtnClearFind" Content="Clear" Style="{StaticResource Btn}" Margin="6,0,6,0" IsEnabled="False" ToolTip="Empty the find box (back to every line)"/>
            </StackPanel>
            <StackPanel Grid.Column="2" Orientation="Horizontal">
                <Button x:Name="BtnReload" Content="Reload" Tag="&#xE72C;" Style="{StaticResource Btn}"/>
                <Button x:Name="BtnCopy" Content="Copy" Tag="&#xE8C8;" Style="{StaticResource Btn}"/>
                <Button x:Name="BtnSave" Content="Save..." Tag="&#xE74E;" Style="{StaticResource Btn}" Margin="0"/>
            </StackPanel>
        </Grid>
        <TextBlock x:Name="TxtInfo" DockPanel.Dock="Bottom" Foreground="{StaticResource SoftInk}" Margin="2,6,0,0"/>
        <Border Background="{StaticResource Navy}" CornerRadius="8" Padding="8">
            <TextBox x:Name="TxtLines" IsReadOnly="True" BorderThickness="0" Background="Transparent" Foreground="#E3ECF7"
                     FontFamily="Consolas" FontSize="12" TextWrapping="NoWrap"
                     VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto"/>
        </Border>
    </DockPanel>
</Window>
'@

function Show-Logs([Dcm.Row]$Row) {
    if (-not $Row -or -not $Row.HasContainer) { return }
    foreach ($open in @($script:LogWindows)) {
        if ($open.Service -eq $Row.Service) { $open.Window.Activate(); return }
    }
    $w = New-XamlObject $logsXaml
    $w.Owner = $window
    if ($window.Icon) { $w.Icon = $window.Icon }
    $w.Title = "Logs: $($Row.Service)"
    $state = @{
        Window = $w; Service = $Row.Service; Container = $Row.ContainerName; InCompose = $Row.InCompose
        Runner = $null; Lines = New-Object System.Collections.Generic.List[string]; Find = ''
        Tail = $w.FindName('CmbTail'); Follow = $w.FindName('ChkFollow'); Times = $w.FindName('ChkTimes')
        Wrap = $w.FindName('ChkWrap'); Text = $w.FindName('TxtLines'); FindBox = $w.FindName('TxtFind'); Info = $w.FindName('TxtInfo')
    }
    foreach ($n in '100', '300', '1000', '5000', 'All') { [void]$state.Tail.Items.Add($n) }
    $state.Tail.SelectedItem = '300'
    [void]$script:LogWindows.Add($state)

    # Every control carries the window's state in DataContext, so the handlers
    # (plain script blocks) can find it without closures.
    $w.DataContext = $state
    $restart = { $s = $this.DataContext; if ($s) { Start-LogStream $s } }
    $state.Tail.Add_SelectionChanged($restart)
    $state.Follow.Add_Click($restart)
    $state.Times.Add_Click($restart)
    $state.Wrap.Add_Click({ $s = $this.DataContext; $s.Text.TextWrapping = if ($s.Wrap.IsChecked) { 'Wrap' } else { 'NoWrap' } })
    $state.FindBox.Add_TextChanged({ $s = $this.DataContext; $s.Find = $s.FindBox.Text.Trim(); $s.Window.FindName('BtnClearFind').IsEnabled = [bool]$s.FindBox.Text; Show-LogLines $s })
    $w.FindName('BtnClearFind').Add_Click({ $s = $this.DataContext; $s.FindBox.Text = ''; [void]$s.FindBox.Focus() })
    $w.FindName('BtnReload').Add_Click($restart)
    $w.FindName('BtnCopy').Add_Click({ $s = $this.DataContext; if ($s.Text.Text) { [Windows.Clipboard]::SetText($s.Text.Text) } })
    $w.FindName('BtnSave').Add_Click({
            $s = $this.DataContext
            $dlg = New-Object Microsoft.Win32.SaveFileDialog
            $dlg.FileName = '{0}-{1}.log' -f $s.Service, (Get-Date).ToString('yyyyMMdd-HHmmss')
            $dlg.Filter = 'Log files (*.log)|*.log|Text files (*.txt)|*.txt'
            if ($dlg.ShowDialog($s.Window)) {
                try { [IO.File]::WriteAllLines($dlg.FileName, $s.Lines.ToArray()) }
                catch { [void]$script:MsgBox.InvokeReturnAsIs($s.Window, $_.Exception.Message, $script:AppName) }
            }
        })
    $w.Add_Closed({
            $s = $this.DataContext
            if ($s.Runner) { $s.Runner.Kill() }
            $script:LogWindows.Remove($s)
        })
    $w.Add_KeyDown({
            param($src, $e)
            if ($e.Key -eq 'Escape') { $src.Close() }
            elseif ($e.Key -eq 'F' -and [Windows.Input.Keyboard]::Modifiers -eq 'Control') { [void]$src.DataContext.FindBox.Focus(); $e.Handled = $true }
        })
    $w.Show()
    Start-LogStream $state
}

function Start-LogStream($State) {
    if ($State.Runner) { $State.Runner.Kill(); $State.Runner = $null }
    $State.Lines.Clear()
    $State.Text.Clear()
    $tail = [string]$State.Tail.SelectedItem
    if ($tail -eq 'All') { $tail = 'all' }
    $opts = @('--tail', $tail)
    if ($State.Times.IsChecked) { $opts += '--timestamps' }
    if ($State.Follow.IsChecked) { $opts += '--follow' }
    if ($State.InCompose) { $cmd = @(Get-ComposeArguments) + @('logs', '--no-color', '--no-log-prefix') + $opts + @($State.Service) }
    else { $cmd = @('logs') + $opts + @($State.Container) }
    try {
        $State.Runner = New-DockerRunner ([string[]]$cmd) $false
        $State.Info.Text = 'Loading...'
    } catch {
        $State.Info.Text = "Couldn't read the logs: $($_.Exception.Message)"
    }
}

function Show-LogLines($State) {
    $q = $State.Find
    $lines = if ($q) { @($State.Lines | Where-Object { $_.IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -ge 0 }) } else { $State.Lines.ToArray() }
    $State.Text.Text = ($lines -join "`r`n")
    $State.Text.ScrollToEnd()
    Update-LogInfo $State
}

function Update-LogInfo($State) {
    $shown = if ($State.Find) { "  ·  showing lines with '$($State.Find)'" } else { '' }
    $live = if ($State.Runner -and -not $State.Runner.IsDone) { '  ·  following' } else { '' }
    $State.Info.Text = '{0} lines{1}{2}' -f $State.Lines.Count, $live, $shown
}

function Update-LogWindows {
    foreach ($s in @($script:LogWindows)) {
        $r = $s.Runner
        if (-not $r) { continue }
        $line = $null
        $new = New-Object System.Collections.Generic.List[string]
        while ($new.Count -lt 2000 -and $r.Lines.TryDequeue([ref]$line)) { $new.Add($line) }
        if ($new.Count) {
            $s.Lines.AddRange($new)
            if ($s.Lines.Count -gt 50000) { $s.Lines.RemoveRange(0, $s.Lines.Count - 40000); Show-LogLines $s; continue }
            $box = $s.Text
            $atEnd = ($box.VerticalOffset + $box.ViewportHeight) -ge ($box.ExtentHeight - 4)
            $add = if ($s.Find) { @($new | Where-Object { $_.IndexOf($s.Find, [StringComparison]::OrdinalIgnoreCase) -ge 0 }) } else { $new.ToArray() }
            if ($add.Count) {
                $prefix = if ($box.Text.Length) { "`r`n" } else { '' }
                $box.AppendText($prefix + ($add -join "`r`n"))
                if ($atEnd) { $box.ScrollToEnd() }
            }
            Update-LogInfo $s
        } elseif ($r.IsDone -and $r.Lines.IsEmpty) {
            $s.Runner = $null
            if ($r.ExitCode -ne 0 -and -not $s.Lines.Count) { $s.Info.Text = 'docker logs failed: ' + (Get-FirstLines $r.Error 2) }
            else { Update-LogInfo $s }
        }
    }
}

# ---------------------------------------------------------------------------
# Settings window
# ---------------------------------------------------------------------------
$settingsXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Settings" Width="680" SizeToContent="Height" ResizeMode="NoResize" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED--></Window.Resources>
    <StackPanel Margin="18">
        <TextBlock Text="Settings" FontSize="18" FontWeight="SemiBold" Margin="0,0,0,12"/>
        <Border Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1" CornerRadius="8" Padding="14">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="160"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>
                <TextBlock Text="Label prefix" Margin="0,5,0,10"/>
                <StackPanel Grid.Column="1" Margin="0,0,0,10">
                    <TextBox x:Name="TxtPrefix" Style="{StaticResource Field}"/>
                    <TextBlock x:Name="TxtPrefixHelp" Foreground="{StaticResource SoftInk}" FontSize="12" TextWrapping="Wrap" Margin="0,4,0,0"/>
                </StackPanel>
                <TextBlock Grid.Row="1" Text="Check status every" VerticalAlignment="Center" Margin="0,0,0,10"/>
                <StackPanel Grid.Row="1" Grid.Column="1" Orientation="Horizontal" Margin="0,0,0,10">
                    <TextBox x:Name="TxtRefresh" Style="{StaticResource Field}" Width="60"/>
                    <TextBlock Text="seconds (2 to 300)" VerticalAlignment="Center" Margin="8,0,0,0" Foreground="{StaticResource SoftInk}"/>
                </StackPanel>
                <TextBlock Grid.Row="2" Text="Editor" VerticalAlignment="Top" Margin="0,5,0,10"/>
                <StackPanel Grid.Row="2" Grid.Column="1" Margin="0,0,0,10">
                    <Grid>
                        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                        <TextBox x:Name="TxtEditor" Style="{StaticResource Field}" ToolTip="Visual Studio Code by default. Leave empty, or point at a missing program, to use Notepad"/>
                        <Button x:Name="BtnEditorCheck" Grid.Column="1" Content="Check" Tag="&#xE73E;" Style="{StaticResource Btn}" Margin="6,0,0,0"
                                ToolTip="Check that the editor is there, and suggest one if it isn't"/>
                        <Button x:Name="BtnEditor" Grid.Column="2" Content="Browse..." Style="{StaticResource Btn}" Margin="6,0,0,0"/>
                    </Grid>
                    <Grid x:Name="PnlEditorCheck" Margin="0,6,0,0" Visibility="Collapsed">
                        <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                        <TextBlock x:Name="TxtEditorCheckIcon" FontFamily="Segoe MDL2 Assets" FontSize="12" Margin="1,3,8,0" VerticalAlignment="Top"/>
                        <StackPanel Grid.Column="1">
                            <TextBlock x:Name="TxtEditorCheck" FontSize="12" TextWrapping="Wrap"/>
                            <WrapPanel Margin="0,3,0,0">
                                <Button x:Name="BtnEditorUse" Style="{StaticResource LinkBtn}" FontSize="12" Margin="0,0,14,0" Visibility="Collapsed"
                                        ToolTip="Put this editor in the box (saved when you press Save)"/>
                                <Button x:Name="BtnEditorOther" Content="Choose another editor..." Style="{StaticResource LinkBtn}" FontSize="12"
                                        ToolTip="Pick any program on this PC, wherever it's installed (saved when you press Save)"/>
                            </WrapPanel>
                        </StackPanel>
                    </Grid>
                </StackPanel>
                <TextBlock Grid.Row="3" Text="Theme" VerticalAlignment="Center" Margin="0,0,0,10"/>
                <StackPanel Grid.Row="3" Grid.Column="1" Orientation="Horizontal" Margin="0,0,0,10">
                    <ComboBox x:Name="CmbTheme" Width="150" VerticalContentAlignment="Center"/>
                    <TextBlock Text="takes effect when the app starts" VerticalAlignment="Center" Margin="8,0,0,0" Foreground="{StaticResource SoftInk}"/>
                </StackPanel>
                <CheckBox x:Name="ChkPrune" Grid.Row="4" Grid.ColumnSpan="2" Margin="0,0,0,8"
                          Content="After Update, remove images nothing uses any more (docker image prune)"/>
                <CheckBox x:Name="ChkConfirm" Grid.Row="5" Grid.ColumnSpan="2" Margin="0,0,0,8" Content="Ask before stopping a group"/>
                <CheckBox x:Name="ChkTray" Grid.Row="6" Grid.ColumnSpan="2" Margin="0,0,0,8" Content="Minimise to the notification area (tray)"/>
                <CheckBox x:Name="ChkIcons" Grid.Row="7" Grid.ColumnSpan="2" Margin="0,0,0,8"
                          Content="Show app icons (downloaded once and kept on this PC)"/>
                <CheckBox x:Name="ChkUpdates" Grid.Row="8" Grid.ColumnSpan="2" Margin="0,0,0,8"
                          Content="Check for newer images when the app starts (at most every 12 hours)"/>
                <CheckBox x:Name="ChkProgress" Grid.Row="9" Grid.ColumnSpan="2" Margin="0,0,0,8"
                          Content="Show a progress window while Docker is starting, stopping or updating containers"/>
                <CheckBox x:Name="ChkFinished" Grid.Row="10" Grid.ColumnSpan="2"
                          Content="Show a box when Docker has finished (when the progress window is hidden)"/>
            </Grid>
        </Border>
        <TextBlock x:Name="TxtWhere" Foreground="{StaticResource SoftInk}" FontSize="12" TextWrapping="Wrap" Margin="2,10,0,0"/>
        <StackPanel Orientation="Horizontal" Margin="2,4,0,0">
            <Button x:Name="BtnSourceLinks" Content="Edit source links..." Style="{StaticResource LinkBtn}" Margin="0,0,16,0" ToolTip="Your own list of project pages for the Source button, kept on this PC (source-links.txt)"/>
            <Button x:Name="BtnMyGroups" Content="My groups..." Style="{StaticResource LinkBtn}" ToolTip="Your own list of which group each container goes in, used first by Group automatically (my-groups.txt on this PC)"/>
        </StackPanel>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,14,0,0">
            <Button x:Name="BtnSaveSettings" Content="Save" Tag="&#xE74E;" Style="{StaticResource PrimaryBtn}" IsDefault="True"/>
            <Button x:Name="BtnCancelSettings" Content="Cancel" Style="{StaticResource Btn}" IsCancel="True" Margin="0"/>
        </StackPanel>
    </StackPanel>
</Window>
'@

function Update-PrefixHelp {
    $p = $script:SettingsForm.TxtPrefix.Text.Trim().TrimEnd('.')
    if (-not $p) { $p = 'home' }
    $script:SettingsForm.TxtPrefixHelp.Text = "Groups come from the $p.group label. $p.url sets a container's web page ($p.url=none hides it), $p.description its tooltip, $p.icon its icon, $p.color its group's colour and $p.source its source page."
}

# The editor path as typed, without quotes and with %VARIABLES% filled in.
function Resolve-EditorPath([string]$Text) {
    $p = ([string]$Text).Trim().Trim('"').Trim()
    if (-not $p) { return '' }
    return [Environment]::ExpandEnvironmentVariables($p)
}

# Is there a program at this path? Returns Ok, the path and a sentence to show.
function Test-EditorPath([string]$Text) {
    $p = Resolve-EditorPath $Text
    $r = [pscustomobject]@{ Ok = $false; Path = $p; Message = '' }
    if (-not $p) { $r.Message = 'No editor is set, so Notepad is used.'; return $r }
    try {
        if (Test-Path -LiteralPath $p -PathType Container) { $r.Message = "That's a folder, not a program: $p"; return $r }
        if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { $r.Message = "There's nothing at $p"; return $r }
    } catch { $r.Message = "That isn't a path Windows can use: $p"; return $r }
    if ([IO.Path]::GetExtension($p).ToLowerInvariant() -notin '.exe', '.cmd', '.bat') {
        $r.Message = "That isn't a program (.exe, .cmd or .bat): $p"; return $r
    }
    $r.Ok = $true
    $r.Message = 'Found: ' + (Get-EditorName $p)
    return $r
}

# A friendly name for a program: its product name and version when it has them.
function Get-EditorName([string]$Path) {
    $name = [IO.Path]::GetFileName($Path)
    try {
        $vi = [Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
        $product = if ($vi.ProductName) { $vi.ProductName.Trim() } elseif ($vi.FileDescription) { $vi.FileDescription.Trim() } else { '' }
        if ($product) {
            $name = $product
            if ($vi.ProductVersion) { $name += ' ' + $vi.ProductVersion.Trim() }
        }
    } catch { Write-Verbose "No version information for $Path." }
    return $name
}

# Where Windows says a program is installed, wherever that is: its App Paths entry,
# its uninstall entry (InstallLocation or DisplayIcon) and, for VS Code, code.cmd on the PATH.
function Find-InstalledEditor([string]$Exe, [string]$DisplayName, [string]$OnPath) {
    $found = New-Object System.Collections.ArrayList
    foreach ($hive in 'HKCU:', 'HKLM:') {
        try {
            $v = (Get-ItemProperty -LiteralPath "$hive\Software\Microsoft\Windows\CurrentVersion\App Paths\$Exe" -ErrorAction Stop).'(default)'
            if ($v) { [void]$found.Add(([string]$v).Trim('"')) }
        } catch { Write-Verbose "No App Paths entry for $Exe in $hive." }
    }
    foreach ($key in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall') {
        foreach ($app in @(Get-ItemProperty -Path "$key\*" -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like $DisplayName })) {
            if ($app.InstallLocation) { [void]$found.Add((Join-Path ([string]$app.InstallLocation).Trim('"') $Exe)) }
            if ($app.DisplayIcon) { [void]$found.Add((([string]$app.DisplayIcon) -replace ',\s*-?\d+$', '').Trim('"')) }
        }
    }
    if ($OnPath) {
        # VS Code puts bin\code.cmd on the PATH; Code.exe is one folder up.
        foreach ($c in @(Get-Command $OnPath -CommandType Application -ErrorAction SilentlyContinue)) {
            [void]$found.Add((Join-Path (Split-Path (Split-Path $c.Source -Parent) -Parent) $Exe))
        }
    }
    return @($found | Where-Object { $_ -and [IO.Path]::GetFileName($_) -ieq $Exe } | Select-Object -Unique)
}

# The first editor found on this PC (VS Code, then Notepad++, then Notepad), other than $Skip.
function Find-Editor([string]$Skip) {
    $candidates = @(
        (Join-Path $env:ProgramFiles 'Microsoft VS Code\Code.exe'),
        $(if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'Programs\Microsoft VS Code\Code.exe' })
    ) + @(Find-InstalledEditor 'Code.exe' 'Microsoft Visual Studio Code*' 'code.cmd') + @(
        (Join-Path $env:ProgramFiles 'Notepad++\notepad++.exe'),
        $(if (${env:ProgramFiles(x86)}) { Join-Path ${env:ProgramFiles(x86)} 'Notepad++\notepad++.exe' })
    ) + @(Find-InstalledEditor 'notepad++.exe' 'Notepad++*' '') + @(
        (Join-Path ([Environment]::SystemDirectory) 'notepad.exe'),
        $(if ($env:WINDIR) { Join-Path $env:WINDIR 'notepad.exe' })
    )
    foreach ($c in $candidates) {
        if (-not $c -or -not (Test-Path -LiteralPath $c -PathType Leaf)) { continue }
        if ($Skip -and [string]::Equals($c, $Skip, [StringComparison]::OrdinalIgnoreCase)) { continue }
        return $c
    }
    return $null
}

# Check the editor box and show the result under it, with a "Use ..." link when there's a better choice.
function Update-EditorCheck {
    $f = $script:SettingsForm
    $r = Test-EditorPath $f.TxtEditor.Text
    $f.EditorChecked = $r.Path
    $f.PnlEditorCheck.Visibility = 'Visible'
    $f.TxtEditorCheck.Text = $r.Message
    if ($r.Ok) {
        $f.TxtEditorCheckIcon.Text = [string][char]0xE73E
        $f.TxtEditorCheckIcon.Foreground = $f.Window.FindResource('Ok')
        $f.TxtEditorCheck.Foreground = $f.Window.FindResource('Ink')
        $f.BtnEditorUse.Visibility = 'Collapsed'
        return
    }
    $f.TxtEditorCheckIcon.Text = [string][char]0xE711
    $f.TxtEditorCheckIcon.Foreground = $f.Window.FindResource('Bad')
    $f.TxtEditorCheck.Foreground = $f.Window.FindResource('Ink')
    $found = Find-Editor $r.Path
    if ($found) {
        $f.EditorSuggestion = $found
        $name = Get-EditorName $found
        $f.TxtEditorCheck.Text = $r.Message + "`nThis PC has $name at $found"
        $f.BtnEditorUse.Content = "Use $name"
        $f.BtnEditorUse.ToolTip = "Put $found in the box (saved when you press Save)"
        $f.BtnEditorUse.Visibility = 'Visible'
    }
    else {
        $f.EditorSuggestion = $null
        $f.BtnEditorUse.Visibility = 'Collapsed'
    }
}

# Pick the editor with a file dialog, starting where the box points (or Program Files).
function Select-EditorFile {
    $s = $script:SettingsForm
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = 'Choose your editor'
    $dlg.Filter = 'Programs (*.exe;*.cmd;*.bat)|*.exe;*.cmd;*.bat|All files (*.*)|*.*'
    $start = ''
    foreach ($p in @((Resolve-EditorPath $s.TxtEditor.Text), [string]$s.EditorSuggestion)) {
        if (-not $p) { continue }
        try {
            $dir = if (Test-Path -LiteralPath $p -PathType Container) { $p } else { Split-Path -Path $p -Parent }
            if ($dir -and (Test-Path -LiteralPath $dir -PathType Container)) { $start = $dir; break }
        } catch { Write-Verbose "Not a usable folder: $p" }
    }
    $dlg.InitialDirectory = if ($start) { $start } else { $env:ProgramFiles }
    if ($dlg.ShowDialog($s.Window)) { $s.TxtEditor.Text = $dlg.FileName; Update-EditorCheck }
}

function Show-Settings {
    $w = New-XamlObject $settingsXaml
    $w.Owner = $window
    if ($window.Icon) { $w.Icon = $window.Icon }
    $f = @{ Window = $w; Saved = $false }
    foreach ($n in 'TxtPrefix', 'TxtPrefixHelp', 'TxtRefresh', 'TxtEditor', 'BtnEditor', 'BtnEditorCheck', 'PnlEditorCheck', 'TxtEditorCheckIcon', 'TxtEditorCheck', 'BtnEditorUse', 'BtnEditorOther', 'CmbTheme', 'ChkPrune', 'ChkConfirm', 'ChkTray', 'ChkIcons', 'ChkUpdates', 'ChkProgress', 'ChkFinished', 'TxtWhere', 'BtnSaveSettings') { $f[$n] = $w.FindName($n) }
    $w.FindName('BtnSourceLinks').Add_Click({ Edit-SourceList })
    $w.FindName('BtnMyGroups').Add_Click({ Show-MyGroups $script:SettingsForm.Window })
    $script:SettingsForm = $f
    $f.TxtPrefix.Text = $script:Settings.LabelPrefix
    $f.TxtRefresh.Text = [string]$script:Settings.RefreshSeconds
    $f.TxtEditor.Text = $script:Settings.Editor
    $f.ChkPrune.IsChecked = [bool]$script:Settings.PruneAfterUpdate
    $f.ChkConfirm.IsChecked = [bool]$script:Settings.ConfirmGroupStop
    $f.ChkTray.IsChecked = [bool]$script:Settings.MinimiseToTray
    $f.ChkIcons.IsChecked = [bool]$script:Settings.DownloadIcons
    $f.ChkUpdates.IsChecked = [bool]$script:Settings.CheckUpdatesOnStart
    $f.ChkProgress.IsChecked = [bool]$script:Settings.ShowProgress
    $f.ChkFinished.IsChecked = [bool]$script:Settings.ShowFinished
    foreach ($t in 'System', 'Light', 'Dark') { [void]$f.CmbTheme.Items.Add($t) }
    $f.CmbTheme.SelectedItem = [string]$script:Settings.Theme
    $f.TxtWhere.Text = "Saved in $script:SettingsPath"
    Update-PrefixHelp
    $f.TxtPrefix.Add_TextChanged({ Update-PrefixHelp })
    $f.BtnEditor.Add_Click({ Select-EditorFile })
    $f.BtnEditorOther.Add_Click({ Select-EditorFile })
    $f.BtnEditorCheck.Add_Click({ Update-EditorCheck })
    $f.BtnEditorUse.Add_Click({
            $s = $script:SettingsForm
            if ($s.EditorSuggestion) { $s.TxtEditor.Text = $s.EditorSuggestion; Update-EditorCheck }
        })
    # A result is about the path that was checked: hide it once the path is changed by hand.
    $f.TxtEditor.Add_TextChanged({
            $s = $script:SettingsForm
            if ($s -and $s.PnlEditorCheck.Visibility -eq 'Visible' -and (Resolve-EditorPath $s.TxtEditor.Text) -ne $s.EditorChecked) { $s.PnlEditorCheck.Visibility = 'Collapsed' }
        })
    $f.BtnSaveSettings.Add_Click({
            $f = $script:SettingsForm
            $sec = 0
            if (-not [int]::TryParse($f.TxtRefresh.Text.Trim(), [ref]$sec) -or $sec -lt 2 -or $sec -gt 300) {
                [void]$script:MsgBox.InvokeReturnAsIs($f.Window, 'Check status every: enter a number of seconds from 2 to 300.', 'Settings', 'OK', 'Warning'); return
            }
            $prefix = $f.TxtPrefix.Text.Trim().TrimEnd('.')
            if ($prefix -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') {
                [void]$script:MsgBox.InvokeReturnAsIs($f.Window, 'Label prefix: use letters, numbers, dots, dashes or underscores, for example home.', 'Settings', 'OK', 'Warning'); return
            }
            $editor = $f.TxtEditor.Text.Trim().Trim('"')
            if ($editor -and -not (Test-EditorPath $editor).Ok) {
                Update-EditorCheck
                [void]$script:MsgBox.InvokeReturnAsIs($f.Window, "Editor: there's no program at $(Resolve-EditorPath $editor). Leave it empty to use Notepad, or see the suggestion under the box.", 'Settings', 'OK', 'Warning'); return
            }
            $prefixChanged = ($prefix -ne $script:Settings.LabelPrefix)
            $script:Settings.LabelPrefix = $prefix
            $script:Settings.RefreshSeconds = $sec
            $script:Settings.Editor = $editor
            $script:Settings.PruneAfterUpdate = [bool]$f.ChkPrune.IsChecked
            $script:Settings.ConfirmGroupStop = [bool]$f.ChkConfirm.IsChecked
            $script:Settings.MinimiseToTray = [bool]$f.ChkTray.IsChecked
            $iconsChanged = ([bool]$f.ChkIcons.IsChecked -ne [bool]$script:Settings.DownloadIcons)
            $script:Settings.DownloadIcons = [bool]$f.ChkIcons.IsChecked
            $script:Settings.CheckUpdatesOnStart = [bool]$f.ChkUpdates.IsChecked
            $script:Settings.ShowProgress = [bool]$f.ChkProgress.IsChecked
            $script:Settings.ShowFinished = [bool]$f.ChkFinished.IsChecked
            $theme = [string]$f.CmbTheme.SelectedItem
            $themeChanged = ($theme -and $theme -ne $script:Settings.Theme)
            if ($theme) { $script:Settings.Theme = $theme }
            Save-Settings
            if ($iconsChanged) { Update-Icons }
            if ($themeChanged) { [void]$script:MsgBox.InvokeReturnAsIs($f.Window, 'The new theme is used the next time you start the app.', 'Settings', 'OK', 'Information') }
            $script:NextPoll = [DateTime]::Now.AddSeconds($sec)
            if ($prefixChanged) { Request-ConfigLoad }
            $f.Window.Close()
        })
    [void]$w.ShowDialog()
    $script:SettingsForm = $null
}

# ---------------------------------------------------------------------------
# About window
# ---------------------------------------------------------------------------
# Only the newest few versions; older ones are in the full CHANGELOG on GitHub
# (the "Older versions" link under the list).
$script:WhatsNew = [ordered]@{
    '1.27' = @(
        'Help has a new look, like Download Queue Board''s: buttons along the top for each page (Getting started, Containers, Groups, Other machines, Configure, Check and Disk, Tools and More), a big title for the page, headings in the app''s colour, and lists with bullets and numbers. The wording is the same, just grouped into pages.'
    )
    '1.26' = @(
        'Easier-to-see scrollbars in the light look: the scrollbar handle is now a darker shade, so it stands out from the window behind it. The dark look is unchanged.'
    )
    '1.25' = @(
        'Check warns when Docker keeps container logs with no size limit (so they can fill the disk), with the steps to set one in Docker Desktop. The app only reads Docker''s settings.',
        'Compare with sheet... in the Check window lists the differences between the compose file and a spreadsheet (.xlsx) of your containers: missing services, extra rows, and a different image, ports or container name.'
    )
}

$aboutXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="580" SizeToContent="Height" ResizeMode="NoResize" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED-->
        <!-- Fold-away sections, in the same style as the group headers in the main list:
             a chevron, a bold title and a soft count (Tag). -->
        <Style x:Key="AboutSection" TargetType="Expander">
            <Setter Property="Foreground" Value="{StaticResource Ink}"/>
            <Setter Property="FontSize" Value="14"/>
            <Setter Property="Margin" Value="0,2,0,2"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Expander">
                        <StackPanel>
                            <ToggleButton IsChecked="{Binding IsExpanded, RelativeSource={RelativeSource TemplatedParent}, Mode=TwoWay}"
                                          Cursor="Hand" FocusVisualStyle="{x:Null}">
                                <ToggleButton.Template>
                                    <ControlTemplate TargetType="ToggleButton">
                                        <Border x:Name="Bd" Background="Transparent" Padding="4,5,4,5" CornerRadius="4">
                                            <StackPanel Orientation="Horizontal">
                                                <TextBlock x:Name="Chevron" Text="&#xE70D;" FontFamily="Segoe MDL2 Assets" FontSize="10"
                                                           VerticalAlignment="Center" Margin="2,0,8,0" Foreground="{StaticResource SoftInk}"/>
                                                <TextBlock Text="{Binding Header, RelativeSource={RelativeSource AncestorType=Expander}}" FontWeight="SemiBold"
                                                           Foreground="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Expander}}"/>
                                                <TextBlock Text="{Binding Tag, RelativeSource={RelativeSource AncestorType=Expander}}" Foreground="{StaticResource SoftInk}" Margin="6,0,0,0"/>
                                            </StackPanel>
                                        </Border>
                                        <ControlTemplate.Triggers>
                                            <Trigger Property="IsChecked" Value="False">
                                                <Setter TargetName="Chevron" Property="Text" Value="&#xE76C;"/>
                                            </Trigger>
                                            <Trigger Property="IsMouseOver" Value="True">
                                                <Setter TargetName="Bd" Property="Background" Value="{StaticResource Hover}"/>
                                            </Trigger>
                                            <Trigger Property="IsKeyboardFocused" Value="True">
                                                <Setter TargetName="Bd" Property="Background" Value="{StaticResource Hover}"/>
                                            </Trigger>
                                        </ControlTemplate.Triggers>
                                    </ControlTemplate>
                                </ToggleButton.Template>
                            </ToggleButton>
                            <ContentPresenter x:Name="Body" Margin="24,2,4,6" Visibility="Collapsed"/>
                        </StackPanel>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsExpanded" Value="True">
                                <Setter TargetName="Body" Property="Visibility" Value="Visible"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <!-- A version inside What's new: the same, a little smaller, the title in the accent colour. -->
        <Style x:Key="AboutVersionSection" TargetType="Expander" BasedOn="{StaticResource AboutSection}">
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Margin" Value="0,0,0,0"/>
            <Setter Property="Foreground" Value="{StaticResource Accent}"/>
        </Style>
    </Window.Resources>
    <Grid>
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <Border Padding="20,16">
            <Border.Background>
                <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                    <GradientStop Color="%%HeadA%%" Offset="0"/>
                    <GradientStop Color="%%HeadB%%" Offset="1"/>
                </LinearGradientBrush>
            </Border.Background>
            <StackPanel Orientation="Horizontal">
                <Image x:Name="AboutLogo" Width="72" Height="72" Margin="0,0,16,0" RenderOptions.BitmapScalingMode="HighQuality"/>
                <StackPanel VerticalAlignment="Center">
                    <TextBlock x:Name="AboutName" FontSize="22" FontWeight="SemiBold" Foreground="#FFFFFF"/>
                    <TextBlock x:Name="AboutVersion" Foreground="#CFE0F5" Margin="0,2,0,0"/>
                </StackPanel>
            </StackPanel>
        </Border>
        <ScrollViewer x:Name="AboutScroll" Grid.Row="1" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
        <StackPanel Margin="16,12,20,0">
            <Expander x:Name="SecAbout" Header="About" IsExpanded="True" Style="{StaticResource AboutSection}">
                <TextBlock Text="Run and organise the containers in a Docker Compose file." TextWrapping="Wrap" FontSize="13"/>
            </Expander>
            <Expander x:Name="SecNew" Header="What's new" IsExpanded="True" Style="{StaticResource AboutSection}">
                <StackPanel Margin="-6,0,0,0">
                    <StackPanel x:Name="AboutNew"/>
                    <Button x:Name="AboutOlder" Content="Older versions: full changelog on GitHub" Style="{StaticResource LinkBtn}"
                            HorizontalAlignment="Left" Margin="6,4,0,2" FontSize="12"/>
                </StackPanel>
            </Expander>
            <Expander x:Name="SecPc" Header="This PC" Style="{StaticResource AboutSection}">
                <StackPanel>
                    <TextBlock x:Name="AboutDocker" Foreground="{StaticResource SoftInk}" TextWrapping="Wrap" FontSize="13"/>
                    <TextBlock x:Name="AboutPaths" Foreground="{StaticResource SoftInk}" TextWrapping="Wrap" FontSize="13" Margin="0,2,0,0"/>
                </StackPanel>
            </Expander>
            <Expander x:Name="SecKeys" Header="Keyboard shortcuts" Style="{StaticResource AboutSection}">
                <TextBlock x:Name="AboutKeys" Foreground="{StaticResource SoftInk}" TextWrapping="Wrap" FontSize="13" LineHeight="20"/>
            </Expander>
        </StackPanel>
        </ScrollViewer>
        <Grid Grid.Row="2" Margin="20,16,20,18">
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <StackPanel VerticalAlignment="Center">
                <Button x:Name="AboutRepo" Style="{StaticResource LinkBtn}" HorizontalAlignment="Left"/>
                <TextBlock x:Name="AboutCopyright" Foreground="{StaticResource SoftInk}" FontSize="12" Margin="0,3,0,0"/>
            </StackPanel>
            <Button x:Name="AboutClose" Grid.Column="1" Content="Close" Style="{StaticResource PrimaryBtn}" IsCancel="True" IsDefault="True" Margin="0"/>
        </Grid>
    </Grid>
</Window>
'@

function Show-About {
    $w = New-XamlObject $aboutXaml
    $w.Owner = $window
    if ($window.Icon) { $w.Icon = $window.Icon }
    $w.Title = "About $script:AppName"
    # No taller than 85% of the screen's work area; the middle part scrolls.
    $w.MaxHeight = [Math]::Floor([Windows.SystemParameters]::WorkArea.Height * 0.85)
    $w.FindName('AboutLogo').Source = $ui.ImgLogo.Source
    $w.FindName('AboutName').Text = $script:AppName
    $w.FindName('AboutVersion').Text = "Version $script:AppVersion"
    $w.FindName('AboutCopyright').Text = 'Copyright (c) 2026 Jason Rhodes  ·  MIT licence'
    $repo = $w.FindName('AboutRepo')
    $repo.Content = $script:RepoUrl
    $repo.Add_Click({ Open-Url $script:RepoUrl })
    $older = $w.FindName('AboutOlder')
    $older.ToolTip = "$script:RepoUrl/blob/main/CHANGELOG.md"
    $older.Add_Click({ Open-Url "$script:RepoUrl/blob/main/CHANGELOG.md" })
    $w.FindName('AboutClose').Add_Click({ [Windows.Window]::GetWindow($this).Close() })
    # What's new: a fold-away section for each version, newest first and the only one open.
    $panel = $w.FindName('AboutNew')
    $versionStyle = $w.FindResource('AboutVersionSection')
    $ink = $w.FindResource('Ink')
    $first = $true
    foreach ($v in $script:WhatsNew.Keys) {
        $items = @($script:WhatsNew[$v])
        $sec = New-Object Windows.Controls.Expander
        $sec.Style = $versionStyle
        $sec.Header = "v$v"
        $sec.Tag = [string][char]0x00B7 + ' ' + $(if ($items.Count -eq 1) { '1 change' } else { "$($items.Count) changes" })
        $sec.IsExpanded = $first
        $first = $false
        $list = New-Object Windows.Controls.StackPanel
        foreach ($item in $items) {
            $t = New-Object Windows.Controls.TextBlock
            $t.Text = [string][char]0x2022 + '  ' + $item
            $t.TextWrapping = 'Wrap'
            $t.Foreground = $ink
            $t.Margin = '0,1,0,1'
            [void]$list.Children.Add($t)
        }
        $sec.Content = $list
        [void]$panel.Children.Add($sec)
    }
    # Keyboard shortcuts: one per line, the key in the normal ink and what it does in the soft ink.
    $keys = $w.FindName('AboutKeys')
    $shortcuts = [ordered]@{
        'F5'                       = 'refresh'
        'Ctrl+F'                   = 'search'
        'Ctrl+T'                   = 'list or cards'
        'Ctrl+E'                   = 'configure'
        'Ctrl+L'                   = 'logs'
        'Ctrl+A'                   = 'select all'
        'F1'                       = 'help'
        'Enter'                    = 'open the web page'
        'Double-click a container' = 'open its web page (or its logs if it has none)'
    }
    $firstKey = $true
    foreach ($k in $shortcuts.Keys) {
        if (-not $firstKey) { $keys.Inlines.Add((New-Object Windows.Documents.LineBreak)) }
        $firstKey = $false
        $run = New-Object Windows.Documents.Run $k
        $run.Foreground = $ink
        $keys.Inlines.Add($run)
        $keys.Inlines.Add((New-Object Windows.Documents.Run ('  ' + [string][char]0x00B7 + '  ' + $shortcuts[$k])))
    }
    # Opening a section makes the window taller: keep its bottom on the screen.
    $w.Add_SizeChanged({
            param($s)
            $wa = [Windows.SystemParameters]::WorkArea
            if ($s.Top + $s.ActualHeight -gt $wa.Bottom) { $s.Top = [Math]::Max($wa.Top, $wa.Bottom - $s.ActualHeight) }
        })
    $script:AboutDockerText = $w.FindName('AboutDocker')
    $script:AboutDockerText.Text = if (Test-DockerReady) { 'Docker: checking...' } else { "Docker: docker.exe wasn't found." }
    $composeText = if ($script:ComposePath) { $script:ComposePath } else { 'none chosen' }
    $w.FindName('AboutPaths').Text = "Machine: $(Get-MachineName)`nCompose file: $composeText`nSettings: $script:SettingsPath"
    if (Test-DockerReady) {
        Start-DockerCall -Arguments @('version', '--format', '{{.Client.Version}}|{{.Server.Version}}') -OnDone {
            param($res)
            $parts = @($res.Output.Trim() -split '\|')
            $script:AboutClient = $parts[0]
            $script:AboutServer = if ($parts.Count -gt 1 -and $parts[1]) { $parts[1] } else { 'not running' }
            Start-DockerCall -Arguments @('compose', 'version', '--short') -OnDone {
                param($c)
                $compose = if ($c.ExitCode -eq 0) { $c.Output.Trim() } else { 'not found' }
                if ($script:AboutDockerText) { $script:AboutDockerText.Text = "Docker $script:AboutClient (engine $script:AboutServer)  ·  Compose $compose" }
            }
        }
    }
    [void]$w.ShowDialog()
    $script:AboutDockerText = $null
}

# ---------------------------------------------------------------------------
# A one-line question: returns what was typed, or $null for Cancel.
# ---------------------------------------------------------------------------
$askXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="620" SizeToContent="Height" ResizeMode="NoResize" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED--></Window.Resources>
    <StackPanel Margin="18">
        <TextBlock x:Name="TxtAskTitle" FontSize="16" FontWeight="SemiBold" Margin="0,0,0,6"/>
        <TextBlock x:Name="TxtAskText" TextWrapping="Wrap" Foreground="{StaticResource SoftInk}" Margin="0,0,0,10"/>
        <TextBox x:Name="TxtAskValue" Style="{StaticResource Field}"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,14,0,0">
            <Button x:Name="BtnAskOk" Content="OK" Style="{StaticResource PrimaryBtn}" IsDefault="True"/>
            <Button Content="Cancel" Style="{StaticResource Btn}" IsCancel="True" Margin="0"/>
        </StackPanel>
    </StackPanel>
</Window>
'@

function Read-TextValue($Owner, [string]$Title, [string]$Text, [string]$Value) {
    $w = New-XamlObject $askXaml
    $w.Owner = $Owner
    $w.Title = $Title
    if ($window.Icon) { $w.Icon = $window.Icon }
    $w.FindName('TxtAskTitle').Text = $Title
    $w.FindName('TxtAskText').Text = $Text
    $box = $w.FindName('TxtAskValue')
    $box.Text = $Value
    $w.FindName('BtnAskOk').Add_Click({ param($s) [Windows.Window]::GetWindow($s).DialogResult = $true })
    $w.Add_ContentRendered({ param($s) $b = $s.FindName('TxtAskValue'); [void]$b.Focus(); $b.SelectAll() })
    if ($w.ShowDialog()) { return $box.Text.Trim() }
    return $null
}

