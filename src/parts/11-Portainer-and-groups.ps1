# ---------------------------------------------------------------------------
# Portainer: one button opens Portainer on the chosen machine, starts it when
# it's stopped, or installs it (after showing the docker run line). Portainer
# Business asks for its licence key in its own web page and keeps it in its
# data folder, so the app never sees or stores it. The data folder is kept for
# each machine in the settings (Machines window; This PC in PortainerFolder).
# ---------------------------------------------------------------------------
$script:PortainerImage = 'portainer/portainer-ee'
$script:PortainerWhat = ''

function Get-PortainerFolder {
    $m = Get-Machine
    if ($m) { return [string]$m.Portainer }
    return [string]$script:Settings.PortainerFolder
}

function Set-PortainerFolder([string]$Folder) {
    $m = Get-Machine
    if ($m) { $m.Portainer = $Folder } else { $script:Settings.PortainerFolder = $Folder }
    Save-Settings
    Write-Activity "Portainer data folder on $(Get-MachineName): $Folder"
}

# A first guess: docker_configs\portainer next to the compose file on this PC,
# the docker shared folder on a Synology, the user's home folder elsewhere.
function Get-PortainerSuggestion {
    $m = Get-Machine
    if (-not $m) {
        $base = if ($script:ComposeDir) { $script:ComposeDir } else { [Environment]::GetFolderPath('MyDocuments') }
        return ((Join-Path $base 'docker_configs\portainer') -replace '\\', '/')
    }
    if ($m.Folder -match '^/(volume\d+)(/|$)') { return "/$($Matches[1])/docker/portainer" }
    $user = ([string]$m.Login -split '@')[0]
    if ($user -eq 'root') { return '/root/docker_configs/portainer' }
    return "/home/$user/docker_configs/portainer"
}

function Read-PortainerFolder {
    $where = Get-MachineName
    $value = Get-PortainerFolder
    if (-not $value) { $value = Get-PortainerSuggestion }
    $hint = if (Get-Machine) { "It's the full path on $where, starting with /." } else { 'For example E:/Docker/portainer.' }
    while ($true) {
        $v = Read-TextValue $window 'Portainer data folder' ("The folder on $where where Portainer keeps its data (mounted as /data). Its settings, users and licence stay there when Portainer is updated. $hint") $value
        if ($null -eq $v) { return $null }
        $v = $v.Trim()
        if (Get-Machine) { $v = $v.TrimEnd('/') } else { $v = ($v -replace '\\', '/'); if ($v -notmatch '^[A-Za-z]:/$') { $v = $v.TrimEnd('/') } }
        $bad = ''
        if (-not $v) { $bad = 'Type a folder.' }
        elseif ($v -match '[;&|`$<>"'']') { $bad = 'The folder name has a character Docker can''t use here.' }
        elseif ((Get-Machine) -and $v -notmatch '^/') { $bad = "Use the full path on $where, starting with /." }
        elseif (-not (Get-Machine) -and $v -notmatch '^[A-Za-z]:/') { $bad = 'Use a full path on this PC, starting with a drive letter, for example E:/Docker/portainer.' }
        if (-not $bad) { return $v }
        [void]$script:MsgBox.InvokeReturnAsIs($window, $bad, 'Portainer data folder', 'OK', 'Warning')
        $value = $v
    }
}

function Get-PortainerRunArguments([string]$Folder) {
    return @('run', '-d', '-p', '8000:8000', '-p', '9000:9000', '--name', 'portainer', '--restart=unless-stopped',
        '-v', '/var/run/docker.sock:/var/run/docker.sock', '-v', ($Folder + ':/data'), $script:PortainerImage)
}

# localhost becomes the machine's address in Open-Url when another machine is chosen.
function Open-Portainer { Open-Url 'http://localhost:9000' }

function Invoke-Portainer([string]$What) {
    if ($What -eq 'open') { Open-Portainer; return }
    if ($What -eq 'folder') { $f = Read-PortainerFolder; if ($f) { Set-PortainerFolder $f }; return }
    if (-not (Test-DockerReady)) {
        [void]$script:MsgBox.InvokeReturnAsIs($window, "Docker can't be reached on $(Get-MachineName), so Portainer can't be checked.", $script:AppName, 'OK', 'Warning')
        return
    }
    $script:PortainerWhat = $What
    Set-Status "Looking for Portainer on $(Get-MachineName)..."
    Start-DockerCall -Arguments @('ps', '-a', '--filter', 'name=^portainer$', '--format', '{{.State}}') -OnDone { param($res) Complete-PortainerCheck $res }
}

function Complete-PortainerCheck($Res) {
    Set-Status ''
    $where = Get-MachineName
    if ($Res.ExitCode -ne 0) {
        [void]$script:MsgBox.InvokeReturnAsIs($window, "Docker on $where didn't answer: $(Get-FirstLines $Res.Error 2)", $script:AppName, 'OK', 'Warning')
        return
    }
    $state = @(@(($Res.Output -split "`r?`n") | ForEach-Object { $_.Trim() } | Where-Object { $_ }) + @(''))[0]
    if ($script:PortainerWhat -eq 'update') {
        if (-not $state) { [void]$script:MsgBox.InvokeReturnAsIs($window, "Portainer isn't installed on $where. Press Portainer to install it.", $script:AppName, 'OK', 'Information'); return }
        # Use the folder the container has now, so an update never starts Portainer with empty data.
        Start-DockerCall -Arguments @('inspect', 'portainer', '--format', '{{range .Mounts}}{{if eq .Destination "/data"}}{{.Type}}|{{.Name}}|{{.Source}}{{end}}{{end}}') -OnDone { param($res) Complete-PortainerUpdate $res }
        return
    }
    if ($state -eq 'running') { Open-Portainer; return }
    if ($state) {
        Add-Job "Start Portainer on $where" @(New-DockerStep @('start', 'portainer')) -OnSuccess { Open-Portainer }
        return
    }
    Install-Portainer
}

function Install-Portainer {
    $where = Get-MachineName
    $folder = Get-PortainerFolder
    if (-not $folder) {
        $folder = Read-PortainerFolder
        if (-not $folder) { return }
        Set-PortainerFolder $folder
    }
    $cmd = 'docker ' + [Dcm.Runner]::Join([string[]](Get-PortainerRunArguments $folder))
    $q = "Portainer isn't installed on $where. Install it now?`n`nThe app runs:`n$cmd`n`n" +
    "Portainer keeps its data in $folder (right-click the Portainer button to change it first). It then opens on port 9000, where Portainer Business asks for your licence key the first time. The app doesn't see or keep the key.`n`n" +
    "Portainer can control Docker on $where (it uses the Docker socket)."
    if (-not (Confirm-Action $q)) { return }
    Add-Job "Install Portainer on $where" @(New-DockerStep (Get-PortainerRunArguments $folder)) -OnSuccess { Open-Portainer }
}

function Complete-PortainerUpdate($Res) {
    $where = Get-MachineName
    $mount = ''
    if ($Res.ExitCode -eq 0) {
        $parts = ([string]$Res.Output).Trim() -split '\|', 3
        if ($parts.Count -eq 3) {
            if ($parts[0] -eq 'volume' -and $parts[1]) { $mount = $parts[1] }
            elseif ($parts[0] -eq 'bind' -and $parts[2]) {
                $mount = $parts[2]
                # Docker Desktop shows a folder on this PC as /run/desktop/mnt/host/e/...
                if ($mount -match '^/run/desktop/mnt/host/([a-zA-Z])(/.*)?$') { $mount = $Matches[1].ToUpperInvariant() + ':' + $(if ($Matches[2]) { $Matches[2] } else { '/' }) }
            }
        }
    }
    $folder = if ($mount) { $mount } else { Get-PortainerFolder }
    if (-not $folder) {
        $folder = Read-PortainerFolder
        if (-not $folder) { return }
    }
    $from = if ($mount) { 'the same data it uses now' } else { 'this data folder' }
    $q = "Update Portainer on $($where)?`n`nThe newest $script:PortainerImage image is downloaded, then the portainer container is removed and made again with $from ($folder), so its settings, users and licence are kept.`n`nThe app runs:`n" +
    "docker pull $script:PortainerImage`ndocker rm -f portainer`ndocker " + [Dcm.Runner]::Join([string[]](Get-PortainerRunArguments $folder))
    if (-not (Confirm-Action $q)) { return }
    # Remember a folder (not a named Docker volume) for next time.
    if ($folder -match '[:/]' -and (Get-PortainerFolder) -ne $folder) { Set-PortainerFolder $folder }
    $steps = @(
        New-DockerStep @('pull', $script:PortainerImage)
        New-DockerStep @('rm', '-f', 'portainer')
        New-DockerStep (Get-PortainerRunArguments $folder)
    )
    Add-Job "Update Portainer on $where" $steps -OnSuccess { Open-Portainer }
}

# ---------------------------------------------------------------------------
# Group automatically: suggests a group for each service without a group label,
# from its image and service name. The list is shown first and can be changed;
# Save adds one label line to each of those services and changes nothing else,
# after a backup. Groups already in the file are reused where they fit.
# ---------------------------------------------------------------------------
$script:GroupHints = [ordered]@{
    'Media'      = @('plex', 'jellyfin', 'emby', 'tautulli', 'overseerr', 'jellyseerr', 'ombi', 'petio', 'wizarr', 'kavita', 'komga', 'audiobookshelf', 'navidrome', 'airsonic', 'immich', 'photoprism', 'tdarr', 'handbrake', 'makemkv', 'jellystat', 'streamystats', 'kometa', 'plex-meta-manager', 'tinymediamanager', 'calibre', 'calibre-web', 'jellyplex', 'koel', 'mstream', 'plexautolanguages')
    'Downloads'  = @('sonarr', 'radarr', 'lidarr', 'readarr', 'prowlarr', 'bazarr', 'mylar3', 'mylar', 'lazylibrarian', 'sabnzbd', 'nzbget', 'qbittorrent', 'transmission', 'deluge', 'rtorrent', 'rutorrent', 'jackett', 'flaresolverr', 'byparr', 'nzbhydra2', 'nzbhydra', 'autobrr', 'unpackerr', 'recyclarr', 'notifiarr', 'cross-seed', 'medusa', 'sickchill', 'sickgear', 'headphones', 'pyload', 'pyload-ng', 'jdownloader', 'jdownloader-2', 'metube', 'yt-dlp', 'youtube-dl', 'tubearchivist', 'pinchflat', 'cleanuparr', 'decluttarr', 'huntarr', 'maintainerr', 'gluetun', 'qbit_manage')
    'Databases'  = @('postgres', 'postgresql', 'mariadb', 'mysql', 'mongo', 'mongodb', 'redis', 'valkey', 'keydb', 'influxdb', 'couchdb', 'elasticsearch', 'opensearch', 'meilisearch', 'typesense', 'clickhouse', 'timescaledb', 'memcached', 'adminer', 'phpmyadmin', 'pgadmin', 'pgadmin4', 'mongo-express', 'redis-commander', 'redisinsight', 'pgvecto-rs')
    'Monitoring' = @('uptime-kuma', 'grafana', 'prometheus', 'node-exporter', 'cadvisor', 'netdata', 'glances', 'loki', 'promtail', 'alloy', 'scrutiny', 'dozzle', 'beszel', 'beszel-agent', 'speedtest-tracker', 'healthchecks', 'gotify', 'ntfy', 'apprise', 'diun', 'watchtower', 'changedetection.io', 'changedetection', 'gatus', 'statping', 'smokeping', 'librespeed', 'whatsupdocker', 'wud')
    'Network'    = @('nginx-proxy-manager', 'traefik', 'caddy', 'swag', 'pihole', 'adguardhome', 'unbound', 'wireguard', 'wg-easy', 'tailscale', 'cloudflared', 'ddclient', 'duckdns', 'authelia', 'authentik', 'crowdsec', 'headscale', 'netbird', 'openvpn', 'zerotier', 'technitium')
    'Home'       = @('home-assistant', 'homeassistant', 'mosquitto', 'eclipse-mosquitto', 'zigbee2mqtt', 'node-red', 'esphome', 'frigate', 'scrypted', 'homebridge', 'zwave-js-ui', 'go2rtc', 'music-assistant-server')
    'Dashboards' = @('homepage', 'homarr', 'heimdall', 'organizr', 'dashy', 'flame', 'homer', 'glance', 'dashdot')
    'Files'      = @('nextcloud', 'syncthing', 'filebrowser', 'seafile', 'owncloud', 'paperless-ngx', 'paperless', 'duplicati', 'kopia', 'restic', 'borgmatic', 'resilio-sync', 'samba', 'sftpgo', 'filestash', 'cloudreve', 'duplicacy')
    'Tools'      = @('portainer', 'portainer-ce', 'portainer-ee', 'vaultwarden', 'bitwarden', 'it-tools', 'stirling-pdf', 'code-server', 'openspeedtest', 'cyberchef', 'excalidraw', 'drawio', 'freshrss', 'miniflux', 'linkding', 'wallabag', 'mealie', 'tandoor', 'actual-server', 'firefly-iii', 'n8n', 'gitea', 'forgejo', 'jenkins', 'searxng', 'open-webui', 'ollama')
    'Websites'   = @('nginx', 'httpd', 'apache', 'wordpress', 'ghost', 'php', 'lighttpd')
}

# ghcr.io/hotio/radarr:release -> radarr
function Get-ImageShortName([string]$Image) {
    $ref = ($Image -split '@')[0]
    $last = ($ref -split '/')[-1]
    return (($last -split ':')[0]).ToLowerInvariant()
}

function Get-GroupHint([string]$Image, [string]$Service) {
    foreach ($word in @((Get-ImageShortName $Image), ([string]$Service).ToLowerInvariant())) {
        if (-not $word) { continue }
        foreach ($g in $script:GroupHints.Keys) {
            foreach ($k in $script:GroupHints[$g]) {
                if ($word -eq $k -or $word.StartsWith($k + '-') -or $word.StartsWith($k + '_') -or ($k.Length -ge 5 -and $word.StartsWith($k))) { return $g }
            }
        }
    }
    return ''
}

# The groups already used, and which of them holds each kind of image (so sonarr
# goes to "Arr" when radarr is already there, rather than to a new "Downloads").
function Get-KnownGroups {
    $grouped = @($script:Rows | Where-Object { $_.InCompose -and $_.Group -ne $script:UngroupedName })
    $used = @($grouped | ForEach-Object Group | Sort-Object -Unique)
    $counts = @{}
    foreach ($r in $grouped) {
        $h = Get-GroupHint $r.Image $r.Service
        if ($h) { $k = "$h|$($r.Group)"; $counts[$k] = 1 + [int]$counts[$k] }
    }
    $map = @{}
    foreach ($k in $counts.Keys) {
        $hint, $group = $k -split '\|', 2
        if (-not $map.ContainsKey($hint) -or $counts[$k] -gt $counts["$hint|$($map[$hint])"]) { $map[$hint] = $group }
    }
    return @{ Used = $used; Map = $map }
}

# Where a service's labels: are in the compose text, and which names they set.
function Find-ServiceLabels($Lines, [string]$Service) {
    $res = @{ Found = $false; Start = -1; End = -1; KeyIndent = -1; LabelsLine = -1; Inline = $false; Form = ''; ItemIndent = -1; Names = @(); Last = -1 }
    $b = Find-ServiceEnv $Lines $Service
    if (-not $b.Found -or $b.KeyIndent -lt 0) { return $res }
    $res.Found = $true; $res.Start = $b.Start; $res.End = $b.End; $res.KeyIndent = $b.KeyIndent
    $names = New-Object System.Collections.ArrayList
    $in = $false
    for ($i = $b.Start + 1; $i -le $b.End; $i++) {
        $l = $Lines[$i]
        if (-not (Test-ContentLine $l)) { continue }
        $ind = Get-LineIndent $l
        $t = (Remove-YamlComment $l.Trim()).Trim()
        $item = ($in -and $ind -eq $b.KeyIndent -and $t.StartsWith('-'))
        if ($ind -le $b.KeyIndent -and -not $item) {
            $in = $false
            if ($ind -eq $b.KeyIndent -and $t -match '^labels\s*:\s*(.*)$') {
                $res.LabelsLine = $i; $res.Last = $i
                if ($Matches[1].Trim()) { $res.Inline = $true } else { $in = $true }
            }
            continue
        }
        if (-not $in) { continue }
        $res.Last = $i
        if ($res.ItemIndent -lt 0) { $res.ItemIndent = $ind }
        if ($ind -ne $res.ItemIndent) { continue }
        if ($t -match '^-\s*(.*)$') {
            if (-not $res.Form) { $res.Form = 'list' }
            [void]$names.Add(((Get-Unquoted $Matches[1]) -split '=', 2)[0].Trim())
        } elseif ($t -match '^("([^"]+)"|''([^'']+)''|([^\s:#]+))\s*:') {
            if (-not $res.Form) { $res.Form = 'map' }
            [void]$names.Add((@($Matches[2], $Matches[3], $Matches[4]) | Where-Object { $_ } | Select-Object -First 1))
        }
    }
    $res.Names = @($names)
    return $res
}

# Whether the file writes its labels as a list (- home.group=X) or a map (home.group: X).
function Get-LabelForm($Lines, [string]$Prefix) {
    $p = [regex]::Escape($Prefix)
    $list = @($Lines | Where-Object { $_ -match ('^\s*-\s*["'']?' + $p + '\.') }).Count
    $map = @($Lines | Where-Object { $_ -match ('^\s*["'']?' + $p + '\.[\w.-]+["'']?\s*:') }).Count
    if ($map -gt $list) { return 'map' }
    return 'list'
}

function Format-LabelLine([int]$Indent, [string]$Form, [string]$Name, [string]$Value) {
    $v = $Value.Replace('$', '$$')
    # In a map, words such as yes or 2024 would not be read as text.
    if ($Form -eq 'map' -and $v -match '^(?i)(true|false|yes|no|on|off|null|~|[-+]?[0-9][0-9._]*([eE][-+]?[0-9]+)?)$') { return "{0}{1}: '{2}'" -f (' ' * $Indent), $Name, $v }
    return Format-ComposeEnvLine $Indent $Form $Name $v
}

# Adds one label to a service. Returns '' when done, otherwise why it was skipped.
function Add-ServiceLabel($Lines, [string]$Service, [string]$Label, [string]$Value, [string]$FileForm) {
    $info = Find-ServiceLabels $Lines $Service
    if (-not $info.Found) { return "it wasn't found in the file" }
    if ($info.Inline) { return 'its labels are written on one line' }
    if ($info.Names -contains $Label) { return "it already has $Label" }
    $step = $info.KeyIndent - (Get-LineIndent $Lines[$info.Start])
    if ($step -lt 1) { $step = 2 }
    $form = if ($info.Form) { $info.Form } elseif ($FileForm) { $FileForm } else { 'list' }
    if ($info.LabelsLine -ge 0) {
        $indent = if ($info.ItemIndent -ge 0) { $info.ItemIndent } else { $info.KeyIndent + $step }
        $Lines.Insert($info.Last + 1, (Format-LabelLine $indent $form $Label $Value))
    } else {
        # A new labels: goes straight after container_name: (or at the end of the service when it has none).
        $at = $info.End
        for ($i = $info.Start + 1; $i -le $info.End; $i++) {
            $l = $Lines[$i]
            if ((Test-ContentLine $l) -and (Get-LineIndent $l) -eq $info.KeyIndent -and $l.Trim() -match '^container_name\s*:') { $at = $i; break }
        }
        $Lines.Insert($at + 1, ((' ' * $info.KeyIndent) + 'labels:'))
        $Lines.Insert($at + 2, (Format-LabelLine ($info.KeyIndent + $step) $form $Label $Value))
    }
    return ''
}

$autoGroupXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Group automatically" Width="860" Height="640" MinWidth="620" MinHeight="380" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED--></Window.Resources>
    <DockPanel Margin="14">
        <StackPanel DockPanel.Dock="Top" Margin="0,0,0,10">
            <TextBlock Text="Group automatically" FontSize="18" FontWeight="SemiBold"/>
            <TextBlock x:Name="TxtAgInfo" Foreground="{StaticResource SoftInk}" TextWrapping="Wrap" Margin="0,2,0,0"/>
            <TextBlock x:Name="TxtAgUsed" Foreground="{StaticResource SoftInk}" TextWrapping="Wrap" Margin="0,4,0,0"/>
        </StackPanel>
        <Grid DockPanel.Dock="Bottom" Margin="0,10,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <StackPanel VerticalAlignment="Center" Margin="0,0,12,0">
                <TextBlock x:Name="TxtAgNote" Foreground="{StaticResource SoftInk}" TextWrapping="Wrap"/>
                <CheckBox x:Name="ChkAgMine" Margin="0,6,0,0" IsChecked="True"
                          Content="Also add the new groups to My groups"
                          ToolTip="After Save groups, adds each saved container that isn't in My groups yet (my-groups.txt on this PC). Groups already in My groups aren't changed."/>
            </StackPanel>
            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Bottom">
                <Button x:Name="BtnAgMine" Content="My groups..." Tag="&#xE8FD;" Style="{StaticResource Btn}"
                        ToolTip="See and change your own list of groups (my-groups.txt on this PC)"/>
                <Button x:Name="BtnAgSave" Content="Save groups" Tag="&#xE74E;" Style="{StaticResource PrimaryBtn}"/>
                <Button Content="Cancel" Style="{StaticResource Btn}" IsCancel="True" Margin="0"/>
            </StackPanel>
        </Grid>
        <Border Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1" CornerRadius="8" Padding="12,8">
            <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                <Grid x:Name="GridAg">
                    <Grid.ColumnDefinitions><ColumnDefinition Width="190"/><ColumnDefinition Width="*"/><ColumnDefinition Width="210"/><ColumnDefinition Width="96"/></Grid.ColumnDefinitions>
                </Grid>
            </ScrollViewer>
        </Border>
    </DockPanel>
</Window>
'@

function Add-AutoGroupCell($Grid, $Element, [int]$Row, [int]$Column) {
    [Windows.Controls.Grid]::SetRow($Element, $Row)
    [Windows.Controls.Grid]::SetColumn($Element, $Column)
    [void]$Grid.Children.Add($Element)
}

function Show-AutoGroup {
    if (-not $script:ComposePath -or -not (Test-Path -LiteralPath $script:ComposePath)) { return }
    $rows = @($script:Rows | Where-Object { $_.InCompose -and $_.Group -eq $script:UngroupedName } | Sort-Object Service)
    if (-not $rows.Count) { Set-Status 'Every container already has a group.'; return }
    $prefix = [string]$script:Settings.LabelPrefix
    $known = Get-KnownGroups
    [void](Initialize-MyGroupsFile)
    $mine = Get-MyGroupsMap
    $w = New-XamlObject $autoGroupXaml
    $w.Owner = $window
    if ($window.Icon) { $w.Icon = $window.Icon }
    $f = @{ Window = $w; Items = (New-Object System.Collections.ArrayList); Stamp = (Get-FileStamp); Note = $w.FindName('TxtAgNote'); Save = $w.FindName('BtnAgSave') }
    $grid = $w.FindName('GridAg')
    $soft = $w.FindResource('SoftInk')
    $i = 0
    foreach ($h in 'Container', 'Image', 'Group', 'From') {
        $tb = New-Object Windows.Controls.TextBlock -Property @{ Text = $h; FontWeight = 'SemiBold'; Foreground = $soft; Margin = '0,0,8,6' }
        if ($i -eq 0) { $grid.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition -Property @{ Height = [Windows.GridLength]::Auto })) }
        Add-AutoGroupCell $grid $tb 0 $i
        $i++
    }
    $n = 1; $suggested = 0; $fromMine = 0
    $accent = $w.FindResource('Accent')
    foreach ($r in $rows) {
        $hint = Get-GroupHint $r.Image $r.Service
        $group = ''
        $from = ''
        if ($mine -and $mine.ContainsKey($r.Service.ToLowerInvariant())) {
            $group = $mine[$r.Service.ToLowerInvariant()]
            $from = 'My groups'
            $fromMine++
        }
        elseif ($hint) {
            $from = 'Guessed'
            $suggested++
            if ($known.Map.ContainsKey($hint)) { $group = $known.Map[$hint] }
            else { $same = @($known.Used | Where-Object { $_ -eq $hint }); $group = if ($same.Count) { $same[0] } else { $hint } }
        }
        $grid.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition -Property @{ Height = [Windows.GridLength]::Auto }))
        Add-AutoGroupCell $grid (New-Object Windows.Controls.TextBlock -Property @{ Text = $r.Service; VerticalAlignment = 'Center'; TextTrimming = 'CharacterEllipsis'; Margin = '0,0,8,6' }) $n 0
        Add-AutoGroupCell $grid (New-Object Windows.Controls.TextBlock -Property @{ Text = $r.Image; ToolTip = $r.Image; Foreground = $soft; VerticalAlignment = 'Center'; TextTrimming = 'CharacterEllipsis'; Margin = '0,0,8,6' }) $n 1
        $box = New-Object Windows.Controls.TextBox -Property @{ Text = $group; Margin = '0,0,0,6'; ToolTip = 'Type a group, or leave it empty to keep this container ungrouped' }
        $box.Style = $w.FindResource('Field')
        Add-AutoGroupCell $grid $box $n 2
        $src = New-Object Windows.Controls.TextBlock -Property @{ Text = $from; VerticalAlignment = 'Center'; Margin = '10,0,0,6'; FontSize = 12 }
        $src.Foreground = if ($from -eq 'My groups') { $accent } else { $soft }
        $src.ToolTip = switch ($from) { 'My groups' { 'From your My groups list' } 'Guessed' { 'Guessed from the image and service name' } default { 'No suggestion' } }
        Add-AutoGroupCell $grid $src $n 3
        [void]$f.Items.Add(@{ Service = $r.Service; Box = $box; From = $from; Suggested = $group; FromText = $src })
        $n++
    }
    $w.FindName('TxtAgInfo').Text = ("{0} container(s) have no {1}.group label. {2} got their group from My groups and {3} were guessed from the image name; the rest are empty. Change any group, type a new one, or clear it to leave that container ungrouped." -f $rows.Count, $prefix, $fromMine, $suggested)
    $w.FindName('TxtAgUsed').Text = if ($known.Used.Count) { 'Groups already in the file: ' + ($known.Used -join ', ') } else { '' }
    $note = "Save adds a $prefix.group label to each container with a group, after a backup of the compose file. Nothing else in the file changes. Those containers then show Changed until you press Apply changes."
    if (Get-Machine) { $note += " They run on $(Get-MachineName), so press Send before Apply changes." }
    $f.Note.Text = $note
    $f.Save.Add_Click({ Save-AutoGroups })
    $f.Mine = $w.FindName('ChkAgMine')
    $w.FindName('BtnAgMine').Add_Click({
            Show-MyGroups $script:AutoGroupForm.Window
            Update-AutoGroupFromMine
        })
    $script:AutoGroupForm = $f
    [void]$w.ShowDialog()
    $script:AutoGroupForm = $null
    $script:AutoGroupSave = $null
}

# "Saving groups": a small box over the Group automatically window that shows each
# step of the save as it happens. Each step runs on its own turn of the window's
# dispatcher (and the Docker check runs in the background), so the app keeps
# drawing. If a step fails, the box says why and the compose file is left as it was.
$saveGroupsXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Saving groups" Width="460" SizeToContent="Height" ResizeMode="NoResize" WindowStartupLocation="CenterOwner" ShowInTaskbar="False"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED--></Window.Resources>
    <StackPanel Margin="18,16,18,16">
        <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <TextBlock x:Name="SgGlyph" FontFamily="Segoe MDL2 Assets" FontSize="20" Text="&#xE74E;" Foreground="{StaticResource Accent}"
                       VerticalAlignment="Center" Margin="0,0,10,0"/>
            <StackPanel Grid.Column="1">
                <TextBlock x:Name="SgTitle" Text="Saving groups" FontSize="16" FontWeight="SemiBold"/>
                <TextBlock x:Name="SgStatus" Foreground="{StaticResource SoftInk}" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
            </StackPanel>
        </Grid>
        <ProgressBar x:Name="SgBar" Height="8" Margin="0,12,0,10" Minimum="0" Maximum="1"
                     Foreground="{StaticResource Accent}" Background="{StaticResource AccentSoft}" BorderThickness="0"/>
        <StackPanel x:Name="SgSteps"/>
        <Border x:Name="SgErrorBox" Background="%%ErrorBg%%" BorderBrush="%%ErrorEdge%%" BorderThickness="1" CornerRadius="6"
                Padding="10,8" Margin="0,10,0,0" Visibility="Collapsed">
            <TextBlock x:Name="SgError" TextWrapping="Wrap"/>
        </Border>
        <Button x:Name="SgClose" Content="Close" Style="{StaticResource PrimaryBtn}" HorizontalAlignment="Right" Margin="0,14,0,0"
                IsCancel="True" IsDefault="True" Visibility="Collapsed"/>
    </StackPanel>
</Window>
'@

$script:SaveGroupSteps = [ordered]@{
    Labels = 'Adding the group labels'
    Check  = 'Checking a test copy with Docker'
    Backup = 'Making a backup of the compose file'
    Write  = 'Writing the compose file'
    Verify = 'Checking the saved file'
    Reload = 'Reloading the list'
}

function Show-SaveGroupsBox($Owner) {
    $w = New-XamlObject $saveGroupsXaml
    $w.Owner = $Owner
    if ($window.Icon) { $w.Icon = $window.Icon }
    $b = @{ Window = $w; Busy = $true; Rows = @{} }
    foreach ($n in 'SgGlyph', 'SgTitle', 'SgStatus', 'SgBar', 'SgSteps', 'SgErrorBox', 'SgError', 'SgClose') { $b[$n] = $w.FindName($n) }
    $b.SgBar.Maximum = $script:SaveGroupSteps.Count
    foreach ($k in $script:SaveGroupSteps.Keys) {
        $row = New-Object Windows.Controls.Grid
        $row.Margin = '0,2,0,2'
        [void]$row.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{ Width = [Windows.GridLength]::Auto }))
        [void]$row.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition))
        $glyph = New-Object Windows.Controls.TextBlock -Property @{ FontFamily = 'Segoe MDL2 Assets'; FontSize = 12; Width = 22; VerticalAlignment = 'Center'; Text = [string][char]0xEA3A }
        $glyph.Foreground = $w.FindResource('Off')
        $text = New-Object Windows.Controls.TextBlock -Property @{ Text = $script:SaveGroupSteps[$k]; TextWrapping = 'Wrap' }
        $text.Foreground = $w.FindResource('SoftInk')
        [Windows.Controls.Grid]::SetColumn($text, 1)
        [void]$row.Children.Add($glyph)
        [void]$row.Children.Add($text)
        [void]$b.SgSteps.Children.Add($row)
        $b.Rows[$k] = @{ Glyph = $glyph; Text = $text }
    }
    $b.SgClose.Add_Click({ $s = $script:SaveGroupsBox; if ($s) { $s.Window.Close() } })
    # While it's working the box can't be closed; afterwards Close or Esc closes it.
    $w.Add_Closing({ param($src, $e) if ($script:SaveGroupsBox -and $script:SaveGroupsBox.Busy) { $e.Cancel = $true } })
    $w.Add_Closed({
            $script:SaveGroupsBox = $null
            if ($script:AutoGroupForm) { $script:AutoGroupForm.Window.IsEnabled = $true; [void]$script:AutoGroupForm.Window.Activate() }
        })
    $script:SaveGroupsBox = $b
    # Modal for the Group automatically window, without blocking the code that does the work.
    $Owner.IsEnabled = $false
    $w.Show()
    return $b
}

# Marks a step as running, done, skipped or failed, with an optional note after its name.
function Set-SaveGroupsStep([string]$Step, [string]$State, [string]$Note = '') {
    $b = $script:SaveGroupsBox
    if (-not $b) { return }
    $r = $b.Rows[$Step]
    $name = $script:SaveGroupSteps[$Step]
    $r.Text.Text = if ($Note) { "$name  $([char]0x00B7)  $Note" } else { $name }
    switch ($State) {
        'running' { $r.Glyph.Text = [string][char]0xE768; $r.Glyph.Foreground = $b.Window.FindResource('Accent'); $r.Text.Foreground = $b.Window.FindResource('Ink'); $r.Text.FontWeight = 'SemiBold'; $b.SgStatus.Text = if ($Note) { "$name ($Note)..." } else { "$name..." } }
        'done' { $r.Glyph.Text = [string][char]0xE73E; $r.Glyph.Foreground = $b.Window.FindResource('Ok'); $r.Text.Foreground = $b.Window.FindResource('Ink'); $r.Text.FontWeight = 'Normal' }
        'skipped' { $r.Glyph.Text = [string][char]0xE738; $r.Glyph.Foreground = $b.Window.FindResource('Off'); $r.Text.Foreground = $b.Window.FindResource('SoftInk'); $r.Text.FontWeight = 'Normal' }
        'failed' { $r.Glyph.Text = [string][char]0xE711; $r.Glyph.Foreground = $b.Window.FindResource('Bad'); $r.Text.Foreground = $b.Window.FindResource('Bad'); $r.Text.FontWeight = 'SemiBold' }
    }
    $i = [array]::IndexOf(@($script:SaveGroupSteps.Keys), $Step)
    if ($State -eq 'running') { $b.SgBar.Value = $i } elseif ($State -ne 'failed') { $b.SgBar.Value = $i + 1 }
}

# Stops with an error: says what went wrong, and lets the box be closed.
function Stop-SaveGroups([string]$Step, [string]$Message) {
    $s = $script:AutoGroupSave
    $script:AutoGroupSave = $null
    if ($s -and $s.Tmp) { Remove-Item -LiteralPath $s.Tmp -Force -ErrorAction SilentlyContinue }
    if ($script:AutoGroupForm) { $script:AutoGroupForm.Save.IsEnabled = $true; $script:AutoGroupForm.Note.Text = 'Nothing was saved.' }
    $b = $script:SaveGroupsBox
    if (-not $b) { [void]$script:MsgBox.InvokeReturnAsIs($window, $Message, $script:AppName, 'OK', 'Warning'); return }
    if ($Step) { Set-SaveGroupsStep $Step 'failed' }
    $b.Busy = $false
    $b.SgTitle.Text = "Groups weren't saved"
    $b.SgGlyph.Text = [string][char]0xEA39
    $b.SgGlyph.Foreground = $b.Window.FindResource('Bad')
    $b.SgStatus.Text = 'The compose file is as it was.'
    $b.SgBar.Foreground = $b.Window.FindResource('Bad')
    $b.SgError.Text = $Message
    $b.SgErrorBox.Visibility = 'Visible'
    $b.SgClose.Visibility = 'Visible'
    [void]$b.SgClose.Focus()
    Write-Activity "Group automatically: nothing was saved. $Message"
}

# Runs the next step once the box has been drawn.
function Invoke-SaveGroupsNext([scriptblock]$Next) {
    $script:SaveGroupsNext = $Next
    [void]$window.Dispatcher.BeginInvoke([Action] {
            $n = $script:SaveGroupsNext; $script:SaveGroupsNext = $null
            if ($n -and $script:AutoGroupSave) { & $n }
        }, [Windows.Threading.DispatcherPriority]::Background)
}

# After My groups was changed: use it for every row whose group you haven't changed by hand.
function Update-AutoGroupFromMine {
    $f = $script:AutoGroupForm
    if (-not $f) { return }
    $mine = Get-MyGroupsMap
    if (-not $mine) { return }
    $n = 0
    foreach ($x in $f.Items) {
        $k = $x.Service.ToLowerInvariant()
        if (-not $mine.ContainsKey($k) -or $x.Box.Text.Trim() -ne $x.Suggested -or $mine[$k] -eq $x.Suggested) { continue }
        $x.Box.Text = $mine[$k]; $x.Suggested = $mine[$k]; $x.From = 'My groups'
        $x.FromText.Text = 'My groups'; $x.FromText.Foreground = $f.Window.FindResource('Accent'); $x.FromText.ToolTip = 'From your My groups list'
        $n++
    }
    if ($n) { $f.Note.Text = "$n group(s) now come from My groups." }
}

function Save-AutoGroups {
    $f = $script:AutoGroupForm
    if (-not $f -or $script:AutoGroupSave) { return }
    $label = "$([string]$script:Settings.LabelPrefix).group"
    $want = [ordered]@{}
    foreach ($x in $f.Items) { $g = $x.Box.Text.Trim(); if ($g) { $want[$x.Service] = $g } }
    if (-not $want.Count) { [void]$script:MsgBox.InvokeReturnAsIs($f.Window, 'Every group is empty, so there is nothing to save.', $script:AppName, 'OK', 'Information'); return }
    if ((Get-FileStamp) -ne $f.Stamp) {
        [void]$script:MsgBox.InvokeReturnAsIs($f.Window, 'The compose file was changed somewhere else since this window opened, so nothing was saved. Close this window and press Group automatically again.', $script:AppName, 'OK', 'Warning')
        return
    }
    try { $file = Read-TextFile $script:ComposePath }
    catch { [void]$script:MsgBox.InvokeReturnAsIs($f.Window, "Couldn't read the compose file: $($_.Exception.Message)", $script:AppName, 'OK', 'Error'); return }
    $f.Save.IsEnabled = $false
    $script:AutoGroupSave = @{
        File = $file; Want = $want; Services = @($want.Keys); Index = 0; Form = (Get-LabelForm $file.Lines ([string]$script:Settings.LabelPrefix))
        Done = (New-Object System.Collections.ArrayList); Skipped = (New-Object System.Collections.ArrayList); Label = $label; Tmp = ''; Bak = ''
    }
    [void](Show-SaveGroupsBox $f.Window)
    Set-SaveGroupsStep 'Labels' 'running' "0 of $($want.Count)"
    Invoke-SaveGroupsNext { Add-SaveGroupsLabel }
}

# Step 1: one label per turn, so the count moves (n of N).
function Add-SaveGroupsLabel {
    $s = $script:AutoGroupSave
    $svc = $s.Services[$s.Index]
    $why = Add-ServiceLabel $s.File.Lines $svc $s.Label $s.Want[$svc] $s.Form
    if ($why) { [void]$s.Skipped.Add("$svc ($why)") } else { [void]$s.Done.Add($svc) }
    $s.Index++
    Set-SaveGroupsStep 'Labels' 'running' "$($s.Index) of $($s.Services.Count)"
    if ($s.Index -lt $s.Services.Count) { Invoke-SaveGroupsNext { Add-SaveGroupsLabel }; return }
    if (-not $s.Done.Count) { Stop-SaveGroups 'Labels' ("Nothing could be added:`n" + ($s.Skipped -join "`n")); return }
    $note = "$($s.Done.Count) of $($s.Services.Count)"
    if ($s.Skipped.Count) { $note += ", $($s.Skipped.Count) left as they were" }
    Set-SaveGroupsStep 'Labels' 'done' $note
    Set-SaveGroupsStep 'Check' 'running'
    Invoke-SaveGroupsNext { Test-SaveGroupsCopy }
}

# Step 2: Docker reads a test copy first (next to the original, so paths mean the same)
# to make sure each service now has exactly the group that was asked for.
function Test-SaveGroupsCopy {
    $s = $script:AutoGroupSave
    if (-not $script:DockerExe) { Set-SaveGroupsStep 'Check' 'skipped' "docker.exe wasn't found"; Invoke-SaveGroupsNext { Complete-AutoGroups $null }; return }
    $tmpPath = Join-Path $script:ComposeDir ('.' + [IO.Path]::GetFileNameWithoutExtension($script:ComposePath) + '.dcm-group' + [IO.Path]::GetExtension($script:ComposePath))
    try { Write-TextFile @{ Path = $tmpPath; Lines = $s.File.Lines; Bom = $s.File.Bom; NewLine = $s.File.NewLine; EndsWithNewline = $s.File.EndsWithNewline } }
    catch { Stop-SaveGroups 'Check' "Couldn't write a test copy next to the compose file: $($_.Exception.Message)"; return }
    $s.Tmp = $tmpPath
    if ($script:AutoGroupForm) { $script:AutoGroupForm.Note.Text = 'Checking the changed file with Docker...' }
    Start-DockerCall -Local -Arguments (Get-TidyConfigArguments $tmpPath) -OnDone { param($res) Complete-AutoGroups $res }
}

# Steps 2 (Docker's answer) to 6.
function Complete-AutoGroups($Res) {
    $s = $script:AutoGroupSave
    $f = $script:AutoGroupForm
    if (-not $s -or -not $f) {
        $script:AutoGroupSave = $null
        if ($s -and $s.Tmp) { Remove-Item -LiteralPath $s.Tmp -Force -ErrorAction SilentlyContinue }
        if ($script:SaveGroupsBox) { $script:SaveGroupsBox.Busy = $false; $script:SaveGroupsBox.Window.Close() }
        return
    }
    if ($s.Tmp) { Remove-Item -LiteralPath $s.Tmp -Force -ErrorAction SilentlyContinue; $s.Tmp = '' }
    if ($Res) {
        $problem = ''
        if ($Res.ExitCode -ne 0) { $problem = "Docker can't read the changed file: $(Get-FirstLines $Res.Error 3)" }
        else {
            try { $cfg = $Res.Output | ConvertFrom-Json } catch { $cfg = $null; $problem = "Docker's answer couldn't be read." }
            if ($cfg) {
                foreach ($svc in $s.Done) {
                    $labels = Get-ServiceLabels (Get-PropValue $cfg.services $svc)
                    $got = [string]$labels[$s.Label]
                    if ($got -cne $s.Want[$svc] -and $got -cne $s.Want[$svc].Replace('$', '$$')) { $problem = "$svc doesn't get the group $($s.Want[$svc]) from the changed file."; break }
                }
            }
        }
        if ($problem) { Stop-SaveGroups 'Check' "$problem`n`nThe Check window can show what to fix in the compose file."; return }
        Set-SaveGroupsStep 'Check' 'done'
    }
    if ((Get-FileStamp) -ne $f.Stamp) { Stop-SaveGroups 'Backup' 'The compose file was changed somewhere else in the meantime, so nothing was saved.'; return }
    Set-SaveGroupsStep 'Backup' 'running'
    Invoke-SaveGroupsNext { Save-AutoGroupsFile }
}

# Steps 3 to 5: backup, write, then read the file back to make sure it says what was meant.
function Save-AutoGroupsFile {
    $s = $script:AutoGroupSave
    try { $s.Bak = Backup-ConfigFile $script:ComposePath }
    catch { Stop-SaveGroups 'Backup' "Couldn't make a backup, so nothing was saved: $($_.Exception.Message)"; return }
    Set-SaveGroupsStep 'Backup' 'done' $(if ($s.Bak) { [IO.Path]::GetFileName($s.Bak) } else { '' })
    Set-SaveGroupsStep 'Write' 'running' "$($s.Done.Count) label(s)"
    try { Write-TextFile $s.File }
    catch { Stop-SaveGroups 'Write' "Saving failed: $($_.Exception.Message)"; return }
    Set-SaveGroupsStep 'Write' 'done' "$($s.Done.Count) label(s)"
    Set-SaveGroupsStep 'Verify' 'running'
    $problem = ''
    try {
        $back = Read-TextFile $script:ComposePath
        if (($back.Lines.ToArray() -join "`n") -cne ($s.File.Lines.ToArray() -join "`n")) { $problem = "The saved file doesn't read back the same as what was written." }
    } catch { $problem = "Couldn't read the saved file back: $($_.Exception.Message)" }
    if ($problem) {
        # Put the original back from the backup, so the file is as it was.
        $restored = $false
        if ($s.Bak) { try { Copy-Item -LiteralPath $s.Bak -Destination $script:ComposePath -Force; $restored = $true } catch { Write-Activity "Couldn't put the original back from the backup: $($_.Exception.Message)" } }
        $problem += if ($restored) { ' The original was put back from the backup.' } else { " Put the backup back by hand: $($s.Bak)" }
        Stop-SaveGroups 'Verify' $problem
        return
    }
    Set-SaveGroupsStep 'Verify' 'done'
    Write-Activity ("Group automatically: added {0} to {1} service(s): {2}." -f $s.Label, $s.Done.Count, ($s.Done -join ', '))
    if ($s.Bak) { Write-Activity "Backup: $($s.Bak)" }
    $script:FileStamp = Get-FileStamp
    Set-SaveGroupsStep 'Reload' 'running'
    Invoke-SaveGroupsNext { Complete-SaveGroups }
}

# "Also add ... to My groups": each saved container that isn't in My groups yet.
# Returns a sentence for the message at the end ('' when nothing was added).
function Add-SavedToMyGroups($Save) {
    try {
        $list = Read-MyGroups
        if ($null -eq $list) { $list = New-Object System.Collections.ArrayList }
        $have = @{}
        foreach ($e in $list) { $have[$e.Service.ToLowerInvariant()] = $true }
        $added = 0
        foreach ($svc in $Save.Done) {
            if ($have.ContainsKey($svc.ToLowerInvariant())) { continue }
            [void]$list.Add((New-Object Dcm.MyGroupEntry -Property @{ Service = $svc; Group = $Save.Want[$svc] }))
            $added++
        }
        if (-not $added) { return '' }
        Save-MyGroupsFile @($list)
        Write-Activity "My groups: added $added container(s) from Group automatically."
        return "`n`nAlso added $added of them to My groups."
    } catch {
        Write-Activity "My groups: couldn't add the new groups: $($_.Exception.Message)"
        return "`n`nThey couldn't be added to My groups: $($_.Exception.Message)"
    }
}

# Step 6, then close the box and say how it went.
function Complete-SaveGroups {
    $s = $script:AutoGroupSave
    $f = $script:AutoGroupForm
    $script:AutoGroupSave = $null
    Request-ConfigLoad
    Set-SaveGroupsStep 'Reload' 'done'
    if ($script:SaveGroupsBox) { $script:SaveGroupsBox.Busy = $false; $script:SaveGroupsBox.Window.Close() }
    Show-Finished @(@{ Label = "Save groups: $($s.Label) added to $($s.Done.Count) container(s)"; Failed = $false; Cancelled = $false; Error = '' })
    $msg = "Added a group to $($s.Done.Count) container(s)."
    if ($f -and $f.Mine -and $f.Mine.IsChecked) { $msg += Add-SavedToMyGroups $s }
    if ($s.Skipped.Count) { $msg += "`n`nLeft as they were:`n" + ($s.Skipped -join "`n") }
    $msg += "`n`nThey show Changed until you press Apply changes, which recreates them. Their data is kept."
    if (Get-Machine) { $msg += " They run on $(Get-MachineName), so press Send first." }
    if ($f) { $f.Window.Close() }
    [void]$script:MsgBox.InvokeReturnAsIs($window, $msg, 'Group automatically', 'OK', 'Information')
}

# ---------------------------------------------------------------------------
# My groups: your own list of which group each container goes in, kept on this
# PC (my-groups.txt in the settings folder, one "service | Group" per line).
# Group automatically uses it first, so a new compose file gets the groups you
# always use. Filled from a compose file's labels, by hand, or from Group
# automatically. The app never writes it without being asked.
# ---------------------------------------------------------------------------
$script:MyGroupsPath = Join-Path $script:SettingsDir 'my-groups.txt'
$script:MyGroupsAuto = $true   # make my-groups.txt from the first compose file loaded, when there isn't one

# The entries in the file, in file order ($null when there's no file yet).
function Read-MyGroups {
    $p = $script:MyGroupsPath
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { return $null }
    $list = New-Object System.Collections.ArrayList
    foreach ($line in [IO.File]::ReadAllLines($p)) {
        $t = $line.Trim()
        if (-not $t -or $t.StartsWith('#')) { continue }
        $parts = $t -split '\|', 2
        if ($parts.Count -lt 2) { continue }
        $svc = $parts[0].Trim(); $grp = $parts[1].Trim()
        if ($svc -and $grp) { [void]$list.Add((New-Object Dcm.MyGroupEntry -Property @{ Service = $svc; Group = $grp })) }
    }
    return , $list
}

# service (lower case) -> group, the first line winning; $null when there's no file.
function Get-MyGroupsMap {
    $list = Read-MyGroups
    if ($null -eq $list) { return $null }
    $map = @{}
    foreach ($e in $list) { $k = $e.Service.ToLowerInvariant(); if (-not $map.ContainsKey($k)) { $map[$k] = $e.Group } }
    return $map
}

# Writes the list (sorted by container), after copying the old file to my-groups.bak.txt.
function Save-MyGroupsFile([object[]]$Entries) {
    $p = $script:MyGroupsPath
    $dir = Split-Path -Parent $p
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination (Join-Path $dir 'my-groups.bak.txt') -Force }
    $lines = @(
        '# My groups for Docker Container Manager. This file stays on this PC.',
        '# One container per line: its service name, a | and its group, for example:',
        '#   web | Websites',
        '# Group automatically uses these first. Capitals and spaces around the | don''t matter.',
        '# Lines starting with # are ignored.',
        ''
    ) + @($Entries | Sort-Object { $_.Service } | ForEach-Object { '{0} | {1}' -f $_.Service.Trim(), $_.Group.Trim() })
    $tmp = $p + '.dcm-tmp'
    [IO.File]::WriteAllText($tmp, (($lines -join "`r`n") + "`r`n"), (New-Object Text.UTF8Encoding $false))
    Move-Item -LiteralPath $tmp -Destination $p -Force
}

# The groups the loaded compose file gives its services (from its labels; nothing is written).
function Get-ComposeGroups {
    $map = [ordered]@{}
    foreach ($r in @($script:Rows | Where-Object { $_.InCompose -and $_.Group -and $_.Group -ne $script:UngroupedName } | Sort-Object Service)) {
        if (-not $map.Contains($r.Service)) { $map[$r.Service] = $r.Group }
    }
    return $map
}

# The built-in My groups list: the my-groups.txt that ships beside the script in a release
# folder, or Source\my-groups.txt running from the repo. $null when there's none.
function Get-BuiltInMyGroups {
    return Get-AssetBytes 'my-groups.txt' -Top
}

# How many containers a my-groups.txt (as bytes) lists.
function Get-MyGroupsCount([byte[]]$Bytes) {
    $text = (New-Object Text.UTF8Encoding $false).GetString($Bytes)
    return @($text -split "`r?`n" | Where-Object { $_.Trim() -and -not $_.Trim().StartsWith('#') -and $_.Contains('|') }).Count
}

# First use: when there's no my-groups.txt yet, it's made from the built-in list or,
# without one, from the group labels of the compose file that's loaded (once it has
# some). Activity says which. Nothing to answer, and an existing file is never replaced.
# Returns $true when a file exists afterwards.
function Initialize-MyGroupsFile {
    if (Test-Path -LiteralPath $script:MyGroupsPath -PathType Leaf) { return $true }
    $builtIn = Get-BuiltInMyGroups
    if ($builtIn) {
        try {
            $dir = Split-Path -Parent $script:MyGroupsPath
            if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
            [IO.File]::WriteAllBytes($script:MyGroupsPath, $builtIn)
            Write-Activity "My groups: made $script:MyGroupsPath from the built-in list ($(Get-MyGroupsCount $builtIn) containers). Settings > My groups... shows it."
            return $true
        } catch { Write-Activity "My groups: couldn't write the built-in list: $($_.Exception.Message)" }
    }
    $groups = Get-ComposeGroups
    if (-not $groups.Count) { return $false }
    try {
        Save-MyGroupsFile @($groups.Keys | ForEach-Object { New-Object Dcm.MyGroupEntry -Property @{ Service = $_; Group = $groups[$_] } })
        Write-Activity "My groups: made $script:MyGroupsPath from the $($groups.Count) group label(s) in the compose file. Settings > My groups... shows it."
        return $true
    } catch {
        Write-Activity "My groups: couldn't make $($script:MyGroupsPath): $($_.Exception.Message)"
        return $false
    }
}
$myGroupsXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="My groups" Width="680" Height="600" MinWidth="560" MinHeight="380" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED--></Window.Resources>
    <DockPanel Margin="14">
        <StackPanel DockPanel.Dock="Top" Margin="0,0,0,10">
            <TextBlock Text="My groups" FontSize="18" FontWeight="SemiBold"/>
            <TextBlock Foreground="{StaticResource SoftInk}" TextWrapping="Wrap" Margin="0,2,0,0"
                       Text="The group you use for each container. Group automatically uses this list first, then guesses from the image name. Double-click a cell (or press F2) to change it."/>
        </StackPanel>
        <Grid DockPanel.Dock="Top" Margin="0,0,0,8">
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBox x:Name="TxtMgFilter" Style="{StaticResource Field}" ToolTip="Show only containers or groups containing this text"/>
            <TextBlock x:Name="TxtMgFilterHint" Text="Filter" Foreground="{StaticResource SoftInk}" IsHitTestVisible="False" VerticalAlignment="Center" Margin="9,0,0,0"/>
            <Button x:Name="BtnMgClearFilter" Grid.Column="1" Content="Clear" Style="{StaticResource Btn}" Margin="6,0,10,0" IsEnabled="False" ToolTip="Empty the filter box (back to the whole list)"/>
            <StackPanel Grid.Column="2" Orientation="Horizontal">
                <Button x:Name="BtnMgAdd" Content="Add" Tag="&#xE710;" Style="{StaticResource Btn}" ToolTip="Add a row for a container"/>
                <Button x:Name="BtnMgRemove" Content="Remove" Tag="&#xE74D;" Style="{StaticResource Btn}" ToolTip="Remove the selected rows from the list (Delete)"/>
                <Button x:Name="BtnMgUpdate" Content="Update from current compose file" Tag="&#xE72C;" Style="{StaticResource Btn}" Margin="0"
                        ToolTip="Read the group labels in the compose file that's open now (it isn't changed). New containers are added; you're asked before any group here changes."/>
            </StackPanel>
        </Grid>
        <Grid DockPanel.Dock="Bottom" Margin="0,10,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBlock x:Name="TxtMgNote" Foreground="{StaticResource SoftInk}" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,12,0"/>
            <StackPanel Grid.Column="1" Orientation="Horizontal">
                <Button x:Name="BtnMgReset" Content="Reset to built-in list..." Tag="&#xE777;" Style="{StaticResource Btn}"
                        ToolTip="Replace this list with the one built into the app. Asks first; your list is kept as my-groups.bak.txt."/>
                <Button x:Name="BtnMgEditor" Content="Open in editor" Tag="&#xE70F;" Style="{StaticResource Btn}" ToolTip="Open my-groups.txt in your editor (from Settings)"/>
                <Button x:Name="BtnMgFolder" Content="Open folder" Tag="&#xE838;" Style="{StaticResource Btn}" ToolTip="Show my-groups.txt in File Explorer"/>
                <Button x:Name="BtnMgSave" Content="Save" Tag="&#xE74E;" Style="{StaticResource PrimaryBtn}" ToolTip="Save the list (the old one is kept as my-groups.bak.txt)"/>
                <Button x:Name="BtnMgClose" Content="Close" Style="{StaticResource Btn}" IsCancel="True" Margin="0"/>
            </StackPanel>
        </Grid>
        <Border Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1" CornerRadius="8" Padding="2">
            <Grid>
                <DataGrid x:Name="GridMg" AutoGenerateColumns="False" HeadersVisibility="Column" GridLinesVisibility="None" BorderThickness="0"
                          Background="Transparent" SelectionMode="Extended" SelectionUnit="FullRow" CanUserAddRows="False" CanUserDeleteRows="False"
                          CanUserSortColumns="True" RowHeight="28">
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
                        <DataGridTextColumn Header="Container" Binding="{Binding Service, UpdateSourceTrigger=LostFocus}" SortMemberPath="Service" Width="*"/>
                        <DataGridTextColumn Header="Group" Binding="{Binding Group, UpdateSourceTrigger=LostFocus}" SortMemberPath="Group" Width="*"/>
                    </DataGrid.Columns>
                </DataGrid>
                <TextBlock x:Name="TxtMgEmpty" HorizontalAlignment="Center" VerticalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" Margin="20"
                           Foreground="{StaticResource SoftInk}" Visibility="Collapsed"/>
            </Grid>
        </Border>
    </DockPanel>
</Window>
'@

function Update-MyGroupsNote {
    $g = $script:MyGroupsForm
    if (-not $g) { return }
    $n = $g.List.Count
    $shown = @($g.View).Count
    $where = if (Test-Path -LiteralPath $script:MyGroupsPath) { "Saved in $script:MyGroupsPath" } else { "Not saved yet. Save makes $script:MyGroupsPath" }
    $count = if ($shown -ne $n) { "$shown of $n shown" } else { "$n container(s)" }
    $g.Note.Text = "$count$(if ($g.Dirty) { ' - not saved yet' }).  $where"
    $g.Empty.Text = if ($n) { 'Nothing matches the filter.' } else { "No containers yet.`nPress Update from current compose file, or Add." }
    $g.Empty.Visibility = if ($shown) { 'Collapsed' } else { 'Visible' }
    $g.Window.Title = 'My groups' + $(if ($g.Dirty) { ' *' } else { '' })
}

function Set-MyGroupsDirty { if ($script:MyGroupsForm) { $script:MyGroupsForm.Dirty = $true; Update-MyGroupsNote } }

# Adds the compose file's groups: new containers straight in, changed groups only after asking.
function Update-MyGroupsFromCompose {
    $g = $script:MyGroupsForm
    [void]$g.Grid.CommitEdit()
    $groups = Get-ComposeGroups
    if (-not $groups.Count) { [void]$script:MsgBox.InvokeReturnAsIs($g.Window, 'The compose file open now has no group labels to add.', 'My groups', 'OK', 'Information'); return }
    $have = @{}
    foreach ($e in $g.List) { if ($e.Service) { $have[$e.Service.Trim().ToLowerInvariant()] = $e } }
    $new = New-Object System.Collections.ArrayList
    $changed = New-Object System.Collections.ArrayList
    foreach ($svc in $groups.Keys) {
        $e = $have[$svc.ToLowerInvariant()]
        if (-not $e) { [void]$new.Add($svc) }
        elseif ($e.Group.Trim() -ne $groups[$svc]) { [void]$changed.Add($svc) }
    }
    if (-not $new.Count -and -not $changed.Count) { $g.Note.Text = 'My groups already has every group in the compose file.'; return }
    $doChange = $false
    if ($changed.Count) {
        $shown = @($changed | Select-Object -First 20 | ForEach-Object { "$($_):  $($have[$_.ToLowerInvariant()].Group.Trim())  ->  $($groups[$_])" }) -join "`n"
        if ($changed.Count -gt 20) { $shown += "`n... and $($changed.Count - 20) more" }
        $q = "The compose file gives $($changed.Count) container(s) a different group from My groups:`n`n$shown`n`nChange them to the compose file's group?`n`nYes: change them$(if ($new.Count) { " and add the $($new.Count) new one(s)" }).`nNo: keep My groups as it is$(if ($new.Count) { " and only add the new one(s)" }).`nCancel: change nothing."
        $a = $script:MsgBox.InvokeReturnAsIs($g.Window, $q, 'My groups', 'YesNoCancel', 'Question')
        if ($a -eq 'Cancel') { return }
        $doChange = ($a -eq 'Yes')
    }
    foreach ($svc in $new) { $g.List.Add((New-Object Dcm.MyGroupEntry -Property @{ Service = $svc; Group = $groups[$svc] })) }
    if ($doChange) { foreach ($svc in $changed) { $have[$svc.ToLowerInvariant()].Group = $groups[$svc] } }
    $g.View.Refresh()
    if ($new.Count -or $doChange) { Set-MyGroupsDirty }
    $g.Note.Text = "Added $($new.Count)$(if ($doChange) { ", changed $($changed.Count)" }) from the compose file. Press Save to keep them."
}

# Saves the window's list. Returns $true when it was saved.
function Save-MyGroupsWindow {
    $g = $script:MyGroupsForm
    [void]$g.Grid.CommitEdit()
    [void]$g.Grid.CommitEdit()
    $keep = New-Object System.Collections.ArrayList
    $problems = New-Object System.Collections.ArrayList
    $seen = @{}
    foreach ($e in $g.List) {
        $svc = ([string]$e.Service).Trim(); $grp = ([string]$e.Group).Trim()
        if (-not $svc -and -not $grp) { continue }
        if (-not $svc) { [void]$problems.Add("A row has the group $grp but no container."); continue }
        if (-not $grp) { [void]$problems.Add("$svc has no group."); continue }
        if ($svc.Contains('|')) { [void]$problems.Add("$svc has a | in its name."); continue }
        $k = $svc.ToLowerInvariant()
        if ($seen.ContainsKey($k)) { [void]$problems.Add("$svc is in the list twice."); continue }
        $seen[$k] = $true
        [void]$keep.Add((New-Object Dcm.MyGroupEntry -Property @{ Service = $svc; Group = $grp }))
    }
    if ($problems.Count) {
        $shown = @($problems | Select-Object -First 15) -join "`n"
        [void]$script:MsgBox.InvokeReturnAsIs($g.Window, "Nothing was saved. Fix these first:`n`n$shown", 'My groups', 'OK', 'Warning')
        return $false
    }
    try { Save-MyGroupsFile @($keep) }
    catch { [void]$script:MsgBox.InvokeReturnAsIs($g.Window, "Couldn't save My groups: $($_.Exception.Message)", 'My groups', 'OK', 'Error'); return $false }
    Write-Activity "My groups: saved $($keep.Count) container(s) to $script:MyGroupsPath."
    # Show it as saved: tidied and sorted the way the file is.
    $g.List.Clear()
    foreach ($e in @($keep | Sort-Object Service)) { $g.List.Add($e) }
    $g.Dirty = $false
    Update-MyGroupsNote
    return $true
}

function Show-MyGroups($Owner) {
    if (-not $Owner) { $Owner = $window }
    if ($script:MyGroupsForm) { [void]$script:MyGroupsForm.Window.Activate(); return }
    [void](Initialize-MyGroupsFile)
    $w = New-XamlObject $myGroupsXaml
    $w.Owner = $Owner
    if ($window.Icon) { $w.Icon = $window.Icon }
    $list = New-Object 'System.Collections.ObjectModel.ObservableCollection[Dcm.MyGroupEntry]'
    $read = Read-MyGroups
    if ($read) { foreach ($e in $read) { $list.Add($e) } }
    $g = @{ Window = $w; List = $list; Dirty = $false; Grid = $w.FindName('GridMg'); Note = $w.FindName('TxtMgNote'); Empty = $w.FindName('TxtMgEmpty'); Filter = $w.FindName('TxtMgFilter'); Hint = $w.FindName('TxtMgFilterHint') }
    $g.Grid.ItemsSource = $list
    $g.View = [Windows.Data.CollectionViewSource]::GetDefaultView($list)
    $script:MyGroupsForm = $g
    # Setting the filter runs it straight away, so the form must be known first.
    $g.View.Filter = [Predicate[object]] {
        param($o)
        $s = $script:MyGroupsForm
        $t = if ($s) { $s.Filter.Text.Trim() } else { '' }
        if (-not $t) { return $true }
        return ([string]$o.Service).IndexOf($t, [StringComparison]::OrdinalIgnoreCase) -ge 0 -or ([string]$o.Group).IndexOf($t, [StringComparison]::OrdinalIgnoreCase) -ge 0
    }
    $g.Filter.Add_TextChanged({
            $s = $script:MyGroupsForm
            $s.Hint.Visibility = if ($s.Filter.Text) { 'Collapsed' } else { 'Visible' }
            $s.Window.FindName('BtnMgClearFilter').IsEnabled = [bool]$s.Filter.Text
            [void]$s.Grid.CommitEdit(); [void]$s.Grid.CommitEdit()
            $s.View.Refresh()
            Update-MyGroupsNote
        })
    $w.FindName('BtnMgClearFilter').Add_Click({ $s = $script:MyGroupsForm; $s.Filter.Text = ''; [void]$s.Filter.Focus() })
    $g.Grid.Add_CellEditEnding({ param($s, $e) if ($e.EditAction -eq 'Commit') { Set-MyGroupsDirty } })
    $g.Grid.Add_PreviewKeyDown({
            param($s, $e)
            if ($e.Key -eq 'Delete' -and -not ($e.OriginalSource -is [Windows.Controls.TextBox])) { Remove-MyGroupsSelected; $e.Handled = $true }
        })
    $w.FindName('BtnMgAdd').Add_Click({
            $s = $script:MyGroupsForm
            [void]$s.Grid.CommitEdit(); [void]$s.Grid.CommitEdit()
            $s.Filter.Text = ''
            $e = New-Object Dcm.MyGroupEntry -Property @{ Service = ''; Group = '' }
            $s.List.Add($e)
            Set-MyGroupsDirty
            $s.Grid.SelectedItem = $e
            $s.Grid.ScrollIntoView($e)
            $s.Grid.CurrentCell = New-Object Windows.Controls.DataGridCellInfo($e, $s.Grid.Columns[0])
            [void]$s.Grid.Focus()
            [void]$s.Grid.BeginEdit()
        })
    $w.FindName('BtnMgRemove').Add_Click({ Remove-MyGroupsSelected })
    $w.FindName('BtnMgUpdate').Add_Click({ Update-MyGroupsFromCompose })
    $reset = $w.FindName('BtnMgReset')
    if (Get-BuiltInMyGroups) { $reset.Add_Click({ Reset-MyGroups }) } else { $reset.Visibility = 'Collapsed' }
    $w.FindName('BtnMgSave').Add_Click({ [void](Save-MyGroupsWindow) })
    $w.FindName('BtnMgClose').Add_Click({ $script:MyGroupsForm.Window.Close() })
    $w.FindName('BtnMgEditor').Add_Click({
            $s = $script:MyGroupsForm
            if (-not (Test-Path -LiteralPath $script:MyGroupsPath)) { [void]$script:MsgBox.InvokeReturnAsIs($s.Window, 'There''s no my-groups.txt yet. Press Save first.', 'My groups', 'OK', 'Information'); return }
            if ($s.Dirty) { [void]$script:MsgBox.InvokeReturnAsIs($s.Window, 'The editor shows the saved file. Your changes here aren''t saved yet.', 'My groups', 'OK', 'Information') }
            Open-InEditor $script:MyGroupsPath
        })
    $w.FindName('BtnMgFolder').Add_Click({
            $p = $script:MyGroupsPath
            if (Test-Path -LiteralPath $p) { Start-Process -FilePath 'explorer.exe' -ArgumentList "/select,`"$p`"" }
            elseif (Test-Path -LiteralPath (Split-Path -Parent $p)) { Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$(Split-Path -Parent $p)`"" }
        })
    $w.Add_Closing({
            param($src, $e)
            $s = $script:MyGroupsForm
            if (-not $s) { return }
            [void]$s.Grid.CommitEdit(); [void]$s.Grid.CommitEdit()
            if (-not $s.Dirty) { return }
            $a = $script:MsgBox.InvokeReturnAsIs($s.Window, 'Save the changes to My groups?', 'My groups', 'YesNoCancel', 'Question')
            if ($a -eq 'Cancel' -or ($a -eq 'Yes' -and -not (Save-MyGroupsWindow))) { $e.Cancel = $true }
        })
    $w.Add_Closed({ $script:MyGroupsForm = $null })
    Update-MyGroupsNote
    [void]$w.ShowDialog()
}

# Replaces my-groups.txt with the built-in list, after asking and a backup.
function Reset-MyGroups {
    $s = $script:MyGroupsForm
    $builtIn = Get-BuiltInMyGroups
    if (-not $s -or -not $builtIn) { return }
    [void]$s.Grid.CommitEdit(); [void]$s.Grid.CommitEdit()
    $q = "Replace My groups with the list built into the app ($(Get-MyGroupsCount $builtIn) containers)?"
    $q += if (Test-Path -LiteralPath $script:MyGroupsPath) { "`n`nYour list now is kept as my-groups.bak.txt in the same folder." } else { '' }
    if ($s.Dirty) { $q += "`n`nChanges here that aren't saved are lost." }
    if ($script:MsgBox.InvokeReturnAsIs($s.Window, $q, 'My groups', 'YesNo', 'Warning', 'No') -ne 'Yes') { return }
    try {
        $dir = Split-Path -Parent $script:MyGroupsPath
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        if (Test-Path -LiteralPath $script:MyGroupsPath) { Copy-Item -LiteralPath $script:MyGroupsPath -Destination (Join-Path $dir 'my-groups.bak.txt') -Force }
        [IO.File]::WriteAllBytes($script:MyGroupsPath, $builtIn)
    } catch { [void]$script:MsgBox.InvokeReturnAsIs($s.Window, "Couldn't reset My groups: $($_.Exception.Message)", 'My groups', 'OK', 'Error'); return }
    Write-Activity 'My groups: replaced with the built-in list (the old one is my-groups.bak.txt).'
    $s.List.Clear()
    $read = Read-MyGroups
    if ($read) { foreach ($x in $read) { $s.List.Add($x) } }
    $s.Dirty = $false
    $s.View.Refresh()
    Update-MyGroupsNote
    $s.Note.Text = "Reset to the built-in list ($($s.List.Count) containers). Your old list is my-groups.bak.txt."
}

function Remove-MyGroupsSelected {
    $s = $script:MyGroupsForm
    $sel = @($s.Grid.SelectedItems | Where-Object { $_ -is [Dcm.MyGroupEntry] })
    if (-not $sel.Count) { return }
    [void]$s.Grid.CancelEdit()
    foreach ($e in $sel) { [void]$s.List.Remove($e) }
    Set-MyGroupsDirty
}

