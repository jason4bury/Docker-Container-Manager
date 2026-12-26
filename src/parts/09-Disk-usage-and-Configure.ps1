# ---------------------------------------------------------------------------
# Disk usage window
# ---------------------------------------------------------------------------
$diskXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Disk usage" Width="940" Height="660" MinWidth="780" MinHeight="420" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED-->
        <!-- Small clean-up buttons that sit in each card under the space they free.
             Accent for things Docker can make again; red (CleanRiskBtn) for anything that deletes data. -->
        <Style x:Key="CleanBtn" TargetType="Button">
            <Setter Property="Foreground" Value="{StaticResource Accent}"/>
            <Setter Property="Background" Value="%%AccentSoft%%"/>
            <Setter Property="BorderBrush" Value="%%InfoEdge%%"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Padding" Value="8,3"/>
            <Setter Property="Margin" Value="0,6,6,0"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="ToolTipService.ShowOnDisabled" Value="True"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="1" CornerRadius="5" Padding="{TemplateBinding Padding}">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock Text="{TemplateBinding Tag}" FontFamily="Segoe MDL2 Assets" FontSize="11" VerticalAlignment="Center" Margin="0,0,6,0"/>
                                <ContentPresenter VerticalAlignment="Center"/>
                            </StackPanel>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="{Binding Foreground, RelativeSource={RelativeSource TemplatedParent}}"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="{Binding Foreground, RelativeSource={RelativeSource TemplatedParent}}"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.75"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.4"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="CleanRiskBtn" TargetType="Button" BasedOn="{StaticResource CleanBtn}">
            <Setter Property="Foreground" Value="{StaticResource Bad}"/>
            <Setter Property="Background" Value="%%ErrorBg%%"/>
            <Setter Property="BorderBrush" Value="%%ErrorEdge%%"/>
        </Style>
    </Window.Resources>
    <DockPanel Margin="14">
        <Grid DockPanel.Dock="Top" Margin="0,0,0,10">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <StackPanel>
                <TextBlock Text="Disk usage" FontSize="18" FontWeight="SemiBold"/>
                <TextBlock x:Name="TxtDiskInfo" Foreground="{StaticResource SoftInk}" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
            </StackPanel>
            <Button x:Name="BtnDiskRefresh" Grid.Column="1" Content="Refresh" Tag="&#xE72C;" Style="{StaticResource Btn}" Margin="0" VerticalAlignment="Center"/>
        </Grid>
        <UniformGrid DockPanel.Dock="Top" Rows="1" Columns="4" Margin="0,0,-8,10">
            <Border Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1" CornerRadius="8" Padding="12,10" Margin="0,0,8,0">
                <StackPanel>
                    <TextBlock Text="Images" Foreground="{StaticResource SoftInk}"/>
                    <TextBlock x:Name="Size0" FontSize="20" FontWeight="SemiBold" Text="..."/>
                    <TextBlock x:Name="Info0" Foreground="{StaticResource SoftInk}" FontSize="12" TextWrapping="Wrap"/>
                    <TextBlock x:Name="Free0" FontSize="12" FontWeight="SemiBold" Margin="0,4,0,0"/>
                    <WrapPanel>
                        <Button x:Name="BtnPruneDangling" Content="Clean unnamed" Tag="&#xE894;" Style="{StaticResource CleanBtn}" IsEnabled="False"
                                ToolTip="Removes old image versions left behind by updates (no name, no container uses them). Runs: docker image prune -f"/>
                        <Button x:Name="BtnPruneUnused" Content="Clean unused..." Tag="&#xE894;" Style="{StaticResource CleanBtn}" IsEnabled="False"
                                ToolTip="Removes every image no container uses, running or stopped. They download again when needed. Asks first. Runs: docker image prune -a -f"/>
                    </WrapPanel>
                </StackPanel>
            </Border>
            <Border Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1" CornerRadius="8" Padding="12,10" Margin="0,0,8,0">
                <StackPanel>
                    <TextBlock Text="Containers" Foreground="{StaticResource SoftInk}"/>
                    <TextBlock x:Name="Size1" FontSize="20" FontWeight="SemiBold" Text="..."/>
                    <TextBlock x:Name="Info1" Foreground="{StaticResource SoftInk}" FontSize="12" TextWrapping="Wrap"/>
                    <TextBlock x:Name="Free1" FontSize="12" FontWeight="SemiBold" Margin="0,4,0,0"/>
                </StackPanel>
            </Border>
            <Border Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1" CornerRadius="8" Padding="12,10" Margin="0,0,8,0">
                <StackPanel>
                    <TextBlock Text="Volumes" Foreground="{StaticResource SoftInk}"/>
                    <TextBlock x:Name="Size2" FontSize="20" FontWeight="SemiBold" Text="..."/>
                    <TextBlock x:Name="Info2" Foreground="{StaticResource SoftInk}" FontSize="12" TextWrapping="Wrap"/>
                    <TextBlock x:Name="Free2" FontSize="12" FontWeight="SemiBold" Margin="0,4,0,0"/>
                    <WrapPanel>
                        <Button x:Name="BtnPruneVolumes" Content="Remove unused..." Tag="&#xE74D;" Style="{StaticResource CleanRiskBtn}" IsEnabled="False"
                                ToolTip="Deletes volumes no container uses, running or stopped, and the data in them, for good. Lists them and asks twice first. Runs: docker volume ls --filter dangling=true, then docker volume rm with exactly those names"/>
                    </WrapPanel>
                </StackPanel>
            </Border>
            <Border Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1" CornerRadius="8" Padding="12,10" Margin="0,0,8,0">
                <StackPanel>
                    <TextBlock Text="Build cache" Foreground="{StaticResource SoftInk}"/>
                    <TextBlock x:Name="Size3" FontSize="20" FontWeight="SemiBold" Text="..."/>
                    <TextBlock x:Name="Info3" Foreground="{StaticResource SoftInk}" FontSize="12" TextWrapping="Wrap"/>
                    <TextBlock x:Name="Free3" FontSize="12" FontWeight="SemiBold" Margin="0,4,0,0"/>
                    <WrapPanel>
                        <Button x:Name="BtnPruneBuild" Content="Clean build cache" Tag="&#xE894;" Style="{StaticResource CleanBtn}" IsEnabled="False"
                                ToolTip="Removes files kept to speed up building images. The next build may take longer. Asks first. Runs: docker builder prune -f"/>
                    </WrapPanel>
                </StackPanel>
            </Border>
        </UniformGrid>
        <Grid DockPanel.Dock="Bottom" Margin="0,10,0,0">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <TextBlock Foreground="{StaticResource SoftInk}" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,12,0"
                       Text="Volumes hold container data. Removing one deletes its data for good, so the red button lists them and asks twice. Hover over a button to see exactly what it runs."/>
            <Button x:Name="BtnPruneNetworks" Grid.Column="1" Content="Clean unused networks" Tag="&#xE894;" Style="{StaticResource CleanBtn}" Margin="0" VerticalAlignment="Center"
                    ToolTip="Removes networks no container is connected to (they take almost no space; Compose makes them again when needed). Asks first. Runs: docker network prune -f"/>        </Grid>
        <TextBlock DockPanel.Dock="Top" Text="Images, biggest first" FontWeight="SemiBold" Margin="0,0,0,6"/>
        <Border Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1" CornerRadius="8" Padding="2">
            <Grid>
                <DataGrid x:Name="GridImages" AutoGenerateColumns="False" IsReadOnly="True" HeadersVisibility="Column"
                          GridLinesVisibility="None" BorderThickness="0" Background="Transparent"
                          SelectionMode="Extended" SelectionUnit="FullRow" CanUserAddRows="False" RowHeight="28">
                    <DataGrid.RowStyle>
                        <Style TargetType="DataGridRow">
                            <Setter Property="Background" Value="Transparent"/>
                            <Setter Property="BorderThickness" Value="4,0,0,0"/>
                            <Setter Property="BorderBrush" Value="Transparent"/>
                            <Style.Triggers>
                                <Trigger Property="IsMouseOver" Value="True">
                                    <Setter Property="Background" Value="{DynamicResource Hover}"/>
                                </Trigger>
                                <Trigger Property="IsSelected" Value="True">
                                    <Setter Property="Background" Value="{DynamicResource Selected}"/>
                                    <Setter Property="BorderBrush" Value="{DynamicResource Accent}"/>
                                    <Setter Property="FontWeight" Value="Bold"/>
                                </Trigger>
                            </Style.Triggers>
                        </Style>
                    </DataGrid.RowStyle>
                    <DataGrid.CellStyle>
                        <Style TargetType="DataGridCell">
                            <Setter Property="BorderThickness" Value="0"/>
                            <Setter Property="Foreground" Value="{DynamicResource Ink}"/>
                            <Setter Property="Template">
                                <Setter.Value>
                                    <ControlTemplate TargetType="DataGridCell">
                                        <Border Padding="8,0" Background="Transparent">
                                            <ContentPresenter VerticalAlignment="Center"/>
                                        </Border>
                                    </ControlTemplate>
                                </Setter.Value>
                            </Setter>
                        </Style>
                    </DataGrid.CellStyle>
                    <DataGrid.Columns>
                        <DataGridTextColumn Header="Image" Binding="{Binding Name}" Width="*"/>
                        <DataGridTextColumn Header="Size" Binding="{Binding Size}" SortMemberPath="Bytes" Width="90"/>
                        <DataGridTextColumn Header="Created" Binding="{Binding Created}" Width="130"/>
                        <DataGridTextColumn Header="Used by" Binding="{Binding UsedBy}" Width="230"/>
                    </DataGrid.Columns>
                </DataGrid>
                <TextBlock x:Name="TxtDiskEmpty" HorizontalAlignment="Center" VerticalAlignment="Center" Foreground="{StaticResource SoftInk}" Visibility="Collapsed"/>
            </Grid>
        </Border>
    </DockPanel>
</Window>
'@

function ConvertFrom-SizeText([string]$Text) {
    if ($Text -match '([\d.]+)\s*([kMGT]?B)') {
        $mult = @{ B = 1; kB = 1e3; MB = 1e6; GB = 1e9; TB = 1e12 }
        return [double]::Parse($Matches[1], [Globalization.CultureInfo]::InvariantCulture) * $mult[$Matches[2]]
    }
    return 0
}

function Format-Bytes([double]$Bytes) {
    if ($Bytes -ge 1e9) { return '{0:0.0} GB' -f ($Bytes / 1e9) }
    if ($Bytes -ge 1e6) { return '{0:0} MB' -f ($Bytes / 1e6) }
    if ($Bytes -ge 1e3) { return '{0:0} kB' -f ($Bytes / 1e3) }
    return '{0:0} B' -f $Bytes
}

function Update-DiskWindow {
    $d = $script:DiskForm
    if (-not $d -or -not (Test-DockerReady)) { return }
    $d.Window.Title = 'Disk usage - ' + (Get-MachineName)
    $d.Info.Text = 'Asking Docker...'
    Start-DockerCall -Arguments @('system', 'df', '--format', '{{json .}}') -OnDone {
        param($res)
        $d = $script:DiskForm
        if (-not $d) { return }
        if ($res.ExitCode -ne 0) { $d.Info.Text = "Docker didn't answer: $(Get-FirstLines $res.Error 2)"; return }
        $total = 0.0
        $free = 0.0
        $slot = @{ 'Images' = 0; 'Containers' = 1; 'Local Volumes' = 2; 'Build Cache' = 3 }
        foreach ($line in ($res.Output -split "`r?`n")) {
            if (-not $line.Trim()) { continue }
            try { $o = $line | ConvertFrom-Json } catch { continue }   # not a JSON line (a warning from docker): skip it
            $n = $slot[[string]$o.Type]
            if ($null -eq $n) { continue }
            $total += ConvertFrom-SizeText $o.Size
            $free += ConvertFrom-SizeText $o.Reclaimable
            $d["Size$n"].Text = [string]$o.Size
            $d["Info$n"].Text = '{0} in all, {1} in use.' -f $o.TotalCount, $o.Active
            $canFree = ConvertFrom-SizeText $o.Reclaimable
            $freeText = ([string]$o.Reclaimable -replace '\s*\(.*\)$', '')
            $d["Free$n"].Text = if ($canFree -le 0) { 'Nothing to free' } elseif ($n -eq 1) { "$freeText in stopped containers" } else { "$freeText can be freed" }
            $d["Free$n"].Foreground = if ($canFree -gt 0) { $d.Window.FindResource('Ink') } else { $d.Window.FindResource('SoftInk') }
            # A button is on only when there's something for it to remove.
            $unused = 0
            [void][int]::TryParse(([string]$o.TotalCount), [ref]$unused)
            $active = 0
            [void][int]::TryParse(([string]$o.Active), [ref]$active)
            $unused -= $active
            switch ($n) {
                0 { $d.BtnPruneUnused.IsEnabled = ($canFree -gt 0 -or $unused -gt 0) }
                2 { $d.BtnPruneVolumes.IsEnabled = ($unused -gt 0) }
                3 { $d.BtnPruneBuild.IsEnabled = ($canFree -gt 0) }
            }
        }
        $d.Info.Text = 'Docker uses {0} on this PC. About {1} of it can be freed.   Checked {2}' -f (Format-Bytes $total), (Format-Bytes $free), (Get-Date).ToString('HH:mm:ss')
    }
    Start-DockerCall -Arguments @('image', 'ls', '--format', '{{json .}}') -OnDone {
        param($res)
        $d = $script:DiskForm
        if (-not $d) { return }
        $users = @{}
        foreach ($r in $script:Rows) {
            $k = Get-ImageKey $r.Image
            if ($k) { if ($users.ContainsKey($k)) { $users[$k] += ", $($r.Service)" } else { $users[$k] = $r.Service } }
        }
        $list = New-Object System.Collections.Generic.List[object]
        foreach ($line in ($res.Output -split "`r?`n")) {
            if (-not $line.Trim()) { continue }
            try { $o = $line | ConvertFrom-Json } catch { continue }   # not a JSON line (a warning from docker): skip it
            $img = New-Object Dcm.ImageInfo
            $img.Repository = [string]$o.Repository
            $img.Tag = [string]$o.Tag
            $img.Id = [string]$o.ID
            $img.Size = [string]$o.Size
            $img.Bytes = ConvertFrom-SizeText $o.Size
            $img.Created = [string]$o.CreatedSince
            $k = if ($img.Repository -ne '<none>') { Get-ImageKey ('{0}:{1}' -f $img.Repository, $(if ($img.Tag -and $img.Tag -ne '<none>') { $img.Tag } else { 'latest' })) } else { '' }
            $img.UsedBy = if ($k -and $users.ContainsKey($k)) { $users[$k] } elseif ($img.Repository -eq '<none>') { 'Nothing (left over from an update)' } else { 'Not in this compose file' }
            $list.Add($img)
        }
        $d.Grid.ItemsSource = @($list | Sort-Object Bytes -Descending)
        $d.BtnPruneDangling.IsEnabled = [bool]@($list | Where-Object { $_.Repository -eq '<none>' }).Count
        $d.Empty.Text = if ($res.ExitCode -ne 0) { "Docker didn't answer: $(Get-FirstLines $res.Error 2)" } else { 'No images on this PC yet.' }
        $d.Empty.Visibility = if ($list.Count) { 'Collapsed' } else { 'Visible' }
    }
}

function Invoke-Prune([string]$What) {
    $owner = $script:DiskForm.Window
    switch ($What) {
        'dangling' {
            $q = "Remove the unnamed images?`n`nThese are old versions left behind after updates. No container uses them."
            $steps = @(New-DockerStep @('image', 'prune', '-f'))
            $label = 'Remove unnamed images'
        }
        'unused' {
            $q = "Remove every image that no container uses?`n`nImages of stopped containers are kept. Services that haven't been created yet download their image again when you start them."
            $steps = @(New-DockerStep @('image', 'prune', '-a', '-f'))
            $label = 'Remove unused images'
        }
        'build' {
            $q = "Clear the build cache?`n`nOnly files kept to speed up building images are removed. The next build may take longer."
            $steps = @(New-DockerStep @('builder', 'prune', '-f'))
            $label = 'Clear build cache'
        }
        'networks' {
            $q = "Remove the networks no container is connected to?`n`nCompose makes them again when the containers that use them start."
            $steps = @(New-DockerStep @('network', 'prune', '-f'))
            $label = 'Remove unused networks'
        }
        default { return }
    }
    if ($script:MsgBox.InvokeReturnAsIs($owner, $q, $script:AppName, 'YesNo', 'Question') -ne 'Yes') { return }
    Add-Job $label $steps
}

# Volumes no container uses (running or stopped). Lists them by name, asks twice,
# then removes exactly those, so nothing else can be caught up in it.
function Invoke-VolumePrune {
    if (-not $script:DiskForm) { return }
    Start-DockerCall -Arguments @('volume', 'ls', '--quiet', '--filter', 'dangling=true') -OnDone {
        param($res)
        $d = $script:DiskForm
        if (-not $d) { return }
        $owner = $d.Window
        if ($res.ExitCode -ne 0) { [void]$script:MsgBox.InvokeReturnAsIs($owner, "Docker didn't answer: $(Get-FirstLines $res.Error 2)", $script:AppName, 'OK', 'Warning'); return }
        $names = @(($res.Output -split "`r?`n") | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        if (-not $names.Count) { [void]$script:MsgBox.InvokeReturnAsIs($owner, 'Every volume is used by a container. Nothing to remove.', $script:AppName, 'OK', 'Information'); return }
        $shown = @($names | Select-Object -First 25) -join "`n"
        if ($names.Count -gt 25) { $shown += "`n... and $($names.Count - 25) more" }
        $q1 = "These $($names.Count) volume(s) aren't used by any container, running or stopped:`n`n$shown`n`nRemove them? Their data is deleted for good."
        if ($script:MsgBox.InvokeReturnAsIs($owner, $q1, $script:AppName, 'YesNo', 'Warning') -ne 'Yes') { return }
        $q2 = "Are you sure? This can't be undone.`n`nThe data in these $($names.Count) volume(s) is lost. A container you remove and make again later starts with empty volumes."
        if ($script:MsgBox.InvokeReturnAsIs($owner, $q2, $script:AppName, 'YesNo', 'Warning', 'No') -ne 'Yes') { return }
        Add-Job "Remove $($names.Count) unused volume(s)" @(New-DockerStep (@('volume', 'rm') + $names) -AllowFail)
    }
}

function Show-Disk {
    if ($script:DiskForm) { $script:DiskForm.Window.Activate(); Update-DiskWindow; return }
    $w = New-XamlObject $diskXaml
    $w.Owner = $window
    if ($window.Icon) { $w.Icon = $window.Icon }
    $d = @{ Window = $w; Info = $w.FindName('TxtDiskInfo'); Grid = $w.FindName('GridImages'); Empty = $w.FindName('TxtDiskEmpty') }
    foreach ($n in 0..3) { $d["Size$n"] = $w.FindName("Size$n"); $d["Info$n"] = $w.FindName("Info$n"); $d["Free$n"] = $w.FindName("Free$n") }
    foreach ($n in 'BtnPruneDangling', 'BtnPruneUnused', 'BtnPruneBuild', 'BtnPruneNetworks', 'BtnPruneVolumes') { $d[$n] = $w.FindName($n) }
    $script:DiskForm = $d
    $w.FindName('BtnDiskRefresh').Add_Click({ Update-DiskWindow })
    $d.BtnPruneDangling.Add_Click({ Invoke-Prune 'dangling' })
    $d.BtnPruneUnused.Add_Click({ Invoke-Prune 'unused' })
    $d.BtnPruneBuild.Add_Click({ Invoke-Prune 'build' })
    $d.BtnPruneNetworks.Add_Click({ Invoke-Prune 'networks' })
    $d.BtnPruneVolumes.Add_Click({ Invoke-VolumePrune })
    $w.Add_KeyDown({ param($src, $e) if ($e.Key -eq 'Escape') { $src.Close() } elseif ($e.Key -eq 'F5') { Update-DiskWindow; $e.Handled = $true } })
    $w.Add_Closed({ $script:DiskForm = $null })
    $w.Show()
    Update-DiskWindow
}

# ---------------------------------------------------------------------------
# Configure window (one per service)
# ---------------------------------------------------------------------------
$configureXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="980" Height="680" MinWidth="700" MinHeight="460" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED--></Window.Resources>
    <DockPanel Margin="14">
        <Grid DockPanel.Dock="Top" Margin="0,0,0,10">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <StackPanel>
                <TextBlock x:Name="TxtCfgTitle" FontSize="18" FontWeight="SemiBold"/>
                <TextBlock x:Name="TxtCfgInfo" Foreground="{StaticResource SoftInk}" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
            </StackPanel>
            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                <Button x:Name="BtnCfgWeb" Content="Web page" Tag="&#xE774;" Style="{StaticResource Btn}" ToolTip="Open the container's web page"/>
                <Button x:Name="BtnCfgFolder" Content="Folders" Tag="&#xE8B7;" Style="{StaticResource Btn}" ToolTip="Open one of the host folders this container uses"/>
                <Button x:Name="BtnCfgShell" Content="Shell" Tag="&#xE756;" Style="{StaticResource Btn}" ToolTip="Open a command prompt inside the running container"/>
                <Button x:Name="BtnCfgLogs" Content="Logs" Tag="&#xE9F9;" Style="{StaticResource Btn}" Margin="0"/>
            </StackPanel>
        </Grid>

        <Grid DockPanel.Dock="Bottom" Margin="0,10,0,0">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <StackPanel VerticalAlignment="Center">
                <CheckBox x:Name="ChkCfgTemplates" IsChecked="True" Visibility="Collapsed"/>
                <TextBlock x:Name="TxtCfgStatus" Foreground="{StaticResource SoftInk}" TextWrapping="Wrap" Margin="0,4,0,0"/>
            </StackPanel>
            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                <Button x:Name="BtnCfgSaveRecreate" Content="Save and recreate" Tag="&#xE72C;" Style="{StaticResource PrimaryBtn}"
                        ToolTip="Save, then recreate the container so it uses the new values (data is kept)"/>
                <Button x:Name="BtnCfgSave" Content="Save" Tag="&#xE74E;" Style="{StaticResource Btn}"
                        ToolTip="Save the changes. The container shows Changed until it's recreated."/>
                <Button x:Name="BtnCfgClose" Content="Close" Style="{StaticResource Btn}" IsCancel="True" Margin="0"/>
            </StackPanel>
        </Grid>

        <Border DockPanel.Dock="Bottom" Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1" CornerRadius="8" Padding="12" Margin="0,10,0,0">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>
                <TextBlock Text="Name" VerticalAlignment="Center" Margin="0,0,10,0"/>
                <TextBox x:Name="TxtEnvName" Grid.Column="1" Style="{StaticResource Field}" IsReadOnly="True"/>
                <TextBlock Grid.Row="1" Text="Value" VerticalAlignment="Center" Margin="0,8,10,0"/>
                <Grid Grid.Row="1" Grid.Column="1" Margin="0,8,0,0">
                    <TextBox x:Name="TxtEnvValue" Style="{StaticResource Field}"/>
                    <PasswordBox x:Name="PwdEnvValue" Padding="6,4" BorderBrush="{StaticResource Edge}" Visibility="Collapsed"/>
                </Grid>
                <TextBlock x:Name="TxtEnvFrom" Grid.Row="2" Grid.Column="1" Foreground="{StaticResource SoftInk}" FontSize="12" TextWrapping="Wrap" Margin="0,6,0,0"/>
                <StackPanel Grid.Row="3" Grid.Column="1" Orientation="Horizontal" Margin="0,10,0,0">
                    <Button x:Name="BtnEnvSet" Content="Set" Tag="&#xE73E;" Style="{StaticResource Btn}" IsDefault="True"
                            ToolTip="Use this value (saved when you press Save)"/>
                    <Button x:Name="BtnEnvMove" Content="Move to .env" Tag="&#xE8DE;" Style="{StaticResource Btn}"
                            ToolTip="Keep the value in .env and put a ${NAME} reference in the compose file instead"/>
                    <Button x:Name="BtnEnvAdd" Content="Add variable" Tag="&#xE710;" Style="{StaticResource Btn}"
                            ToolTip="Add a new environment variable to this service (its value goes in .env)"/>
                    <Button x:Name="BtnEnvUndo" Content="Undo" Tag="&#xE7A7;" Style="{StaticResource Btn}" Margin="0"
                            ToolTip="Forget the change to this variable"/>
                </StackPanel>
            </Grid>
        </Border>

        <Grid DockPanel.Dock="Top" Margin="0,0,0,6">
            <TextBlock Text="Environment variables" FontWeight="SemiBold" VerticalAlignment="Center"/>
            <CheckBox x:Name="ChkCfgReveal" Content="Show passwords and keys" HorizontalAlignment="Right" VerticalAlignment="Center"/>
        </Grid>
        <Border Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1" CornerRadius="8" Padding="2">
            <Grid>
                <DataGrid x:Name="GridEnv" AutoGenerateColumns="False" IsReadOnly="True" HeadersVisibility="Column"
                          GridLinesVisibility="None" BorderThickness="0" Background="Transparent"
                          SelectionMode="Single" SelectionUnit="FullRow" CanUserAddRows="False" RowHeight="28">
                    <DataGrid.RowStyle>
                        <Style TargetType="DataGridRow">
                            <Setter Property="Background" Value="Transparent"/>
                            <Setter Property="BorderThickness" Value="4,0,0,0"/>
                            <Setter Property="BorderBrush" Value="Transparent"/>
                            <Style.Triggers>
                                <Trigger Property="IsMouseOver" Value="True">
                                    <Setter Property="Background" Value="{DynamicResource Hover}"/>
                                </Trigger>
                                <Trigger Property="IsSelected" Value="True">
                                    <Setter Property="Background" Value="{DynamicResource Selected}"/>
                                    <Setter Property="BorderBrush" Value="{DynamicResource Accent}"/>
                                    <Setter Property="FontWeight" Value="Bold"/>
                                </Trigger>
                            </Style.Triggers>
                        </Style>
                    </DataGrid.RowStyle>
                    <DataGrid.CellStyle>
                        <Style TargetType="DataGridCell">
                            <Setter Property="BorderThickness" Value="0"/>
                            <Setter Property="Foreground" Value="{DynamicResource Ink}"/>
                            <Setter Property="Template">
                                <Setter.Value>
                                    <ControlTemplate TargetType="DataGridCell">
                                        <Border Padding="8,0" Background="Transparent">
                                            <ContentPresenter VerticalAlignment="Center"/>
                                        </Border>
                                    </ControlTemplate>
                                </Setter.Value>
                            </Setter>
                        </Style>
                    </DataGrid.CellStyle>
                    <DataGrid.Columns>
                        <DataGridTextColumn Header="Name" Binding="{Binding Name}" Width="230"/>
                        <DataGridTextColumn Header="Value" Binding="{Binding Shown}" Width="*"/>
                        <DataGridTextColumn Header="Kept in" Binding="{Binding From}" Width="200"/>
                        <DataGridTextColumn Header="Status" Binding="{Binding Status}" Width="110"/>
                    </DataGrid.Columns>
                </DataGrid>
                <TextBlock x:Name="TxtEnvEmpty" HorizontalAlignment="Center" VerticalAlignment="Center" Foreground="{StaticResource SoftInk}"
                           Text="This service has no environment variables yet. Press Add variable to give it one." Visibility="Collapsed"/>
            </Grid>
        </Border>
    </DockPanel>
</Window>
'@

function Get-ServiceFolders([string]$Service) {
    # Host folders (bind mounts) of a service, from the last docker compose config.
    $list = New-Object System.Collections.ArrayList
    $svc = if ($script:ServiceConfigs) { $script:ServiceConfigs[$Service] } else { $null }
    if (-not $svc) { return @() }
    foreach ($v in @(Get-PropValue $svc 'volumes')) {
        if ($null -eq $v) { continue }
        if ([string](Get-PropValue $v 'type') -ne 'bind') { continue }
        $src = [string](Get-PropValue $v 'source')
        $dst = [string](Get-PropValue $v 'target')
        if ($src) { [void]$list.Add(@{ Source = $src; Target = $dst }) }
    }
    return @($list)
}

# On another machine the values live in its Env_ file here, which Send to machine copies across as .env.
function Get-ConfigureEnvPath {
    $m = Get-Machine
    if ($m -and $m.EnvFile) { return (Join-Path $script:ComposeDir $m.EnvFile) }
    return (Join-Path $script:ComposeDir '.env')
}

function Import-ConfigureEntries($State) {
    $compose = Read-TextFile $script:ComposePath
    $info = Find-ServiceEnv $compose.Lines $State.Service
    $reason = Get-NoEnvTargetReason
    $noTarget = [bool]$reason
    $m = Get-Machine
    # A machine that keeps its own .env: show its values from the last check (never this PC's .env).
    $remoteVals = $m -and -not $m.EnvFile -and $script:RemoteEnv.ContainsKey($m.Name)
    $masterTpl = if (-not $m) { Get-MasterEnvFile } else { '' }
    $envVals = if ($m -and -not $m.EnvFile) { if ($remoteVals) { $script:RemoteEnv[$m.Name] } else { @{} } }
    elseif ($masterTpl) { Get-EnvFileValues $masterTpl }
    else { Get-EnvFileValues (Get-ConfigureEnvPath) }
    $State.Entries.Clear()
    $State.Info = $info
    $State.Stamp = Get-FileStamp
    if (-not $info.Found) {
        $State.Status.Text = "Couldn't find '$($State.Service)' in the compose file."
        return
    }
    foreach ($e in $info.Entries) {
        $x = New-Object Dcm.EnvEntry
        $x.Name = $e.Name; $x.Raw = [string]$e.Raw; $x.Line = $e.Line; $x.Form = $e.Form
        $var = Get-EnvVarReference $e.Raw
        $x.Secret = ($e.Name -match $script:SecretNamePattern) -or ($var -and $var -match $script:SecretNamePattern)
        if ($var) {
            $x.VarName = $var
            $x.Editable = -not $noTarget
            $uses = Get-VarUseCount $compose.Lines $var
            $x.From = if ($uses -gt 1) { '.env: {0} (used {1} times)' -f $var, $uses } else { '.env: ' + $var }
            $x.Original = if ($envVals.ContainsKey($var)) { $envVals[$var].Value } else { '' }
            $x.Missing = (-not $noTarget -or $remoteVals -or $masterTpl) -and -not $envVals.ContainsKey($var)
        } elseif ($null -eq $e.Raw) {
            $x.From = "This PC's environment"
            $x.Original = [string][Environment]::GetEnvironmentVariable($e.Name)
            $x.Editable = $false
        } elseif ($e.Raw.Replace('$$', '').Contains('$')) {
            $x.From = 'Compose file (uses .env)'
            $x.Original = $e.Raw
            $x.Editable = $false
        } else {
            $x.From = 'Compose file, line {0}' -f ($e.Line + 1)
            $x.Original = $e.Raw.Replace('$$', '$')
            $x.Editable = $true
            $x.Literal = $true
        }
        $x.Value = $x.Original
        $x.Reveal = [bool]$State.Reveal.IsChecked
        $State.Entries.Add($x)
    }
    $State.EmptyText.Visibility = if ($State.Entries.Count) { 'Collapsed' } else { 'Visible' }
    $notes = @()
    if ($info.EnvFiles.Count) {
        $files = @($info.EnvFiles | ForEach-Object { Resolve-ComposeVars $_ (Get-EnvTable $envVals) })
        $notes += 'It also reads variables from ' + ($files -join ', ') + ' (open that file to change them).'
    }
    if ($noTarget) {
        $notes += $reason
        if ($remoteVals) { $notes += "The values shown are from the .env on $($m.Name) when it was last checked." }
        elseif ($masterTpl) { $notes += "The values shown are from $([IO.Path]::GetFileName($masterTpl)), which This PC reads them from." }
        elseif ($m) { $notes += "Its values aren't known yet (they're read when the machine is checked)." }
    }
    elseif (-not (Test-Path -LiteralPath (Get-ConfigureEnvPath))) { $notes += "There's no $([IO.Path]::GetFileName((Get-ConfigureEnvPath))) yet; saving creates one." }
    if ($m -and -not $noTarget) { $notes += "Values are saved in $([IO.Path]::GetFileName((Get-ConfigureEnvPath))) on this PC. Save and recreate sends it to $($m.Name) first." }
    $State.Status.Text = ($notes -join '  ')
}

function Get-EnvTable([hashtable]$EnvValues) {
    $t = @{}
    foreach ($k in $EnvValues.Keys) { $t[$k] = $EnvValues[$k].Value }
    return $t
}

function Show-ConfigureEntry($State) {
    $x = $State.Grid.SelectedItem
    $State.Loading = $true
    try {
        $has = $x -is [Dcm.EnvEntry]
        $State.NameBox.Text = if ($has) { $x.Name } else { '' }
        $State.NameBox.IsReadOnly = -not ($has -and $x.IsNew)
        $value = if ($has) { $x.Value } else { '' }
        $State.ValueBox.Text = $value
        $State.PwdBox.Password = $value
        $masked = $has -and $x.Secret -and -not $State.Reveal.IsChecked
        $State.ValueBox.Visibility = if ($masked) { 'Collapsed' } else { 'Visible' }
        $State.PwdBox.Visibility = if ($masked) { 'Visible' } else { 'Collapsed' }
        $editable = $has -and $x.Editable
        $State.ValueBox.IsReadOnly = -not $editable
        $State.PwdBox.IsEnabled = $editable
        $State.SetBtn.IsEnabled = $editable
        $State.MoveBtn.IsEnabled = $has -and $x.Literal -and -not $x.MoveToEnv -and -not (Test-NoEnvTarget)
        $State.UndoBtn.IsEnabled = $has -and ($x.Status -ne '')
        $State.FromText.Text = if (-not $has) { 'Pick a variable above, or press Add variable.' }
        elseif ($x.IsNew) { 'New variable. Its value is saved in .env and the compose file gets a ${NAME} reference to it.' }
        elseif ($x.MoveToEnv) { 'The value moves to .env when you save, and the compose file gets a ${NAME} reference instead.' }
        elseif ($x.VarName -and -not $x.Editable) {
            $t = 'Comes from .env as {0}. ' -f $x.VarName
            if ($x.Missing) { $t += "It isn't in that .env, so the container gets an empty value. " }
            $t + (Get-NoEnvTargetReason)
        }
        elseif ($x.VarName) {
            $t = 'Saved in .env as {0}.' -f $x.VarName
            if ($x.Missing) { $t += " It isn't in .env yet, so the container gets an empty value." }
            if ($x.From -match 'used (\d+) times') { $t += ' Other services use it too, so changing it changes them as well.' }
            $t
        }
        elseif ($x.Literal) {
            $t = 'Written in the compose file on line {0}.' -f ($x.Line + 1)
            if ($x.Secret) { $t += ' Move to .env keeps passwords and keys out of the compose file.' }
            $t
        }
        elseif ($x.From -like 'This PC*') { "Taken from this PC's own environment variables. Set it in Windows, or add it to .env." }
        else { "This value mixes text and variables, so change it in the compose file (Edit) or the variables in .env." }
    } finally { $State.Loading = $false }
}

function Set-ConfigureEntry($State) {
    $x = $State.Grid.SelectedItem
    if (-not ($x -is [Dcm.EnvEntry]) -or -not $x.Editable) { return }
    $value = if ($State.PwdBox.Visibility -eq 'Visible') { $State.PwdBox.Password } else { $State.ValueBox.Text }
    if ($x.IsNew) {
        $name = $State.NameBox.Text.Trim()
        if ($name -notmatch '^[A-Za-z_][A-Za-z0-9_.-]*$') {
            [void]$script:MsgBox.InvokeReturnAsIs($State.Window, 'Use letters, numbers and _ for the name, starting with a letter.', $script:AppName, 'OK', 'Information'); return
        }
        foreach ($o in $State.Entries) {
            if ($o -ne $x -and $o.Name -eq $name) { [void]$script:MsgBox.InvokeReturnAsIs($State.Window, "There's already a variable called $name.", $script:AppName, 'OK', 'Information'); return }
        }
        $x.Name = $name
        $x.Secret = $name -match $script:SecretNamePattern
    }
    $x.Value = $value
    Show-ConfigureEntry $State
    Update-ConfigureButtons $State
}

function Update-ConfigureButtons($State) {
    $changed = @($State.Entries | Where-Object { $_.Status -ne '' }).Count
    $State.SaveBtn.IsEnabled = $changed -gt 0
    $State.SaveRecreateBtn.IsEnabled = $changed -gt 0
    $State.SaveRecreateBtn.Content = if ($State.Row.HasContainer) { 'Save and recreate' } else { 'Save' }
    $State.SaveBtn.Visibility = if ($State.Row.HasContainer) { 'Visible' } else { 'Collapsed' }
    $State.Window.Title = if ($changed) { 'Configure: {0} ({1} unsaved)' -f $State.Service, $changed } else { 'Configure: ' + $State.Service }
    $templates = @($State.Templates)
    $needsEnv = @($State.Entries | Where-Object { $_.IsNew -or $_.MoveToEnv }).Count
    $State.Templates_Check.Visibility = if ($templates.Count -and $needsEnv) { 'Visible' } else { 'Collapsed' }
}

function Save-ConfigureEntries($State, [switch]$Recreate) {
    $changed = @($State.Entries | Where-Object { $_.Status -ne '' })
    if (-not $changed.Count) { return }
    if ((Get-FileStamp) -ne $State.Stamp) {
        [void]$script:MsgBox.InvokeReturnAsIs($State.Window, "The compose file or .env was changed somewhere else since this window opened, so nothing was saved.`n`nYour changes are still listed. Note them, then press Reload.", $script:AppName, 'OK', 'Warning')
        return
    }
    $compose = Read-TextFile $script:ComposePath
    $info = Find-ServiceEnv $compose.Lines $State.Service
    foreach ($x in $changed) {
        if ($x.IsNew) { continue }
        $match = @($info.Entries | Where-Object { $_.Line -eq $x.Line -and $_.Name -eq $x.Name })
        if (-not $match.Count) {
            [void]$script:MsgBox.InvokeReturnAsIs($State.Window, "The compose file doesn't match what this window read any more, so nothing was saved. Press Reload.", $script:AppName, 'OK', 'Warning')
            return
        }
    }
    $why = Get-NoEnvTargetReason
    if ($why -and @($changed | Where-Object { $_.IsNew -or $_.VarName -or $_.MoveToEnv }).Count) {
        [void]$script:MsgBox.InvokeReturnAsIs($State.Window, "Nothing was saved, because some of the changes belong in .env.`n`n$why", $script:AppName, 'OK', 'Information')
        return
    }
    $envPath = Get-ConfigureEnvPath
    $envExists = Test-Path -LiteralPath $envPath
    $envFile = if ($envExists) { Read-TextFile $envPath } else {
        @{ Path = $envPath; Lines = (New-Object System.Collections.Generic.List[string]); Bom = $false; NewLine = "`r`n"; EndsWithNewline = $true }
    }
    $envVals = Get-EnvFileValues $envPath
    $composeChanged = $false; $envChanged = $false
    $newVars = [ordered]@{}
    $inserts = New-Object System.Collections.ArrayList
    $log = New-Object System.Collections.ArrayList

    foreach ($x in $changed) {
        if ($x.IsNew) {
            $var = New-EnvVarName $State.Service $x.Name $envVals $x.Value
            Set-EnvFileValue $envFile $var $x.Value; $envChanged = $true
            $envVals[$var] = @{ Value = $x.Value; Line = -1 }
            $newVars[$var] = $x.Value
            [void]$inserts.Add(@($x.Name, ('${' + $var + '}')))
            [void]$log.Add("added $($x.Name) (value in .env as $var)")
        } elseif ($x.VarName) {
            Set-EnvFileValue $envFile $x.VarName $x.Value; $envChanged = $true
            $envVals[$x.VarName] = @{ Value = $x.Value; Line = -1 }
            [void]$log.Add("changed $($x.VarName) in .env")
        } elseif ($x.MoveToEnv) {
            $var = New-EnvVarName $State.Service $x.Name $envVals $x.Value
            Set-EnvFileValue $envFile $var $x.Value; $envChanged = $true
            $envVals[$var] = @{ Value = $x.Value; Line = -1 }
            $newVars[$var] = $x.Value
            $compose.Lines[$x.Line] = Format-ComposeEnvLine (Get-LineIndent $compose.Lines[$x.Line]) $x.Form $x.Name ('${' + $var + '}')
            $composeChanged = $true
            [void]$log.Add("moved $($x.Name) to .env as $var")
        } elseif ($x.Literal) {
            $compose.Lines[$x.Line] = Format-ComposeEnvLine (Get-LineIndent $compose.Lines[$x.Line]) $x.Form $x.Name ($x.Value.Replace('$', '$$'))
            $composeChanged = $true
            [void]$log.Add("changed $($x.Name) in the compose file")
        }
    }

    if ($inserts.Count) {
        $form = if ($info.Form) { $info.Form } else { 'list' }
        $itemIndent = if ($info.ItemIndent -ge 0) { $info.ItemIndent } else { $info.KeyIndent + 2 }
        $newLines = New-Object System.Collections.Generic.List[string]
        if ($info.EnvLine -lt 0) { $newLines.Add((' ' * $info.KeyIndent) + 'environment:') }
        foreach ($p in $inserts) { $newLines.Add((Format-ComposeEnvLine $itemIndent $form $p[0] $p[1])) }
        $at = if ($info.Entries.Count) { ($info.Entries | ForEach-Object { $_.Line } | Measure-Object -Maximum).Maximum + 1 }
        elseif ($info.EnvLine -ge 0) { $info.EnvLine + 1 }
        else { $info.End + 1 }
        $compose.Lines.InsertRange($at, $newLines)
        $composeChanged = $true
    }

    try {
        $backups = @()
        if ($composeChanged) { $backups += Backup-ConfigFile $script:ComposePath }
        if ($envChanged -and $envExists) { $backups += Backup-ConfigFile $envPath }
        if ($composeChanged) { Write-TextFile $compose }
        if ($envChanged) { Write-TextFile $envFile }
        if ($newVars.Count -and $State.Templates_Check.IsChecked) {
            foreach ($t in @($State.Templates)) {
                $tf = Read-TextFile $t
                $have = Get-EnvFileValues $t
                $added = 0
                foreach ($k in $newVars.Keys) { if (-not $have.ContainsKey($k)) { Set-EnvFileValue $tf $k $newVars[$k]; $added++ } }
                if ($added) { Write-TextFile $tf; [void]$log.Add("added $added value(s) to $([IO.Path]::GetFileName($t))") }
            }
        }
    } catch {
        [void]$script:MsgBox.InvokeReturnAsIs($State.Window, "Saving failed: $($_.Exception.Message)", $script:AppName, 'OK', 'Error')
        Write-Activity "Configure $($State.Service): saving failed: $($_.Exception.Message)"
        return
    }
    Write-Activity ("Configure {0}: {1}." -f $State.Service, ($log -join ', '))
    foreach ($b in $backups) { if ($b) { Write-Activity "Backup: $b" } }
    Import-ConfigureEntries $State
    Update-ConfigureButtons $State
    $script:FileStamp = Get-FileStamp
    Request-ConfigLoad
    if ($Recreate -and $State.Row.HasContainer) {
        $steps = @()
        if (Get-Machine) {
            $send = Get-SendSteps (Get-Machine)
            if (-not $send) { return }
            $steps += $send
        }
        $steps += Get-RecreateSteps @($State.Row) -Force
        Add-Job ('Apply settings: ' + $State.Service) $steps
        $State.Status.Text = 'Saved. Recreating the container with the new values...'
    } else {
        $State.Status.Text = if ($State.Row.HasContainer) { 'Saved. The container shows Changed until you recreate it.' } else { 'Saved. The container uses the new values when it is created.' }
    }
}

function Backup-ConfigFile([string]$Path) {
    # Copies to %APPDATA%\Docker Container Manager\Backups\<project>\, not next to the file.
    if (-not (Test-Path -LiteralPath $Path)) { return '' }
    $project = if ($script:ProjectName) { $script:ProjectName } else { 'compose' }
    $dir = Join-Path (Join-Path $script:SettingsDir 'Backups') $project
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $target = Join-Path $dir ('{0}.{1}.bak' -f [IO.Path]::GetFileName($Path), (Get-Date).ToString('yyyy-MM-dd_HHmmss'))
    Copy-Item -LiteralPath $Path -Destination $target -Force
    return $target
}

function Open-ContainerShell([Dcm.Row]$Row) {
    if (-not $Row -or -not $Row.IsRunning -or -not (Test-DockerReady)) { return }
    $m = Get-Machine
    try {
        if ($m) {
            # ssh -t gives the shell a terminal; the remote command is one quoted word.
            $remote = (Get-RemotePathPrefix) + "$($m.Docker) exec -it $($Row.ContainerName) sh -c 'if command -v bash >/dev/null 2>&1; then exec bash; else exec sh; fi'"
            $argLine = [Dcm.Runner]::Join([string[]](@(Get-SshArguments $m -Tty) + @($remote)))
            Start-Process -FilePath (Find-Ssh) -ArgumentList $argLine
        } else {
            $argLine = 'exec -it {0} sh -c "if command -v bash >/dev/null 2>&1; then exec bash; else exec sh; fi"' -f $Row.ContainerName
            Start-Process -FilePath $script:DockerExe -ArgumentList $argLine
        }
        Write-Activity "Opened a shell in $($Row.ContainerName)"
    } catch { [void]$script:MsgBox.InvokeReturnAsIs($window, "Couldn't open a shell: $($_.Exception.Message)", $script:AppName, 'OK', 'Error') }
}

function Show-Configure([Dcm.Row]$Row) {
    if (-not $Row -or -not $Row.InCompose -or -not $script:ComposePath) { return }
    foreach ($open in @($script:ConfigureWindows)) {
        if ($open.Service -eq $Row.Service) { $open.Window.Activate(); return }
    }
    $w = New-XamlObject $configureXaml
    $w.Owner = $window
    if ($window.Icon) { $w.Icon = $window.Icon }
    $state = @{
        Window = $w; Row = $Row; Service = $Row.Service; Info = $null; Stamp = ''; Loading = $false
        Entries = New-Object 'System.Collections.ObjectModel.ObservableCollection[Dcm.EnvEntry]'
        Templates = @(Get-ChildItem -LiteralPath $script:ComposeDir -Filter 'Env_*' -File -ErrorAction SilentlyContinue | ForEach-Object FullName)
        Grid = $w.FindName('GridEnv'); EmptyText = $w.FindName('TxtEnvEmpty'); Reveal = $w.FindName('ChkCfgReveal')
        NameBox = $w.FindName('TxtEnvName'); ValueBox = $w.FindName('TxtEnvValue'); PwdBox = $w.FindName('PwdEnvValue'); FromText = $w.FindName('TxtEnvFrom')
        SetBtn = $w.FindName('BtnEnvSet'); MoveBtn = $w.FindName('BtnEnvMove'); AddBtn = $w.FindName('BtnEnvAdd'); UndoBtn = $w.FindName('BtnEnvUndo')
        SaveBtn = $w.FindName('BtnCfgSave'); SaveRecreateBtn = $w.FindName('BtnCfgSaveRecreate'); Status = $w.FindName('TxtCfgStatus')
        Templates_Check = $w.FindName('ChkCfgTemplates')
    }
    $names = @($state.Templates | ForEach-Object { [IO.Path]::GetFileName($_) })
    $state.Templates_Check.Content = 'Also add new .env values to ' + ($names -join ', ') + ' (the templates you copy to other machines)'
    $w.FindName('TxtCfgTitle').Text = $Row.Service
    $w.FindName('TxtCfgInfo').Text = '{0}   ·   {1}   ·   {2}' -f $Row.Image, $Row.Group, $Row.StateText
    $state.Grid.ItemsSource = $state.Entries
    [void]$script:ConfigureWindows.Add($state)
    $w.DataContext = $state

    $web = $w.FindName('BtnCfgWeb'); $web.IsEnabled = $Row.HasUrl
    $web.Add_Click({ $s = $this.DataContext; Open-Url $s.Row.Url })
    $shell = $w.FindName('BtnCfgShell'); $shell.IsEnabled = $Row.IsRunning
    if (-not $Row.IsRunning) { $shell.ToolTip = 'Start the container to open a shell in it' }
    $shell.Add_Click({ $s = $this.DataContext; Open-ContainerShell $s.Row })
    $logs = $w.FindName('BtnCfgLogs'); $logs.IsEnabled = $Row.HasContainer
    $logs.Add_Click({ $s = $this.DataContext; Show-Logs $s.Row })

    $folderBtn = $w.FindName('BtnCfgFolder')
    $folders = @(Get-ServiceFolders $Row.Service)
    $menu = New-Object Windows.Controls.ContextMenu
    foreach ($f in $folders) {
        $item = New-Object Windows.Controls.MenuItem
        $item.Header = '{0}   ->   {1}' -f $f.Source, $f.Target
        $item.Tag = $f.Source
        $item.Add_Click({
                $p = [string]$this.Tag
                if (Test-Path -LiteralPath $p -PathType Container) { Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$p`"" }
                elseif (Test-Path -LiteralPath $p) { Start-Process -FilePath 'explorer.exe' -ArgumentList "/select,`"$p`"" }
                else { [void]$script:MsgBox.InvokeReturnAsIs("$p doesn't exist yet. Docker creates it when the container starts.", $script:AppName, 'OK', 'Information') }
            })
        [void]$menu.Items.Add($item)
    }
    $folderBtn.IsEnabled = ($folders.Count -gt 0)
    if (-not $folders.Count) { $folderBtn.ToolTip = "This container doesn't use any host folders" }
    Set-MenuTheme $menu $w
    $folderBtn.ContextMenu = $menu
    $folderBtn.Add_Click({ $this.ContextMenu.PlacementTarget = $this; $this.ContextMenu.IsOpen = $true })

    $state.Grid.Add_SelectionChanged({ param($src) try { Show-ConfigureEntry $src.DataContext } catch { Write-Activity "Configure: $($_.Exception.Message)" } })
    $state.Reveal.Add_Click({
            $s = $this.DataContext
            foreach ($x in $s.Entries) { $x.Reveal = [bool]$s.Reveal.IsChecked }
            Show-ConfigureEntry $s
        })
    $state.SetBtn.Add_Click({ Set-ConfigureEntry $this.DataContext })
    $state.MoveBtn.Add_Click({
            $s = $this.DataContext; $x = $s.Grid.SelectedItem
            if ($x -is [Dcm.EnvEntry] -and $x.Literal) {
                $x.Value = if ($s.PwdBox.Visibility -eq 'Visible') { $s.PwdBox.Password } else { $s.ValueBox.Text }
                $x.MoveToEnv = $true
                Show-ConfigureEntry $s; Update-ConfigureButtons $s
            }
        })
    $state.AddBtn.Add_Click({
            $s = $this.DataContext
            $why = Get-NoEnvTargetReason
            if ($why) {
                [void]$script:MsgBox.InvokeReturnAsIs($s.Window, "A new variable's value goes in .env.`n`n$why", $script:AppName, 'OK', 'Information')
                return
            }
            $x = New-Object Dcm.EnvEntry
            $x.Name = 'NEW_VARIABLE'; $x.IsNew = $true; $x.Editable = $true; $x.From = '.env (when saved)'; $x.Line = -1
            $x.Reveal = [bool]$s.Reveal.IsChecked
            $s.Entries.Add($x)
            $s.EmptyText.Visibility = 'Collapsed'
            $s.Grid.SelectedItem = $x
            $s.Grid.ScrollIntoView($x)
            [void]$s.NameBox.Focus(); $s.NameBox.SelectAll()
            Update-ConfigureButtons $s
        })
    $state.UndoBtn.Add_Click({
            $s = $this.DataContext; $x = $s.Grid.SelectedItem
            if (-not ($x -is [Dcm.EnvEntry])) { return }
            if ($x.IsNew) { [void]$s.Entries.Remove($x) } else { $x.MoveToEnv = $false; $x.Value = $x.Original }
            Show-ConfigureEntry $s; Update-ConfigureButtons $s
        })
    $state.SaveBtn.Add_Click({ Save-ConfigureEntries $this.DataContext })
    $state.SaveRecreateBtn.Add_Click({ $s = $this.DataContext; Save-ConfigureEntries $s -Recreate:($s.Row.HasContainer) })
    $w.FindName('BtnCfgClose').Add_Click({ $this.DataContext.Window.Close() })
    $w.Add_Closing({
            param($src, $e)
            $s = $src.DataContext
            $n = @($s.Entries | Where-Object { $_.Status -ne '' }).Count
            if ($n -and $script:MsgBox.InvokeReturnAsIs($src, "Close without saving $n change(s)?", $script:AppName, 'YesNo', 'Question') -ne 'Yes') { $e.Cancel = $true }
        })
    $w.Add_Closed({ $script:ConfigureWindows.Remove($this.DataContext) })
    $w.Add_KeyDown({ param($src, $e) if ($e.Key -eq 'Escape') { $src.Close() } })

    try { Import-ConfigureEntries $state } catch { $state.Status.Text = "Couldn't read the compose file: $($_.Exception.Message)" }
    Update-ConfigureButtons $state
    Show-ConfigureEntry $state
    $w.Show()
}

