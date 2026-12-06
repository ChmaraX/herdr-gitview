# gitview inside the real herdr TUI on Windows, headless: the Windows twin of
# the test box's `tui` driver (tests/box/image/bin/tui) with one scene. CI runs
# it on windows-latest (job tui-windows).
#
# It installs herdr with its official installer, starts a herdr server on a
# private config and state dir (no client attached), links gitview from this
# checkout with -Binary as bin\herdr-gitview.exe, opens a workspace on a
# scratch repo with two unstaged changes, and then, reading herdr's own pane
# list and the panes' screen text:
#   1. `chmarax.gitview.toggle` opens the list and the diff pane;
#   2. the list shows both files and the diff pane shows the selected file's
#      diff (the list told the preview over the named pipe, across processes);
#   3. `j` in the list moves the diff pane to the other file;
#   4. toggle again closes both panes.
#
#   pwsh -NoProfile -File tests/tui-windows.ps1 -Binary target\release\herdr-gitview.exe -Out DIR
#
# -Out gets transcript.md, every pane read (`*.txt`), the server's log and
# gitview's debug.log. Exits 1 on the first failed check.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPositionalParameters', '', Justification = 'internal helpers')]
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Binary,
    [Parameter(Mandatory = $true)][string]$Out
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot '../herdr-app/e2e/common.ps1')

if (-not $IsWindows) { throw 'tui-windows.ps1 is for Windows (the test box runs the TUI on Linux)' }
$Repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$Out = [IO.Path]::GetFullPath($Out, (Get-Location).Path)
$Binary = [IO.Path]::GetFullPath($Binary, (Get-Location).Path)
if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Recurse -Force }
New-Item -ItemType Directory -Path $Out | Out-Null
$Root = Join-Path $env:USERPROFILE ('.cache\gv-tui-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
$Plugin = Join-Path $Root 'plugin'
$Scratch = Join-Path $Root 'shop'
# herdr reads both on Windows too (config/io.rs): this run's server, socket,
# plugin registry, plugin state and logs are its own.
$env:XDG_CONFIG_HOME = Join-Path $Root 'config'
$env:XDG_STATE_HOME = Join-Path $Root 'state'
Get-ChildItem env: | Where-Object { $_.Name -like 'HERDR_*' } | ForEach-Object { Remove-Item "env:$($_.Name)" }
$script:Herdr = $null
$script:Server = $null
$script:Step = 0

function Invoke-Herdr([string[]]$Arguments, [int]$TimeoutSec = 60, [switch]$Quiet) {
    Invoke-Native $script:Herdr $Arguments -TimeoutSec $TimeoutSec -Quiet:$Quiet
}

function Get-HerdrJson([string[]]$Arguments) {
    $r = Invoke-Herdr $Arguments -Quiet
    if ($r.Code -ne 0) { throw "herdr $($Arguments -join ' ') exit $($r.Code): $($r.Err)" }
    $r.Out | ConvertFrom-Json
}

function Get-Panes {
    @((Get-HerdrJson @('pane', 'list')).result.panes)
}

# A plugin pane's manifest title is its `label` in herdr's pane list.
function Get-PaneName($pane) {
    foreach ($key in 'label', 'title') { if ($pane.PSObject.Properties[$key]) { return $pane.$key } }
    ''
}

function Get-PaneByTitle([string]$title) {
    Get-Panes | Where-Object { (Get-PaneName $_) -eq $title } | Select-Object -First 1
}

function Read-Pane([string]$id) {
    $r = Invoke-Herdr @('pane', 'read', $id, '--source', 'visible', '--format', 'text') -Quiet
    if ($r.Code -ne 0) { return '' }
    $r.Out
}

# Saves a pane's screen to -Out and the transcript.
function Save-Pane([string]$id, [string]$name) {
    $text = Read-Pane $id
    Write-Utf8 (Join-Path $Out "$name.txt") $text
    Write-Transcript (Format-Output "pane $id ($name)" $text)
    $text
}

function Wait-Until([scriptblock]$condition, [int]$TimeoutSec = 20) {
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSec)
    while ([DateTime]::UtcNow -lt $deadline) {
        try { if (& $condition) { return $true } } catch { $null = $_ }
        Start-Sleep -Milliseconds 250
    }
    $false
}

function Write-Step([string]$text) {
    $script:Step++
    Write-Transcript "`n## $($script:Step). $text"
}

# --- herdr ---------------------------------------------------------------------

function Install-Herdr {
    Write-Step 'herdr with its official installer'
    # Windows PowerShell 5.1, as the documented line runs it. Without
    # PSModulePath it loads its own modules, not pwsh's (Expand-Archive).
    $r = Invoke-Native 'powershell.exe' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', 'irm https://herdr.dev/install.ps1 | iex') -Environment @{ PSModulePath = $null } -TimeoutSec 300
    Assert-That ($r.Code -eq 0) 'the herdr installer finished' "exit $($r.Code)"
    $script:Herdr = Join-Path $env:LOCALAPPDATA 'Programs\Herdr\bin\herdr.exe'
    Assert-That (Test-Path -LiteralPath $script:Herdr) "herdr.exe is at $script:Herdr"
    $null = Invoke-Herdr @('--version')
}

function Start-HerdrServer {
    Write-Step 'a headless herdr server on a private config'
    Write-Utf8 (Join-Path $env:XDG_CONFIG_HOME 'herdr\config.toml') @'
onboarding = false

[update]
version_check = false
manifest_check = false
'@
    $script:Server = Start-Process -FilePath $script:Herdr -ArgumentList 'server' -PassThru -WindowStyle Hidden `
        -WorkingDirectory $Root -RedirectStandardOutput (Join-Path $Out 'server.out.log') -RedirectStandardError (Join-Path $Out 'server.err.log')
    $up = Wait-Until { (Invoke-Herdr @('status', 'server') -Quiet).Out -match '(?m)^status: running' } 30
    $null = Invoke-Herdr @('status', 'server')
    Assert-That $up 'herdr status server: running'
}

# The plugin root as `herdr plugin install` leaves it: the manifest, its
# build-hook folder, and the binary its build hook would put in bin\.
function Register-Gitview {
    Write-Step 'gitview linked from this checkout'
    New-Item -ItemType Directory -Force -Path (Join-Path $Plugin 'bin') | Out-Null
    Copy-Item -LiteralPath (Join-Path $Repo 'herdr-plugin.toml') -Destination $Plugin
    Copy-Item -LiteralPath (Join-Path $Repo 'herdr') -Destination $Plugin -Recurse
    Copy-Item -LiteralPath $Binary -Destination (Join-Path $Plugin 'bin\herdr-gitview.exe')
    $r = Invoke-Herdr @('plugin', 'link', $Plugin)
    Assert-That ($r.Code -eq 0) 'herdr plugin link' "exit $($r.Code)"
    $r = Invoke-Herdr @('plugin', 'list')
    Assert-That ($r.Out -match 'chmarax\.gitview\b.*enabled') 'herdr plugin list: chmarax.gitview enabled'
}

# Two committed files, both edited and not staged: list order is cart, then payment.
function New-Scratch {
    Write-Step 'a scratch repo with two unstaged changes'
    New-Item -ItemType Directory -Force -Path $Scratch | Out-Null
    $git = { param([string[]]$a) $r = Invoke-Native 'git' (@('-C', $Scratch) + $a) -Quiet; if ($r.Code -ne 0) { throw "git $a : $($r.Err)" } }
    & $git @('init', '-q', '-b', 'main')
    & $git @('config', 'user.email', 'tui@ci')
    & $git @('config', 'user.name', 'tui')
    Write-Utf8 (Join-Path $Scratch 'cart.txt') "cart`n"
    Write-Utf8 (Join-Path $Scratch 'payment.txt') "pay`n"
    & $git @('add', '-A')
    & $git @('commit', '-qm', 'init')
    Write-Utf8 (Join-Path $Scratch 'cart.txt') "cart`ncheckout button`n"
    Write-Utf8 (Join-Path $Scratch 'payment.txt') "pay`npay with card`n"
    $r = Invoke-Native 'git' @('-C', $Scratch, 'status', '--short')
    Assert-That ($r.Out -match 'cart\.txt' -and $r.Out -match 'payment\.txt') 'git status: cart.txt and payment.txt modified'
}

function Open-Workspace {
    Write-Step 'a workspace on the scratch repo'
    $r = Invoke-Herdr @('workspace', 'create', '--cwd', $Scratch, '--label', 'shop', '--focus')
    Assert-That ($r.Code -eq 0) 'herdr workspace create --cwd <scratch> --focus' "exit $($r.Code)"
    $ok = Wait-Until { @(Get-Panes | Where-Object { $_.cwd -and $_.cwd -like "*shop*" }).Count -ge 1 } 20
    $null = Invoke-Herdr @('pane', 'list')
    Assert-That $ok 'a pane is open in the scratch repo'
}

function Invoke-Toggle {
    $r = Invoke-Herdr @('plugin', 'action', 'invoke', 'chmarax.gitview.toggle')
    Assert-That ($r.Code -eq 0) 'herdr plugin action invoke chmarax.gitview.toggle' "exit $($r.Code)"
}

# --- the scene -----------------------------------------------------------------

function Test-Gitview {
    Write-Step 'toggle: gitview opens its list and diff panes'
    Invoke-Toggle
    $opened = Wait-Until { (Get-PaneByTitle 'gitview: files') -and (Get-PaneByTitle 'gitview: diff') } 30
    $null = Invoke-Herdr @('pane', 'list')
    Assert-That $opened 'herdr pane list has "gitview: files" and "gitview: diff"'
    $list = (Get-PaneByTitle 'gitview: files').pane_id
    $diff = (Get-PaneByTitle 'gitview: diff').pane_id

    Write-Step 'the list shows both files; the diff pane shows the selected one'
    $null = Wait-Until { $t = Read-Pane $list; $t -match 'cart\.txt' -and $t -match 'payment\.txt' } 30
    $null = Wait-Until { (Read-Pane $diff) -match 'checkout button|pay with card' } 30
    $listText = Save-Pane $list '1-list'
    $diffText = Save-Pane $diff '1-diff'
    Assert-That ($listText -match 'cart\.txt') 'the list shows cart.txt'
    Assert-That ($listText -match 'payment\.txt') 'the list shows payment.txt'
    Assert-That ($diffText -match 'checkout button') "the diff pane shows cart.txt's change (checkout button)" 'the preview got no selection over the pipe'
    Assert-That ($diffText -notmatch 'pay with card') "the diff pane doesn't show payment.txt's change yet"

    Write-Step 'j in the list: the diff pane moves to payment.txt'
    $r = Invoke-Herdr @('pane', 'send-text', $list, 'j')
    Assert-That ($r.Code -eq 0) 'herdr pane send-text <list> j'
    $moved = Wait-Until { (Read-Pane $diff) -match 'pay with card' } 20
    $null = Save-Pane $list '2-list'
    $diffText = Save-Pane $diff '2-diff'
    Assert-That $moved "the diff pane shows payment.txt's change (pay with card)" 'the preview never got the new selection'
    Assert-That ($diffText -notmatch 'checkout button') "the diff pane no longer shows cart.txt's change"

    Write-Step 'toggle again: both panes close'
    Invoke-Toggle
    $closed = Wait-Until { -not (Get-PaneByTitle 'gitview: files') -and -not (Get-PaneByTitle 'gitview: diff') } 30
    $null = Invoke-Herdr @('pane', 'list')
    Assert-That $closed 'herdr pane list has no gitview pane'
}

# --- run -----------------------------------------------------------------------

$failed = $false
try {
    Write-Transcript "# gitview in the herdr TUI on Windows`n`ncommit: $(git -C $Repo rev-parse HEAD)`nbinary: $Binary`nroot: $Root"
    Install-Herdr
    Start-HerdrServer
    Register-Gitview
    New-Scratch
    Open-Workspace
    Test-Gitview
    Write-Transcript "`nRESULT: PASS"
} catch {
    $failed = $true
    Write-Transcript "`nRESULT: FAIL ($($_.Exception.Message))"
    if ($_.Exception -isnot [E2EFailure]) { Write-Transcript ($_.ScriptStackTrace) }
} finally {
    if ($script:Herdr -and (Test-Path -LiteralPath $script:Herdr)) {
        Write-Transcript "`n## Evidence"
        try {
            foreach ($p in Get-Panes) {
                Write-Transcript "pane $($p.pane_id): $(Get-PaneName $p)"
                $null = Save-Pane $p.pane_id ('end-' + ($p.pane_id -replace '[^\w-]', '_'))
            }
        } catch { Write-Transcript "pane dump failed: $($_.Exception.Message)" }
        $null = Invoke-Herdr @('plugin', 'log', 'list', '--plugin', 'chmarax.gitview', '--limit', '20') -TimeoutSec 20
        $null = Invoke-Herdr @('server', 'stop') -TimeoutSec 30
    }
    if ($script:Server -and -not $script:Server.HasExited) { $script:Server.Kill($true) }
    foreach ($dir in @($env:XDG_CONFIG_HOME, $env:XDG_STATE_HOME)) {
        if (Test-Path -LiteralPath $dir) {
            Get-ChildItem -LiteralPath $dir -Recurse -File -Include '*.log', '*.log.1' -ErrorAction SilentlyContinue |
                ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $Out ($_.Directory.Name + '-' + $_.Name)) -Force }
        }
    }
    Write-Utf8 (Join-Path $Out 'transcript.md') (($Transcript -join "`n") + "`n")
}
if ($failed) { exit 1 }
