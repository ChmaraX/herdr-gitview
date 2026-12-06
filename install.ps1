# gitview's installer on Windows, for the Herdr desktop app, the herdr TUI, or
# both: the twin of install.sh. Windows PowerShell 5.1 or PowerShell 7; no Git
# Bash, no admin.
#
#   irm https://raw.githubusercontent.com/ChmaraX/herdr-gitview/main/install.ps1 | iex
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/ChmaraX/herdr-gitview/main/install.ps1))) -App
#
#   install.ps1 [-App] [-Tui] [-Uninstall] [-Version vX.Y.Z] [-Bundle FILE] [-AppHome DIR] [-AppBin PATH]
#
# With neither -App nor -Tui: whichever Herdr is installed (both if both).
# Run it again to upgrade.
#
# App: downloads the release's app bundle (herdr-gitview.exe and the mods),
# checks it against the release's SHA-256, unpacks it with Windows' own tar,
# and runs its `herdr-gitview app-install` with the app open. -Uninstall
# takes it out.
#
# TUI: `herdr plugin install ChmaraX/herdr-gitview` (or `herdr plugin update`).

# Everything runs in this one script block's scope: under `irm | iex` the
# script runs in the caller's session, whose variables and settings it must
# not change, and which it must not end (a failure throws). Run as a file
# (-File), a failure is exit 1, which Windows PowerShell 5.1 doesn't make of
# every error on its own.
try {
& {
    param(
        [switch]$App,
        [switch]$Tui,
        [switch]$Uninstall,
        [string]$Version,
        [string]$Bundle,
        [string]$AppHome,
        [string]$AppBin
    )

    # What was asked, in one place the functions below read.
    $o = [pscustomobject]@{
        App = [bool]$App; Tui = [bool]$Tui; Uninstall = [bool]$Uninstall; Version = $Version
        Bundle = $Bundle; AppHome = $AppHome; AppBin = $AppBin
    }
    Set-StrictMode -Version 2.0
    $ErrorActionPreference = "Stop"
    $ProgressPreference = "SilentlyContinue"
    $repo = "ChmaraX/herdr-gitview"
    $plugin = "chmarax.gitview"

    function Say([string]$message) { [Console]::Out.WriteLine("gitview: $message") }

    # A Windows program from System32 by full path: never Git's curl or tar
    # that a PATH may put first.
    function System32([string]$name) {
        $path = Join-Path $env:SystemRoot "System32\$name"
        if (-not (Test-Path -LiteralPath $path)) { throw "gitview: no $path (Windows 10 1803 or later has it)" }
        $path
    }

    # One argument as the program's command line spells it (the rules
    # CommandLineToArgvW and Rust read back).
    function Quote([string]$arg) {
        if ($arg -ne "" -and $arg -notmatch '[\s"]') { return $arg }
        $out = '"'
        $slashes = 0
        foreach ($c in $arg.ToCharArray()) {
            if ($c -eq '\') { $slashes++; continue }
            if ($c -eq '"') { $out += ('\' * (2 * $slashes + 1)) + '"' }
            else { $out += ('\' * $slashes) + $c }
            $slashes = 0
        }
        $out + ('\' * (2 * $slashes)) + '"'
    }

    # Runs a program on this console (its prompts, output and errors are the
    # person's) and returns its exit code. Not `&`: Windows PowerShell 5.1
    # turns a native program's stderr into errors when output is redirected.
    function Invoke-Program([string]$path, [string[]]$arguments) {
        $info = New-Object System.Diagnostics.ProcessStartInfo
        $info.FileName = $path
        $info.Arguments = (@($arguments) | ForEach-Object { Quote $_ }) -join " "
        $info.UseShellExecute = $false
        $process = [System.Diagnostics.Process]::Start($info)
        $process.WaitForExit()
        $process.ExitCode
    }

    function Get-AppHome {
        if ($o.AppHome) { return $o.AppHome }
        if ($env:HERDR_APP_HOME) { return $env:HERDR_APP_HOME }
        Join-Path $HOME ".config\herdr-app"
    }

    function Test-App {
        (Get-Command herdr-app.exe -CommandType Application -ErrorAction SilentlyContinue) -or
            (Get-Process -Name herdr-app -ErrorAction SilentlyContinue) -or
            (Test-Path -LiteralPath (Get-AppHome))
    }

    function Test-Tui {
        [bool](Get-Command herdr -CommandType Application -ErrorAction SilentlyContinue)
    }

    function Get-Target {
        # A 32-bit PowerShell on 64-bit Windows reports the real machine in PROCESSOR_ARCHITEW6432.
        $arch = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
        # ARM64 Windows 11 runs the x64 build; the probe below says if it can't.
        if ($arch -eq "AMD64" -or $arch -eq "ARM64") { return "x86_64-pc-windows-msvc" }
        throw "gitview: no prebuilt herdr-gitview for $arch; build from source (README: Development)"
    }

    function Save-Url([string]$url, [string]$path) {
        $code = Invoke-Program (System32 "curl.exe") @("--fail", "--silent", "--show-error", "--location", "--retry", "2", "--output", $path, $url)
        if ($code -ne 0) { throw "gitview: could not download $url (releases before the Windows app bundle have none)" }
    }

    function Install-App {
        $work = Join-Path ([System.IO.Path]::GetTempPath()) ("gitview-" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
        New-Item -ItemType Directory -Path $work | Out-Null
        try {
            $archive = Join-Path $work "app.tar.gz"
            if ($o.Bundle) {
                if (-not (Test-Path -LiteralPath $o.Bundle)) { throw "gitview: no bundle at $($o.Bundle)" }
                Copy-Item -LiteralPath $o.Bundle -Destination $archive
                if (Test-Path -LiteralPath "$($o.Bundle).sha256") { Copy-Item -LiteralPath "$($o.Bundle).sha256" -Destination "$archive.sha256" }
            }
            else {
                $name = "herdr-gitview-app-$(Get-Target).tar.gz"
                $base = if ($o.Version) { "https://github.com/$repo/releases/download/$($o.Version)" } else { "https://github.com/$repo/releases/latest/download" }
                Say "downloading $name ($(if ($o.Version) { $o.Version } else { 'latest' }))"
                Save-Url "$base/$name" $archive
                Save-Url "$base/$name.sha256" "$archive.sha256"
            }
            if (Test-Path -LiteralPath "$archive.sha256") {
                $want = ((Get-Content -LiteralPath "$archive.sha256" -TotalCount 1) -split '\s+')[0].ToLowerInvariant()
                $sha = [Security.Cryptography.SHA256]::Create()
                $stream = [IO.File]::OpenRead($archive)
                try { $got = (($sha.ComputeHash($stream) | ForEach-Object { $_.ToString("x2") }) -join "") }
                finally { $stream.Dispose(); $sha.Dispose() }
                if ($got -ne $want) { throw "gitview: the bundle does not match its SHA-256; nothing installed" }
            }
            if ((Invoke-Program (System32 "tar.exe") @("-xzf", $archive, "-C", $work)) -ne 0) {
                throw "gitview: could not unpack the bundle"
            }
            $dir = Get-ChildItem -LiteralPath $work -Directory -Filter "herdr-gitview-app-*" | Select-Object -First 1
            $exe = if ($dir) { Join-Path $dir.FullName "bin\herdr-gitview.exe" } else { $null }
            if (-not $exe -or -not (Test-Path -LiteralPath $exe)) { throw "gitview: the bundle has no bin\herdr-gitview.exe" }
            # The binary runs here (`json` with no op: an error, exit 1);
            # anything else (blocked, another architecture) means it can't.
            $info = New-Object System.Diagnostics.ProcessStartInfo
            $info.FileName = $exe
            $info.Arguments = "json"
            $info.UseShellExecute = $false
            $info.RedirectStandardOutput = $true
            $probe = [System.Diagnostics.Process]::Start($info)
            $answer = $probe.StandardOutput.ReadToEnd()
            $probe.WaitForExit()
            if ($probe.ExitCode -ne 1 -or $answer -notmatch '"error"') { throw "gitview: the prebuilt herdr-gitview does not run on this machine (exit $($probe.ExitCode)); build from source (README: Development)" }

            $arguments = @("app-install")
            if ($o.Uninstall) { $arguments += "--uninstall" }
            if ($o.AppHome) { $arguments += @("--home", $o.AppHome) }
            if ($o.AppBin) { $arguments += @("--app-bin", $o.AppBin) }
            $code = Invoke-Program $exe $arguments
            if ($code -ne 0) { throw "gitview: the install stopped (exit $code)" }
        }
        finally {
            Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    function Install-Tui {
        $herdr = Get-Command herdr -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $herdr) { throw "gitview: the herdr TUI is not installed (https://herdr.dev)" }
        $listed = (& $herdr.Path plugin list 2>$null) | Where-Object { $_ -like "*- $plugin *" } | Select-Object -First 1
        if ($o.Uninstall) {
            if (-not $listed) { Say "the TUI plugin is not installed"; return }
            & $herdr.Path plugin uninstall $plugin
            Say "removed the TUI plugin"
        }
        elseif ($listed -and $listed -like "*``[local:*") {
            Say "the TUI plugin is linked from a checkout ($listed); left as it is"
        }
        elseif ($listed) {
            & $herdr.Path plugin update --yes $plugin
            Say "updated the TUI plugin"
        }
        else {
            & $herdr.Path plugin install --yes $repo
            Say "installed the TUI plugin; bind its keys in herdr's config.toml (https://github.com/$repo/blob/main/TUI.md#install)"
        }
    }

    $wantApp = [bool]$o.App
    $wantTui = [bool]$o.Tui
    if (-not $wantApp -and -not $wantTui) {
        $wantApp = [bool](Test-App)
        $wantTui = Test-Tui
        if (-not $wantApp -and -not $wantTui) { throw "gitview: found neither the Herdr app nor the herdr TUI; install one first (https://herdr.dev)" }
    }
    if ($wantApp) { Install-App }
    if ($wantTui) { Install-Tui }
} @args
}
catch {
    if (-not $MyInvocation.MyCommand.Path) { throw }
    [Console]::Error.WriteLine($_)
    exit 1
}
