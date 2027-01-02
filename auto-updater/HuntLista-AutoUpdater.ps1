# ============================================================
# Hunt Lista - Auto Updater (GUI) v2
# ============================================================

$ErrorActionPreference = 'Stop'
$helperPath = Join-Path $PSScriptRoot 'HuntLista-Data.ps1'
. $helperPath

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$RawUrl = "https://raw.githubusercontent.com/frethborn/HuntLista/main/HuntLista/Data.lua"
$ConfigPath = Join-Path $PSScriptRoot "auto-updater-config.txt"

$script:addonDir = $null
$script:running = $false
$script:closing = $false
$script:updateShell = $null
$script:updateInvocation = $null

function Write-Log {
    param([string]$msg, [string]$color = "White")
    $ts = Get-Date -Format "HH:mm:ss"
    try {
        $script:box.SelectionStart = $script:box.TextLength
        $script:box.SelectionColor = [System.Drawing.Color]::FromName($color)
        if (-not $script:box.SelectionColor.IsKnownColor) {
            $script:box.SelectionColor = [System.Drawing.Color]::LightGray
        }
        $script:box.AppendText("[$ts] $msg`r`n")
        $script:box.ScrollToCaret()
    } catch {
        Write-Host "[$ts] $msg"
    }
}

function Find-AddonDir {
    $candidates = @(
        "${env:ProgramFiles(x86)}\World of Warcraft\_forever_\Interface\AddOns\HuntLista",
        "${env:ProgramFiles}\World of Warcraft\_forever_\Interface\AddOns\HuntLista",
        "$env:USERPROFILE\Games\World of Warcraft\_forever_\Interface\AddOns\HuntLista",
        "D:\World of Warcraft\_forever_\Interface\AddOns\HuntLista",
        "E:\World of Warcraft\_forever_\Interface\AddOns\HuntLista",
        "C:\Games\World of Warcraft\_forever_\Interface\AddOns\HuntLista",
        "D:\Games\World of Warcraft\_forever_\Interface\AddOns\HuntLista"
    )
    if (Test-Path -LiteralPath $ConfigPath -PathType Leaf) {
        $saved = (Get-Content -LiteralPath $ConfigPath -Raw -ErrorAction SilentlyContinue)
        if ($saved) {
            $saved = $saved.Trim()
            if (Test-HuntListaAddonDir $saved) { return (Resolve-Path -LiteralPath $saved).ProviderPath }
        }
    }
    foreach ($p in $candidates) {
        if (Test-HuntListaAddonDir $p) { return $p }
    }
    return $null
}

function Save-Config {
    if ($script:addonDir) {
        try { $script:addonDir | Set-Content -LiteralPath $ConfigPath -Encoding UTF8 -Force } catch {}
    }
}

function Set-AddonDirFromInput {
    $path = $script:txtPath.Text.Trim()
    if (-not (Test-HuntListaAddonDir $path)) {
        $script:lblStatus.Text = "Status: BLAD"
        $script:lblStatus.ForeColor = [System.Drawing.Color]::Red
        Write-Log "Wybierz folder addona zawierajacy HuntLista.toc." "Red"
        return $false
    }
    $script:addonDir = (Resolve-Path -LiteralPath $path).ProviderPath
    Save-Config
    return $true
}

function Update-Controls {
    $busy = $null -ne $script:updateInvocation
    $script:txtPath.ReadOnly = $script:running -or $busy -or $script:closing
    $script:btnBrowse.Enabled = -not $script:txtPath.ReadOnly
    $script:btnNow.Enabled = -not ($busy -or $script:closing)
    $script:btnToggle.Enabled = -not $script:closing -and ($script:running -or -not $busy)
}

function Update-Data {
    if ($script:updateInvocation -or $script:closing) { return }
    if (-not (Test-HuntListaAddonDir $script:addonDir)) {
        $script:lblStatus.Text = "Status: BLAD"
        $script:lblStatus.ForeColor = [System.Drawing.Color]::Red
        Write-Log "W folderze addona brakuje pliku HuntLista.toc." "Red"
        return
    }

    $target = Join-Path $script:addonDir "Data.lua"
    $shell = $null
    try {
        $shell = [System.Management.Automation.PowerShell]::Create()
        $worker = {
            param($helper, $uri, $target)
            $ErrorActionPreference = 'Stop'
            $ProgressPreference = 'SilentlyContinue'
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            . $helper
            Update-HuntListaData -Uri $uri -TargetPath $target
        }
        [void]$shell.AddScript($worker.ToString()).AddArgument($helperPath).AddArgument($RawUrl).AddArgument($target)
        $invocation = $shell.BeginInvoke()
    } catch {
        if ($shell) { $shell.Dispose() }
        $script:lblStatus.Text = "Status: BLAD"
        $script:lblStatus.ForeColor = [System.Drawing.Color]::Red
        Write-Log "BLAD: $($_.Exception.GetBaseException().Message)" "Red"
        return
    }
    $script:updateShell = $shell
    $script:updateInvocation = $invocation
    $script:lblStatus.Text = "Status: pobieranie..."
    $script:lblStatus.ForeColor = [System.Drawing.Color]::Orange
    Update-Controls
    $script:completionTimer.Start()
}

function Complete-Update {
    if (-not $script:updateInvocation -or -not $script:updateInvocation.IsCompleted) { return $false }
    $script:completionTimer.Stop()
    try {
        $result = $script:updateShell.EndInvoke($script:updateInvocation)
        $info = $result[0]
        if ($null -eq $info) { throw 'Brak wyniku aktualizacji.' }
        $script:lblVersion.Text = "Wersja danych: $($info.Version)"
        $script:lblPlayers.Text = "Graczy na liscie: $($info.PlayerCount)"
        $script:lblLast.Text = "Ostatnie sprawdzenie: $(Get-Date -Format 'HH:mm:ss')"
        if ($info.Status -eq 'OlderVersion') {
            $script:lblStatus.Text = "Status: pominieto starsza wersje"
            $script:lblStatus.ForeColor = [System.Drawing.Color]::Orange
            Write-Log "Pominieto starsza wersje $($info.DownloadedVersion). Zostaje $($info.Version)." "Orange"
        } else {
            $script:lblStatus.Text = if ($info.Status -eq 'Unchanged') { "Status: lista aktualna" } else { "Status: OK" }
            $script:lblStatus.ForeColor = [System.Drawing.Color]::LightGreen
            Write-Log "$($script:lblStatus.Text)  v=$($info.Version)  graczy=$($info.PlayerCount)" "LightGreen"
        }
    } catch {
        $script:lblStatus.Text = "Status: BLAD"
        $script:lblStatus.ForeColor = [System.Drawing.Color]::Red
        Write-Log "BLAD: $($_.Exception.GetBaseException().Message)" "Red"
    } finally {
        $script:updateShell.Dispose()
        $script:updateShell = $null
        $script:updateInvocation = $null
        Update-Controls
    }
    return $true
}

function Set-TimerInterval {
    $mins = [Math]::Max(1, [int]$script:numInterval.Value)
    $script:timer.Interval = $mins * 60 * 1000
    return $mins
}

function Set-Running {
    param([bool]$on)
    $script:running = $on
    Update-Controls
    if ($on) {
        $mins = Set-TimerInterval
        $script:timer.Start()
        $script:btnToggle.Text = "Stop auto"
        $script:btnToggle.BackColor = [System.Drawing.Color]::LightCoral
        Write-Log "Auto-update WLaczony co $mins min." "Cyan"
        Update-Data
    } else {
        $script:timer.Stop()
        $script:btnToggle.Text = "Start auto"
        $script:btnToggle.BackColor = [System.Drawing.Color]::LightGreen
        Write-Log "Auto-update wylaczony." "Cyan"
    }
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "Hunt Lista - Auto Updater"
$form.Size = New-Object System.Drawing.Size(520, 420)
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = "FixedSingle"
$form.MaximizeBox = $false
$form.BackColor = [System.Drawing.Color]::FromArgb(30, 30, 30)
$form.ForeColor = [System.Drawing.Color]::WhiteSmoke

$fontTitle = New-Object System.Drawing.Font("Segoe UI", 12, [System.Drawing.FontStyle]::Bold)
$fontNorm = New-Object System.Drawing.Font("Segoe UI", 9)

$lblTitle = New-Object System.Windows.Forms.Label
$lblTitle.Text = "Hunt Lista - Auto Updater"
$lblTitle.Font = $fontTitle
$lblTitle.ForeColor = [System.Drawing.Color]::IndianRed
$lblTitle.Location = New-Object System.Drawing.Point(16, 12)
$lblTitle.AutoSize = $true
$form.Controls.Add($lblTitle)

$lblPath = New-Object System.Windows.Forms.Label
$lblPath.Text = "Folder addona:"
$lblPath.Font = $fontNorm
$lblPath.Location = New-Object System.Drawing.Point(16, 48)
$lblPath.AutoSize = $true
$form.Controls.Add($lblPath)

$txtPath = New-Object System.Windows.Forms.TextBox
$txtPath.Location = New-Object System.Drawing.Point(16, 70)
$txtPath.Size = New-Object System.Drawing.Size(360, 24)
$txtPath.BackColor = [System.Drawing.Color]::FromArgb(45, 45, 45)
$txtPath.ForeColor = [System.Drawing.Color]::White
$form.Controls.Add($txtPath)
$script:txtPath = $txtPath

$btnBrowse = New-Object System.Windows.Forms.Button
$btnBrowse.Text = "Wybierz..."
$btnBrowse.Location = New-Object System.Drawing.Point(386, 68)
$btnBrowse.Size = New-Object System.Drawing.Size(100, 26)
$btnBrowse.FlatStyle = "Flat"
$btnBrowse.BackColor = [System.Drawing.Color]::FromArgb(60, 60, 60)
$btnBrowse.ForeColor = [System.Drawing.Color]::White
$btnBrowse.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "Wybierz folder HuntLista (AddOns\HuntLista)"
    if ($dlg.ShowDialog() -eq "OK") {
        $script:txtPath.Text = $dlg.SelectedPath
        if (Set-AddonDirFromInput) { Write-Log "Sciezka: $script:addonDir" }
    }
})
$form.Controls.Add($btnBrowse)
$script:btnBrowse = $btnBrowse

$lblInt = New-Object System.Windows.Forms.Label
$lblInt.Text = "Interwal (minuty):"
$lblInt.Font = $fontNorm
$lblInt.Location = New-Object System.Drawing.Point(16, 108)
$lblInt.AutoSize = $true
$form.Controls.Add($lblInt)

$numInterval = New-Object System.Windows.Forms.NumericUpDown
$numInterval.Location = New-Object System.Drawing.Point(140, 106)
$numInterval.Size = New-Object System.Drawing.Size(60, 24)
$numInterval.Minimum = 1
$numInterval.Maximum = 120
$numInterval.Value = 5
$numInterval.BackColor = [System.Drawing.Color]::FromArgb(45, 45, 45)
$numInterval.ForeColor = [System.Drawing.Color]::White
$numInterval.Add_ValueChanged({
    if ($script:running) {
        $mins = Set-TimerInterval
        Write-Log "Nowy interwal: co $mins min." "Cyan"
    }
})
$form.Controls.Add($numInterval)
$script:numInterval = $numInterval

$btnNow = New-Object System.Windows.Forms.Button
$btnNow.Text = "Update teraz"
$btnNow.Location = New-Object System.Drawing.Point(220, 104)
$btnNow.Size = New-Object System.Drawing.Size(110, 28)
$btnNow.FlatStyle = "Flat"
$btnNow.BackColor = [System.Drawing.Color]::FromArgb(70, 100, 160)
$btnNow.ForeColor = [System.Drawing.Color]::White
$btnNow.Add_Click({
    if (Set-AddonDirFromInput) { Update-Data }
})
$form.Controls.Add($btnNow)
$script:btnNow = $btnNow

$btnToggle = New-Object System.Windows.Forms.Button
$btnToggle.Text = "Start auto"
$btnToggle.Location = New-Object System.Drawing.Point(340, 104)
$btnToggle.Size = New-Object System.Drawing.Size(146, 28)
$btnToggle.FlatStyle = "Flat"
$btnToggle.BackColor = [System.Drawing.Color]::LightGreen
$btnToggle.ForeColor = [System.Drawing.Color]::Black
$btnToggle.Add_Click({
    if ($script:running) {
        Set-Running $false
    } elseif (Set-AddonDirFromInput) {
        Set-Running $true
    }
})
$form.Controls.Add($btnToggle)
$script:btnToggle = $btnToggle

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Text = "Status: gotowy"
$lblStatus.Font = $fontNorm
$lblStatus.Location = New-Object System.Drawing.Point(16, 148)
$lblStatus.AutoSize = $true
$lblStatus.ForeColor = [System.Drawing.Color]::LightGray
$form.Controls.Add($lblStatus)
$script:lblStatus = $lblStatus

$lblVersion = New-Object System.Windows.Forms.Label
$lblVersion.Text = "Wersja danych: -"
$lblVersion.Location = New-Object System.Drawing.Point(16, 172)
$lblVersion.AutoSize = $true
$form.Controls.Add($lblVersion)
$script:lblVersion = $lblVersion

$lblPlayers = New-Object System.Windows.Forms.Label
$lblPlayers.Text = "Graczy na liscie: -"
$lblPlayers.Location = New-Object System.Drawing.Point(200, 172)
$lblPlayers.AutoSize = $true
$form.Controls.Add($lblPlayers)
$script:lblPlayers = $lblPlayers

$lblLast = New-Object System.Windows.Forms.Label
$lblLast.Text = "Ostatnie sprawdzenie: -"
$lblLast.Location = New-Object System.Drawing.Point(16, 194)
$lblLast.AutoSize = $true
$form.Controls.Add($lblLast)
$script:lblLast = $lblLast

$lblHint = New-Object System.Windows.Forms.Label
$lblHint.Text = "Po update w grze wpisz:  /reload"
$lblHint.ForeColor = [System.Drawing.Color]::Gold
$lblHint.Location = New-Object System.Drawing.Point(16, 218)
$lblHint.AutoSize = $true
$form.Controls.Add($lblHint)

$box = New-Object System.Windows.Forms.RichTextBox
$box.Location = New-Object System.Drawing.Point(16, 248)
$box.Size = New-Object System.Drawing.Size(470, 120)
$box.ReadOnly = $true
$box.BackColor = [System.Drawing.Color]::FromArgb(20, 20, 20)
$box.ForeColor = [System.Drawing.Color]::LightGray
$box.Font = New-Object System.Drawing.Font("Consolas", 8.5)
$form.Controls.Add($box)
$script:box = $box

$timer = New-Object System.Windows.Forms.Timer
$timer.Add_Tick({ Update-Data })
$script:timer = $timer
$completionTimer = New-Object System.Windows.Forms.Timer
$completionTimer.Interval = 100
$completionTimer.Add_Tick({
    if ((Complete-Update) -and $script:closing) { $form.Close() }
})
$script:completionTimer = $completionTimer

$script:addonDir = Find-AddonDir
if ($script:addonDir) {
    $txtPath.Text = $script:addonDir
    Write-Log "Znaleziono addon: $script:addonDir" "LightGreen"
} else {
    Write-Log "Ustaw sciezke do folderu HuntLista." "Orange"
}
Write-Log "Gotowy. Kliknij Update teraz albo Start auto."

$form.Add_FormClosing({
    param($sender, $eventArgs)
    $script:timer.Stop()
    if ($script:updateInvocation) {
        # Let the worker release the file lock and remove temporary files.
        $eventArgs.Cancel = $true
        $script:closing = $true
        Update-Controls
        $script:lblStatus.Text = "Status: zamykanie po zakonczeniu aktualizacji..."
    }
})

try {
    [void]$form.ShowDialog()
} finally {
    $completionTimer.Dispose()
    $timer.Dispose()
    $form.Dispose()
}
