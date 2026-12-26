# ---------------------------------------------------------------------------
# Log size limit: Docker's json-file log driver keeps every line a container
# writes, for ever, unless a max-size is set. The app reads Docker's settings
# (docker info, and Docker Desktop's daemon.json) and never changes them.
# DCM_DAEMON_JSON points at another daemon.json (used by the tests).
# ---------------------------------------------------------------------------
$script:LogSizeCheck = $null          # the last answer: @{ Key; State; Driver; Detail; Retry }
$script:LogSizePending = ''      # the machine a check is running for

function Get-DaemonJsonPath {
    if ($env:DCM_DAEMON_JSON) { return $env:DCM_DAEMON_JSON }
    if (-not $env:USERPROFILE) { return '' }
    return (Join-Path $env:USERPROFILE '.docker\daemon.json')
}

# Works out the answer from what docker info said and the daemon.json file.
# State is NoLimit, Limited, OtherDriver or Unknown ("couldn't tell"): only
# NoLimit gives a warning, so anything unclear is Unknown, never a warning.
function Get-LogLimitState([string]$InfoOutput, [int]$ExitCode, [string]$DaemonPath, [string]$Machine) {
    $r = @{ State = 'Unknown'; Driver = ''; Detail = '' }
    if ($Machine) {
        $r.Detail = "Docker on $Machine keeps its settings on that machine, so the app can't read them from here."
        return $r
    }
    if ($ExitCode -ne 0) {
        $r.Detail = "Docker didn't answer, so the app couldn't read its settings."
        return $r
    }
    $parts = ([string]$InfoOutput).Trim() -split '\|', 2
    $driver = ([string]$parts[0]).Trim().Trim('"')
    $os = if ($parts.Count -gt 1) { ([string]$parts[1]).Trim().Trim('"') } else { '' }
    $r.Driver = $driver
    if (-not $driver) { $r.Detail = "Docker didn't say which log driver it uses."; return $r }
    if ($driver -eq 'local') {
        $r.State = 'OtherDriver'
        $r.Detail = 'Docker uses the local log driver, which keeps about 100 MB per container on its own.'
        return $r
    }
    if ($driver -ne 'json-file') {
        $r.State = 'OtherDriver'
        $r.Detail = "Docker sends logs to $driver, not to files Docker keeps."
        return $r
    }
    if ($os -notmatch 'Docker Desktop') {
        $r.Detail = "This isn't Docker Desktop, so its settings file isn't somewhere the app can read."
        return $r
    }
    if (-not $DaemonPath -or -not (Test-Path -LiteralPath $DaemonPath)) {
        $r.Detail = "Docker Desktop's settings file (daemon.json) wasn't found."
        return $r
    }
    try {
        $cfg = [IO.File]::ReadAllText($DaemonPath) | ConvertFrom-Json
    } catch {
        $r.Detail = "Docker Desktop's settings file (daemon.json) couldn't be read: $($_.Exception.Message)"
        return $r
    }
    $opts = if ($cfg) { $cfg.PSObject.Properties['log-opts'] } else { $null }
    $size = if ($opts -and $opts.Value) { $opts.Value.PSObject.Properties['max-size'] } else { $null }
    if ($size -and ([string]$size.Value).Trim()) {
        $r.State = 'Limited'
        $r.Detail = "Each container's log is kept to $(([string]$size.Value).Trim())."
        return $r
    }
    $r.State = 'NoLimit'
    $r.Detail = 'Docker keeps container logs with no size limit.'
    return $r
}

# Services that set their own log size in the compose file (logging: options: max-size:).
function Get-ServicesWithoutLogLimit([hashtable]$Configs) {
    $without = New-Object System.Collections.Generic.List[string]
    if (-not $Configs) { return , $without }
    foreach ($name in @($Configs.Keys | Sort-Object)) {
        $logging = Get-PropValue $Configs[$name] 'logging'
        $driver = [string](Get-PropValue $logging 'driver')
        $size = [string](Get-PropValue (Get-PropValue $logging 'options') 'max-size')
        if ($size.Trim() -or ($driver -and $driver -ne 'json-file')) { continue }
        $without.Add($name)
    }
    return , $without
}

function Get-LogLimitKey { return 'm:' + [string]$script:Settings.Machine }

function Start-LogLimitCheck {
    $key = Get-LogLimitKey
    if ($script:LogSizePending -eq $key) { return }
    $m = Get-Machine
    if ($m) {
        $s = Get-LogLimitState '' 0 '' ([string]$m.Name)
        $s.Key = $key; $s.Retry = $false
        $script:LogSizeCheck = $s
        return
    }
    if (-not $script:DockerExe) {
        $s = Get-LogLimitState '' -1 '' ''
        $s.Key = $key; $s.Retry = $true
        $script:LogSizeCheck = $s
        return
    }
    $script:LogSizePending = $key
    Start-DockerCall -Local -Arguments @('info', '--format', '{{json .LoggingDriver}}|{{json .OperatingSystem}}') -Tag $key -OnDone {
        param($res, $tag)
        $script:LogSizePending = ''
        if ($tag -ne (Get-LogLimitKey)) { return }   # the machine changed while it ran
        $s = Get-LogLimitState ([string]$res.Output) ([int]$res.ExitCode) (Get-DaemonJsonPath) ''
        $s.Key = $tag; $s.Retry = ([int]$res.ExitCode -ne 0)
        $old = $script:LogSizeCheck
        $script:LogSizeCheck = $s
        if ($s.State -eq 'NoLimit' -and -not ($old -and $old.State -eq 'NoLimit')) {
            Write-Activity 'Docker keeps container logs with no size limit, so they can slowly fill the disk. Check explains how to set one.'
        }
        if ($script:CheckForm) { Update-CheckWindow } else { Update-CheckBadge }
    }
}

# The Check window's line for it (or none), from the last answer.
function Get-LogLimitFinding {
    $key = Get-LogLimitKey
    if (-not $script:LogSizeCheck -or $script:LogSizeCheck.Key -ne $key) {
        Start-LogLimitCheck
        if (-not $script:LogSizeCheck -or $script:LogSizeCheck.Key -ne $key) { return $null }
    }
    $s = $script:LogSizeCheck
    $f = New-Object Dcm.Finding
    $f.Line = 0; $f.Service = '(Docker)'; $f.Check = 'Log size'
    switch ($s.State) {
        'NoLimit' {
            $without = Get-ServicesWithoutLogLimit $script:ServiceConfigs
            $total = if ($script:ServiceConfigs) { $script:ServiceConfigs.Count } else { 0 }
            if ($total -and $without.Count -eq 0) {
                $f.Severity = 'Info'
                $f.Message = 'Docker has no log size limit, but every service sets its own (logging: max-size), so nothing to do.'
            } else {
                $f.Severity = 'Warning'
                $who = if ($total) { " ($($without.Count) of $total services don't set their own)" } else { '' }
                $f.Message = "Docker keeps container logs with no size limit$who, so they can slowly fill the disk. Double-click for how to set one."
            }
        }
        'Unknown' {
            $f.Severity = 'Info'
            $f.Message = "Couldn't tell whether Docker has a log size limit. $($s.Detail)"
        }
        default { return $null }
    }
    return $f
}

function Get-LogLimitSteps {
    return @(
        'Docker keeps everything a container writes to its log, for ever, unless it has a size limit. Busy containers can slowly fill the disk.',
        '',
        'To set a limit in Docker Desktop:',
        '1. Open Docker Desktop and go to Settings > Docker Engine.',
        '2. Inside the outer { }, add these two lines (with a comma after the line before them):',
        '     "log-driver": "json-file",',
        '     "log-opts": { "max-size": "10m", "max-file": "3" }',
        '3. Press Apply & restart.',
        '',
        'Each container then keeps at most three 10 MB log files. The limit applies to containers made after the change, so press Recreate (or Apply changes) for the ones already there.',
        'This app only reads Docker''s settings; it never changes them.'
    ) -join "`n"
}

function Show-LogLimitHelp($Owner) {
    if (-not $Owner) { $Owner = $window }
    [void](Show-AppMessage $Owner (Get-LogLimitSteps) 'Container log size limit' 'OK' 'Information')
}

# ---------------------------------------------------------------------------
# Compare with a spreadsheet: lists the differences between the compose file
# and an .xlsx list of containers. The .xlsx is read as a zip of XML (Open XML),
# so Excel isn't needed, and the file is opened read only.
# ---------------------------------------------------------------------------
$script:SheetHeaders = [ordered]@{
    Service       = @('service', 'servicename', 'services', 'name', 'app', 'application', 'container')
    ContainerName = @('containername', 'container_name')
    Image         = @('image', 'dockerimage', 'imagename', 'images')
    Ports         = @('port', 'ports', 'hostport', 'hostports', 'publishedports', 'portmapping', 'portmappings')
}

function ConvertTo-HeaderKey([string]$Text) { return ([string]$Text).ToLowerInvariant() -replace '[\s_\-\.\(\)]', '' }

function Get-SheetColumnIndex([string]$Ref) {
    $letters = ([string]$Ref -replace '[^A-Za-z]', '').ToUpperInvariant()
    $n = 0
    foreach ($ch in $letters.ToCharArray()) { $n = $n * 26 + ([int]$ch - 64) }
    return $n - 1
}

function Read-ZipText($Zip, [string]$Name) {
    $entry = $Zip.GetEntry($Name)
    if (-not $entry) { return $null }
    $sr = New-Object IO.StreamReader($entry.Open())
    try { return $sr.ReadToEnd() } finally { $sr.Dispose() }
}

# Reads every sheet of an .xlsx: a list of @{ Name; Rows }, where Rows is a list
# of @{ Number; Cells } and Cells is a string array indexed by column (A = 0).
function Read-XlsxSheets([string]$Path) {
    Add-Type -AssemblyName System.IO.Compression
    $ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'
    $sheets = New-Object System.Collections.Generic.List[object]
    $fs = [IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')   # it may be open in Excel
    try {
        $zip = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Read)
        try {
            $strings = New-Object System.Collections.Generic.List[string]
            $ssText = Read-ZipText $zip 'xl/sharedStrings.xml'
            if ($ssText) {
                $ssx = New-Object Xml.XmlDocument; $ssx.XmlResolver = $null; $ssx.LoadXml($ssText)
                $m = New-Object Xml.XmlNamespaceManager($ssx.NameTable); $m.AddNamespace('m', $ns)
                foreach ($si in $ssx.SelectNodes('/m:sst/m:si', $m)) {
                    # Rich text comes in runs; phonetic hints (rPh) aren't part of the text.
                    $strings.Add((@($si.SelectNodes('m:t | m:r/m:t', $m) | ForEach-Object { $_.InnerText }) -join ''))
                }
            }
            $wbText = Read-ZipText $zip 'xl/workbook.xml'
            if (-not $wbText) { throw "This isn't an Excel workbook (.xlsx): it has no xl/workbook.xml." }
            $wb = New-Object Xml.XmlDocument; $wb.XmlResolver = $null; $wb.LoadXml($wbText)
            $relsText = Read-ZipText $zip 'xl/_rels/workbook.xml.rels'
            $targets = @{}
            if ($relsText) {
                $rels = New-Object Xml.XmlDocument; $rels.XmlResolver = $null; $rels.LoadXml($relsText)
                foreach ($rel in $rels.DocumentElement.ChildNodes) {
                    if ($rel.LocalName -ne 'Relationship') { continue }
                    $t = [string]$rel.GetAttribute('Target')
                    $t = if ($t.StartsWith('/')) { $t.TrimStart('/') } else { 'xl/' + $t }
                    $targets[[string]$rel.GetAttribute('Id')] = $t
                }
            }
            $rNs = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
            $i = 0
            foreach ($sh in @($wb.GetElementsByTagName('sheet', $ns))) {
                $i++
                $rid = [string]$sh.GetAttribute('id', $rNs)
                $part = if ($rid -and $targets.ContainsKey($rid)) { $targets[$rid] } else { "xl/worksheets/sheet$i.xml" }
                $xmlText = Read-ZipText $zip $part
                if (-not $xmlText) { continue }   # a chart sheet, or a part that isn't there
                $sx = New-Object Xml.XmlDocument; $sx.XmlResolver = $null; $sx.LoadXml($xmlText)
                $m = New-Object Xml.XmlNamespaceManager($sx.NameTable); $m.AddNamespace('m', $ns)
                $rows = New-Object System.Collections.Generic.List[object]
                $rowNo = 0
                foreach ($row in $sx.SelectNodes('/m:worksheet/m:sheetData/m:row', $m)) {
                    $rowNo = if ($row.GetAttribute('r')) { [int]$row.GetAttribute('r') } else { $rowNo + 1 }
                    $cells = @{}
                    $col = -1
                    $max = -1
                    foreach ($c in $row.SelectNodes('m:c', $m)) {
                        $col = if ($c.GetAttribute('r')) { Get-SheetColumnIndex $c.GetAttribute('r') } else { $col + 1 }
                        $type = [string]$c.GetAttribute('t')
                        $v = $c.SelectSingleNode('m:v', $m)
                        $text = switch ($type) {
                            's' { if ($v -and [int]$v.InnerText -lt $strings.Count) { $strings[[int]$v.InnerText] } else { '' } }
                            'inlineStr' { (@($c.SelectNodes('m:is/m:t | m:is/m:r/m:t', $m) | ForEach-Object { $_.InnerText }) -join '') }
                            'b' { if ($v -and $v.InnerText -eq '1') { 'TRUE' } else { 'FALSE' } }
                            default { if ($v) { $v.InnerText } else { '' } }
                        }
                        $cells[$col] = [string]$text
                        if ($col -gt $max) { $max = $col }
                    }
                    $arr = New-Object string[] ($max + 1)
                    foreach ($k in $cells.Keys) { $arr[$k] = $cells[$k] }
                    $rows.Add(@{ Number = $rowNo; Cells = $arr })
                }
                $sheets.Add(@{ Name = [string]$sh.GetAttribute('name'); Rows = $rows })
            }
        } finally { $zip.Dispose() }
    } finally { $fs.Dispose() }
    return , $sheets
}

# Finds the header row (in the first 20 rows) and the columns it names. Several
# blocks side by side (Service, Image, Ports, then Service, Image, Ports again)
# each count. Returns @{ Row; Blocks } or $null.
function Find-SheetHeader($Sheet) {
    $lookup = @{}
    foreach ($field in $script:SheetHeaders.Keys) { foreach ($h in $script:SheetHeaders[$field]) { $lookup[$h] = $field } }
    foreach ($row in @($Sheet.Rows | Select-Object -First 20)) {
        $found = @()
        for ($c = 0; $c -lt $row.Cells.Count; $c++) {
            $key = ConvertTo-HeaderKey $row.Cells[$c]
            if ($key -and $lookup.ContainsKey($key)) { $found += , @($c, $lookup[$key], $key) }
        }
        if (-not $found.Count) { continue }
        # A block starts at each name column. "Container" only counts as the name
        # when the block has no Service/Name column and no Container name column.
        $blocks = New-Object System.Collections.Generic.List[object]
        $cur = $null
        foreach ($f in $found) {
            $col = $f[0]; $field = $f[1]; $key = $f[2]
            $isName = ($field -eq 'Service' -and $key -ne 'container')
            if ($isName -or -not $cur -or $cur.ContainsKey($field)) {
                $cur = @{}
                $blocks.Add($cur)
            }
            $cur[$field] = $col
        }
        foreach ($b in $blocks.ToArray()) {
            if (-not $b.ContainsKey('Service') -and $b.ContainsKey('ContainerName')) { $b['ByContainerName'] = $true }
            if (-not $b.ContainsKey('Service') -and -not $b.ContainsKey('ContainerName')) { [void]$blocks.Remove($b) }
        }
        if ($blocks.Count) { return @{ Row = $row.Number; Blocks = $blocks } }
    }
    return $null
}

# The containers a sheet lists: @{ Name; Image; Ports; ContainerName; Has* ; Row; ByContainerName }.
function Get-SheetEntries($Sheet, $Header) {
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($row in $Sheet.Rows) {
        if ($row.Number -le $Header.Row) { continue }
        foreach ($b in $Header.Blocks) {
            $get = { param($f) if ($b.ContainsKey($f) -and $b[$f] -lt $row.Cells.Count) { ([string]$row.Cells[$b[$f]]).Trim() } else { '' } }
            $name = if ($b.ByContainerName) { & $get 'ContainerName' } else { & $get 'Service' }
            if (-not $name) { continue }
            $list.Add(@{
                    Name = $name; Row = $row.Number; ByContainerName = [bool]$b.ByContainerName
                    Image = (& $get 'Image'); Ports = (& $get 'Ports'); ContainerName = (& $get 'ContainerName')
                    HasImage = $b.ContainsKey('Image'); HasPorts = $b.ContainsKey('Ports'); HasContainerName = $b.ContainsKey('ContainerName')
                })
        }
    }
    return , $list
}

# docker.io/library/nginx and nginx are the same image, and no tag means :latest.
function ConvertTo-ImageKey([string]$Image) {
    $i = ([string]$Image).Trim().ToLowerInvariant()
    if (-not $i) { return '' }
    $i = $i -replace '^(docker\.io|index\.docker\.io|registry-1\.docker\.io)/', ''
    $i = $i -replace '^library/', ''
    if ($i -notmatch '@' -and ($i -split '/')[-1] -notmatch ':') { $i += ':latest' }
    return $i
}

# Compose ports as "published:target" (and "/udp" when not tcp), sorted.
function Get-ComposePortList($Service) {
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($p in @(Get-PropValue $Service 'ports')) {
        if ($null -eq $p) { continue }
        if ($p -is [string]) { $out.Add((ConvertTo-PortKey $p)); continue }
        $pub = [string](Get-PropValue $p 'published')
        $tgt = [string](Get-PropValue $p 'target')
        $proto = [string](Get-PropValue $p 'protocol')
        $suffix = if ($proto -and $proto -ne 'tcp') { "/$proto" } else { '' }
        $out.Add($(if ($pub) { "${pub}:$tgt$suffix" } else { "$tgt$suffix" }))
    }
    return , @($out | Sort-Object)
}

# One port as written in a sheet or compose file: 127.0.0.1:8080:80/tcp -> 8080:80.
function ConvertTo-PortKey([string]$Text) {
    $t = ([string]$Text).Trim().ToLowerInvariant() -replace '\s', ''
    $proto = ''
    if ($t -match '^(.*)/(tcp|udp|sctp)$') { $t = $Matches[1]; if ($Matches[2] -ne 'tcp') { $proto = '/' + $Matches[2] } }
    $bits = @($t -split ':')
    if ($bits.Count -gt 2) { $bits = $bits[-2..-1] }
    return (($bits -join ':') + $proto)
}

function Get-SheetPortList([string]$Text) {
    $t = ([string]$Text).Trim()
    if (-not $t -or $t -match '^(-+|none|n/?a)$') { return , @() }
    return , @(@($t -split '[,;\s]+' | Where-Object { $_ } | ForEach-Object { ConvertTo-PortKey $_ }) | Sort-Object)
}

# Ports match when the lists are the same. A sheet port with no colon (8080)
# is the published port only, so it's compared with the published side, and a
# sheet with no /udp or /tcp anywhere doesn't compare protocols.
function Test-PortsMatch([string[]]$Compose, [string[]]$Sheet) {
    $c = @($Compose); $s = @($Sheet)
    # A sheet that never names a protocol (3389:3389) means the port, whether compose opens it for tcp, udp or both.
    if ($s.Count -and -not @($s | Where-Object { $_ -match '/' }).Count) {
        $c = @($c | ForEach-Object { $_ -replace '/\w+$', '' } | Sort-Object -Unique)
        $s = @($s | Sort-Object -Unique)
    }
    if ($c.Count -ne $s.Count) { return $false }
    if (@($s | Where-Object { $_ -notmatch ':' }).Count) {
        $strip = { param($k) $proto = if ($k -match '(/\w+)$') { $Matches[1] } else { '' }; (($k -replace '/\w+$', '') -split ':')[0] + $proto }
        $c = @($c | ForEach-Object { & $strip $_ } | Sort-Object)
        $s = @($s | ForEach-Object { if ($_ -match ':') { & $strip $_ } else { $_ } } | Sort-Object)
    }
    return (($c -join ',') -eq ($s -join ','))
}

# The differences: a list of @{ Kind; Service; What; Compose; Sheet; Row }.
function Compare-SheetWithCompose([hashtable]$Configs, [object[]]$Entries) {
    $diffs = New-Object System.Collections.Generic.List[object]
    $add = { param($Kind, $Svc, $What, $InCompose, $InSheet, $Row) $diffs.Add([pscustomobject]@{ Kind = $Kind; Service = $Svc; What = $What; Compose = $InCompose; Sheet = $InSheet; Row = $Row }) }
    $byName = @{}; $byContainer = @{}
    foreach ($n in $Configs.Keys) {
        $byName[$n.ToLowerInvariant()] = $n
        $cn = [string](Get-PropValue $Configs[$n] 'container_name')
        if ($cn) { $byContainer[$cn.ToLowerInvariant()] = $n }
    }
    $matched = @{}
    foreach ($e in $Entries) {
        $k = $e.Name.ToLowerInvariant()
        $svcName = if ($e.ByContainerName) {
            if ($byContainer.ContainsKey($k)) { $byContainer[$k] } elseif ($byName.ContainsKey($k)) { $byName[$k] } else { $null }
        } else {
            if ($byName.ContainsKey($k)) { $byName[$k] } elseif ($byContainer.ContainsKey($k)) { $byContainer[$k] } else { $null }
        }
        if (-not $svcName) { & $add 'Only in the sheet' $e.Name '' '' 'listed in the sheet' $e.Row; continue }
        if ($matched.ContainsKey($svcName)) { & $add 'In the sheet twice' $svcName '' '' "also on row $($matched[$svcName])" $e.Row; continue }
        $matched[$svcName] = $e.Row
        $svc = $Configs[$svcName]
        if ($e.HasImage -and $e.Image -and $e.Image -notmatch '^-+$') {
            $ci = [string](Get-PropValue $svc 'image')
            if ((ConvertTo-ImageKey $ci) -ne (ConvertTo-ImageKey $e.Image)) {
                & $add 'Different' $svcName 'image' $(if ($ci) { $ci } else { '(none)' }) $e.Image $e.Row
            }
        }
        if ($e.HasPorts -and $e.Ports) {
            $cp = Get-ComposePortList $svc
            $sp = Get-SheetPortList $e.Ports
            if (-not (Test-PortsMatch $cp $sp)) {
                & $add 'Different' $svcName 'ports' $(if ($cp.Count) { $cp -join ', ' } else { '(none)' }) $e.Ports $e.Row
            }
        }
        if ($e.HasContainerName -and $e.ContainerName -and -not $e.ByContainerName) {
            $cn = [string](Get-PropValue $svc 'container_name')
            if ($cn -ne $e.ContainerName) {
                & $add 'Different' $svcName 'container_name' $(if ($cn) { $cn } else { '(none)' }) $e.ContainerName $e.Row
            }
        }
    }
    foreach ($n in @($Configs.Keys | Sort-Object)) {
        if (-not $matched.ContainsKey($n)) { & $add 'Only in compose' $n '' 'in the compose file' '' 0 }
    }
    return , $diffs
}

# Reads the sheet and compares it: @{ Sheet; HeaderRow; Columns; Entries; Diffs } or throws a plain message.
function Invoke-SheetCompare([string]$Path, [hashtable]$Configs) {
    $sheets = Read-XlsxSheets $Path
    foreach ($s in $sheets) {
        $h = Find-SheetHeader $s
        if (-not $h) { continue }
        $entries = Get-SheetEntries $s $h
        $cols = @($script:SheetHeaders.Keys | Where-Object { $f = $_; @($h.Blocks | Where-Object { $_.ContainsKey($f) }).Count })
        return @{ Sheet = $s.Name; HeaderRow = $h.Row; Columns = $cols; Blocks = $h.Blocks.Count; Entries = $entries; Diffs = (Compare-SheetWithCompose $Configs $entries.ToArray()) }
    }
    throw "No sheet in this file has a header row the app understands. Give the list a row of column names such as Service, Image, Ports and Container name (see Help > Check, Disk and updates)."
}

$sheetXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Compare with a spreadsheet" Width="1000" Height="600" MinWidth="640" MinHeight="320" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED--></Window.Resources>
    <DockPanel Margin="12">
        <Grid DockPanel.Dock="Top" Margin="0,0,0,8">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <StackPanel>
                <TextBlock x:Name="TxtSheetTitle" FontSize="15" FontWeight="SemiBold"/>
                <TextBlock x:Name="TxtSheetFile" Foreground="{StaticResource SoftInk}" FontSize="12" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
            </StackPanel>
            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Bottom">
                <Button x:Name="BtnSheetPick" Content="Other sheet..." Tag="&#xE8E5;" Style="{StaticResource Btn}" ToolTip="Pick another .xlsx file to compare with"/>
                <Button x:Name="BtnSheetAgain" Content="Compare again" Tag="&#xE72C;" Style="{StaticResource Btn}" ToolTip="Read the sheet and the compose file again (F5)"/>
                <Button x:Name="BtnSheetCopy" Content="Copy" Tag="&#xE8C8;" Style="{StaticResource Btn}" Margin="0" ToolTip="Copy the selected lines (or all of them) as text"/>
            </StackPanel>
        </Grid>
        <TextBlock x:Name="TxtSheetNote" DockPanel.Dock="Bottom" Foreground="{StaticResource SoftInk}" Margin="2,6,0,0" TextWrapping="Wrap"/>
        <Border Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1" CornerRadius="8" Padding="2">
            <Grid>
                <DataGrid x:Name="GridSheet" AutoGenerateColumns="False" IsReadOnly="True" HeadersVisibility="Column"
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
                        <DataGridTextColumn Header="Difference" Binding="{Binding Kind}" Width="140"/>
                        <DataGridTextColumn Header="Service" Binding="{Binding Service}" Width="170"/>
                        <DataGridTextColumn Header="What" Binding="{Binding What}" Width="110"/>
                        <DataGridTextColumn Header="Compose file" Binding="{Binding Compose}" Width="*"/>
                        <DataGridTextColumn Header="Sheet" Binding="{Binding Sheet}" Width="*"/>
                        <DataGridTextColumn Header="Row" Binding="{Binding RowText}" SortMemberPath="Row" Width="60"/>
                    </DataGrid.Columns>
                </DataGrid>
                <TextBlock x:Name="TxtSheetEmpty" HorizontalAlignment="Center" VerticalAlignment="Center" Foreground="{StaticResource SoftInk}"
                           FontSize="14" Visibility="Collapsed" TextWrapping="Wrap" TextAlignment="Center" Margin="20"/>
            </Grid>
        </Border>
    </DockPanel>
</Window>
'@

function Select-CompareSheet($Owner) {
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = 'Pick a spreadsheet (.xlsx) that lists your containers'
    $dlg.Filter = 'Excel workbook (*.xlsx)|*.xlsx'
    $start = if ($script:CompareSheet) { Split-Path -Parent $script:CompareSheet } else { $script:ComposeDir }
    if ($start -and (Test-Path -LiteralPath $start)) { $dlg.InitialDirectory = $start }
    if (-not $dlg.ShowDialog($Owner)) { return $null }
    return $dlg.FileName
}

function Update-SheetWindow {
    $c = $script:SheetForm
    if (-not $c) { return }
    $c.File.Text = '{0}   ·   compared with {1}   ·   {2}' -f $c.Path, $(if ($script:ComposePath) { $script:ComposePath } else { '(no compose file)' }), (Get-Date).ToString('HH:mm:ss')
    $c.Grid.ItemsSource = $null
    try {
        if (-not $script:ServiceConfigs -or -not $script:ServiceConfigs.Count) { throw "The compose file hasn't been read yet. Wait for the list to fill, then press Compare again." }
        $r = Invoke-SheetCompare $c.Path $script:ServiceConfigs
    } catch {
        $c.Title.Text = "Couldn't compare"
        $c.Empty.Text = $_.Exception.Message
        $c.Empty.Visibility = 'Visible'
        $c.Note.Text = ''
        Write-Activity "Compare with sheet: $($_.Exception.Message)"
        return
    }
    $items = @($r.Diffs | ForEach-Object { $_ | Add-Member -NotePropertyName RowText -NotePropertyValue $(if ($_.Row) { [string]$_.Row } else { '' }) -PassThru })
    $c.Title.Text = if ($items.Count) { '{0} difference(s) between the compose file and the sheet' -f $items.Count } else { 'The compose file and the sheet match' }
    $names = @{ Service = 'Service'; ContainerName = 'Container name'; Image = 'Image'; Ports = 'Ports' }
    $colText = (@($r.Columns | ForEach-Object { $names[$_] }) -join ', ')
    $blocks = if ($r.Blocks -gt 1) { " in $($r.Blocks) blocks side by side" } else { '' }
    $c.Note.Text = "Sheet '$($r.Sheet)': header on row $($r.HeaderRow), $($r.Entries.Count) containers listed. Columns used: $colText$blocks. The file is only read, never changed."
    $c.Grid.ItemsSource = $items
    $c.Empty.Text = 'Every service in the compose file is in the sheet, with the same details.'
    $c.Empty.Visibility = if ($items.Count) { 'Collapsed' } else { 'Visible' }
    Write-Activity ("Compared the compose file with {0}: {1} difference(s)." -f [IO.Path]::GetFileName($c.Path), $items.Count)
}

function Show-SheetCompare {
    if (-not $script:ComposePath) { Set-Status 'Pick a compose file first.'; return }
    $owner = if ($script:CheckForm) { $script:CheckForm.Window } else { $window }
    $path = Select-CompareSheet $owner
    if (-not $path) { return }
    $script:CompareSheet = $path
    if ($script:SheetForm) { $script:SheetForm.Path = $path; $script:SheetForm.Window.Activate() | Out-Null; Update-SheetWindow; return }
    $w = New-XamlObject $sheetXaml
    $w.Owner = $window
    if ($window.Icon) { $w.Icon = $window.Icon }
    $script:SheetForm = @{
        Window = $w; Path = $path
        Title = $w.FindName('TxtSheetTitle'); File = $w.FindName('TxtSheetFile'); Grid = $w.FindName('GridSheet')
        Empty = $w.FindName('TxtSheetEmpty'); Note = $w.FindName('TxtSheetNote')
    }
    $w.FindName('BtnSheetAgain').Add_Click({ Update-SheetWindow })
    $w.FindName('BtnSheetPick').Add_Click({
            $p = Select-CompareSheet $script:SheetForm.Window
            if ($p) { $script:CompareSheet = $p; $script:SheetForm.Path = $p; Update-SheetWindow }
        })
    $w.FindName('BtnSheetCopy').Add_Click({
            $items = @($script:SheetForm.Grid.SelectedItems)
            if (-not $items.Count) { $items = @($script:SheetForm.Grid.ItemsSource) }
            $text = ($items | ForEach-Object { "{0}`t{1}`t{2}`t{3}`t{4}`t{5}" -f $_.Kind, $_.Service, $_.What, $_.Compose, $_.Sheet, $_.RowText }) -join "`r`n"
            if ($text) { [Windows.Clipboard]::SetText($text) }
        })
    $w.Add_KeyDown({
            param($src, $e)
            if ($e.Key -eq 'Escape') { $src.Close() }
            elseif ($e.Key -eq 'F5') { Update-SheetWindow; $e.Handled = $true }
        })
    $w.Add_Closed({ $script:SheetForm = $null })
    $w.Show()
    Update-SheetWindow
}
