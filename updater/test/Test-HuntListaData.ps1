param([string]$FixtureDirectory, [string]$RepositoryRoot)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $RepositoryRoot 'updater/HuntLista-Data.ps1')
$utf8 = New-Object System.Text.UTF8Encoding($false, $true)
$script:checks = 0
function Check($Condition, $Message) { if (-not $Condition) { throw $Message } }
function Reject([scriptblock]$Action) {
    $failed = $false
    try { & $Action | Out-Null } catch { $failed = $true }
    Check $failed 'Expected an error, not a success result'
}
function Case($Name, [scriptblock]$Action) {
    try { & $Action; $script:checks++ } catch { throw ($Name + ': ' + $_.Exception.Message) }
}
$cases = ConvertFrom-Json ([System.IO.File]::ReadAllText((Join-Path $FixtureDirectory 'cases.json'), $utf8))
foreach ($case in $cases) {
    Case $case.name {
        if ($case.accepted) {
            $info = [HuntLista.UpdateDataParser]::Parse($case.content)
            Check ($info.Version -ceq $case.version) 'Version differs from bot parser'
            Check ($info.LastUpdate -ceq $case.lastUpdate) 'Timestamp differs from bot parser'
            Check ($info.PlayerCount -eq $case.count) 'Count differs from bot parser'
        } else { Reject { [HuntLista.UpdateDataParser]::Parse($case.content) } }
    }
}
$original = [System.IO.File]::ReadAllText((Join-Path $FixtureDirectory 'valid.lua'), $utf8)
$next = $original.Replace('test-v1', 'test-v2')
$target = Join-Path $FixtureDirectory 'Data.lua'
$backup = $target + '.bak'
function Same($Path, $Expected) { Check ([System.IO.File]::ReadAllText($Path, $utf8) -ceq $Expected) ('Changed unexpectedly: ' + $Path) }
Case 'first install' {
    $info = Save-HuntListaData -Content $original -TargetPath $target
    Check ($info.Version -eq 'test-v1' -and $info.PlayerCount -eq 1) 'Wrong install metadata'
    Same $target $original
    Check (-not (Test-Path -LiteralPath $backup)) 'Unexpected backup on first install'
}
Case 'replace and back up valid data' {
    Save-HuntListaData -Content $next -TargetPath $target | Out-Null
    Same $target $next
    Same $backup $original
}
Case 'repeat invalid downloads cannot erase the last good backup' {
    1..2 | ForEach-Object { Reject { Save-HuntListaData -Content 'HuntLista_Data = {' -TargetPath $target } }
    Same $target $next
    Same $backup $original
}
Case 'rejected syntax fixtures never replace installed data or its backup' {
    foreach ($case in $cases) {
        if (-not $case.accepted) { Reject { Save-HuntListaData -Content $case.content -TargetPath $target } }
    }
    Same $target $next
    Same $backup $original
}
Case 'no-op preserves previous backup' {
    $info = Save-HuntListaData -Content $next -TargetPath $target
    Check ($info.Status -eq 'Unchanged') 'Identical data was reported as updated'
    Same $backup $original
}
Case 'ordered versions protect both installed data and backup' {
    $versionTarget = Join-Path $FixtureDirectory 'versioned.lua'
    $v9 = $original.Replace('test-v1', '2026-12-10.9')
    $v10 = $original.Replace('test-v1', '2026-12-10.10')
    $nextDay = $original.Replace('test-v1', '2026-12-11.1')
    Save-HuntListaData -Content $v9 -TargetPath $versionTarget | Out-Null
    $info = Save-HuntListaData -Content $v10 -TargetPath $versionTarget
    Check ($info.Status -eq 'Updated') 'Revision 10 must follow revision 9'
    $info = Save-HuntListaData -Content $v9 -TargetPath $versionTarget
    Check ($info.Status -eq 'OlderVersion' -and $info.Version -eq '2026-12-10.10' -and $info.DownloadedVersion -eq '2026-12-10.9') 'Wrong skipped-version metadata'
    Same $versionTarget $v10
    Same ($versionTarget + '.bak') $v9
    Save-HuntListaData -Content $nextDay -TargetPath $versionTarget | Out-Null
    $info = Save-HuntListaData -Content $v10 -TargetPath $versionTarget
    Check ($info.Status -eq 'OlderVersion') 'An older date with a higher revision was accepted'
    Same $versionTarget $nextDay
    Same ($versionTarget + '.bak') $v10
}
Case 'repair invalid local data without backing it up' {
    [System.IO.File]::WriteAllText($target, 'HuntLista_Data = {', $utf8)
    Save-HuntListaData -Content $next -TargetPath $target | Out-Null
    Same $target $next
    Same $backup $original
}
Case 'repair invalid local UTF-8 without backing it up' {
    [System.IO.File]::WriteAllBytes($target, [byte[]]@(255, 254, 255))
    Save-HuntListaData -Content $next -TargetPath $target | Out-Null
    Same $target $next
    Same $backup $original
}
Case 'locked destination aborts without success or data loss' {
    $lock = [System.IO.File]::Open($target, 'Open', 'Read', 'None')
    try { Reject { Save-HuntListaData -Content $original -TargetPath $target } } finally { $lock.Dispose() }
    Same $target $next
    Same $backup $original
}
Case 'backup write failure aborts without truncating live data' {
    $lock = [System.IO.File]::Open($backup, 'Open', 'Read', 'None')
    try { Reject { Save-HuntListaData -Content $original -TargetPath $target } } finally { $lock.Dispose() }
    Same $target $next
    Same $backup $original
}

# Download bytes exactly as Invoke-WebRequest -OutFile would, with no network.
function Invoke-WebRequest {
    param($Uri, [switch]$UseBasicParsing, $TimeoutSec, $OutFile, $ErrorAction)
    [System.IO.File]::WriteAllBytes($OutFile, $script:downloadBytes)
    if ($script:downloadFailure) { throw 'Simulated interrupted download' }
}
Case 'invalid UTF-8 download leaves installation unchanged' {
    $script:downloadBytes = [byte[]]@(255)
    Reject { Update-HuntListaData -Uri 'https://unused.invalid/' -TargetPath $target }
    Same $target $next
    Same $backup $original
}
Case 'interrupted download leaves installation unchanged' {
    $script:downloadBytes = $utf8.GetBytes('HuntLista_Data = {')
    $script:downloadFailure = $true
    Reject { Update-HuntListaData -Uri 'https://unused.invalid/' -TargetPath $target }
    $script:downloadFailure = $false
    Same $target $next
    Same $backup $original
}
Case 'valid UTF-8 download uses parsed metadata and atomic backup' {
    $script:downloadBytes = $utf8.GetBytes($original)
    $info = Update-HuntListaData -Uri 'https://unused.invalid/' -TargetPath $target
    Check ($info.Version -eq 'test-v1' -and $info.PlayerCount -eq 1) 'Wrong downloaded metadata'
    Same $target $original
    Same $backup $next
}

# Exercise the GUI handlers with their real PowerShell worker and a controlled download.
Add-Type -AssemblyName System.Drawing
$tokens = $null; $errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $RepositoryRoot 'auto-updater/HuntLista-AutoUpdater.ps1'), [ref]$tokens, [ref]$errors)
Check ($errors.Count -eq 0) 'GUI script syntax error'
foreach ($functionName in @('Find-AddonDir', 'Save-Config', 'Set-AddonDirFromInput', 'Update-Controls', 'Update-Data', 'Complete-Update', 'Set-TimerInterval', 'Set-Running')) {
    $definition = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $functionName }, $true)
    . ([scriptblock]::Create($definition.Extent.Text))
}
function Write-Log { param($msg, $color) }
function EventHandler($Event, $Control) {
    $handler = $ast.Find({ param($node)
        $node -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and
        $node.Member.Value -eq $Event -and $node.Expression.VariablePath.UserPath -eq $Control
    }, $true)
    return $handler.Arguments[0].ScriptBlock.GetScriptBlock()
}
function New-TestTimer {
    $timer = [pscustomobject]@{ Interval = 0; Active = $false }
    $timer | Add-Member ScriptMethod Start { $this.Active = $true }
    $timer | Add-Member ScriptMethod Stop { $this.Active = $false }
    return $timer
}
function Wait-Fixture([scriptblock]$Condition) {
    $timeout = [Diagnostics.Stopwatch]::StartNew()
    while (-not (& $Condition)) {
        Check ($timeout.Elapsed.TotalSeconds -lt 6) 'Timed out waiting for the GUI worker'
        Start-Sleep -Milliseconds 20
    }
}
function Finish-GuiUpdate {
    Wait-Fixture { $script:updateInvocation.IsCompleted }
    Check (Complete-Update) 'No completed GUI update'
    Check (-not $script:completionTimer.Active -and -not $script:updateShell -and -not $script:updateInvocation) 'Worker resources retained'
}

$helperPath = Join-Path $FixtureDirectory 'gui-helper.ps1'
Copy-Item -LiteralPath (Join-Path $RepositoryRoot 'auto-updater/HuntLista-Data.ps1') -Destination (Join-Path $FixtureDirectory 'gui-real-helper.ps1')
@'
. (Join-Path $PSScriptRoot 'gui-real-helper.ps1')
$script:guiFixtureRoot = $PSScriptRoot
function Invoke-WebRequest {
    param($Uri, [switch]$UseBasicParsing, $TimeoutSec, $OutFile, $ErrorAction)
    $gate = Join-Path $script:guiFixtureRoot 'gui-paused'
    if ([System.IO.File]::Exists($gate)) {
        [System.IO.File]::WriteAllText((Join-Path $script:guiFixtureRoot 'gui-started'), '')
        $timeout = [Diagnostics.Stopwatch]::StartNew()
        while ([System.IO.File]::Exists($gate)) {
            if ($timeout.Elapsed.TotalSeconds -ge 8) { throw 'Fixture did not release the download' }
            Start-Sleep -Milliseconds 20
        }
    }
    [System.IO.File]::Copy((Join-Path $script:guiFixtureRoot 'gui-remote.lua'), $OutFile)
}
'@ | Set-Content -LiteralPath $helperPath -Encoding UTF8
$guiRemote = Join-Path $FixtureDirectory 'gui-remote.lua'
$ConfigPath = Join-Path $FixtureDirectory 'gui-config.txt'
$RawUrl = 'https://unused.invalid/'
$script:addonDir = $FixtureDirectory
$script:running = $false
$script:closing = $false
$script:updateShell = $null
$script:updateInvocation = $null
$script:lblStatus = [pscustomobject]@{ Text = ''; ForeColor = $null }
$script:lblVersion = [pscustomobject]@{ Text = '' }
$script:lblPlayers = [pscustomobject]@{ Text = '' }
$script:lblLast = [pscustomobject]@{ Text = '' }
$script:txtPath = [pscustomobject]@{ Text = ''; ReadOnly = $false }
$script:btnBrowse = [pscustomobject]@{ Enabled = $true }
$script:btnNow = [pscustomobject]@{ Enabled = $true }
$script:btnToggle = [pscustomobject]@{ Enabled = $true; Text = ''; BackColor = $null }
$script:numInterval = [pscustomobject]@{ Value = 5 }
$script:timer = New-TestTimer
$script:completionTimer = New-TestTimer
$form = [pscustomobject]@{ Closed = $false }
$form | Add-Member ScriptMethod Close { $this.Closed = $true }

Case 'GUI reports rejected data as failure and does not change files' {
    [System.IO.File]::WriteAllText($guiRemote, 'HuntLista_Data = {', $utf8)
    Update-Data
    Finish-GuiUpdate
    Check ($script:lblStatus.Text -eq 'Status: BLAD') 'GUI did not report failure'
    Same $target $original
    Same $backup $next
}
Case 'GUI reports parsed metadata only after success' {
    [System.IO.File]::WriteAllText($guiRemote, $next, $utf8)
    Update-Data
    Finish-GuiUpdate
    Check ($script:lblStatus.Text -eq 'Status: OK') 'GUI rejected valid data'
    Check ($script:lblVersion.Text -eq 'Wersja danych: test-v2') 'GUI version mismatch'
    Check ($script:lblPlayers.Text -eq 'Graczy na liscie: 1') 'GUI player count mismatch'
    Same $target $next
    Same $backup $original
}
$guiDirectory = Join-Path $FixtureDirectory 'gui-path[1]'
[void][System.IO.Directory]::CreateDirectory($guiDirectory)
$guiTarget = Join-Path $guiDirectory 'Data.lua'
try {
    Case 'existing directory without TOC is rejected before downloading or saving the path' {
        $script:txtPath.Text = $guiDirectory
        & (EventHandler 'Add_Click' 'btnNow')
        Check ($script:lblStatus.Text -eq 'Status: BLAD' -and -not $script:updateInvocation) 'GUI accepted the wrong folder'
        Check (-not [System.IO.File]::Exists($ConfigPath)) 'Invalid folder was saved to config'
        Reject { Update-HuntListaData -Uri 'https://unused.invalid/' -TargetPath $guiTarget }
        Reject { Save-HuntListaData -Content $original -TargetPath $guiTarget }
        Check (-not [System.IO.File]::Exists($guiTarget) -and -not [System.IO.File]::Exists($guiTarget + '.update.lock')) 'Wrong folder was touched'
    }
    [System.IO.File]::WriteAllText((Join-Path $guiDirectory 'HuntLista.toc'), '')
    Case 'Update now uses the edited literal directory instead of cached state' {
        $script:addonDir = $FixtureDirectory
        $script:txtPath.Text = $guiDirectory
        [System.IO.File]::WriteAllText($guiRemote, $original, $utf8)
        & (EventHandler 'Add_Click' 'btnNow')
        Finish-GuiUpdate
        Check ($script:addonDir -ceq $guiDirectory) 'Stale GUI directory retained'
        Check ((Find-AddonDir) -ceq $guiDirectory) 'Saved GUI directory did not restore literally'
        Same $guiTarget $original
        Same $target $next
    }
    Case 'GUI reports a skipped download using the installed metadata' {
        $installed = $original.Replace('test-v1', '2026-12-10.10')
        [System.IO.File]::WriteAllText($guiTarget, $installed, $utf8)
        [System.IO.File]::WriteAllText($guiRemote, $original.Replace('test-v1', '2026-12-10.9'), $utf8)
        & (EventHandler 'Add_Click' 'btnNow')
        Finish-GuiUpdate
        Check ($script:lblStatus.Text -eq 'Status: pominieto starsza wersje') 'Older download was not reported'
        Check ($script:lblVersion.Text -eq 'Wersja danych: 2026-12-10.10') 'GUI did not show installed version'
        Same $guiTarget $installed
        Check (-not [System.IO.File]::Exists($guiTarget + '.bak')) 'Skipped update created a backup'
    }
    Case 'manual and scheduled updates cannot overlap, and Stop works during a slow download' {
        $gate = Join-Path $FixtureDirectory 'gui-paused'
        $started = Join-Path $FixtureDirectory 'gui-started'
        [System.IO.File]::WriteAllText($gate, '')
        $script:addonDir = $FixtureDirectory
        $script:txtPath.Text = $guiDirectory
        try {
            & (EventHandler 'Add_Click' 'btnToggle')
            Wait-Fixture { [System.IO.File]::Exists($started) }
            Check ($script:addonDir -ceq $guiDirectory -and $script:timer.Active) 'Start used the wrong directory'
            Check ($script:txtPath.ReadOnly -and -not $script:btnBrowse.Enabled -and -not $script:btnNow.Enabled) 'Update controls not locked while busy'
            Check ($script:timer.Interval -eq 300000) 'Start used the wrong interval'
            $script:numInterval.Value = 7
            & (EventHandler 'Add_ValueChanged' 'numInterval')
            Check ($script:timer.Interval -eq 420000) 'Changed interval ignored while running'
            $invocation = $script:updateInvocation
            & (EventHandler 'Add_Tick' 'timer')
            & (EventHandler 'Add_Click' 'btnNow')
            Check ([object]::ReferenceEquals($invocation, $script:updateInvocation)) 'Started another download'
            Check (-not (Complete-Update) -and $script:completionTimer.Active) 'Completion blocked before download was ready'
            & (EventHandler 'Add_Click' 'btnToggle')
            Check (-not $script:timer.Active -and -not $script:running -and -not $invocation.IsCompleted) 'Stop waited for the download'
            $script:numInterval.Value = 5
            & (EventHandler 'Add_ValueChanged' 'numInterval')
            Check (-not $script:timer.Active) 'Changing the interval restarted a stopped timer'
            Check ($script:txtPath.ReadOnly -and -not $script:btnToggle.Enabled) 'Busy controls unlocked too soon'
        } finally {
            [System.IO.File]::Delete($gate)
        }
        Finish-GuiUpdate
        Check (-not $script:txtPath.ReadOnly -and $script:btnBrowse.Enabled -and $script:btnNow.Enabled) 'Idle controls not restored'
    }
    Case 'invalid edited path cannot silently update the old directory' {
        $script:addonDir = $FixtureDirectory
        $script:txtPath.Text = Join-Path $FixtureDirectory 'missing-addon'
        & (EventHandler 'Add_Click' 'btnNow')
        Same $target $next
        Check ($script:lblStatus.Text -eq 'Status: BLAD') 'Missing directory not reported'
    }
    Case 'closing waits asynchronously for the worker and then closes the form' {
        $gate = Join-Path $FixtureDirectory 'gui-paused'
        [System.IO.File]::WriteAllText($gate, '')
        $script:txtPath.Text = $guiDirectory
        try {
            & (EventHandler 'Add_Click' 'btnToggle')
            $closeArgs = [pscustomobject]@{ Cancel = $false }
            & (EventHandler 'Add_FormClosing' 'form') $form $closeArgs
            Check ($closeArgs.Cancel -and $script:closing -and -not $script:timer.Active -and -not $form.Closed) 'Close did not defer while downloading'
            Check (-not $script:btnToggle.Enabled) 'Controls still allowed starting an update while closing'
        } finally {
            [System.IO.File]::Delete($gate)
        }
        Wait-Fixture { $script:updateInvocation.IsCompleted }
        & (EventHandler 'Add_Tick' 'completionTimer')
        Check ($form.Closed -and -not $script:updateInvocation -and -not $script:completionTimer.Active) 'Close did not complete after the download'
    }
    Check (-not [System.IO.File]::Exists((Join-Path $guiDirectory 'Data.lua.update.lock'))) 'GUI update lock leaked'
    Check (@(Get-ChildItem -LiteralPath $guiDirectory -Filter '.HuntLista-*.tmp').Count -eq 0) 'GUI staging file leaked'
} finally {
    # Only files in this freshly-created fixture directory, no recursive deletion.
    foreach ($file in [System.IO.Directory]::GetFiles($guiDirectory)) { [System.IO.File]::Delete($file) }
    [System.IO.Directory]::Delete($guiDirectory)
}
Check (@(Get-ChildItem -LiteralPath $FixtureDirectory -Filter '.HuntLista-*.tmp').Count -eq 0) 'Staging files leaked after success/failure'
Check (@(Get-ChildItem -LiteralPath $FixtureDirectory -Filter '*.update.lock').Count -eq 0) 'Update locks leaked after success/failure'
Write-Output ('PASS: updater checks ' + $script:checks + ' on PowerShell ' + $PSVersionTable.PSVersion)
