# The Herdr app install end to end, without the app, on macOS, Linux and
# Windows (PowerShell 7). Ported from herdr-nvim's. It installs a release
# bundle through the bootstrap a person runs (install.sh; on Windows
# install.ps1 under Windows PowerShell 5.1) into a private app home, against
# a stand-in herdr-app and hc that are real exes (examples/herdr_app_stub.rs;
# its `check` really follows the mods' imports), and checks what a person and
# the app would see:
#
#   0. the stand-in's check fails a broken mod and passes a good one
#   1. a fresh install: the mods, the binary, config.json, this OS's keys, the
#      Changes slot, every mod checked before it went in
#  1b. with -ScriptUrl, on Windows: install.ps1 fetched with Windows
#      PowerShell 5.1's `irm` and run from memory, as the README's line runs it
#   2. the mods' engine, run as the app runs it (the stand-in's exec: no
#      environment of gitview's own): it finds its app and hc, and traces
#   3. again with nothing new: no mod is replaced (the app would reload it)
#   4. an upgrade that changes one mod replaces that mod only
#   5. a mods/gitview that isn't gitview's is refused, nothing changed
#   6. uninstall: keys.json and the layout byte for byte as before (CRLF on
#      Windows, as the app writes them), no gitview mod left
#
#   pwsh -NoProfile -File herdr-app/e2e/install-e2e.ps1 -Out e2e-out [-Bundle FILE] [-ScriptUrl URL]
#
# Without -Bundle it builds one (herdr-app/bundle.sh, from `cargo build
# --release`). -Out gets transcript.md (every command, its exit code and
# output, every assertion), stub-calls.jsonl (every herdr-app and hc call),
# and per step the app home's tree, keys.json and the layout. It exits 1 on
# the first failed assertion, after writing all of that.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'the steps read them from the script scope')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPositionalParameters', '', Justification = 'internal helpers')]
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Out,
    [string]$Bundle,
    [string]$ScriptUrl
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'common.ps1')

$Repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
$Exe = if ($IsWindows) { '.exe' } else { '' }
$Out = [IO.Path]::GetFullPath($Out, (Get-Location).Path)
if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Recurse -Force }
New-Item -ItemType Directory -Path $Out | Out-Null
$StubLog = Join-Path $Out 'stub-calls.jsonl'
$Base = if ($IsWindows) { if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { [IO.Path]::GetTempPath() } }
elseif (Test-Path -LiteralPath '/private/tmp') { '/private/tmp' } else { '/tmp' }
$Root = Join-Path $Base ('gv-e2e-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
$Mods = @('gitview', 'gitview-agents', 'gitview-ask', 'gitview-diff', 'gitview-keys', 'gitview-mark', 'gitview-sidebar', 'gitview-tab', 'gitview-tracing')

function Get-StubCall {
    if (-not (Test-Path -LiteralPath $StubLog)) { return @() }
    @(Get-Content -LiteralPath $StubLog -Encoding utf8 | ForEach-Object { $_ | ConvertFrom-Json })
}

# Every entry under `dir`, sorted: `d rel/` or `f rel size sha256[0..12]`.
function Get-TreeListing([string]$dir) {
    if (-not (Test-Path -LiteralPath $dir)) { return @('(absent)') }
    [string[]]$lines = @(Get-ChildItem -LiteralPath $dir -Recurse -Force | ForEach-Object {
            $rel = [IO.Path]::GetRelativePath($dir, $_.FullName).Replace('\', '/')
            if ($_.PSIsContainer) { "d $rel/" }
            else { "f $rel $($_.Length) $((Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.Substring(0, 12).ToLowerInvariant())" }
        })
    [Array]::Sort($lines, [StringComparer]::Ordinal)
    $lines
}

# A private app home (with a space in its path): Herdr's installed.json,
# the person's keys.json and personal layout `mine`, with the line ends the
# app writes (CRLF on Windows).
function Initialize-AppHome([string]$name) {
    $dir = Join-Path $Root "$name/app home"
    $fixtures = Join-Path $PSScriptRoot 'fixtures'
    $eol = if ($IsWindows) { "`r`n" } else { "`n" }
    foreach ($file in 'keys.json', 'layout-mine.json') {
        $text = (Get-Content -Raw -LiteralPath (Join-Path $fixtures $file)).Replace("`r`n", "`n").Replace("`n", $eol)
        $dest = if ($file -eq 'keys.json') { 'keys.json' } else { 'layouts/mine.json' }
        Write-Utf8 (Join-Path $dir $dest) $text
    }
    Write-Utf8 (Join-Path $dir 'installed.json') "{`"layout:main`": {`"version`": `"0.1.16`"}}$eol"
    $dir
}

function Save-Snapshot([string]$label, [string]$appHome) {
    $dir = Join-Path $Out $label
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    foreach ($file in 'keys.json', 'layouts/mine.json', 'mods/gitview/config.json') {
        $path = Join-Path $appHome $file
        if (Test-Path -LiteralPath $path) { Copy-Item -LiteralPath $path -Destination (Join-Path $dir (Split-Path -Leaf $file)) }
    }
    Get-TreeListing $appHome | Set-Content -LiteralPath (Join-Path $dir 'tree-app-home.txt') -Encoding utf8NoBOM
    Write-Transcript "`nsnapshot: $label/"
}

# The bootstrap a person runs: install.sh, or on Windows install.ps1 under
# Windows PowerShell 5.1.
function Invoke-Bootstrap([string]$archive, [string]$appHome, [switch]$Uninstall) {
    $environment = @{ HERDR_APP_HOME = $appHome; HERDR_APP_BIN = $StubApp; PATH = "$StubDir$([IO.Path]::PathSeparator)$env:PATH" }
    if ($IsWindows) {
        $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $Repo 'install.ps1'), '-App', '-Bundle', $archive, '-AppBin', $StubApp)
        if ($Uninstall) { $arguments += '-Uninstall' }
        # As a person's own Windows PowerShell starts: without pwsh's module path.
        $environment.PSModulePath = $null
        return Invoke-Native 'powershell.exe' $arguments $environment
    }
    $arguments = @((Join-Path $Repo 'install.sh'), '--app', '--bundle', $archive)
    if ($Uninstall) { $arguments += '--uninstall' }
    Invoke-Native 'sh' $arguments $environment
}

function Get-OurKeys {
    $file = Get-Content -Raw -LiteralPath (Join-Path $TreeA 'herdr-app/keys.json') | ConvertFrom-Json -AsHashtable
    $os = if ($IsWindows) { 'windows' } elseif ($IsMacOS) { 'macos' } else { 'linux' }
    $file[$os]
}

function Assert-Installed($result, [string]$appHome, [string]$what) {
    Assert-That ($result.Code -eq 0) "$what exits 0" "exit $($result.Code)"
    Assert-That ($result.Out -match 'gitview: installed into') "$what reports 'installed into'"
    foreach ($mod in $Mods) {
        Assert-That (Test-Path -LiteralPath (Join-Path $appHome "mods/$mod/main.js")) "mods/$mod is there"
    }
    $bin = Join-Path $appHome "mods/gitview/bin/herdr-gitview$Exe"
    Assert-That (Test-SameContent (Get-ByteContent $bin) (Get-ByteContent (Join-Path $TreeA "bin/herdr-gitview$Exe"))) 'the installed binary is the bundle''s'
    $config = Get-Content -Raw -LiteralPath (Join-Path $appHome 'mods/gitview/config.json') | ConvertFrom-Json
    Assert-That ([IO.Path]::GetFullPath($config.bin) -eq [IO.Path]::GetFullPath($bin)) 'config.json names the installed binary' $config.bin
    Assert-That ($config.herdr_app -eq $StubApp) 'config.json names the herdr-app found' $config.herdr_app
    Assert-That ([IO.Path]::GetFullPath($config.hc) -eq [IO.Path]::GetFullPath($StubHc)) 'config.json names the hc found on PATH' $config.hc
    $keys = Get-Content -Raw -LiteralPath (Join-Path $appHome 'keys.json') | ConvertFrom-Json -AsHashtable
    $ours = Get-OurKeys
    foreach ($section in $ours.Keys) {
        foreach ($key in $ours[$section].Keys) {
            Assert-That ($keys[$section][$key] -eq $ours[$section][$key]) "keys.json binds $section $key to $($ours[$section][$key]) (this OS's keys)"
        }
    }
    Assert-That ($keys.global['cmd-o'] -eq 'palette.open' -and $keys.terminal['ctrl-l'] -eq 'terminal.clear') 'keys.json keeps the person''s own keys'
    $layout = Get-Content -Raw -LiteralPath (Join-Path $appHome 'layouts/mine.json')
    Assert-That ($layout -match '"mod": "gitview"') 'the layout''s Changes slot shows gitview'
}

function Build-Bundle {
    Write-Transcript "`n## Build"
    $cargo = if ($Bundle) { @('build', '--release', '--example', 'herdr_app_stub') } else { @('build', '--release', '--bins', '--example', 'herdr_app_stub') }
    $built = Invoke-Native 'cargo' $cargo -Environment @{ CARGO_TERM_COLOR = 'never' }
    Assert-That ($built.Code -eq 0) "cargo $($cargo -join ' ')"
    $script:StubDir = Join-Path $Root 'bin'
    $script:StubApp = Join-Path $StubDir "herdr-app$Exe"
    $script:StubHc = Join-Path $StubDir "hc$Exe"
    New-Item -ItemType Directory -Force -Path $StubDir | Out-Null
    foreach ($stub in $StubApp, $StubHc) {
        Copy-Item -LiteralPath (Join-Path $Repo "target/release/examples/herdr_app_stub$Exe") -Destination $stub
    }
    $tarEnv = @{ COPYFILE_DISABLE = '1' }
    $tar = if ($IsWindows) { Join-Path $env:SystemRoot 'System32\tar.exe' } else { 'tar' }
    $bundles = Join-Path $Root 'bundles'
    if ($Bundle) {
        $script:BundleA = [IO.Path]::GetFullPath($Bundle, (Get-Location).Path)
    }
    else {
        $bash = if ($IsWindows) { Join-Path $env:ProgramFiles 'Git\bin\bash.exe' } else { 'bash' }
        $made = Invoke-Native $bash @(
            (Join-Path $Repo 'herdr-app/bundle.sh').Replace('\', '/'),
            (Join-Path $Repo "target/release/herdr-gitview$Exe").Replace('\', '/'),
            'e2e',
            (Join-Path $bundles 'a').Replace('\', '/')
        ) -Environment $tarEnv
        Assert-That ($made.Code -eq 0) 'herdr-app/bundle.sh makes bundle A'
        $script:BundleA = Join-Path $bundles 'a/herdr-gitview-app-e2e.tar.gz'
    }
    $tree = Join-Path $bundles 'a-tree'
    New-Item -ItemType Directory -Force -Path $tree | Out-Null
    Assert-That ((Invoke-Native $tar @('-xzf', $BundleA, '-C', $tree) -Environment $tarEnv).Code -eq 0) 'bundle A unpacks'
    $top = @(Get-ChildItem -LiteralPath $tree -Directory)[0]
    $script:TreeA = $top.FullName
    # Bundle B: A with gitview-keys changed.
    $treeB = Join-Path $bundles 'b-tree'
    New-Item -ItemType Directory -Force -Path $treeB | Out-Null
    Assert-That ((Invoke-Native $tar @('-xzf', $BundleA, '-C', $treeB) -Environment $tarEnv).Code -eq 0) 'bundle A unpacks for B'
    [IO.File]::AppendAllText((Join-Path $treeB "$($top.Name)/herdr-app/mods/gitview-keys/main.js"), "`n// install-e2e: bundle B`n", $Utf8)
    New-Item -ItemType Directory -Force -Path (Join-Path $bundles 'b') | Out-Null
    $script:BundleB = Join-Path $bundles "b/$($top.Name).tar.gz"
    Assert-That ((Invoke-Native $tar @('-czf', $BundleB, '-C', $treeB, $top.Name) -Environment $tarEnv).Code -eq 0) 'bundle B packs'
    Write-Utf8 "$BundleB.sha256" "$((Get-FileHash -LiteralPath $BundleB -Algorithm SHA256).Hash.ToLowerInvariant())  $($top.Name).tar.gz`n"
}

function Step-StubSelfCheck {
    Write-Transcript "`n## 0. The stand-in's check fails a broken mod and passes a good one"
    $broken = Join-Path $Root 'broken-mod'
    Write-Utf8 (Join-Path $broken 'mod.json') "{`"title`": `"broken`"}`n"
    Write-Utf8 (Join-Path $broken 'main.js') "import { x } from `"./engine.js`";`n"
    $result = Invoke-Native $StubApp @('check', $broken)
    Assert-That ($result.Code -eq 1 -and $result.Err.Contains('./engine.js')) 'check fails a main.js whose import does not resolve, and names it'
    foreach ($mod in $Mods) {
        $result = Invoke-Native $StubApp @('check', (Join-Path $TreeA "herdr-app/mods/$mod")) -Quiet
        Assert-That ($result.Code -eq 0) "check passes the bundle's $mod" $result.Err
    }
}

function Step-FreshInstall {
    Write-Transcript "`n## 1. Fresh install through the bootstrap"
    $script:PreKeys = Get-ByteContent (Join-Path $AppHome 'keys.json')
    $script:PreLayout = Get-ByteContent (Join-Path $AppHome 'layouts/mine.json')
    Save-Snapshot '00-before' $AppHome
    $since = @(Get-StubCall).Count
    $result = Invoke-Bootstrap $BundleA $AppHome
    Assert-Installed $result $AppHome 'the fresh install'
    $checked = @(Get-StubCall | Select-Object -Skip $since | Where-Object { $_.name -eq 'herdr-app' -and $_.argv[0] -eq 'check' -and $_.exit -eq 0 } |
            ForEach-Object { Split-Path -Leaf $_.argv[1] })
    foreach ($mod in $Mods) {
        Assert-That ($checked -contains $mod) "herdr-app check passed on the staged $mod (stub log)"
    }
    Assert-That (-not (Test-Path -LiteralPath (Join-Path $AppHome 'mods/.gitview-install'))) 'no staging folder is left'
    Save-Snapshot '01-fresh-install' $AppHome
}

function Step-OneLiner {
    if (-not $ScriptUrl) { return }
    Write-Transcript "`n## 1b. install.ps1 from $ScriptUrl, run from memory"
    if (-not $IsWindows) {
        Write-Transcript '- SKIP: the irm one-line install (Windows only)'
        return
    }
    $served = (Invoke-WebRequest -UseBasicParsing -Uri $ScriptUrl).Content
    if ($served -is [byte[]]) { $served = $Utf8.GetString($served) }
    $local = Get-Content -Raw -LiteralPath (Join-Path $Repo 'install.ps1')
    Assert-That ($served.Replace("`r`n", "`n") -eq $local.Replace("`r`n", "`n")) 'the URL serves this checkout''s install.ps1 (line endings aside)'
    $one = Initialize-AppHome 'oneliner'
    $url = Format-PsLiteral $ScriptUrl
    $environment = @{ PSModulePath = $null; HERDR_APP_HOME = $one; PATH = "$StubDir;$env:PATH" }
    $missing = Format-PsLiteral (Join-Path $Root 'no-such-bundle.tar.gz')
    $failed = Invoke-Native 'powershell.exe' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', "& ([scriptblock]::Create((irm $url))) -App -Bundle $missing -AppBin $(Format-PsLiteral $StubApp)") $environment
    Assert-That ($failed.Code -ne 0 -and $failed.Err.Contains('no bundle at')) 'a failing in-memory install exits non-zero and says why' "exit $($failed.Code)"
    Assert-That (-not (Test-Path -LiteralPath (Join-Path $one 'mods/gitview'))) 'and installs nothing'
    $result = Invoke-Native 'powershell.exe' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', "& ([scriptblock]::Create((irm $url))) -App -Bundle $(Format-PsLiteral $BundleA) -AppBin $(Format-PsLiteral $StubApp)") $environment
    Assert-Installed $result $one 'the in-memory install'
    Save-Snapshot '01b-oneliner' $one
}

function Step-EngineAsTheAppRunsIt {
    Write-Transcript "`n## 2. The mods' engine, run as the app runs it"
    $repoDir = Join-Path $Root 'repo with space'
    New-Item -ItemType Directory -Force -Path $repoDir | Out-Null
    foreach ($git in @('init', '-q', '-b', 'main'), @('config', 'core.autocrlf', 'false'), @('config', 'user.email', 't@t'), @('config', 'user.name', 't')) {
        Assert-That ((Invoke-Native 'git' (@('-C', $repoDir) + $git) -Quiet).Code -eq 0) "git $($git -join ' ')"
    }
    Write-Utf8 (Join-Path $repoDir 'a.txt') "one`n"
    $null = Invoke-Native 'git' @('-C', $repoDir, 'add', '.') -Quiet
    $null = Invoke-Native 'git' @('-C', $repoDir, 'commit', '-q', '-m', 'base') -Quiet
    Write-Utf8 (Join-Path $repoDir 'a.txt') "one`ntwo`n"
    Write-Utf8 (Join-Path $repoDir 'new.txt') "fresh`n"
    $config = Get-Content -Raw -LiteralPath (Join-Path $AppHome 'mods/gitview/config.json') | ConvertFrom-Json
    $trace = Join-Path $Root 'trace/engine.jsonl'
    # The stand-in's exec runs the binary with its own environment: none of
    # gitview's variables (the mods pass none).
    $result = Invoke-Native $StubApp @('exec', $config.bin, 'json', '--trace', $trace, 'status', '--repo', $repoDir) @{ HERDR_APP_HOME = $null; HERDR_APP_BIN = $null; GITVIEW_HC = $null; GITVIEW_HERDR_APP = $null }
    Assert-That ($result.Code -eq 0) 'json status through the stand-in''s exec exits 0' "exit $($result.Code)"
    $status = $result.Out | ConvertFrom-Json
    $files = @($status.sections | ForEach-Object { $_.files } | ForEach-Object { $_.path } | Sort-Object)
    Assert-That (($files -join ',') -eq 'a.txt,new.txt') 'it lists the repo''s changes' ($files -join ',')
    Assert-That ((Test-Path -LiteralPath $trace) -and ((Get-Content -LiteralPath $trace | ConvertFrom-Json).op -eq 'status')) 'json --trace wrote the op''s trace line'
    $since = @(Get-StubCall).Count
    $result = Invoke-Native $StubApp @('exec', $config.bin, 'json', 'sidebar', '--tab', 't1', '--mod', 'gitview-diff') @{ HERDR_APP_HOME = $null; HERDR_APP_BIN = $null; GITVIEW_HC = $null; GITVIEW_HERDR_APP = $null }
    $asked = @(Get-StubCall | Select-Object -Skip $since | Where-Object { $_.name -eq 'hc' -and $_.argv[0] -eq 'connect' })
    Assert-That ($asked.Count -ge 1) 'json sidebar asks the hc config.json names (no GITVIEW_HC)'
    $home_ = @(Get-StubCall | Select-Object -Skip $since | Where-Object { $_.name -eq 'herdr-app' } | Select-Object -First 1)
    Assert-That ($home_.Count -eq 1 -and [IO.Path]::GetFullPath($home_[0].HERDR_APP_HOME) -eq [IO.Path]::GetFullPath($AppHome)) 'and the herdr-app config.json names, for the app home it is installed in (no HERDR_APP_HOME)' ($home_ | ConvertTo-Json -Compress)
}

function Step-Again {
    Write-Transcript "`n## 3. Again with nothing new"
    $result = Invoke-Bootstrap $BundleA $AppHome
    Assert-Installed $result $AppHome 'the second install'
    Assert-That ($result.Out -match 'gitview: mods: none changed') 'no mod is replaced'
}

function Step-Upgrade {
    Write-Transcript "`n## 4. An upgrade that changes one mod"
    $before = Get-TreeListing (Join-Path $AppHome 'mods/gitview-diff')
    $result = Invoke-Bootstrap $BundleB $AppHome
    Assert-Installed $result $AppHome 'the upgrade'
    Assert-That ($result.Out -match 'gitview: mods: gitview-keys\r?\n') 'only gitview-keys is replaced' (($result.Out -split "`n" | Where-Object { $_ -match 'mods:' }) -join ' ')
    Assert-That ((Get-Content -Raw -LiteralPath (Join-Path $AppHome 'mods/gitview-keys/main.js')).Contains('install-e2e: bundle B')) 'gitview-keys is bundle B''s'
    Assert-That (((Get-TreeListing (Join-Path $AppHome 'mods/gitview-diff')) -join "`n") -eq ($before -join "`n")) 'gitview-diff is untouched'
    Save-Snapshot '04-upgrade' $AppHome
}

function Step-Foreign {
    Write-Transcript "`n## 5. A mods/gitview that isn't gitview's"
    $foreign = Initialize-AppHome 'foreign'
    Write-Utf8 (Join-Path $foreign 'mods/gitview/mod.json') "{`"title`": `"someone else`"}`n"
    $keys = Get-ByteContent (Join-Path $foreign 'keys.json')
    $result = Invoke-Bootstrap $BundleA $foreign
    Assert-That ($result.Code -ne 0) 'the install refuses' "exit $($result.Code)"
    Assert-That (($result.Out + $result.Err) -match "isn't gitview's") 'and says why'
    Assert-That ((Get-Content -Raw -LiteralPath (Join-Path $foreign 'mods/gitview/mod.json')).Contains('someone else')) 'the foreign mod is untouched'
    Assert-That (Test-SameContent (Get-ByteContent (Join-Path $foreign 'keys.json')) $keys) 'keys.json is untouched'
}

function Step-Uninstall {
    Write-Transcript "`n## 6. Uninstall through the bootstrap"
    $result = Invoke-Bootstrap $BundleB $AppHome -Uninstall
    Assert-That ($result.Code -eq 0) 'the uninstall exits 0' "exit $($result.Code)"
    $left = @(Get-ChildItem -LiteralPath (Join-Path $AppHome 'mods') -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '*gitview*' } | ForEach-Object Name)
    Assert-That ($left.Count -eq 0) 'no gitview mod is left' ($left -join ',')
    Assert-That (Test-SameContent (Get-ByteContent (Join-Path $AppHome 'keys.json')) $PreKeys) 'keys.json is byte for byte as before the install'
    Assert-That (Test-SameContent (Get-ByteContent (Join-Path $AppHome 'layouts/mine.json')) $PreLayout) 'the layout is byte for byte as before the install'
    Save-Snapshot '06-uninstalled' $AppHome
}

$exitCode = 0
try {
    Get-ChildItem env: | Where-Object { $_.Name -match '^(HERDR_|HC_|GITVIEW_)' } | ForEach-Object { Remove-Item -LiteralPath "env:$($_.Name)" }
    New-Item -ItemType Directory -Force -Path $Root | Out-Null
    Write-Transcript "# install-e2e on $([Runtime.InteropServices.RuntimeInformation]::OSDescription), PowerShell $($PSVersionTable.PSVersion)"
    Write-Transcript "`nroot: $Root"
    Build-Bundle
    $env:HERDR_STUB_LOG = $StubLog
    $AppHome = Initialize-AppHome 'main'
    Step-StubSelfCheck
    Step-FreshInstall
    Step-OneLiner
    Step-EngineAsTheAppRunsIt
    Step-Again
    Step-Upgrade
    Step-Foreign
    Step-Uninstall
    Write-Transcript "`n**install-e2e: all steps passed**"
}
catch [E2EFailure] {
    Write-Transcript "`n**install-e2e: FAILED: $($_.Exception.Message)**"
    $exitCode = 1
}
catch {
    Write-Transcript "`n**install-e2e: ERROR: $_**`n~~~`n$($_.ScriptStackTrace)`n~~~"
    $exitCode = 1
}
finally {
    if ($exitCode -ne 0 -and (Get-Variable -Name AppHome -ErrorAction SilentlyContinue) -and $AppHome) {
        try { Save-Snapshot 'failed' $AppHome } catch { Write-Transcript "could not snapshot: $_" }
    }
    Set-Content -LiteralPath (Join-Path $Out 'transcript.md') -Value $Transcript -Encoding utf8NoBOM
    if ($exitCode -eq 0) { Remove-Item -LiteralPath $Root -Recurse -Force -ErrorAction SilentlyContinue }
    else { [Console]::Out.WriteLine("private folders kept for a look: $Root") }
}
exit $exitCode
