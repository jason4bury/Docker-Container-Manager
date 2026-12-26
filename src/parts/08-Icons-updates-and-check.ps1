# ---------------------------------------------------------------------------
# App icons. Found from the image name (lscr.io/linuxserver/sonarr -> sonarr) or
# a home.icon label (a name, a web address or a picture file), downloaded once
# from the dashboard-icons project and kept in %LOCALAPPDATA%. Containers
# without one get a letter in their group colour.
# ---------------------------------------------------------------------------
$script:IconDir       = Join-Path (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) $script:AppName) 'Icons'
$script:IconBase      = 'https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/'
$script:IconImages    = @{}   # file -> decoded picture
$script:IconRequested = @{}   # name -> $true once asked for in this session

$script:IconWork = {
    param($Jobs, $Dir)
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    foreach ($j in $Jobs) {
        $wc = New-Object Net.WebClient
        $wc.Headers['User-Agent'] = 'Docker-Container-Manager'
        try {
            $bytes = $wc.DownloadData($j.Url)
            $hex = if ($bytes.Length -ge 4) { [BitConverter]::ToString($bytes, 0, 4) } else { '' }
            # PNG, JPEG, GIF, ICO or BMP; anything else (an error page, WebP) counts as no icon.
            if ($hex -match '^(89-50-4E-47|FF-D8-FF|47-49-46-38|00-00-01-00|42-4D)') {
                [IO.File]::WriteAllBytes((Join-Path $Dir ($j.Key + '.png')), $bytes); 'ok'
            } else {
                [IO.File]::WriteAllText((Join-Path $Dir ($j.Key + '.none')), ''); 'none'
            }
        } catch {
            $ex = $_.Exception
            while ($ex -and -not ($ex -is [Net.WebException])) { $ex = $ex.InnerException }
            if ($ex -and $ex.Response -and [int]$ex.Response.StatusCode -eq 404) {
                [IO.File]::WriteAllText((Join-Path $Dir ($j.Key + '.none')), ''); 'none'
            } else { 'error' }
        } finally { $wc.Dispose() }
    }
}

function Get-IconSlugs([Dcm.Row]$Row) {
    $cands = New-Object System.Collections.Generic.List[string]
    $label = [string]$Row.IconLabel
    if ($label -and $label -notmatch '[\\/:.]') { $cands.Add($label) }
    $img = [string]$Row.Image
    if ($img -and -not $img.StartsWith('(')) {
        $name = ($img -split '@')[0]
        $slash = $name.LastIndexOf('/')
        $colon = $name.LastIndexOf(':')
        if ($colon -gt $slash) { $name = $name.Substring(0, $colon) }
        $name = $name.Substring($slash + 1)
        $cands.Add($name)
        $cands.Add(($name -replace '[-_]?\d+$', ''))
        $cands.Add(($name -replace '[-_](server|web|app|docker|ce|oss)$', ''))
    }
    $cands.Add($Row.Service)
    $cands.Add(($Row.Service -replace '[-_]?\d+$', ''))
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($c in $cands) {
        $s = (([string]$c).ToLowerInvariant() -replace '[^a-z0-9-]+', '-').Trim('-')
        if ($s -and -not $out.Contains($s)) { $out.Add($s) }
    }
    return $out.ToArray()
}

function Get-UrlIconKey([string]$Url) {
    $sha = [Security.Cryptography.SHA1]::Create()
    try { $hash = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Url)) } finally { $sha.Dispose() }
    return 'url-' + ([BitConverter]::ToString($hash, 0, 8) -replace '-', '').ToLowerInvariant()
}

function Get-IconImage([string]$Path) {
    if ($script:IconImages.ContainsKey($Path)) { return $script:IconImages[$Path] }
    $bmp = $null
    try {
        $bmp = New-Object Windows.Media.Imaging.BitmapImage
        $bmp.BeginInit()
        $bmp.CacheOption = [Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bmp.DecodePixelWidth = 72
        $bmp.UriSource = New-Object Uri($Path)
        $bmp.EndInit()
        $bmp.Freeze()
    } catch {
        Write-Verbose "Icon unreadable: $Path"
        $bmp = $null
    }
    $script:IconImages[$Path] = $bmp
    return $bmp
}

function Update-Icons {
    $show = [bool]$script:Settings.DownloadIcons
    if ($show -and -not (Test-Path -LiteralPath $script:IconDir)) {
        try { New-Item -ItemType Directory -Path $script:IconDir -Force | Out-Null } catch { Write-Activity "Couldn't make the icon folder, so no icons are shown: $($_.Exception.Message)"; $show = $false }
    }
    $fetch = [ordered]@{}
    foreach ($row in @($script:Rows)) {
        $found = ''
        $label = [string]$row.IconLabel
        if ($show -and $label -and $label -notmatch '^(?i)https?://' -and $label -match '[\\/]|\.(?i:png|jpe?g|ico|bmp|gif)$') {
            $p = if ([IO.Path]::IsPathRooted($label)) { $label } elseif ($script:ComposeDir) { Join-Path $script:ComposeDir $label } else { '' }
            if ($p -and (Test-Path -LiteralPath $p -PathType Leaf)) { $found = $p }
        } elseif ($show) {
            $keys = @()
            if ($label -match '^(?i)https?://') { $keys += Get-UrlIconKey $label }
            $keys += @(Get-IconSlugs $row)
            foreach ($k in $keys) {
                $png = Join-Path $script:IconDir "$k.png"
                if (Test-Path -LiteralPath $png) { $found = $png; break }
                $miss = Get-Item -LiteralPath (Join-Path $script:IconDir "$k.none") -ErrorAction SilentlyContinue
                if ($miss -and ([DateTime]::Now - $miss.LastWriteTime).TotalDays -lt 14) { continue }
                # Not known yet: ask for it, and wait for the answer before trying the next name.
                if (-not $script:IconRequested.ContainsKey($k)) { $fetch[$k] = if ($k.StartsWith('url-')) { $label } else { $script:IconBase + "$k.png" } }
                break
            }
        }
        if ($row.IconKey -ne $found -or ($found -and -not $row.HasIcon)) {
            $row.IconKey = $found
            $row.Icon = if ($found) { Get-IconImage $found } else { $null }
        }
    }
    if (-not $fetch.Count) { return }
    $jobs = @(foreach ($k in $fetch.Keys) { $script:IconRequested[$k] = $true; @{ Key = $k; Url = $fetch[$k] } })
    $parts = 4
    for ($p = 0; $p -lt $parts; $p++) {
        $chunk = @(for ($i = $p; $i -lt $jobs.Count; $i += $parts) { $jobs[$i] })
        if (-not $chunk.Count) { continue }
        [void](Start-Background -Work $script:IconWork -Arguments @($chunk, $script:IconDir) -OnDone {
                param($out, $err)
                $fails = @($out | Where-Object { $_ -eq 'error' }).Count
                if (($fails -or $err) -and -not $script:IconErrorShown) {
                    $script:IconErrorShown = $true
                    Write-Activity "Some app icons couldn't be downloaded (no internet?). Letters are shown instead; they're tried again next time."
                }
                if (@($out | Where-Object { $_ -eq 'ok' -or $_ -eq 'none' }).Count) { Update-Icons }
            })
    }
}

# ---------------------------------------------------------------------------
# Update checker. Asks each image's registry for the digest of its tag (a HEAD
# request, so nothing is downloaded and Docker Hub's pull limit isn't touched)
# and compares it with the digest of the image on this PC.
# ---------------------------------------------------------------------------
$script:UpdatesPath        = Join-Path $script:SettingsDir 'updates.json'
$script:LocalDigests       = @{}   # image key -> digests of the image on this PC
$script:RemoteDigests      = @{}   # image key -> @{ Digest; Checked }
$script:LocalScanRunning   = $false
$script:UpdateCheckRunning = $false
$script:UpdateAutoDone     = $false

# Splits an image reference into registry, repository and tag. $null for
# references that can't be checked (built from source, pinned to a digest).
function Get-ImageParts([string]$Ref) {
    $r = ([string]$Ref).Trim()
    if (-not $r -or $r.Contains('@') -or $r.StartsWith('(') -or $r -match '\s') { return $null }
    $slash = $r.LastIndexOf('/')
    $colon = $r.LastIndexOf(':')
    $tag = 'latest'
    if ($colon -gt $slash) { $tag = $r.Substring($colon + 1); $r = $r.Substring(0, $colon) }
    $parts = $r.Split('/')
    $registry = 'docker.io'
    if ($parts.Count -gt 1 -and ($parts[0] -match '[.:]' -or $parts[0] -eq 'localhost')) {
        $registry = $parts[0].ToLowerInvariant()
        $r = $parts[1..($parts.Count - 1)] -join '/'
    }
    if ($registry -eq 'index.docker.io' -or $registry -eq 'registry-1.docker.io') { $registry = 'docker.io' }
    if ($registry -eq 'docker.io' -and -not $r.Contains('/')) { $r = "library/$r" }
    if (-not $r -or -not $tag) { return $null }
    $api = if ($registry -eq 'docker.io') { 'registry-1.docker.io' } else { $registry }
    return @{ Registry = $registry; Api = $api; Repo = $r; Tag = $tag; Key = "$registry/$($r):$tag" }
}

function Get-ImageKey([string]$Ref) {
    $p = Get-ImageParts $Ref
    if ($p) { return $p.Key }
    return ''
}

$script:UpdateCheckWork = {
    param($Items)
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $accept = 'application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, ' +
        'application/vnd.docker.distribution.manifest.v2+json, application/vnd.oci.image.manifest.v1+json'
    $tokens = @{}
    function Send-Head([string]$Url, [string]$Token) {
        for ($hop = 0; $hop -lt 4; $hop++) {
            $req = [Net.HttpWebRequest]::Create($Url)
            $req.Method = 'HEAD'
            $req.Accept = $accept
            $req.Timeout = 15000
            $req.AllowAutoRedirect = $false
            $req.UserAgent = 'Docker-Container-Manager'
            if ($Token) { $req.Headers['Authorization'] = "Bearer $Token" }
            $resp = $null
            try { $resp = $req.GetResponse() }
            catch {
                $ex = $_.Exception
                while ($ex -and -not ($ex -is [Net.WebException])) { $ex = $ex.InnerException }
                if (-not $ex -or -not $ex.Response) { throw }
                $resp = $ex.Response
            }
            try {
                $code = [int]$resp.StatusCode
                $location = $resp.Headers['Location']
                if ($code -ge 300 -and $code -lt 400 -and $location) { $Url = [string](New-Object Uri((New-Object Uri($Url)), $location)); continue }
                return @{ Code = $code; Digest = $resp.Headers['Docker-Content-Digest']; Auth = $resp.Headers['WWW-Authenticate'] }
            } finally { $resp.Close() }
        }
        return @{ Code = 0 }
    }
    function Get-Token([string]$Auth) {
        $p = @{}
        foreach ($m in [regex]::Matches($Auth, '(\w+)="([^"]*)"')) { $p[$m.Groups[1].Value] = $m.Groups[2].Value }
        if (-not $p['realm']) { return $null }
        $q = @()
        foreach ($k in 'service', 'scope') { if ($p[$k]) { $q += "$k=" + [Uri]::EscapeDataString($p[$k]) } }
        $url = $p['realm'] + $(if ($q.Count) { '?' + ($q -join '&') } else { '' })
        if ($tokens.ContainsKey($url)) { return $tokens[$url] }
        $wc = New-Object Net.WebClient
        $wc.Headers['User-Agent'] = 'Docker-Container-Manager'
        try { $j = $wc.DownloadString($url) | ConvertFrom-Json } finally { $wc.Dispose() }
        $t = if ($j.token) { $j.token } else { $j.access_token }
        $tokens[$url] = $t
        return $t
    }
    foreach ($it in $Items) {
        $r = @{ Key = $it.Key; Digest = ''; Error = '' }
        try {
            $h = Send-Head $it.Url $null
            if ($h.Code -eq 401 -and $h.Auth -match '^Bearer') { $h = Send-Head $it.Url (Get-Token $h.Auth) }
            if ($h.Code -eq 200 -and $h.Digest) { $r.Digest = [string]$h.Digest } else { $r.Error = "HTTP $($h.Code)" }
        } catch { $r.Error = $_.Exception.Message }
        [pscustomobject]$r
    }
}

function Read-UpdateCache {
    if (-not (Test-Path -LiteralPath $script:UpdatesPath)) { return }
    try {
        $j = [IO.File]::ReadAllText($script:UpdatesPath) | ConvertFrom-Json
        foreach ($p in $j.Images.PSObject.Properties) {
            $when = [DateTime]::Parse([string]$p.Value.Checked, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
            $script:RemoteDigests[$p.Name] = @{ Digest = [string]$p.Value.Digest; Checked = $when.ToLocalTime() }
        }
    } catch { Write-Activity "Couldn't read the saved update check results, so they'll be checked again: $($_.Exception.Message)" }
}

function Save-UpdateCache {
    try {
        $images = [ordered]@{}
        foreach ($k in ($script:RemoteDigests.Keys | Sort-Object)) {
            $v = $script:RemoteDigests[$k]
            $images[$k] = [ordered]@{ Digest = $v.Digest; Checked = $v.Checked.ToUniversalTime().ToString('o') }
        }
        if (-not (Test-Path -LiteralPath $script:SettingsDir)) { New-Item -ItemType Directory -Path $script:SettingsDir -Force | Out-Null }
        $json = [pscustomobject]@{ Images = [pscustomobject]$images } | ConvertTo-Json -Depth 4
        [IO.File]::WriteAllText($script:UpdatesPath, $json, (New-Object Text.UTF8Encoding($false)))
    } catch { Write-Activity "Couldn't save the update check results: $($_.Exception.Message)" }
}

# Reads the digests of the images on this PC, then marks containers with a newer image.
function Start-LocalDigestScan {
    if (-not (Test-DockerReady) -or $script:LocalScanRunning -or -not $script:ConfigLoaded) { return }
    $refs = @($script:Rows | Where-Object { $_.InCompose -and (Get-ImageKey $_.Image) } | ForEach-Object Image | Sort-Object -Unique)
    if (-not $refs.Count) { return }
    $script:LocalScanRunning = $true
    Start-DockerCall -Arguments (@('image', 'inspect', '--format', '{{json .RepoTags}}|{{json .RepoDigests}}') + $refs) -OnDone {
        param($res)
        $script:LocalScanRunning = $false
        $map = @{}
        foreach ($line in ($res.Output -split "`r?`n")) {
            $p = $line.Split('|')
            if ($p.Count -ne 2) { continue }
            try { $tags = @($p[0] | ConvertFrom-Json); $digests = @($p[1] | ConvertFrom-Json) } catch { continue }   # not an image line (a warning from docker): skip it
            $d = @($digests | Where-Object { $_ } | ForEach-Object { ([string]$_ -split '@')[-1] })
            foreach ($t in $tags) { $k = Get-ImageKey ([string]$t); if ($k) { $map[$k] = $d } }
        }
        $script:LocalDigests = $map
        Update-UpdateFlags
        if ($script:Settings.CheckUpdatesOnStart -and -not $script:UpdateAutoDone -and $map.Count) {
            $script:UpdateAutoDone = $true
            $stale = @($map.Keys | Where-Object { -not $script:RemoteDigests.ContainsKey($_) -or ([DateTime]::Now - $script:RemoteDigests[$_].Checked).TotalHours -ge 12 })
            if ($stale.Count) { Start-UpdateCheck -Keys $stale -Quiet }
        }
    }
}

function Start-UpdateCheck([string[]]$Keys, [switch]$Quiet) {
    if ($script:UpdateCheckRunning) { return }
    if (-not $Keys) { $Keys = @($script:LocalDigests.Keys) }
    $items = @(foreach ($k in $Keys) {
            $p = Get-ImageParts $k
            if ($p) { @{ Key = $k; Url = "https://$($p.Api)/v2/$($p.Repo)/manifests/$($p.Tag)" } }
        })
    if (-not $items.Count) {
        if (-not $Quiet) { Set-Status 'No downloaded images to check yet. Start or update a container first.' }
        return
    }
    $script:UpdateCheckRunning = $true
    $script:UpdatePartsLeft = 0
    $script:UpdateErrors = 0
    $script:UpdateErrorSample = ''
    $ui.BtnCheckUpdates.IsEnabled = $false
    $ui.BtnCheckUpdates.Content = 'Checking...'
    Write-Activity "Checking $($items.Count) image(s) for updates..."
    $parts = 4
    for ($p = 0; $p -lt $parts; $p++) {
        $chunk = @(for ($i = $p; $i -lt $items.Count; $i += $parts) { $items[$i] })
        if (-not $chunk.Count) { continue }
        $script:UpdatePartsLeft++
        $started = Start-Background -Work $script:UpdateCheckWork -Arguments @(, $chunk) -OnDone {
            param($out, $err)
            if ($err -and -not $out.Count) { $script:UpdateErrors++; $script:UpdateErrorSample = $err }
            foreach ($r in $out) {
                if ($r.Digest) { $script:RemoteDigests[$r.Key] = @{ Digest = $r.Digest; Checked = [DateTime]::Now } }
                else { $script:UpdateErrors++; if (-not $script:UpdateErrorSample) { $script:UpdateErrorSample = "$($r.Key): $($r.Error)" } }
            }
            $script:UpdatePartsLeft--
            if ($script:UpdatePartsLeft -le 0) { Complete-UpdateCheck }
        }
        if (-not $started) { $script:UpdatePartsLeft-- }
    }
    if ($script:UpdatePartsLeft -le 0) { Complete-UpdateCheck }
}

function Complete-UpdateCheck {
    $script:UpdateCheckRunning = $false
    $ui.BtnCheckUpdates.IsEnabled = $true
    $ui.BtnCheckUpdates.Content = 'Check for updates'
    Save-UpdateCache
    Update-UpdateFlags
    $n = @($script:Rows | Where-Object UpdateAvailable).Count
    $msg = if ($n) { "Update check: $n container(s) have a newer image. Update them to download it." } else { 'Update check: every image is up to date.' }
    if ($script:UpdateErrors) { $msg += " $($script:UpdateErrors) image(s) couldn't be checked, for example $script:UpdateErrorSample." }
    Write-Activity $msg
    Set-Status $(if ($n) { "$n container(s) have a newer image." } else { 'Every image is up to date.' })
}

function Update-UpdateFlags {
    $changed = $false
    foreach ($row in @($script:Rows)) {
        $flag = $false
        $k = if ($row.InCompose) { Get-ImageKey $row.Image } else { '' }
        if ($k -and $script:RemoteDigests.ContainsKey($k) -and $script:LocalDigests.ContainsKey($k)) {
            $local = @($script:LocalDigests[$k])
            $remote = $script:RemoteDigests[$k].Digest
            $flag = [bool]($local.Count -and $remote -and ($local -notcontains $remote))
        }
        if ($row.UpdateAvailable -ne $flag) { $row.UpdateAvailable = $flag; Update-RowNote $row; $changed = $true }
    }
    if ($changed) {
        Update-GroupBar
        if ($script:StateFilter -eq 'Updates available') { Update-View -Refilter }
    }
}

# ---------------------------------------------------------------------------
# Check window
# ---------------------------------------------------------------------------
$checkXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Check compose file" Width="1000" Height="620" MinWidth="640" MinHeight="320" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED--></Window.Resources>
    <DockPanel Margin="12">
        <Grid DockPanel.Dock="Top" Margin="0,0,0,8">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <StackPanel>
                <TextBlock x:Name="TxtCheckTitle" FontSize="15" FontWeight="SemiBold"/>
                <TextBlock x:Name="TxtCheckFile" Foreground="{StaticResource SoftInk}" FontSize="12" TextTrimming="CharacterEllipsis" Margin="0,2,0,6"/>
                <StackPanel Orientation="Horizontal">
                    <CheckBox x:Name="ChkErrors" IsChecked="True" VerticalAlignment="Center" Margin="0,0,14,0" ToolTip="Mistakes that stop a container or the whole file from working"/>
                    <CheckBox x:Name="ChkWarnings" IsChecked="True" VerticalAlignment="Center" Margin="0,0,14,0" ToolTip="Things that are probably wrong"/>
                    <CheckBox x:Name="ChkInfo" IsChecked="False" VerticalAlignment="Center" ToolTip="Tidying up and suggestions"/>
                </StackPanel>
            </StackPanel>
            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Bottom">
                <Button x:Name="BtnCheckSheet" Content="Compare with sheet..." Tag="&#xE9F9;" Style="{StaticResource Btn}"
                        ToolTip="List the differences between the compose file and a spreadsheet (.xlsx) of your containers. The sheet is only read."/>
                <Button x:Name="BtnCheckTidy" Content="Tidy spacing" Tag="&#xE8E4;" Style="{StaticResource Btn}"
                        ToolTip="Re-indent the whole file to two spaces per level. Saved only if Docker reads the result exactly the same."/>
                <Button x:Name="BtnCheckAgain" Content="Check again" Tag="&#xE72C;" Style="{StaticResource Btn}"/>
                <Button x:Name="BtnCheckOpen" Content="Open at line" Tag="&#xE70F;" Style="{StaticResource Btn}"/>
                <Button x:Name="BtnCheckCopy" Content="Copy" Tag="&#xE8C8;" Style="{StaticResource Btn}" Margin="0"/>
            </StackPanel>
        </Grid>
        <TextBlock DockPanel.Dock="Bottom" Foreground="{StaticResource SoftInk}" Margin="2,6,0,0"
                   Text="Double-click a line to open the compose file at that line. The check reads the file as text, so it also works when Docker rejects the file."/>
        <Border Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1" CornerRadius="8" Padding="2">
            <Grid>
                <DataGrid x:Name="GridFindings" AutoGenerateColumns="False" IsReadOnly="True" HeadersVisibility="Column"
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
                        <DataGridTemplateColumn Header="Severity" Width="100" SortMemberPath="Order">
                            <DataGridTemplateColumn.CellTemplate>
                                <DataTemplate>
                                    <StackPanel Orientation="Horizontal">
                                        <Ellipse x:Name="Dot" Width="9" Height="9" Margin="0,0,7,0" Fill="{DynamicResource Off}"/>
                                        <TextBlock Text="{Binding Severity}"/>
                                    </StackPanel>
                                    <DataTemplate.Triggers>
                                        <DataTrigger Binding="{Binding Severity}" Value="Error">
                                            <Setter TargetName="Dot" Property="Fill" Value="{DynamicResource Bad}"/>
                                        </DataTrigger>
                                        <DataTrigger Binding="{Binding Severity}" Value="Warning">
                                            <Setter TargetName="Dot" Property="Fill" Value="{DynamicResource Warn}"/>
                                        </DataTrigger>
                                        <DataTrigger Binding="{Binding Severity}" Value="Info">
                                            <Setter TargetName="Dot" Property="Fill" Value="{DynamicResource Accent}"/>
                                        </DataTrigger>
                                    </DataTemplate.Triggers>
                                </DataTemplate>
                            </DataGridTemplateColumn.CellTemplate>
                        </DataGridTemplateColumn>
                        <DataGridTextColumn Header="Line" Binding="{Binding LineText}" SortMemberPath="Line" Width="60"/>
                        <DataGridTextColumn Header="Service" Binding="{Binding Service}" Width="170"/>
                        <DataGridTextColumn Header="Check" Binding="{Binding Check}" Width="90"/>
                        <DataGridTextColumn Header="Problem" Binding="{Binding Message}" Width="*"/>
                    </DataGrid.Columns>
                </DataGrid>
                <TextBlock x:Name="TxtCheckEmpty" HorizontalAlignment="Center" VerticalAlignment="Center" Foreground="{StaticResource SoftInk}"
                           FontSize="14" Visibility="Collapsed"/>
            </Grid>
        </Border>
    </DockPanel>
</Window>
'@

function Invoke-ComposeCheck {
    if (-not $script:ComposePath -or -not (Test-Path -LiteralPath $script:ComposePath)) { return @() }
    try {
        $found = @(Test-ComposeFile -Path $script:ComposePath -Prefix ([string]$script:Settings.LabelPrefix))
    } catch {
        Write-Activity "Compose check failed: $($_.Exception.Message)"
        $found = @()
    }
    # Docker's own log size limit (see 15-Log-limit-and-sheet-compare.ps1).
    $log = Get-LogLimitFinding
    if ($log) { $found += $log }
    return $found
}

function Update-CheckBadge([object[]]$Findings) {
    if ($null -eq $Findings) { $Findings = Invoke-ComposeCheck }
    $errors = @($Findings | Where-Object { $_.Severity -eq 'Error' }).Count
    $warnings = @($Findings | Where-Object { $_.Severity -eq 'Warning' }).Count
    $ui.BtnCheck.Content = if ($errors + $warnings) { 'Check ({0})' -f ($errors + $warnings) } else { 'Check' }
    $ui.BtnCheck.ToolTip = if ($errors + $warnings) {
        'Check the compose file: {0} error(s) and {1} warning(s) found' -f $errors, $warnings
    } else { 'Check the compose file for spacing, ${...} variables, port clashes and other mistakes' }
}

function Update-CheckWindow {
    $c = $script:CheckForm
    if (-not $c) { return }
    $c.All = Invoke-ComposeCheck
    $e = @($c.All | Where-Object { $_.Severity -eq 'Error' }).Count
    $w = @($c.All | Where-Object { $_.Severity -eq 'Warning' }).Count
    $i = @($c.All | Where-Object { $_.Severity -eq 'Info' }).Count
    $c.ChkErrors.Content = "Errors ($e)"
    $c.ChkWarnings.Content = "Warnings ($w)"
    $c.ChkInfo.Content = "Suggestions ($i)"
    $c.Title.Text = if ($e + $w -eq 0) { 'No errors or warnings found' } else { '{0} error(s) and {1} warning(s) found' -f $e, $w }
    $c.File.Text = '{0}   ·   checked {1}' -f $script:ComposePath, (Get-Date).ToString('HH:mm:ss')
    Update-CheckBadge $c.All
    Show-CheckFindings
}

function Show-CheckFindings {
    $c = $script:CheckForm
    if (-not $c) { return }
    $keep = @{ Error = [bool]$c.ChkErrors.IsChecked; Warning = [bool]$c.ChkWarnings.IsChecked; Info = [bool]$c.ChkInfo.IsChecked }
    $shown = @($c.All | Where-Object { $keep[$_.Severity] })
    $c.Grid.ItemsSource = $shown
    $c.Empty.Text = if (@($c.All).Count -eq 0) { 'Nothing to report. The compose file looks good.' } else { 'Nothing to show. Tick Suggestions to see them.' }
    $c.Empty.Visibility = if ($shown.Count) { 'Collapsed' } else { 'Visible' }
}

function Open-CheckFinding {
    $c = $script:CheckForm
    if (-not $c) { return }
    $f = $c.Grid.SelectedItem
    if ($f -is [Dcm.Finding] -and $f.Check -eq 'Log size') { Show-LogLimitHelp $c.Window; return }
    if ($f -is [Dcm.Finding]) { Open-InEditor $script:ComposePath $f.Line }
}

function Show-Check {
    if (-not $script:ComposePath) { return }
    if ($script:CheckForm) { $script:CheckForm.Window.Activate(); Update-CheckWindow; return }
    $w = New-XamlObject $checkXaml
    $w.Owner = $window
    if ($window.Icon) { $w.Icon = $window.Icon }
    $script:CheckForm = @{
        Window = $w; All = @()
        Title = $w.FindName('TxtCheckTitle'); File = $w.FindName('TxtCheckFile'); Grid = $w.FindName('GridFindings'); Empty = $w.FindName('TxtCheckEmpty')
        ChkErrors = $w.FindName('ChkErrors'); ChkWarnings = $w.FindName('ChkWarnings'); ChkInfo = $w.FindName('ChkInfo')
    }
    foreach ($n in 'ChkErrors', 'ChkWarnings', 'ChkInfo') { $script:CheckForm[$n].Add_Click({ Show-CheckFindings }) }
    $w.FindName('BtnCheckAgain').Add_Click({ $script:LogSizeCheck = $null; Update-CheckWindow })
    $w.FindName('BtnCheckSheet').Add_Click({ Show-SheetCompare })
    $w.FindName('BtnCheckTidy').Add_Click({ Invoke-TidySpacing })
    $w.FindName('BtnCheckOpen').Add_Click({ Open-CheckFinding })
    $w.FindName('BtnCheckCopy').Add_Click({
            $items = @($script:CheckForm.Grid.SelectedItems)
            if (-not $items.Count) { $items = @($script:CheckForm.Grid.ItemsSource) }
            $text = ($items | ForEach-Object { "{0}`tline {1}`t{2}`t{3}`t{4}" -f $_.Severity, $_.Line, $_.Service, $_.Check, $_.Message }) -join "`r`n"
            if ($text) { [Windows.Clipboard]::SetText($text) }
        })
    $script:CheckForm.Grid.Add_MouseDoubleClick({
            param($src, $e)
            try {
                $dep = $e.OriginalSource
                while ($dep -and -not ($dep -is [Windows.Controls.DataGridRow])) {
                    $dep = if ($dep -is [Windows.Media.Visual]) { [Windows.Media.VisualTreeHelper]::GetParent($dep) } else { [Windows.LogicalTreeHelper]::GetParent($dep) }
                }
                if ($dep) { Open-CheckFinding }
            } catch { Write-Activity "Check window: $($_.Exception.Message)" }
        })
    $w.Add_KeyDown({
            param($src, $e)
            if ($e.Key -eq 'Escape') { $src.Close() }
            elseif ($e.Key -eq 'Enter') { Open-CheckFinding; $e.Handled = $true }
            elseif ($e.Key -eq 'F5') { $script:LogSizeCheck = $null; Update-CheckWindow; $e.Handled = $true }
        })
    $w.Add_Closed({ $script:CheckForm = $null })
    $w.Show()
    Update-CheckWindow
}

# ---------------------------------------------------------------------------
# Tidy spacing: re-indents the compose file to two spaces per level. Lists stay
# in the style they were written in, block text (| and >) moves with its key,
# comments move with the line below them. The result is only saved when
# "docker compose config" reads both versions exactly the same.
# ---------------------------------------------------------------------------
function Format-ComposeSpacing($Lines) {
    $out = New-Object System.Collections.Generic.List[string]
    $so = New-Object System.Collections.Generic.List[int]   # indents as written...
    $sn = New-Object System.Collections.Generic.List[int]   # ...and as they will be
    $pending = New-Object System.Collections.Generic.List[int]
    $inBlock = $false
    $blockOrig = 0
    $blockDelta = 0
    foreach ($line in $Lines) {
        if ($inBlock) {
            if (-not $line.Trim()) { $out.Add($line); continue }
            $ind = Get-LineIndent $line
            if ($ind -gt $blockOrig) { $out.Add((' ' * [Math]::Max(0, $ind + $blockDelta)) + $line.TrimStart(' ')); continue }
            $inBlock = $false
        }
        $t = $line.Trim()
        if (-not $t -or $t.StartsWith('#')) { $pending.Add($out.Count); $out.Add($line.TrimEnd()); continue }
        if ($line -match '^ *\t') { throw "Line $($out.Count + 1) is indented with a tab. Change it to spaces first." }
        $i = Get-LineIndent $line
        if ($t -eq '---' -or $t -eq '...') {
            $so.Clear(); $sn.Clear()
            $new = 0
        } else {
            while ($so.Count -and $so[$so.Count - 1] -gt $i) { $so.RemoveAt($so.Count - 1); $sn.RemoveAt($sn.Count - 1) }
            if ($so.Count -and $so[$so.Count - 1] -eq $i) {
                $new = $sn[$sn.Count - 1]
                $so.RemoveAt($so.Count - 1); $sn.RemoveAt($sn.Count - 1)
            } elseif ($so.Count) { $new = $sn[$sn.Count - 1] + 2 }
            else { $new = 0 }
            $so.Add($i); $sn.Add($new)
            # "-   value" becomes "- value", and the value is one level in.
            $co = $i; $cn = $new; $rest = $t; $norm = ''
            while ($rest.StartsWith('- ') -and $rest.Substring(2).Trim()) {
                $after = $rest.Substring(1)
                $co = $co + 1 + ($after.Length - $after.TrimStart(' ').Length)
                $cn += 2
                $norm += '- '
                $rest = $after.TrimStart(' ')
                $so.Add($co); $sn.Add($cn)
            }
            $t = $norm + $rest
        }
        $delta = $new - $i
        foreach ($p in $pending) {
            $c = $out[$p]
            if ($c.Trim() -and (Get-LineIndent $c) -gt 0) { $out[$p] = (' ' * [Math]::Max(0, (Get-LineIndent $c) + $delta)) + $c.TrimStart(' ') }
        }
        $pending.Clear()
        $out.Add((' ' * $new) + $t)
        if ((Remove-YamlComment $t) -match '(^|:\s+|^-\s+)[|>][-+0-9]*$') { $inBlock = $true; $blockOrig = $i; $blockDelta = $delta }
    }
    return , $out
}

function Get-TidyConfigArguments([string]$File) {
    return @('compose', '--project-directory', $script:ComposeDir, '-p', 'dcmtidy', '-f', $File, 'config', '--format', 'json', '--no-interpolate', '--no-env-resolution')
}

function Invoke-TidySpacing {
    $path = $script:ComposePath
    if (-not $path -or -not (Test-Path -LiteralPath $path) -or $script:Tidy) { return }
    $owner = if ($script:CheckForm) { $script:CheckForm.Window } else { $window }
    try {
        $file = Read-TextFile $path
        $tidy = Format-ComposeSpacing $file.Lines
    } catch {
        [void]$script:MsgBox.InvokeReturnAsIs($owner, "The spacing can't be tidied automatically. $($_.Exception.Message)", $script:AppName, 'OK', 'Warning')
        return
    }
    $changed = New-Object System.Collections.Generic.List[int]
    for ($i = 0; $i -lt $file.Lines.Count; $i++) { if ($file.Lines[$i] -cne $tidy[$i]) { $changed.Add($i + 1) } }
    if (-not $changed.Count) {
        [void]$script:MsgBox.InvokeReturnAsIs($owner, 'The spacing is already tidy. Nothing to change.', $script:AppName, 'OK', 'Information')
        return
    }
    if (-not $script:DockerExe) {
        [void]$script:MsgBox.InvokeReturnAsIs($owner, "docker.exe wasn't found, so the tidied file can't be checked. Nothing was changed.", $script:AppName, 'OK', 'Warning')
        return
    }
    # The test copy sits next to the original so paths in the file mean the same.
    $tmpPath = Join-Path $script:ComposeDir ('.' + [IO.Path]::GetFileNameWithoutExtension($path) + '.dcm-tidy' + [IO.Path]::GetExtension($path))
    try {
        Write-TextFile @{ Path = $tmpPath; Lines = $tidy; Bom = $file.Bom; NewLine = $file.NewLine; EndsWithNewline = $file.EndsWithNewline }
    } catch {
        [void]$script:MsgBox.InvokeReturnAsIs($owner, "Couldn't write a test copy next to the compose file: $($_.Exception.Message)", $script:AppName, 'OK', 'Warning')
        return
    }
    $script:Tidy = @{ Path = $path; File = $file; Lines = $tidy; Changed = $changed; TmpPath = $tmpPath; Owner = $owner; Before = $null
        Stamp = (Get-Item -LiteralPath $path).LastWriteTimeUtc
    }
    Set-Status 'Checking that Docker reads the tidied file the same way...'
    Start-DockerCall -Local -Arguments (Get-TidyConfigArguments $path) -OnDone {
        param($before)
        $script:Tidy.Before = $before
        Start-DockerCall -Local -Arguments (Get-TidyConfigArguments $script:Tidy.TmpPath) -OnDone { param($after) Complete-TidySpacing $after }
    }
}

function Complete-TidySpacing($After) {
    $t = $script:Tidy
    $script:Tidy = $null
    if (-not $t) { return }
    Remove-Item -LiteralPath $t.TmpPath -Force -ErrorAction SilentlyContinue
    $before = $t.Before
    Set-Status ''
    if ($before.ExitCode -ne 0) {
        [void]$script:MsgBox.InvokeReturnAsIs($t.Owner, "Docker can't read the compose file as it is now, so tidying can't be checked safely. Nothing was changed.`n`nFix the errors first. Docker says: $(Get-FirstLines $before.Error 3)", $script:AppName, 'OK', 'Warning')
        return
    }
    if ($After.ExitCode -ne 0 -or $After.Output -cne $before.Output) {
        Write-Activity 'Tidy spacing: the tidied file would mean something different to Docker, so it was not saved.'
        [void]$script:MsgBox.InvokeReturnAsIs($t.Owner, "Tidying would change what the file means to Docker, so nothing was changed. The Check window lists the lines to fix by hand.", $script:AppName, 'OK', 'Warning')
        return
    }
    $list = @($t.Changed | Select-Object -First 15) -join ', '
    if ($t.Changed.Count -gt 15) { $list += " and $($t.Changed.Count - 15) more" }
    $q = "Tidy the spacing on $($t.Changed.Count) line(s)?`n`nLines $list`n`nDocker reads the tidied file exactly the same as now. A copy of the current file is kept in the backups folder first."
    if ($script:MsgBox.InvokeReturnAsIs($t.Owner, $q, $script:AppName, 'YesNo', 'Question') -ne 'Yes') { return }
    if ((Get-Item -LiteralPath $t.Path).LastWriteTimeUtc -ne $t.Stamp) {
        [void]$script:MsgBox.InvokeReturnAsIs($t.Owner, 'The compose file was saved by something else in the meantime, so nothing was changed. Press Tidy spacing again.', $script:AppName, 'OK', 'Warning')
        return
    }
    try {
        $bak = Backup-ConfigFile $t.Path
        $t.File.Lines = $t.Lines
        Write-TextFile $t.File
        Write-Activity "Tidied the spacing on $($t.Changed.Count) line(s) of the compose file. Backup: $bak"
    } catch {
        [void]$script:MsgBox.InvokeReturnAsIs($t.Owner, "Couldn't save the compose file: $($_.Exception.Message)", $script:AppName, 'OK', 'Error')
    }
    if ($script:CheckForm) { Update-CheckWindow }
}

