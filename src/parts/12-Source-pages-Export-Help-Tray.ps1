# ---------------------------------------------------------------------------
# Source pages: a container's project page (GitHub, GitLab, Docker Hub).
# Found from, in order: a <prefix>.source label, your own list (a text file in
# the settings folder, kept on this PC only), the image's own
# org.opencontainers.image.source label, then a guess from the image name.
# ---------------------------------------------------------------------------
$script:SourcesPath = Join-Path $script:SettingsDir 'source-links.txt'
$script:SourceList = $null
$script:SourceCache = @{}   # machine|image -> the image's own source label ('' when it has none)

function ConvertTo-SourceKey([string]$Text) { return ([string]$Text).ToLowerInvariant() -replace '[^a-z0-9]', '' }

# https://github.com/linuxserver/docker-firefox -> firefox
function Get-SourceUrlKey([string]$Url) {
    $m = [regex]::Match($Url, '^https?://(?:www\.)?(?:github\.com|gitlab\.com)/[^/]+/([^/?#]+)')
    if (-not $m.Success) { return '' }
    return ConvertTo-SourceKey ($m.Groups[1].Value -replace '^docker-', '' -replace '\.git$', '')
}

# Reads the list again only when the file has changed.
function Read-SourceList {
    $p = $script:SourcesPath
    if (-not (Test-Path -LiteralPath $p)) { $script:SourceList = @{ Stamp = $null; Map = @{} }; return }
    $stamp = (Get-Item -LiteralPath $p).LastWriteTimeUtc
    if ($script:SourceList -and $script:SourceList.Stamp -eq $stamp) { return }
    $map = @{}
    foreach ($line in [IO.File]::ReadAllLines($p)) {
        $t = $line.Trim()
        if (-not $t -or $t.StartsWith('#')) { continue }
        $m = [regex]::Match($t, '^(.*?)[\s=|,;]*(https?://\S+)\s*$')
        if (-not $m.Success) { continue }
        $url = $m.Groups[2].Value
        foreach ($k in @((ConvertTo-SourceKey $m.Groups[1].Value), (Get-SourceUrlKey $url))) {
            if ($k -and -not $map.ContainsKey($k)) { $map[$k] = $url }
        }
    }
    $script:SourceList = @{ Stamp = $stamp; Map = $map }
}

# The words a list entry is matched against: the image's name and the service's name.
function Get-SourceKeys([Dcm.Row]$Row) {
    $keys = New-Object System.Collections.ArrayList
    $parts = Get-ImageParts $Row.Image
    if ($parts) { [void]$keys.Add((ConvertTo-SourceKey ((($parts.Repo -split '/')[-1]) -replace '^docker-', ''))) }
    [void]$keys.Add((ConvertTo-SourceKey $Row.Service))
    [void]$keys.Add((ConvertTo-SourceKey $Row.ContainerName))
    return @($keys | Where-Object { $_ } | Select-Object -Unique)
}

function Get-GuessedSource([string]$Image) {
    $p = Get-ImageParts $Image
    if (-not $p) { return '' }
    $repo = $p.Repo
    $parts = $repo -split '/'
    $name = $parts[-1]
    if ($p.Registry -eq 'ghcr.io' -and $parts.Count -ge 2) { return "https://github.com/$($parts[0])/$($parts[1])" }
    if ($p.Registry -eq 'registry.gitlab.com' -and $parts.Count -ge 2) { return "https://gitlab.com/$($parts[0])/$($parts[1])" }
    if (($p.Registry -eq 'lscr.io' -or $p.Registry -eq 'docker.io') -and $parts[0] -eq 'linuxserver') { return "https://github.com/linuxserver/docker-$name" }
    if ($p.Registry -eq 'docker.io') {
        if ($parts[0] -eq 'library') { return "https://hub.docker.com/_/$name" }
        return "https://hub.docker.com/r/$repo"
    }
    return ''
}

# The page found without asking Docker: the label, then your list, then what an
# earlier lookup of the image found. Url is '' when the label says none.
function Get-SourcePage([Dcm.Row]$Row) {
    $label = ([string]$Row.SourceLabel).Trim()
    if ($label -eq 'none') { return @{ Url = ''; From = "the $($script:Settings.LabelPrefix).source label" } }
    if ($label -match '^https?://') { return @{ Url = $label; From = "the $($script:Settings.LabelPrefix).source label" } }
    Read-SourceList
    foreach ($k in (Get-SourceKeys $Row)) {
        if ($script:SourceList.Map.ContainsKey($k)) { return @{ Url = $script:SourceList.Map[$k]; From = 'your source links list' } }
    }
    $ck = (Get-MachineName) + '|' + $Row.Image
    if ($script:SourceCache.ContainsKey($ck) -and $script:SourceCache[$ck]) { return @{ Url = $script:SourceCache[$ck]; From = "the image's own label" } }
    return $null
}

# What the Source page button and menu item will open, for their tooltips.
function Get-SourceHint([Dcm.Row]$Row) {
    if (-not $Row) { return 'Open the selected container''s project page (GitHub, GitLab or Docker Hub)' }
    $s = Get-SourcePage $Row
    if ($s -and -not $s.Url) { return "Hidden by the $($script:Settings.LabelPrefix).source label" }
    if ($s) { return "Opens $($s.Url)" }
    $ck = (Get-MachineName) + '|' + $Row.Image
    $guess = Get-GuessedSource $Row.Image
    if ($script:SourceCache.ContainsKey($ck)) { if ($guess) { return "Opens $guess" } else { return 'No source page known for this image' } }
    if ($guess) { return "Asks Docker for the image's own source page first, otherwise opens $guess" }
    return 'Asks Docker for the image''s own source page'
}

function Open-SourceUrl([string]$Url, [Dcm.Row]$Row, [string]$From) {
    Write-Activity "Source page of $($Row.Service): $Url (from $From)"
    try { Start-Process -FilePath $Url } catch { Set-Status "Couldn't open $Url" }
}

function Open-SourcePage([Dcm.Row]$Row) {
    if (-not $Row) { return }
    $s = Get-SourcePage $Row
    if ($s -and -not $s.Url) { Set-Status "The $($script:Settings.LabelPrefix).source label hides the source page of $($Row.Service)."; return }
    if ($s) { Open-SourceUrl $s.Url $Row $s.From; return }
    # Most images name their source in a label of their own; ask Docker before guessing.
    $ck = (Get-MachineName) + '|' + $Row.Image
    if ($script:SourceCache.ContainsKey($ck) -or -not $Row.Image -or -not (Test-DockerReady)) { Complete-SourceLookup $null $Row; return }
    Set-Status "Looking up the source page of $($Row.Service)..."
    Start-DockerCall -Arguments @('image', 'inspect', '--format', '{{index .Config.Labels "org.opencontainers.image.source"}}', $Row.Image) -Tag $Row -OnDone { param($res, $row) Complete-SourceLookup $res $row }
}

function Complete-SourceLookup($Res, [Dcm.Row]$Row) {
    $row = $Row
    if (-not $row) { return }
    Set-Status ''
    $url = ''
    if ($Res -and $Res.ExitCode -eq 0) {
        $url = ((([string]$Res.Output).Trim() -split "`r?`n")[0]).Trim() -replace '\.git$', ''
        if ($url -notmatch '^https?://') { $url = '' }
        # Remember the answer (also "none"), so the image is asked about once.
        $script:SourceCache[(Get-MachineName) + '|' + $row.Image] = $url
    }
    if ($url) { Open-SourceUrl $url $row "the image's own label"; return }
    $guess = Get-GuessedSource $row.Image
    if ($guess) { Open-SourceUrl $guess $row 'a guess from the image name'; return }
    Set-Status "No source page found for $($row.Service). Add it to your source links (right-click > Edit source links)."
}

function Edit-SourceList {
    $p = $script:SourcesPath
    if (-not (Test-Path -LiteralPath $p)) {
        if (-not (Test-Path -LiteralPath $script:SettingsDir)) { New-Item -ItemType Directory -Path $script:SettingsDir -Force | Out-Null }
        $text = @(
            '# Source links for Docker Container Manager. This file stays on this PC.',
            '# One page per line: a name, a | and the page''s address, for example:',
            '#   Sonarr | https://github.com/Sonarr/Sonarr',
            '# The name (or the project name in a GitHub or GitLab address) is matched to the image, service or container name.',
            '# Capitals, spaces, dashes, dots and underscores don''t matter. Lines starting with # are ignored.',
            '') -join "`r`n"
        [IO.File]::WriteAllText($p, $text, (New-Object Text.UTF8Encoding $false))
    }
    Open-InEditor $p
}

# ---------------------------------------------------------------------------
# Export: the list as a web page (one HTML file, no other files needed).
# ---------------------------------------------------------------------------
function ConvertTo-HtmlText([string]$Text) { return [Net.WebUtility]::HtmlEncode([string]$Text) }

# Web pages on another machine are on that machine, not on this PC.
function Get-ShownUrl([string]$Url) {
    $m = Get-Machine
    if ($m -and $Url) { return ($Url -replace '^(?i)(https?://)(localhost|127\.0\.0\.1)(?=[:/]|$)', ('${1}' + (Get-MachineHost $m))) }
    return $Url
}

# A cached icon as a data: address, so the page needs no other files.
function Get-IconDataUri([Dcm.Row]$Row) {
    $p = [string]$Row.IconKey
    if (-not $p -or -not (Test-Path -LiteralPath $p -PathType Leaf)) { return '' }
    try {
        $f = Get-Item -LiteralPath $p
        if ($f.Length -gt 300kb) { return '' }
        $type = switch -Regex ($f.Extension.ToLowerInvariant()) { '\.jpe?g' { 'image/jpeg' } '\.gif' { 'image/gif' } '\.ico' { 'image/x-icon' } '\.bmp' { 'image/bmp' } default { 'image/png' } }
        return "data:$type;base64," + [Convert]::ToBase64String([IO.File]::ReadAllBytes($p))
    } catch { return '' }   # best effort: the page just shows no icon for this one
}

function New-ExportHtml([object[]]$Rows, [string]$Scope) {
    $rows = @($Rows)
    $running = @($rows | Where-Object IsRunning).Count
    $problems = @($rows | Where-Object Problem).Count
    $changed = @($rows | Where-Object Changed).Count
    $updates = @($rows | Where-Object UpdateAvailable).Count
    $title = if ($script:ProjectName) { "$script:ProjectName - Docker containers" } else { 'Docker containers' }
    $sb = New-Object Text.StringBuilder
    $add = { param($s) [void]$sb.Append($s) }
    & $add @'
<!DOCTYPE html>
<html lang="en" class="%THEME%">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
'@
    & $add "<title>$(ConvertTo-HtmlText $title)</title>`n"
    & $add @'
<style>
/* The app's theme picks the colours: html.light, html.dark, or html.auto (follows the browser).
   The switch at the top (a checkbox, no scripts) shows the other one. */
.page, html.dark .flip:checked ~ .page { --page:#f4f6f9; --card:#ffffff; --ink:#1b2430; --soft:#5d6b7c; --edge:#dde3ea; --accent:#1a73d9; --ok:#2da44e; --bad:#cf222e; --off:#97a3b3; --warn:#b07a00; }
html.dark .page, html.light .flip:checked ~ .page, html.auto .flip:checked ~ .page { --page:#161b22; --card:#1f2630; --ink:#e6edf3; --soft:#9aa7b4; --edge:#30363d; --accent:#4c9bea; --ok:#3fb950; --bad:#f85149; --off:#6e7681; --warn:#e3b341; }
@media (prefers-color-scheme: dark) { html.auto .page { --page:#161b22; --card:#1f2630; --ink:#e6edf3; --soft:#9aa7b4; --edge:#30363d; --accent:#4c9bea; --ok:#3fb950; --bad:#f85149; --off:#6e7681; --warn:#e3b341; } html.auto .flip:checked ~ .page { --page:#f4f6f9; --card:#ffffff; --ink:#1b2430; --soft:#5d6b7c; --edge:#dde3ea; --accent:#1a73d9; --ok:#2da44e; --bad:#cf222e; --off:#97a3b3; --warn:#b07a00; } }
* { box-sizing: border-box; }
body { margin: 0; font: 14px/1.45 "Segoe UI", system-ui, sans-serif; }
.page { min-height: 100vh; padding: 24px; background: var(--page); color: var(--ink); }
.flip { position: absolute; opacity: 0; pointer-events: none; }
.flipper { position: absolute; top: 14px; right: 16px; background: rgba(255,255,255,.16); color: #fff; border: 1px solid rgba(255,255,255,.55); border-radius: 16px; padding: 5px 14px; font-size: 13px; font-weight: 600; cursor: pointer; user-select: none; }
.flipper:hover { background: rgba(255,255,255,.28); }
.flip:focus-visible ~ .page .flipper { outline: 2px solid var(--accent); }
header { position: relative; background: linear-gradient(90deg, #12325a, #1e5fa8); color: #fff; border-radius: 10px; padding: 18px 170px 18px 22px; margin-bottom: 16px; }
header h1 { margin: 0 0 4px; font-size: 22px; font-weight: 600; }
header p { margin: 0; color: #cfe0f5; overflow-wrap: anywhere; }
.chips { display: flex; flex-wrap: wrap; gap: 8px; margin: 0 0 16px; }
.chip { background: var(--card); border: 1px solid var(--edge); border-radius: 8px; padding: 8px 14px; }
.chip b { font-size: 18px; display: block; }
section { background: var(--card); border: 1px solid var(--edge); border-radius: 10px; padding: 14px 16px; margin-bottom: 14px; }
h2 { margin: 0 0 8px; font-size: 16px; display: flex; align-items: center; gap: 8px; }
h2 .bar { width: 5px; height: 18px; border-radius: 3px; }
h2 small { color: var(--soft); font-weight: 400; }
.wrap { overflow-x: auto; }
table { width: 100%; border-collapse: collapse; table-layout: fixed; min-width: 900px; }
th:nth-child(1) { width: 24px; } th:nth-child(2) { width: 20%; } th:nth-child(3) { width: 10%; } th:nth-child(4) { width: 11%; }
th:nth-child(5) { width: 8%; } th:nth-child(6) { width: 17%; } th:nth-child(7) { width: 19%; }
td { overflow-wrap: anywhere; }
th { text-align: left; color: var(--soft); font-weight: 600; border-bottom: 1px solid var(--edge); padding: 6px 8px; white-space: nowrap; }
td { padding: 6px 8px; border-bottom: 1px solid var(--edge); vertical-align: top; }
tr:last-child td { border-bottom: none; }
.dot { display: inline-block; width: 10px; height: 10px; border-radius: 50%; background: var(--off); }
.dot.ok { background: var(--ok); } .dot.bad { background: var(--bad); }
.st.ok { color: var(--ok); } .st.bad { color: var(--bad); } .st.off { color: var(--soft); }
.name { font-weight: 600; } .desc, .soft { color: var(--soft); font-size: 12px; }
.ico { width: 20px; height: 20px; vertical-align: middle; margin-right: 6px; object-fit: contain; }
.note { color: var(--warn); }
a { color: var(--accent); text-decoration: none; } a:hover { text-decoration: underline; }
footer { color: var(--soft); font-size: 12px; margin-top: 18px; }
@media print {
  .page { --page:#ffffff !important; --card:#ffffff !important; --ink:#000000 !important; --soft:#444444 !important; --edge:#cccccc !important; --accent:#1a73d9 !important; --ok:#2da44e !important; --bad:#cf222e !important; --off:#97a3b3 !important; --warn:#b07a00 !important; padding: 0; }
  body { font-size: 11px; }
  .flipper { display: none; }
  header, .dot, h2 .bar { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
  section { break-inside: avoid; }
  a { color: inherit; }
}
</style>
</head>
<body>
<input type="checkbox" id="flip" class="flip" aria-label="Switch between light and dark">
<div class="page">
'@
    $machine = Get-MachineName
    $where = if ($script:ComposePath) { Get-ComposeDisplay } else { '' }
    $project = if ($script:ProjectName) { "project $script:ProjectName &middot; " } else { '' }
    & $add ("<header><label for=""flip"" class=""flipper"" title=""Switch between light and dark"">&#9680; Light / dark</label><h1>{0}</h1><p>{1}</p><p>Containers on {2} &middot; {3}{4} containers{5} &middot; exported {6} by {7} v{8}</p></header>`n" -f (ConvertTo-HtmlText $title), (ConvertTo-HtmlText $where), (ConvertTo-HtmlText $machine), $project, $rows.Count, $(if ($Scope) { ' (' + (ConvertTo-HtmlText $Scope) + ')' } else { '' }), (ConvertTo-HtmlText ((Get-Date).ToString('d MMMM yyyy HH:mm'))), (ConvertTo-HtmlText $script:AppName), $script:AppVersion)
    & $add '<div class="chips">'
    foreach ($c in @(@('Running', $running), @('Stopped', ($rows.Count - $running)), @('Need a look', $problems), @('Changed', $changed), @('Newer image', $updates))) {
        & $add ('<div class="chip"><b>{0}</b>{1}</div>' -f $c[1], (ConvertTo-HtmlText $c[0]))
    }
    & $add "</div>`n"
    foreach ($g in @($rows | Group-Object { $_.GroupSort } | Sort-Object Name)) {
        $items = @($g.Group | Sort-Object Service)
        $gname = $items[0].Group
        $up = @($items | Where-Object IsRunning).Count
        & $add ("<section><h2><span class=""bar"" style=""background:{0}""></span>{1} <small>{2} of {3} running</small></h2>`n" -f (ConvertTo-HtmlText $items[0].GroupColor), (ConvertTo-HtmlText $gname), $up, $items.Count)
        & $add "<div class=""wrap""><table><thead><tr><th></th><th>Container</th><th>State</th><th>Since</th><th>Web page</th><th>Image</th><th>Source</th><th>Note</th></tr></thead><tbody>`n"
        foreach ($r in $items) {
            $dot = if ($r.Problem) { 'bad' } elseif ($r.IsRunning) { 'ok' } else { '' }
            $st = if ($dot) { $dot } else { 'off' }
            $icon = Get-IconDataUri $r
            $img = if ($icon) { "<img class=""ico"" alt="""" src=""$icon"">" } else { '' }
            $desc = if ($r.Description) { "<div class=""desc"">$(ConvertTo-HtmlText $r.Description)</div>" } else { '' }
            $url = Get-ShownUrl $r.Url
            $web = if ($url -match '^https?://') { "<a href=""$(ConvertTo-HtmlText $url)"">$(ConvertTo-HtmlText $(if ($r.Ports) { $r.Ports } else { 'open' }))</a>" } else { "<span class=""soft"">$(ConvertTo-HtmlText $r.Ports)</span>" }
            $src = Get-SourcePage $r
            $srcUrl = if ($src) { $src.Url } else { Get-GuessedSource $r.Image }
            $srcCell = if ($srcUrl) { "<a href=""$(ConvertTo-HtmlText $srcUrl)"">$(ConvertTo-HtmlText (($srcUrl -replace '^https?://(www\.)?', '') -replace '/$', ''))</a>" } else { '' }
            & $add ("<tr><td><span class=""dot {0}""></span></td><td>{1}<span class=""name"">{2}</span>{3}</td><td class=""st {4}"">{5}</td><td>{6}</td><td>{7}</td><td>{8}</td><td>{9}</td><td class=""note"">{10}</td></tr>`n" -f $dot, $img, (ConvertTo-HtmlText $r.Service), $desc, $st, (ConvertTo-HtmlText $r.StateText), (ConvertTo-HtmlText $r.Since), $web, (ConvertTo-HtmlText $r.Image), $srcCell, (ConvertTo-HtmlText $r.Note))
        }
        & $add "</tbody></table></div></section>`n"
    }
    & $add ("<footer>Made with {0} v{1}</footer>`n</div>`n</body>`n</html>`n" -f (ConvertTo-HtmlText $script:AppName), $script:AppVersion)
    # The theme setting, not the colours loaded at start, so a theme just changed in Settings is used.
    $mode = switch ([string]$script:Settings.Theme) { 'Light' { 'light' } 'Dark' { 'dark' } default { 'auto' } }
    return $sb.ToString().Replace('%THEME%', $mode)
}

function Export-List {
    if (-not $script:Rows.Count) { Set-Status 'There is nothing in the list to export yet.'; return }
    # The rows the list shows now (group, state filter and search), or all of them.
    $shown = @($script:View | Where-Object { $_ -is [Dcm.Row] })
    $rows = @($script:Rows)
    $scope = ''
    if ($shown.Count -and $shown.Count -lt $rows.Count) {
        $q = "Export only the $($shown.Count) container(s) the list shows now?`n`nYes: only those (the group, filter and search you picked).`nNo: all $($rows.Count) containers."
        $a = $script:MsgBox.InvokeReturnAsIs($window, $q, 'Export', 'YesNoCancel', 'Question')
        if ($a -eq 'Cancel') { return }
        if ($a -eq 'Yes') { $rows = $shown; $scope = 'the ones shown' }
    }
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Title = 'Export the list as a web page'
    $dlg.Filter = 'Web page (*.html)|*.html'
    $base = if ($script:ProjectName) { $script:ProjectName } else { 'containers' }
    $dlg.FileName = ('{0} containers {1}.html' -f $base, (Get-Date).ToString('yyyy-MM-dd')) -replace '[\\/:*?"<>|]', '-'
    $dlg.InitialDirectory = [Environment]::GetFolderPath('MyDocuments')
    if (-not $dlg.ShowDialog($window)) { return }
    try { [IO.File]::WriteAllText($dlg.FileName, (New-ExportHtml $rows $scope), (New-Object Text.UTF8Encoding $false)) }
    catch { [void]$script:MsgBox.InvokeReturnAsIs($window, "Couldn't save the file: $($_.Exception.Message)", $script:AppName, 'OK', 'Error'); return }
    Write-Activity "Exported $($rows.Count) container(s) to $($dlg.FileName)"
    if ($script:MsgBox.InvokeReturnAsIs($window, "Saved $($dlg.FileName)`n`nOpen it in your browser now?", 'Export', 'YesNo', 'Question') -eq 'Yes') {
        try { Start-Process -FilePath $dlg.FileName } catch { Set-Status "Couldn't open $($dlg.FileName)" }
    }
}

# ---------------------------------------------------------------------------
# Help window (Help button or F1): topics on the left, the text on the right.
# A line starting with "- " is a bullet; "## " starts a small heading.
# ---------------------------------------------------------------------------
$script:HelpTopics = [ordered]@{
    'Getting started' = @(
        'Docker Container Manager runs the containers in a Docker Compose file (docker-compose.yml) and shows how each one is doing.',
        '- Press Compose file... and pick your docker-compose.yml. Next time the app opens the same file.',
        '- Pick a group on the left, or All containers.',
        '- Select one or more containers (Ctrl+click, Shift+click or Ctrl+A) and use the buttons above the list.',
        'Everything the app does is a normal docker command, listed with what Docker said in the Activity log at the bottom.',
        'To try it out safely, open docs\demo\docker-compose.yml from the app''s folder and press Start all.'
    )
    'The lists at the top' = @(
        '## Containers on',
        'Which computer''s Docker the app shows and controls: This PC, or another machine (a Linux laptop, a VM, a Synology NAS) reached over SSH. Machines... in this list adds or changes them.',
        '## Compose file',
        'The compose file on this PC that the app reads (the one in bold). Each machine remembers the file you last used with it.',
        'Other compose file... at the end of the list picks a file anywhere on this PC (like the Compose file... button). Right-click any other entry for Remove from list; the file itself is never touched. The file that''s open can''t be removed until you switch to another one.',
        'With another machine picked, the box reads Send from: that machine runs its own copy of the file, and the file here is the master copy. Send copies it across.',
        '## Variables from',
        'The box next to the compose file says where its ${...} variables come from, such as .env, .env on NAS, or Env_Windows (master folder). Click it to open that file, as the .env button does.'
    )
    'Groups and labels' = @(
        'Groups come from labels in the compose file, so they travel with the file:',
        '- home.group: the group a container is listed under. Without it, it''s under Ungrouped.',
        '- home.url: its web page (home.url=none hides the link). Without it, the first published port is used.',
        '- home.description: the tooltip in the list.',
        '- home.icon and home.color: its icon, and its group''s colour.',
        '- home.source: its source page (GitHub, GitLab and so on).',
        'The home part can be changed in Settings. Adding or changing a label marks the container Changed until you press Apply changes.'
    )
    'The list and cards' = @(
        'Each container shows a dot for its state, its name and icon, the state, how long it''s been up or down, its web page, its image and a note when something needs doing (for example Changed, or a newer image).',
        '- Cards (or Ctrl+T) switches between the list and cards; each card has start, stop, configure and logs buttons.',
        '- The box next to Search shows only running, stopped, problem, changed or updatable containers.',
        '- Search finds containers by name, image, group or port. Clear (or Esc) empties it.',
        '- Groups on the left show how many are running, with a red dot when something in the group needs a look.',
        'The list is checked again every few seconds, and whenever the compose file or .env is saved.'
    )
    'Right-click menu' = @(
        'Right-click one or more containers for:',
        '- Start, Stop and Restart,',
        '- Update (download the newest image and recreate) and Recreate (make the container again from the compose file),',
        '- Configure, Logs, Open web page and Source page,',
        '- Copy name, and Edit source links (your own list of project pages),',
        '- Remove container: stops and deletes the container. Its image, volumes and data folders are kept, and Start makes it again.'
    )
    'Logs' = @(
        'Logs (Ctrl+L) opens a window with the selected container''s log. Several can be open at once.',
        '- Follow keeps showing new lines as they come.',
        '- Search, copy and save the log from the window. Clear empties the find box.'
    )
    'Starting, stopping and updating' = @(
        '- Start creates the containers if needed and starts them (docker compose up -d).',
        '- Stop and Restart do what they say. Stopped containers keep their data.',
        '- Update downloads the newest image and recreates the container on it. Stopped ones stay stopped.',
        '- Start all, Stop all and Update all in the bar above the list work on the whole group (or everything, after asking).',
        '- Right-click a container for Recreate, Copy name, Source page and Remove container.',
        'Changed means the compose file says something different from the running container. Apply changes recreates those containers; their data in volumes and folders is kept.'
    )
    'Other machines and Send' = @(
        'Pick a machine in Containers on and every docker command runs there over SSH, using that machine''s copy of the compose file.',
        '- Machines... sets the SSH login, the folder with the compose file, the Env_ file to send as .env, and Portainer''s data folder.',
        '- SSH key help shows the one-time setup, with a Copy button for each command; Test connection checks it.',
        '- If a machine doesn''t answer within 2 minutes, the bar at the top says so and what to check (switched on, connected, SSH login right in Machines). The command that timed out is in the Activity log. An IP address in the SSH login is often more reliable than a name.',
        '- Send backs up the files on the machine, then copies your compose file (and the Env_ file as .env) there. Nothing restarts; press Apply changes afterwards.',
        '## Missing .env values',
        'Before the app reads a machine''s compose file, it checks that machine''s .env for every ${NAME} the compose file uses. Variables with a default, such as ${NAME:-x}, don''t count.',
        '- If some are missing, a window lists them, with the line they''re used on and the value this PC uses (if any). A yellow bar stays at the top until they''re set; Add values... opens the window again.',
        '- Type the value that machine should use (a path as the machine sees it, such as /volume1/music) and press Add to .env. Empty boxes are skipped.',
        '- Only new lines are added to the end of the machine''s .env, after a dated .bak copy. Nothing already in it changes, and this PC''s .env is never sent.',
        '- When the machine gets its .env from an Env_ file, the values are filled in from that file and can be added to it too, so the next Send keeps them.',
        '## Master folders',
        'A folder that keeps Env_ templates (Env_Windows, Env_Synology and so on) and no .env is a master folder: the one you copy to each machine, where one Env_ file becomes that machine''s .env. It never needs a .env of its own, so the app doesn''t warn about one or make one there. Check tests its variables against each Env_ template instead. On This PC its variables are read from Env_Windows (or the first Env_ file if there''s no Env_Windows), without making a .env. Configure shows .env values but only changes them for a machine that gets an Env_ file. The .env button opens the Master folder window, which lists each Env_ template with the machines that use it, an Edit button for each, and Open folder.',
        '## Machines that keep their own .env',
        'With .env comes from set to (leave .env as it is), Send never copies a .env there, so Configure shows that machine''s own .env values (from its last check) read only. Add new ones with Missing .env values, or change them on the machine.',
        '## The usual routine for a NAS',
        '- Pick the NAS in Containers on.',
        '- Edit the master copy on this PC (Edit, or Configure).',
        '- Press Send, then Apply changes.'
    )
    'Configure' = @(
        'Configure (Ctrl+E) shows a container''s settings from the compose file and .env: environment variables, API keys and passwords.',
        '- Change a value and press Save, or Save and recreate to use it straight away.',
        '- .env values are saved in .env on This PC, or in the picked machine''s Env_ file. In a master folder, or for a machine that keeps its own .env, they''re read only.',
        '- Values written in the compose file can be moved to .env, which is the safer place for passwords.',
        '- It also opens the container''s host folders, a shell inside it, its web page and its logs.',
        'Both files are backed up before anything is saved.'
    )
    'Check, Disk and updates' = @(
        '- Check finds mistakes in the compose file: spacing, ${...} variables, ports used twice, missing folders and more. Double-click a result to open the file at that line. Tidy spacing fixes the indents, and only saves when Docker reads the file the same.',
        '- Disk shows how much space images, containers, volumes and the build cache use. Each card has a small clean-up button next to the space it frees (red for unused volumes, which deletes their data and asks twice). A button is off when there''s nothing to free, and its tooltip shows the exact docker command.',
        '- Check for updates asks each image''s registry whether a newer image is out, without downloading anything. Containers with one show a note, and the Updates available filter lists them.',
        '## Log size limit',
        'Docker keeps everything a container writes to its log, for ever, unless it has a size limit. Check reads Docker''s settings (docker info, and Docker Desktop''s daemon.json in .docker in your user folder) and shows a warning when the json-file log driver has no max-size. Double-click the warning for the steps:',
        '- In Docker Desktop, open Settings > Docker Engine.',
        '- Inside the outer { }, add "log-driver": "json-file", and "log-opts": { "max-size": "10m", "max-file": "3" } (with a comma after the line before).',
        '- Press Apply & restart, then Recreate (or Apply changes) so the containers already there get the limit too.',
        'Services that set their own limit in the compose file (logging: options: max-size:) are already fine, and the warning says how many don''t. The app never changes Docker''s settings. For another machine, or a Docker that isn''t Docker Desktop, it can''t read the settings, so Suggestions says it couldn''t tell instead of warning.',
        '## Compare with a spreadsheet',
        'Compare with sheet... in the Check window lists the differences between the compose file and a spreadsheet (.xlsx) that lists your containers: services in the compose file that aren''t in the sheet, rows in the sheet that aren''t in the compose file, and a different image, ports or container_name. The file picker starts in the compose file''s folder. The sheet is only read (Excel isn''t needed, and the file can be open in Excel at the same time).',
        'The app looks in the first 20 rows of each sheet, in order, for a header row it understands, and uses the first sheet that has one. Upper and lower case, spaces, _ and - don''t matter:',
        '- Service, Service name, Name, App or Application: the service name in the compose file (the one column that''s needed). Container works too when there''s no Container name column.',
        '- Container name (or container_name): compared with container_name. With no Service column, the rows are matched by container name.',
        '- Image (or Docker image, Image name): nginx, nginx:latest and docker.io/library/nginx:latest count as the same.',
        '- Port, Ports, Host port or Port mapping: 8080:80 is host port 8080 to port 80 inside; 8080 alone is the host port. Several go in one cell with commas or spaces, and - or none means no ports. Without /udp anywhere in the cell, protocols aren''t compared, so 3389:3389 matches a port the compose file opens for both tcp and udp.',
        'Several blocks of these columns side by side (for example Service, Image, Ports, then Service, Image, Ports again) all count. An empty cell isn''t compared, and rows without a name are skipped.',
        '- Other sheet... picks another .xlsx file, Compare again (or F5) reads the sheet and the compose file again, and Copy puts the selected lines (or all of them) on the clipboard.'
    )
    'Group automatically' = @(
        'When some containers have no group, the bar above the list shows Group automatically. It suggests a group for each one from its image name, reusing the groups already in your file.',
        '- Change any group, type a new one, or clear it to leave that container ungrouped.',
        '- Save groups adds one label line to each of them (after a backup) and changes nothing else. A service with no labels yet gets labels: straight after its container_name:. A Saving groups box shows each step; if one fails, the file is left as it was.',
        '- My groups (in Group automatically and Settings) is your own list of which group each container goes in, kept on this PC as my-groups.txt. Group automatically uses it first and only guesses the rest; the From column says which. Update from current compose file fills it from the labels you already have. The Filter box shows only the containers or groups containing what you type; Clear empties it.',
        '- The list is ready from the start: the app makes it from the built-in list (or, without one, from the first compose file it loads). Reset to built-in list in the My groups window goes back to it, after asking and a backup. Also add the new groups to My groups (in Group automatically) adds what you save.',
        '- The containers then show Changed until you press Apply changes. On another machine, press Send first.'
    )
    'Portainer' = @(
        'The Portainer button works on the machine picked in Containers on:',
        '- Running: opens Portainer on port 9000.',
        '- Stopped: starts it, then opens it.',
        '- Not installed: asks for its data folder, shows the docker run line and asks before installing it.',
        'Right-click the button to update Portainer (keeping its data) or change its data folder. Portainer Business asks for its licence key in its own page; the app never sees or keeps it.'
    )
    'Source pages' = @(
        'Right-click a container and pick Source page (or press Source) to open its project page on GitHub, GitLab or Docker Hub. The app looks, in order, at:',
        '- a home.source label on the service,',
        '- your own source links (right-click > Edit source links, or the link in Settings). It''s a text file, source-links.txt, in the settings folder and stays on this PC: one "Name | address" per line,',
        '- the address the image itself names,',
        '- a guess from the image name.',
        'The Activity log says which page was opened and where it came from.'
    )
    'Export' = @(
        'Export... in the bar above the list saves the list as one web page (HTML): every group with its containers, icon, state, web page, image, source page and notes. When a group, filter or search is picked, it asks whether to save only the containers shown.',
        'The page uses the app''s theme (Light, Dark, or the browser''s setting for System), with a Light / dark switch at the top. It prints in light, has no scripts and needs no other files, so it can be kept or sent as it is.'
    )
    'Progress and the Finished box' = @(
        'While Docker works, the progress window shows what it says. Hide closes the window; the work carries on.',
        'If the progress window was hidden (or is turned off in Settings), a box in the bottom-right corner of the screen says when Docker has finished. Success closes itself after 10 seconds; a failure shows what went wrong, with Show log, and stays until it''s closed.'
    )
    'Keyboard shortcuts' = @(
        '- F1: this help',
        '- F5: read the compose file and status again',
        '- Ctrl+F: search',
        '- Ctrl+T: list or cards',
        '- Ctrl+E: configure the selected container',
        '- Ctrl+L: logs of the selected container',
        '- Enter or double-click: open the selected container''s web page',
        '- Ctrl+A: select everything; Esc: clear the search'
    )
    'Settings and files' = @(
        'Settings sets the label prefix, how often the status is checked, the editor (Check says whether it''s there and suggests VS Code, Notepad++ or Notepad wherever they''re installed; Choose another editor... picks any program), the theme, the tray, app icons, update checks, the progress window and the Finished box.',
        '- Settings (settings.json), your source links (source-links.txt), My groups (my-groups.txt, with my-groups.bak.txt from the save before) and backups of the compose file and .env (Backups) are in %APPDATA%\Docker Container Manager.',
        '- Downloaded icons are in %LOCALAPPDATA%\Docker Container Manager\Icons.',
        '- Edit source links... and My groups... are links in Settings too.',
        '- About (in the header) shows the version, what''s new in the latest three versions in sections that open and close (the newest open) with a link to the full changelog for older ones, this PC''s Docker and Compose versions, and the keys.',
        'Nothing is installed: delete that folder to start again.'
    )
}

$helpXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Help" Width="940" Height="660" MinWidth="640" MinHeight="400" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED--></Window.Resources>
    <DockPanel Margin="14">
        <TextBlock DockPanel.Dock="Top" Text="Help" FontSize="18" FontWeight="SemiBold" Margin="0,0,0,10"/>
        <Grid DockPanel.Dock="Bottom" Margin="0,10,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                <TextBlock Text="More in the README: " Foreground="{StaticResource SoftInk}" VerticalAlignment="Center"/>
                <Button x:Name="BtnHelpReadme" Style="{StaticResource LinkBtn}" VerticalAlignment="Center"/>
            </StackPanel>
            <Button x:Name="BtnHelpClose" Grid.Column="1" Content="Close" Style="{StaticResource PrimaryBtn}" IsCancel="True" Margin="0"/>
        </Grid>
        <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="230"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <ListBox x:Name="LstHelp" ScrollViewer.HorizontalScrollBarVisibility="Disabled" Margin="0,0,12,0" Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" Foreground="{StaticResource Ink}" Padding="2,4"/>
            <Border Grid.Column="1" Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1" CornerRadius="8">
                <ScrollViewer x:Name="HelpScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="18,14">
                    <StackPanel x:Name="HelpBody"/>
                </ScrollViewer>
            </Border>
        </Grid>
    </DockPanel>
</Window>
'@

function Show-HelpTopic {
    $h = $script:HelpForm
    if (-not $h) { return }
    $topic = [string]$h.List.SelectedItem
    if (-not $topic) { return }
    $body = $h.Body
    $body.Children.Clear()
    $ink = $h.Window.FindResource('Ink')
    $prefix = [string]$script:Settings.LabelPrefix
    # Read-only text boxes, so the text can be selected and copied.
    $new = {
        param($Text, $Size, $Weight, $Margin)
        $tb = New-Object Windows.Controls.TextBox
        $tb.Text = $Text; $tb.IsReadOnly = $true; $tb.TextWrapping = 'Wrap'; $tb.BorderThickness = 0
        $tb.Background = [Windows.Media.Brushes]::Transparent; $tb.Foreground = $ink; $tb.Padding = '0'
        $tb.FontSize = $Size; $tb.FontWeight = $Weight; $tb.Margin = $Margin
        [void]$body.Children.Add($tb)
    }
    & $new $topic 17 'SemiBold' '0,0,0,10'
    foreach ($p in $script:HelpTopics[$topic]) {
        $text = $p -replace '\bhome\.', "$prefix."
        if ($text.StartsWith('## ')) { & $new $text.Substring(3) 13 'SemiBold' '0,6,0,4' }
        elseif ($text.StartsWith('- ')) { & $new ([string][char]0x2022 + '  ' + $text.Substring(2)) 13 'Normal' '10,0,0,6' }
        else { & $new $text 13 'Normal' '0,0,0,10' }
    }
    $h.Scroll.ScrollToTop()
}

function Show-Help([string]$Topic) {
    if ($script:HelpForm) {
        $script:HelpForm.Window.Activate() | Out-Null
        if ($Topic) { $script:HelpForm.List.SelectedItem = $Topic }
        return
    }
    $w = New-XamlObject $helpXaml
    $w.Owner = $window
    if ($window.Icon) { $w.Icon = $window.Icon }
    $h = @{ Window = $w; List = $w.FindName('LstHelp'); Body = $w.FindName('HelpBody'); Scroll = $w.FindName('HelpScroll') }
    foreach ($t in $script:HelpTopics.Keys) { [void]$h.List.Items.Add($t) }
    $readme = $w.FindName('BtnHelpReadme')
    $readme.Content = ($script:RepoUrl -replace '^https://', '') + '#readme'
    $readme.Add_Click({ try { Start-Process -FilePath ($script:RepoUrl + '#readme') } catch { Set-Status "Couldn't open $script:RepoUrl" } })
    $script:HelpForm = $h
    $h.List.Add_SelectionChanged({ Show-HelpTopic })
    $w.FindName('BtnHelpClose').Add_Click({ if ($script:HelpForm) { $script:HelpForm.Window.Close() } })
    $w.Add_Closed({ $script:HelpForm = $null })
    $h.List.SelectedItem = if ($Topic -and $script:HelpTopics.Contains($Topic)) { $Topic } else { @($script:HelpTopics.Keys)[0] }
    $w.Show()
}

# ---------------------------------------------------------------------------
# Tray icon
# ---------------------------------------------------------------------------
function Show-MainWindow {
    $window.Show()
    if ($window.WindowState -eq 'Minimized') { $window.WindowState = if ($script:Settings.WindowMaximised) { 'Maximized' } else { 'Normal' } }
    [void]$window.Activate()
    $script:NextPoll = [DateTime]::MinValue
}

function Update-TrayMenu {
    $menu = $script:Tray.ContextMenuStrip
    $menu.Items.Clear()
    $open = $menu.Items.Add("Open $script:AppName")
    $open.Font = New-Object Drawing.Font($open.Font, [Drawing.FontStyle]::Bold)
    $open.Add_Click({ Show-MainWindow })
    [void]$menu.Items.Add((New-Object Windows.Forms.ToolStripSeparator))
    if ($script:ConfigLoaded -and $script:DockerState -eq 'ok') {
        foreach ($g in @($script:Groups | Where-Object { $_.Key -ne '~orphans' })) {
            $item = New-Object Windows.Forms.ToolStripMenuItem("$($g.Name)   $($g.Counts)")
            $start = $item.DropDownItems.Add('Start')
            $start.Tag = $g.Key
            $start.Add_Click({ $script:SelectedGroupKeyForTray = $this.Tag; Invoke-TrayGroup 'start' })
            $stop = $item.DropDownItems.Add('Stop')
            $stop.Tag = $g.Key
            $stop.Add_Click({ $script:SelectedGroupKeyForTray = $this.Tag; Invoke-TrayGroup 'stop' })
            [void]$menu.Items.Add($item)
        }
    } else {
        $none = $menu.Items.Add($(if ($script:DockerState -eq 'down') { "Docker isn't running" } else { 'No containers yet' }))
        $none.Enabled = $false
    }
    [void]$menu.Items.Add((New-Object Windows.Forms.ToolStripSeparator))
    $exit = $menu.Items.Add('Exit')
    $exit.Add_Click({ $window.Close() })
}

function Invoke-TrayGroup([string]$What) {
    $key = $script:SelectedGroupKeyForTray
    $rows = Get-GroupRows $key
    $entry = @($script:Groups | Where-Object Key -eq $key)
    $name = if ($key -eq '*') { 'all containers' } elseif ($entry.Count) { $entry[0].Name } else { 'group' }
    if ($What -eq 'start') { Invoke-Start @($rows | Where-Object { -not $_.IsRunning }) "Start $name" }
    else { Invoke-Stop $rows "Stop $name" }
}

function New-Tray {
    $tray = New-Object Windows.Forms.NotifyIcon
    $tray.Icon = Get-TrayIcon
    $tray.Text = $script:AppName
    $tray.ContextMenuStrip = New-Object Windows.Forms.ContextMenuStrip
    $tray.Add_MouseDoubleClick({ Show-MainWindow })
    $tray.Add_MouseUp({ param($s, $e) if ($e.Button -eq 'Left') { Show-MainWindow } })
    $tray.ContextMenuStrip.Add_Opening({ Update-TrayMenu })
    $tray.Visible = $true
    return $tray
}

