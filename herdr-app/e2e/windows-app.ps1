# gitview in the real Herdr desktop app on Windows, for CI (the
# windows-real-app workflow, by hand) or a Windows machine that may be
# changed. Ported from herdr-nvim's. It installs herdr-core and the app with
# their official installers into this user's profile, starts the app on a
# private home and core session, installs gitview with the one-line install's
# "with options" form, opens the Changes panel on a repo with a change, has
# the diff pane render it, stages it from the panel, and uninstalls.
#
#   pwsh -NoProfile -File herdr-app/e2e/windows-app.ps1 -Out DIR -Bundle FILE -ScriptUrl URL
#
# -Out gets transcript.md, summary.md (one line a step), screenshots (the
# app's own frame `*.png` and the desktop `*-desktop.png`), app.log, the
# core's state and the app home's files. A failed critical step skips the
# rest. It exits 1 if any step failed. Best effort: a hosted runner has no
# person at the screen; what it can't show is a human's check (README).
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPositionalParameters', '', Justification = 'internal helpers')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'the steps read them from the script scope')]
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Out,
    [Parameter(Mandatory = $true)][string]$Bundle,
    [Parameter(Mandatory = $true)][string]$ScriptUrl
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'common.ps1')

if (-not $IsWindows) { throw 'windows-app.ps1 is for Windows (run.sh is the macOS run, the test box the Linux one)' }
$Repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
$Out = [IO.Path]::GetFullPath($Out, (Get-Location).Path)
$Bundle = [IO.Path]::GetFullPath($Bundle, (Get-Location).Path)
if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Recurse -Force }
New-Item -ItemType Directory -Path $Out | Out-Null
# Under the profile, not %TEMP%: a mod reads files only inside the home folder.
$Root = Join-Path $env:USERPROFILE ('.cache\gv-win-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
$AppDir = Join-Path $env:LOCALAPPDATA 'Programs\herdr-app'
$CoreDir = Join-Path $env:LOCALAPPDATA 'Programs\herdr-core'
$AppExe = Join-Path $AppDir 'herdr-app.exe'
$Results = [Collections.Generic.List[object]]::new()
$Notes = [Collections.Generic.List[string]]::new()
$script:Stopped = $false
$script:App = $null

# --- steps ------------------------------------------------------------------

function Add-Note([string]$text) {
    $Notes.Add($text)
    Write-Transcript "- NOTE: $text"
}

function Invoke-Step([string]$name, [string]$about, [scriptblock]$body, [switch]$Critical) {
    if ($script:Stopped) {
        $Results.Add([pscustomobject]@{ Step = $name; Result = 'SKIP'; Detail = 'a critical step before it failed' })
        return
    }
    Write-Transcript "`n## $name`: $about"
    $Notes.Clear()
    $result = 'PASS'
    $detail = ''
    try { & $body }
    catch [E2EFailure] { $result = 'FAIL'; $detail = $_.Exception.Message }
    catch { $result = 'ERROR'; $detail = "$_"; Write-Transcript "~~~`n$($_.ScriptStackTrace)`n~~~" }
    if ($result -ne 'PASS') {
        Write-Transcript "- $result`: $detail"
        try { Save-Shot "FAIL-$name" } catch { Write-Transcript "no failure screenshot: $_" }
        try { Get-AppDoc | ConvertTo-Json -Depth 40 | Set-Content -LiteralPath (Join-Path $Out "FAIL-$name-doc.json") -Encoding utf8NoBOM } catch { Write-Transcript "no app document: $_" }
        if ($Critical) { $script:Stopped = $true }
    }
    $Results.Add([pscustomobject]@{ Step = $name; Result = $result; Detail = (@($detail) + $Notes | Where-Object { $_ }) -join '; ' })
}

# --- the app and the core ----------------------------------------------------

function Invoke-App([string[]]$arguments, [int]$TimeoutSec = 30, [switch]$Quiet) {
    Invoke-Native $AppExe $arguments -TimeoutSec $TimeoutSec -Quiet:$Quiet
}

# `herdr-app do <command> [<json>]`, its JSON answer (fails on an error).
function Invoke-AppCommand([string]$command, [hashtable]$arguments = @{}) {
    $argv = @('do', $command)
    if ($arguments.Count) { $argv += ($arguments | ConvertTo-Json -Compress -Depth 10) }
    $result = Invoke-App $argv
    Assert-That ($result.Code -eq 0) "herdr-app do $command" "exit $($result.Code): $($result.Out)$($result.Err)"
    if ($result.Out.Trim()) { $result.Out | ConvertFrom-Json } else { $null }
}

function Get-AppStatus { $r = Invoke-App @('status') -Quiet; if ($r.Code -eq 0) { $r.Out | ConvertFrom-Json } else { $null } }
function Get-AppList { (Invoke-App @('ls') -Quiet).Out | ConvertFrom-Json }

function Invoke-Hc([string[]]$arguments, [int]$TimeoutSec = 30, [switch]$Quiet) {
    Invoke-Native (Join-Path $CoreDir 'hc.exe') $arguments -TimeoutSec $TimeoutSec -Quiet:$Quiet
}

# A frame drawn now: the mods act when they draw. A window that is shown
# draws by itself; this also covers one that isn't.
function Request-Frame { $null = Invoke-App @('shot', (Join-Path $Root '.frame.png')) -TimeoutSec 10 -Quiet }

function Wait-Until([int]$seconds, [scriptblock]$test) {
    $deadline = (Get-Date).AddSeconds($seconds)
    while ($true) {
        $ok = $false
        try { $ok = [bool](& $test) } catch { $ok = $false }
        if ($ok) { return $true }
        if ((Get-Date) -gt $deadline) { return $false }
        Request-Frame
        Start-Sleep -Milliseconds 300
    }
}

# The app's frame (`herdr-app shot`) and the whole desktop, as a person sees it.
function Save-Shot([string]$name) {
    $frame = Join-Path $Out "$name.png"
    $null = Invoke-App @('shot', $frame) -TimeoutSec 20 -Quiet
    $desktop = Join-Path $Out "$name-desktop.png"
    $grab = @"
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
`$b = [Windows.Forms.SystemInformation]::VirtualScreen
`$bmp = New-Object Drawing.Bitmap `$b.Width, `$b.Height
`$g = [Drawing.Graphics]::FromImage(`$bmp)
`$g.CopyFromScreen(`$b.Left, `$b.Top, 0, 0, `$bmp.Size)
`$bmp.Save($(Format-PsLiteral $desktop))
"@
    $r = Invoke-Native 'powershell.exe' @('-NoProfile', '-Command', $grab) @{ PSModulePath = $null } -TimeoutSec 30 -Quiet
    $saved = @($frame, $desktop | Where-Object { Test-Path -LiteralPath $_ } | ForEach-Object { Split-Path -Leaf $_ })
    Write-Transcript "screenshot $name`: $(if ($saved) { $saved -join ', ' } else { 'none' })$(if ($r.Code -ne 0) { " (desktop: $($r.Err.Trim()))" })"
}

function Open-App {
    $script:App = Start-Process -FilePath $AppExe -PassThru -RedirectStandardOutput (Join-Path $Root 'app.out.log') -RedirectStandardError (Join-Path $Root 'app.err.log')
    Assert-That (Wait-Until 60 { $null -ne (Get-AppStatus) }) "the app (pid $($script:App.Id)) answers herdr-app status"
}

function Close-App {
    if ($script:App -and -not $script:App.HasExited) {
        $null = Invoke-App @('do', 'app.quit') -TimeoutSec 10 -Quiet
        if (-not $script:App.WaitForExit(10000)) { $script:App.Kill($true); $null = $script:App.WaitForExit(10000) }
    }
}

function Find-Node($node, [string]$id) {
    if ($null -eq $node -or $node -isnot [pscustomobject]) { return $null }
    if ($node.PSObject.Properties['id'] -and $node.id -eq $id) { return $node }
    if ($node.PSObject.Properties['children']) {
        foreach ($child in $node.children) { $found = Find-Node $child $id; if ($found) { return $found } }
    }
    $null
}

# The app's document (spaces, tabs and their layout trees), through the core.
function Get-AppDoc {
    $hc = Join-Path $CoreDir 'hc.exe'
    $info = [Diagnostics.ProcessStartInfo]::new($hc)
    $info.ArgumentList.Add('connect')
    $info.UseShellExecute = $false
    $info.RedirectStandardInput = $true
    $info.RedirectStandardOutput = $true
    $process = [Diagnostics.Process]::Start($info)
    $process.StandardInput.WriteLine('{"jsonrpc":"2.0","id":1,"method":"hello","params":{}}')
    $process.StandardInput.WriteLine('{"jsonrpc":"2.0","id":2,"method":"doc.get","params":{"name":"herdr-app"}}')
    $process.StandardInput.Flush()
    # Read until the answer to 2 arrives; only then end the connection (at
    # the end of its input hc connect may stop before it answers).
    $deadline = (Get-Date).AddSeconds(10)
    $doc = $null
    try {
        while ($null -eq $doc -and (Get-Date) -lt $deadline) {
            $line = $process.StandardOutput.ReadLineAsync()
            if (-not $line.Wait(10000) -or $null -eq $line.Result) { break }
            if (-not $line.Result.Trim()) { continue }
            $message = $line.Result | ConvertFrom-Json
            if ($message.PSObject.Properties['id'] -and $message.id -eq 2) { $doc = $message.result.value }
        }
    }
    finally {
        $process.StandardInput.Close()
        if (-not $process.WaitForExit(5000)) { $process.Kill($true) }
    }
    if ($null -eq $doc) { throw 'hc connect gave no app document' }
    $doc
}

# --- gitview's state -----------------------------------------------------------

# What the tab's diff pane shows (shared "gitview.views"), as the box's
# `app view` reads it.
function Get-View([string]$tab) {
    $shared = Join-Path $env:HERDR_APP_HOME 'shared.json'
    if (-not (Test-Path -LiteralPath $shared)) { return $null }
    $views = (Get-Content -Raw -LiteralPath $shared | ConvertFrom-Json -AsHashtable)['gitview.views']
    if ($views -and $views.Contains($tab)) { $views[$tab] } else { $null }
}

# The mod panes of a tab in the app's document.
function Get-ModPane([string]$tab) {
    $node = @((Get-AppDoc).spaces | ForEach-Object { $_.tabs } | Where-Object { $_.id -eq $tab })[0].root
    $found = [Collections.Generic.List[string]]::new()
    $walk = {
        param($n)
        if ($n.PSObject.Properties['content'] -and $n.content.PSObject.Properties['mod']) { $found.Add($n.content.mod) }
        if ($n.PSObject.Properties['children']) { foreach ($c in $n.children) { & $walk $c } }
    }
    & $walk $node
    @($found)
}

# install.ps1 from $ScriptUrl, the one-line install's "with options" form,
# under Windows PowerShell 5.1.
function Invoke-OneLineInstall([string[]]$options) {
    $line = "& ([scriptblock]::Create((irm $(Format-PsLiteral $ScriptUrl)))) -App -Bundle $(Format-PsLiteral $Bundle) -AppBin $(Format-PsLiteral $AppExe) $($options -join ' ')"
    Invoke-Native 'powershell.exe' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $line) @{ PSModulePath = $null } -TimeoutSec 600
}

function Invoke-Git([string[]]$arguments) {
    $r = Invoke-Native 'git' (@('-C', $script:RepoDir) + $arguments) -Quiet
    Assert-That ($r.Code -eq 0) "git $($arguments -join ' ')" $r.Err
    $r.Out
}

# --- the run -----------------------------------------------------------------

$exitCode = 0
try {
    Write-Transcript "# gitview in the real Herdr app on $([Runtime.InteropServices.RuntimeInformation]::OSDescription)"
    Write-Transcript "`nroot: $Root"

    Invoke-Step 'install-herdr' 'herdr-core and the app with their official installers' -Critical {
        $r = Invoke-Native 'powershell.exe' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', 'irm https://releases.herdr.dev/app/install.ps1 | iex') @{ PSModulePath = $null } -TimeoutSec 600
        Assert-That ($r.Code -eq 0) "the app's installer exits 0" "exit $($r.Code)"
        Assert-That (Test-Path -LiteralPath $AppExe) "herdr-app.exe is in $AppDir"
        Assert-That (Test-Path -LiteralPath (Join-Path $CoreDir 'hc.exe')) "hc.exe is in $CoreDir"
        $env:PATH = (@($AppDir, $CoreDir) + @($env:PATH -split ';' | Where-Object { $_ })) -join ';'
        $app = Invoke-App @('--version')
        $core = Invoke-Hc @('--version')
        Add-Note "app: $($app.Out.Trim()) - core: $($core.Out.Trim())"
        Write-Utf8 (Join-Path $Out 'versions.txt') "$($app.Out.Trim())`n$($core.Out.Trim())`n"
    }

    Invoke-Step 'start-app' 'the app on a private home and core session' -Critical {
        foreach ($name in @(Get-ChildItem env: | Where-Object { $_.Name -match '^(HERDR_|HC_|GITVIEW_)' } | ForEach-Object Name)) { Remove-Item -LiteralPath "env:$name" }
        $vars = [ordered]@{
            HERDR_APP_HOME = Join-Path $Root 'home'; XDG_STATE_HOME = Join-Path $Root 'state'
            XDG_CONFIG_HOME = Join-Path $Root 'config'; XDG_DATA_HOME = Join-Path $Root 'data'
        }
        foreach ($name in $vars.Keys) { New-Item -ItemType Directory -Force -Path $vars[$name] | Out-Null; Set-Item "env:$name" $vars[$name] }
        $env:HC_SESSION = 'gvwin'
        $env:HERDR_APP_NO_SOUND = '1'; $env:HERDR_TELEMETRY = '0'; $env:DO_NOT_TRACK = '1'
        $env:HERDR_RELEASES_URL = 'http://127.0.0.1:9' # never update the installed app or core
        Write-Utf8 (Join-Path $env:HERDR_APP_HOME 'shared.json') "{`"frame.welcomed`": true, `"layout`": `"main`"}`n"
        $version = ((Invoke-App @('--version') -Quiet).Out.Trim() -split '\s+')[-1]
        Write-Utf8 (Join-Path $env:HERDR_APP_HOME 'update-notes.json') "{`"last_run`": `"$version`", `"presented`": []}`n"
        $r = Invoke-Hc @('server', 'start') -TimeoutSec 60
        Assert-That ($r.Code -eq 0) "hc server start (session $env:HC_SESSION)" "exit $($r.Code)"
        Open-App
        $status = Get-AppStatus
        Assert-That ($status.errors.Count -eq 0) 'the app reports no errors' ($status.errors -join '; ')
        Save-Shot '01-app-started'
    }

    Invoke-Step 'install' 'gitview from this commit: the one-line install, "with options" form' -Critical {
        $home_ = $env:HERDR_APP_HOME
        $script:KeysBefore = Get-ByteContent (Join-Path $home_ 'keys.json')
        $r = Invoke-OneLineInstall @()
        Assert-That ($r.Code -eq 0 -and $r.Out -match 'gitview: installed into') 'the install exits 0 and says installed into' "exit $($r.Code)"
        $exe = Join-Path $home_ 'mods\gitview\bin\herdr-gitview.exe'
        Assert-That (Test-Path -LiteralPath $exe) 'mods\gitview\bin\herdr-gitview.exe is there'
        $zone = Get-Item -LiteralPath $exe -Stream 'Zone.Identifier' -ErrorAction SilentlyContinue
        Assert-That (-not $zone) 'herdr-gitview.exe carries no Mark of the Web'
        foreach ($mod in 'gitview', 'gitview-diff') {
            $check = Invoke-App @('check', (Join-Path $home_ "mods\$mod"))
            Assert-That ($check.Code -eq 0) "herdr-app check passes the installed $mod"
        }
        $keys = Get-Content -Raw -LiteralPath (Join-Path $home_ 'keys.json') | ConvertFrom-Json -AsHashtable
        $ours = (Get-Content -Raw -LiteralPath (Join-Path $Repo 'herdr-app\keys.json') | ConvertFrom-Json -AsHashtable)['windows']
        foreach ($section in $ours.Keys) {
            foreach ($key in $ours[$section].Keys) {
                $got = if ($keys.Contains($section)) { $keys[$section][$key] } else { $null }
                if ($null -eq $got) { Add-Note "keys.json has no $section $key" }
                else { Assert-That ($got -eq $ours[$section][$key]) "keys.json binds $section $key to $($ours[$section][$key])" "is $got" }
            }
        }
        $status = Get-AppStatus
        Assert-That ($status.errors.Count -eq 0) 'the app reports no errors after the install' ($status.errors -join '; ')
        Add-Note "layout shown: $($status.layout)"
    }

    Invoke-Step 'panel' 'the Changes panel lists a change, and the diff pane shows it' -Critical {
        $script:RepoDir = Join-Path $Root 'work\demo'
        New-Item -ItemType Directory -Force -Path $script:RepoDir | Out-Null
        $null = Invoke-Git @('init', '-q', '-b', 'main')
        $null = Invoke-Git @('config', 'user.email', 'e2e@win'); $null = Invoke-Git @('config', 'user.name', 'e2e')
        Write-Utf8 (Join-Path $script:RepoDir 'src\greet.js') "export function greet(name) {`n  return name;`n}`n"
        $null = Invoke-Git @('add', '-A'); $null = Invoke-Git @('commit', '-q', '-m', 'init')
        Write-Utf8 (Join-Path $script:RepoDir 'src\greet.js') "export function greet(name) {`n  return ``hello `${name}``;`n}`n"
        $made = Invoke-AppCommand 'space.new' @{ name = 'e2e'; folder = $script:RepoDir }
        $script:Tab = $made.tab
        Add-Note "space $($made.space), tab $($script:Tab)"
        $null = Invoke-AppCommand 'layout.select' @{ stack = 'panel-body'; child = 'changes' }
        $null = Invoke-AppCommand 'layout.show' @{ id = 'panel' }
        $shown = Wait-Until 40 { (Get-ModPane $script:Tab) -contains 'gitview-diff' -and (Get-View $script:Tab).path -eq 'src/greet.js' }
        Save-Shot '02-panel'
        Assert-That $shown 'the diff pane opens on src/greet.js' (Get-View $script:Tab | ConvertTo-Json -Compress)
    }

    Invoke-Step 'stage' 'stage the file from the panel' {
        $null = Invoke-AppCommand 'gitview.button:stage:src/greet.js'
        $staged = Wait-Until 20 { (Invoke-Native 'git' @('-C', $script:RepoDir, 'diff', '--cached', '--name-only') -Quiet).Out.Trim() -eq 'src/greet.js' }
        Save-Shot '03-staged'
        Assert-That $staged 'git has src/greet.js staged'
    }

    Invoke-Step 'uninstall' 'the uninstall leaves nothing, keys.json byte for byte' {
        $null = Invoke-AppCommand 'layout.hide' @{ id = 'panel' }
        $r = Invoke-OneLineInstall @('-Uninstall')
        Assert-That ($r.Code -eq 0) 'the uninstall exits 0' "exit $($r.Code)"
        $home_ = $env:HERDR_APP_HOME
        $left = @(Get-ChildItem -LiteralPath (Join-Path $home_ 'mods') -Force -ErrorAction SilentlyContinue | ForEach-Object Name | Where-Object { $_ -like '*gitview*' })
        Assert-That ($left.Count -eq 0) 'no gitview mod is left' ($left -join ', ')
        Assert-That (Test-SameContent (Get-ByteContent (Join-Path $home_ 'keys.json')) $script:KeysBefore) 'keys.json is byte for byte as before the install'
        $layouts = @(Get-ChildItem -LiteralPath (Join-Path $home_ 'layouts') -Filter '*.json')
        $mentions = @($layouts | Where-Object { (Get-Content -Raw -LiteralPath $_.FullName) -match '"gitview' } | ForEach-Object Name)
        Assert-That ($mentions.Count -eq 0) 'no layout shows gitview' ($mentions -join ', ')
        $status = Get-AppStatus
        Assert-That ($status.errors.Count -eq 0) 'the app reports no errors after the uninstall' ($status.errors -join '; ')
        Save-Shot '04-uninstalled'
    }
}
catch {
    Write-Transcript "`n**ERROR outside a step: $_**`n~~~`n$($_.ScriptStackTrace)`n~~~"
    $exitCode = 1
}
finally {
    # Logs first, whatever happened; then everything this run started ends.
    try {
        foreach ($f in 'app.out.log', 'app.err.log') { if (Test-Path -LiteralPath (Join-Path $Root $f)) { Copy-Item -LiteralPath (Join-Path $Root $f) -Destination $Out } }
        foreach ($d in 'state', 'run') { if (Test-Path -LiteralPath (Join-Path $Root $d)) { Copy-Item -LiteralPath (Join-Path $Root $d) -Destination (Join-Path $Out $d) -Recurse -ErrorAction SilentlyContinue } }
        $homeCopy = Join-Path $Out 'app-home'
        if (Test-Path -LiteralPath (Join-Path $Root 'home')) {
            Get-ChildItem -LiteralPath (Join-Path $Root 'home') -Recurse -File -Include '*.json', '*.log', '*.toml' -ErrorAction SilentlyContinue |
                Where-Object { $_.FullName -notmatch '\\(gen|node_modules)\\' } | ForEach-Object {
                    $rel = [IO.Path]::GetRelativePath((Join-Path $Root 'home'), $_.FullName)
                    $to = Join-Path $homeCopy $rel
                    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $to) | Out-Null
                    Copy-Item -LiteralPath $_.FullName -Destination $to
                }
        }
        Get-ChildItem -LiteralPath $env:LOCALAPPDATA -Directory -Filter 'herdr*' -ErrorAction SilentlyContinue | ForEach-Object {
            Get-ChildItem -LiteralPath $_.FullName -Recurse -File -Filter '*.log' -ErrorAction SilentlyContinue |
                ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $Out "localappdata-$($_.Name)") }
        }
    }
    catch { Write-Transcript "collecting logs: $_" }
    try {
        Close-App
        $hc = Join-Path $CoreDir 'hc.exe'
        if (Test-Path -LiteralPath $hc) {
            $list = Invoke-Native $hc @('ls', '--json') -TimeoutSec 20 -Quiet
            if ($list.Code -eq 0) { foreach ($t in @(($list.Out | ConvertFrom-Json).terminals)) { $null = Invoke-Native $hc @('kill', $t.address) -TimeoutSec 20 -Quiet } }
            $null = Invoke-Native $hc @('server', 'stop') -TimeoutSec 30 -Quiet
        }
        Get-Process -Name 'herdr-gitview' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    }
    catch { Write-Transcript "cleanup: $_" }
    $failed = @($Results | Where-Object { $_.Result -in 'FAIL', 'ERROR' })
    if ($failed) { $exitCode = 1 }
    $summary = @('| Step | Result | Detail |', '|---|---|---|') + @($Results | ForEach-Object { "| $($_.Step) | $($_.Result) | $(($_.Detail -replace '\|', '/') -replace "`r?`n", ' ') |" })
    Set-Content -LiteralPath (Join-Path $Out 'summary.md') -Value $summary -Encoding utf8NoBOM
    Set-Content -LiteralPath (Join-Path $Out 'transcript.md') -Value $Transcript -Encoding utf8NoBOM
    $summary | ForEach-Object { [Console]::Out.WriteLine($_) }
}
exit $exitCode
