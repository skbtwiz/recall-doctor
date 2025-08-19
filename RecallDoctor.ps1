# ============================================================================
# File:        RecallDoctor.ps1
# Name:        Recall Doctor
# Purpose:     Diagnose and fix Windows Recall setup issues on Windows 11.
# Author:      Shivam Agarwal
# Version:     1.0.0
# License:     Apache-2.0
# Copyright:   (c) 2025 Shivam Agarwal
# 
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
# 
#     http://www.apache.org/licenses/LICENSE-2.0
# 
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
# Requirements:
#   - Windows 11 24H2 or later (Build >= 26100)
#   - PowerShell 7+
#   - Run as Administrator for fix operations
# Usage:
#   pwsh -NoLogo -NoProfile -File "<path_to_script>\RecallDoctor.ps1" `
#       [-DryRun] [-FixDetected] [-ApplyAll] [-NoRestartPrompt] [-TryEnableESS] `
#       [-LogPath <path>] [-RollbackESSBackup <dir>] [-NoBanner] [-Color auto|always|never]
# Parameters:
#   -ApplyAll                  Apply all recommended fixes without prompting.
#   -FixDetected               Apply fixes only for detected issues.
#   -TryEnableESS              Attempt to enable Enhanced Sign-in Security.
#   -DryRun                    Do not change system state; show intended actions.
#   -NoRestartPrompt           Suppress restart prompts after applying changes.
#   -LogPath <path>            Optional path for log file output.
#   -RollbackESSBackup <dir>   Restore registry from a backup created by this script.
#   -NoBanner                  Skip startup banner (useful for automation/logs).
#   -Color                     Control color output: auto (default), always, never. Honors NO_COLOR env var.
# Repository:   <https://example.com/your-repo>
# Issues:       <https://example.com/your-repo/issues>
# ----------------------------------------------------------------------------

param(
    [switch]$ApplyAll,
    [switch]$FixDetected,
    [switch]$TryEnableESS,
    [switch]$DryRun,
    [switch]$NoRestartPrompt,
    [string]$LogPath,
    [switch]$RollbackESSBackup,
    [switch]$NoBanner,
    [ValidateSet('auto','always','never')][string]$Color = 'auto'
)

$script:ScriptVersion = '1.0.0'

# --- Color Handling (theme-friendly) ---
Function Initialize-ColorMode {
    $script:ColorInit = $true
    if ($env:NO_COLOR) { $script:UseColor = $false; return }
    switch ($Color) {
        'never'  { $script:UseColor = $false }
        'always' { $script:UseColor = $true }
        default  {
            # Auto: enable colors for interactive hosts unless rendering is Plain
            $supports = $true
            try { if ($PSStyle -and $PSStyle.OutputRendering -eq 'Plain') { $supports = $false } } catch {}
            $script:UseColor = $supports
        }
    }
}

Function Write-Host {
    [CmdletBinding()] param(
        [Parameter(Position=0, ValueFromRemainingArguments=$true)]
        $Object,
        [ConsoleColor]$ForegroundColor,
        [ConsoleColor]$BackgroundColor,
        [switch]$NoNewline,
        [string]$Separator
    )
    if (-not $script:ColorInit) { Initialize-ColorMode }
    $params = @{}
    if ($PSBoundParameters.ContainsKey('Object'))       { $params.Object = $Object }
    if ($PSBoundParameters.ContainsKey('NoNewline'))     { $params.NoNewline = $NoNewline }
    if ($PSBoundParameters.ContainsKey('Separator'))     { $params.Separator = $Separator }
    if ($script:UseColor -and $PSBoundParameters.ContainsKey('ForegroundColor')) { $params.ForegroundColor = $ForegroundColor }
    if ($script:UseColor -and $PSBoundParameters.ContainsKey('BackgroundColor')) { $params.BackgroundColor = $BackgroundColor }
    Microsoft.PowerShell.Utility\Write-Host @params
}

Function Show-RecallDoctorBanner {
    $banner = @'

    ░█▀▄░█▀▀░█▀▀░█▀█░█░░░█░░░░░█▀▄░█▀█░█▀▀░▀█▀░█▀█░█▀▄
    ░█▀▄░█▀▀░█░░░█▀█░█░░░█░░░░░█░█░█░█░█░░░░█░░█░█░█▀▄
    ░▀░▀░▀▀▀░▀▀▀░▀░▀░▀▀▀░▀▀▀░░░▀▀░░▀▀▀░▀▀▀░░▀░░▀▀▀░▀░▀                                          

'@
    Write-Host $banner -ForegroundColor Cyan
    Write-Host "        Diagnose & Fix Recall Setup Issues`n`n" -ForegroundColor White
}

if (-not $NoBanner) {
    Show-RecallDoctorBanner
    Start-Sleep -Milliseconds 500
}

# Suppress noisy errors; individual cmdlets also use -ErrorAction SilentlyContinue
$ErrorActionPreference = 'SilentlyContinue'

### Central Config and Helpers
Function Get-Config {
    return [pscustomobject]@{
        Thresholds = [pscustomobject]@{
            MinBuild = 26100
            MinRAMGB = 16
            MinLogicalProcessors = 8
            MinSystemDriveCapacityGB = 256
            EnableThresholdGB = 50
            PauseThresholdGB = 25
        }
        Registry = [pscustomobject]@{
            LsaPath = 'HKLM:SYSTEM\CurrentControlSet\Control\Lsa'
            PolicyManagerDefaultSettings = 'HKLM:SOFTWARE\Microsoft\PolicyManager\default\Settings'
            PolicyManagerCurrentWindowsAI = 'HKLM:SOFTWARE\Microsoft\PolicyManager\current\device\WindowsAI'
            BiometricsPolicy = 'HKLM:SOFTWARE\Policies\Microsoft\Biometrics'
            BiometricsCurrent = 'HKLM:SOFTWARE\Microsoft\PolicyManager\current\device\Biometrics'
        }
        FeatureNameCandidates = @('Recall','Microsoft-Windows-Recall')
        LogsBase = "$env:ProgramData\RecallDoctor\logs"
    }
}

Function Get-SystemStatus {
    $status = [pscustomobject]@{
        Edition                 = $null
        OSInfo                  = $null
        WbioStatus              = 'Unknown'   # Running | Stopped | NotFound | Unknown
        HelloConfigured         = $null       # $true/$false/$null
        SMode                   = $false
        ESS                     = $null       # $true/$false/$null
        DeviceEncryptionEnabled = $false
        RecallFeatureName       = $null
        RecallFeatureState      = $null       # Enabled/Disabled/Unknown
        Policy_AllowRecall      = $null       # 1/0/$null
        Policy_DisableAI        = $null       # 1/0/$null
        BiometricsDisabled      = $false
        BiometricsGp            = $null
        BiometricsMdm           = $null
        TpmPresent              = $false
        TpmReady                = $false
        TpmWmiDetected          = $false
        FreeSpace               = $null       # From Get-FreeSpaceState
    }

    try { $status.Edition = Get-WindowsEdition } catch {}
    try { $status.OSInfo  = Get-OSBuildInfo } catch {}

    # Wbio service
    try {
        $wbio = Get-Service -Name WbioSrvc -ErrorAction SilentlyContinue
        if ($wbio -and $wbio.Status -eq 'Running') { $status.WbioStatus = 'Running' }
        elseif ($wbio) { $status.WbioStatus = 'Stopped' }
        else { $status.WbioStatus = 'NotFound' }
    } catch { $status.WbioStatus = 'Unknown' }

    # Hello configured (best effort)
    try {
        $helloKey = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Authentication\LogonUI" -ErrorAction SilentlyContinue
        $status.HelloConfigured = [bool]$helloKey
    } catch { $status.HelloConfigured = $null }

    # S mode hint
    $status.SMode = ($status.OSInfo -and $status.OSInfo.ProductName -match '(?i)S\s*mode')

    # ESS
    $status.ESS = Test-ESS

    # Device Encryption
    $status.DeviceEncryptionEnabled = Test-DeviceEncryptionEnabled

    # Recall optional feature
    try {
        $fname = Get-RecallFeatureName
        if ($fname) {
            $feat = Get-WindowsOptionalFeature -Online -FeatureName $fname -ErrorAction SilentlyContinue
            $status.RecallFeatureName = $fname
            if ($feat) { $status.RecallFeatureState = $feat.State } else { $status.RecallFeatureState = 'Unknown' }
        }
    } catch {}

    # Policies
    $polBase = "HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\WindowsAI"
    try { $status.Policy_AllowRecall = (Get-ItemProperty -Path (Join-Path $polBase 'AllowRecallEnablement') -ErrorAction SilentlyContinue).Value } catch {}
    try { $status.Policy_DisableAI  = (Get-ItemProperty -Path (Join-Path $polBase 'DisableAIDataAnalysis') -ErrorAction SilentlyContinue).Value } catch {}

    # Biometrics policies
    try { $bioGp = Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Biometrics" -ErrorAction SilentlyContinue; $status.BiometricsGp = $bioGp.Enabled } catch {}
    try { $bioMdm = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\Biometrics" -ErrorAction SilentlyContinue; $status.BiometricsMdm = $bioMdm.Enabled } catch {}
    if (($status.BiometricsGp -eq 0) -or ($status.BiometricsMdm -eq 0)) { $status.BiometricsDisabled = $true }

    # TPM
    try {
        $tpm = Get-Tpm -ErrorAction SilentlyContinue
        if ($tpm) { $status.TpmPresent = [bool]$tpm.TpmPresent; $status.TpmReady = [bool]$tpm.TpmReady }
    } catch {}
    if (-not $status.TpmPresent) {
        try {
            $tpmWmi = Get-WmiObject -Namespace root\cimv2\security\microsofttpm -Class Win32_Tpm -ErrorAction SilentlyContinue
            if ($tpmWmi) { $status.TpmWmiDetected = [bool]$tpmWmi.IsEnabled_InitialValue }
        } catch {}
    }

    # Free space
    $status.FreeSpace = Get-FreeSpaceState

    return $status
}

Function Initialize-Logging {
    param([string]$Path)
    $cfg = Get-Config
    $default = Join-Path $cfg.LogsBase ("RecallDoctor_" + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.log')
    $script:LogPath = if ($Path) { $Path } else { $default }
    try {
        $dir = Split-Path -Parent $script:LogPath
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    } catch {
        $script:LogPath = Join-Path $env:TEMP ("RecallDoctor_" + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.log')
    }
}

Function Write-Log {
    param([string]$Message)
    if (-not $script:LogPath) { return }
    try { "$(Get-Date -Format o) `t $Message" | Out-File -FilePath $script:LogPath -Append -Encoding UTF8 } catch {}
}

Function Get-FreeSpaceState {
    $cfg = Get-Config
    $obj = [pscustomobject]@{ FreeGB = $null; BelowPause=$false; BelowEnable=$false }
    try {
        $sys = Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='" + $env:SystemDrive + "'") -ErrorAction SilentlyContinue
        if ($sys) {
            $obj.FreeGB = [math]::Round(($sys.FreeSpace / 1GB), 2)
            $obj.BelowPause  = ($obj.FreeGB -lt $cfg.Thresholds.PauseThresholdGB)
            $obj.BelowEnable = ($obj.FreeGB -lt $cfg.Thresholds.EnableThresholdGB)
        }
    } catch {}
    return $obj
}

Function Get-RecallFeatureName {
    $cfg = Get-Config
    foreach ($name in $cfg.FeatureNameCandidates) {
        try {
            $f = Get-WindowsOptionalFeature -Online -FeatureName $name -ErrorAction SilentlyContinue
            if ($f) { return $name }
        } catch {}
    }
    # Fallback: enumerate and look for recall-like
    try {
        $all = Get-WindowsOptionalFeature -Online -ErrorAction SilentlyContinue
        $hit = $all | Where-Object { $_.Name -match '(?i)Recall' } | Select-Object -First 1
        if ($hit) { return $hit.Name }
    } catch {}
    return $null
}

Function Get-GuidanceMap {
    return @{
        Hello       = "- Open Settings > Accounts > Sign-in options > Set up a PIN/Windows Hello (Face/Fingerprint)."
        TPM         = "- Reboot > Enter BIOS/UEFI > Security > Enable TPM (Intel PTT/AMD fTPM) > Save & Exit."
        Wbio        = "- Service: Windows Biometric Service (WbioSrvc) should be Automatic and Running."
        FreeSpace50 = "- Free up space on C: (Disk Cleanup, uninstall apps, move files). Needs >= 50 GB to enable; snapshots pause < 25 GB."
        FreeSpace25 = "- Free up space on C:. Snapshots pause when free space < 25 GB."
        ESS         = "- ESS is required on Copilot+ PCs. Update BIOS/UEFI, OEM camera/fingerprint drivers, and ensure VBS/TPM are enabled."
        Recall      = "- Enable the Recall optional component (Enable-WindowsOptionalFeature -Online -FeatureName 'Recall' or resolved name)."
        BitLocker   = "- Turn on Device Encryption or BitLocker for the system drive (Settings > Privacy & security > Device encryption or BitLocker)."
        PolicyAllow = "- Configure policy AllowRecallEnablement=1 via Intune/MDM or local policy (managed devices)."
        PolicyAI    = "- Configure policy DisableAIDataAnalysis=0 to let users opt-in to snapshots."
    }
}

Function Restore-ESSBackup {
    param([string]$BackupDir)
    if (-not $BackupDir) { Write-Host "No backup directory specified." -ForegroundColor Yellow; return }
    if (-not (Test-Path $BackupDir)) { Write-Host "Backup directory not found: $BackupDir" -ForegroundColor Red; return }
    $lsaBak = Join-Path $BackupDir 'lsa.reg'
    $pmBak  = Join-Path $BackupDir 'policy_settings.reg'
    if (Test-Path $lsaBak) { & reg.exe import $lsaBak | Out-Null }
    if (Test-Path $pmBak)  { & reg.exe import $pmBak  | Out-Null }
    Write-Host "Restored ESS-related registry backups from $BackupDir" -ForegroundColor Green
    Write-Log "Restored ESS registry backups from $BackupDir"
}

Function Test-IsAdmin {
    try {
        $currentIdentity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($currentIdentity)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}

# Evaluate elevation status early and inform the user
$script:IsAdmin = Test-IsAdmin
if (-not $script:IsAdmin) {
    Write-Host "Note: PowerShell is not running as Administrator. Some fixes may require elevation." -ForegroundColor Yellow
}

# Initialize logging
Initialize-Logging -Path $LogPath
Write-Host "Recall Doctor v$($script:ScriptVersion)" -ForegroundColor Cyan
Write-Host "Log file: ${script:LogPath}" -ForegroundColor DarkGray
Write-Log "Script started. Admin=${script:IsAdmin}"
$script:RestartRequired = $false

# Optional: rollback ESS from a prior backup and exit
if ($RollbackESSBackup) {
    $bk = Read-Host "Enter ESS backup folder path (contains lsa.reg and policy_settings.reg)"
    Restore-ESSBackup -BackupDir $bk
    Write-Host "Rollback completed. Exiting." -ForegroundColor Cyan
    Write-Log "Rollback requested and processed from $bk"
    exit
}

### Function: Get Windows Edition
Function Get-WindowsEdition {
    try {
        $edition = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion").EditionID
        return $edition
    } catch {
        return "Unknown"
    }
}

### Function: Detect if this is a Copilot+ PC (Robust Check)
Function Get-OSBuildInfo {
    try {
        $cv = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion"
        return [pscustomobject]@{
            DisplayVersion = $cv.DisplayVersion
            CurrentBuild   = [int]$cv.CurrentBuildNumber
            UBR            = [int]$cv.UBR
            ProductName    = $cv.ProductName
            EditionID      = $cv.EditionID
        }
    } catch {
        return [pscustomobject]@{
            DisplayVersion = $null
            CurrentBuild   = 0
            UBR            = 0
            ProductName    = $null
            EditionID      = $null
        }
    }
}

Function Test-IsHome {
    try {
        $os = Get-OSBuildInfo
        return ($os.ProductName -match '(?i)Home' -or $os.EditionID -match '(?i)Core|CoreSingleLanguage|CoreN|Home')
    } catch { return $false }
}

Function Test-HasNPU {
    try {
        # Heuristic: look for known NPU identifiers exposed via PnP
        $devices = Get-CimInstance Win32_PnPEntity -ErrorAction SilentlyContinue
        if (-not $devices) { return $false }
        $npuMatches = $devices | Where-Object {
            $_.Name -match '(?i)\b(NPU|Neural Processing|AI Boost|XDNA|Hexagon|VPU)\b' -or
            ($_.Class -and $_.Class -match '(?i)Processor' -and $_.Name -match '(?i)Neural')
        }
        if (-not $npuMatches) { return $false }
        # Consider device working state where available (ConfigManagerErrorCode == 0)
        $working = $npuMatches | Where-Object { $_.PSObject.Properties.Name -contains 'ConfigManagerErrorCode' -and $_.ConfigManagerErrorCode -eq 0 }
        if ($working -and $working.Count -gt 0) { return $true }
        # If state unknown, fall back to presence
        return $true
    } catch {
        return $false
    }
}

# Verify ESS by checking Biometrics Operational log Event ID 1108 mentioning Virtual Secure Mode
Function Test-ESS {
    try {
        $log = Get-WinEvent -ListLog 'Microsoft-Windows-Biometrics/Operational' -ErrorAction SilentlyContinue
        if (-not $log) { return $null }
        $events = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Biometrics/Operational'; Id = 1108 } -MaxEvents 25 -ErrorAction SilentlyContinue
        if (-not $events) { return $null }
        foreach ($e in $events) {
            if ($e.Message -match '(?i)Virtual Secure Mode') { return $true }
        }
        return $false
    } catch { return $null }
}

# Check Device Encryption / BitLocker protection on system drive
Function Test-DeviceEncryptionEnabled {
    try {
        $bl = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction SilentlyContinue
        if ($bl) { return (($bl.ProtectionStatus -eq 'On') -or ($bl.ProtectionStatus -eq 1)) }
    } catch {}
    try {
        $out = & manage-bde -status $env:SystemDrive 2>$null
        if ($LASTEXITCODE -eq 0 -and $out) {
            return ($out -match '(?i)Protection\s+Status:\s*Protection\s+On')
        }
    } catch {}
    return $false
}

Function Test-CopilotPC {
    try {
        $os = Get-OSBuildInfo
        $cs = Get-CimInstance Win32_ComputerSystem
        $ramGB = [math]::Round(($cs.TotalPhysicalMemory / 1GB), 2)
        $lp = (Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Measure-Object -Sum NumberOfLogicalProcessors).Sum
        if (-not $lp) { $lp = $cs.NumberOfLogicalProcessors }
        $lpOk = [int]$lp -ge 8
        $sysDisk = Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='" + $env:SystemDrive + "'") -ErrorAction SilentlyContinue
        $diskSizeGB = if ($sysDisk) { [math]::Round(($sysDisk.Size/1GB),2) } else { 0 }
        $capOk = ($sysDisk -and [double]$sysDisk.Size -ge 256GB)
        $arch = (Get-CimInstance Win32_OperatingSystem).OSArchitecture
        $model = $cs.Model
        $manufacturer = $cs.Manufacturer
        $cpuName = (Get-CimInstance Win32_Processor | Select-Object -ExpandProperty Name) -join ', '

        # Diagnostics
        # Windows 11 begins at build 22000 (21H2). Earlier builds are Windows 10.
        $osName = if ($os.CurrentBuild -ge 22000) { "Windows 11" } else { $os.ProductName }
        Write-Host ("OS: {0} {1} (Build {2}.{3})" -f $osName, $os.DisplayVersion, $os.CurrentBuild, $os.UBR)
        Write-Host "Architecture: $arch"
        Write-Host "Device: $manufacturer $model"
        Write-Host "CPU: $cpuName"
        Write-Host "RAM: $ramGB GB"

        # VM guard (Recall/Copilot+ requirements won't be met in typical VMs)
        $isVM = $model -match '(?i)Virtual|Hyper-V|VMware|VirtualBox|KVM|Parallels'
        if ($isVM) {
            Write-Host "Environment appears to be a VM. Skipping Copilot+ eligibility." -ForegroundColor Yellow
            return $false
        }

        # OS build: Copilot+ PCs ship with Windows 11 24H2 (build >= 26100)
        $buildOk = ($os.CurrentBuild -ge 26100)

        # RAM requirement
        $ramOk = ($ramGB -ge 16)

        # NPU presence
        $hasNPU = Test-HasNPU
        Write-Host "NPU present: $hasNPU"

        # surface details for later messaging
        $script:CopilotCheck = @{ BuildOk = $buildOk; RamOk = $ramOk; HasNPU = $hasNPU; RamGB = $ramGB; Build = $os.CurrentBuild }

        # Diagnostics
        Write-Host (" - Logical processors: {0} (>=8): {1}" -f $lp, $lpOk) -ForegroundColor DarkGray
        Write-Host (" - System drive capacity: {0} GB (>=256): {1}" -f $diskSizeGB, $capOk) -ForegroundColor DarkGray

        if ($hasNPU -and $buildOk -and $ramOk -and $lpOk -and $capOk) {
            return $true
        }

        # Informative fallback (does not override NPU requirement)
        if (-not $hasNPU -and ($cpuName -match '(?i)Snapdragon|Ryzen\s*AI|Core\s*Ultra|Lunar\s*Lake|X\s*Elite|X\s*Plus')) {
            Write-Host "CPU suggests next-gen platform, but no NPU device was detected. Ensure NPU drivers are installed." -ForegroundColor Yellow
        }

        if (-not $buildOk) { Write-Host "Requirement not met: Windows 11 24H2 (build >= 26100)." -ForegroundColor Yellow }
        if (-not $ramOk)   { Write-Host "Requirement not met: at least 16 GB RAM." -ForegroundColor Yellow }
        if (-not $hasNPU)  { Write-Host "Requirement not met: NPU device not detected." -ForegroundColor Yellow }
        if (-not $lpOk)    { Write-Host "Requirement not met: at least 8 logical processors." -ForegroundColor Yellow }
        if (-not $capOk)   { Write-Host "Requirement not met: system drive capacity >= 256 GB." -ForegroundColor Yellow }

        return $false
    } catch {
        return $false
    }
}

### Function: Perform Recall System Check
Function Invoke-RecallCheck {
    param([pscustomobject]$status)
    $report = @()
    if (-not $status) { $status = Get-SystemStatus }

    Write-Host "`nRunning Recall compatibility checks..." -ForegroundColor Cyan
    Start-Sleep -Milliseconds 400

    # Wbio service
    switch ($status.WbioStatus) {
        'Running'  { $report += "✅ Windows Biometric Service is running" }
        'Stopped'  { $report += "❌ Windows Biometric Service not running" }
        'NotFound' { $report += "❌ Windows Biometric Service not found" }
        default    { $report += "❌ Windows Biometric Service status unknown" }
    }

    # Hello
    if ($status.HelloConfigured -eq $true) { $report += "✅ Windows Hello available (verify PIN/Face/Fingerprint configured)" }
    elseif ($status.HelloConfigured -eq $false) { $report += "❌ Windows Hello not configured (Set up PIN/Face/Fingerprint in Settings > Accounts > Sign-in options)" }
    else { $report += "❌ Unable to verify Windows Hello status" }

    # S mode
    if ($status.SMode) { $report += "ℹ️ Windows is in S mode (may restrict driver installation). Consider switching out of S mode to install OEM NPU drivers." }

    # ESS
    if ($status.ESS -eq $true) { $report += "✅ Enhanced Sign-in Security (ESS) detected" }
    elseif ($status.ESS -eq $false) { $report += "❌ ESS missing or disabled (Copilot+ PCs require ESS; update BIOS/firmware/drivers or contact OEM)" }
    else { $report += "ℹ️ Unable to verify ESS via event logs. Ensure Copilot+ PC with ESS-enabled hardware." }

    # Device encryption
    if ($status.DeviceEncryptionEnabled) { $report += "✅ Device Encryption/BitLocker is enabled on the system drive" }
    else { $report += "❌ Device Encryption/BitLocker is not enabled on the system drive (required for Recall)" }

    # Recall feature
    if ($status.RecallFeatureName) {
        if ($status.RecallFeatureState -eq 'Enabled') { $report += "✅ Recall optional component is installed ($($status.RecallFeatureName))" }
        elseif ($status.RecallFeatureState) { $report += "❌ Recall optional component not enabled (State: $($status.RecallFeatureState), Name: $($status.RecallFeatureName))" }
        else { $report += "ℹ️ Unable to query Recall optional component ($($status.RecallFeatureName))" }
    } else {
        $report += "ℹ️ Could not locate the Recall optional component on this build/SKU"
    }

    # Policies
    if ($null -ne $status.Policy_AllowRecall) {
        if ($status.Policy_AllowRecall -eq 1) { $report += "✅ Policy allows Recall component (AllowRecallEnablement=1)" }
        elseif ($status.Policy_AllowRecall -eq 0) { $report += "❌ Policy blocks Recall component (AllowRecallEnablement=0)" }
        else { $report += "ℹ️ AllowRecallEnablement policy value: $($status.Policy_AllowRecall)" }
    } else { $report += "ℹ️ AllowRecallEnablement policy not configured" }

    if ($null -ne $status.Policy_DisableAI) {
        if ($status.Policy_DisableAI -eq 1) { $report += "❌ Policy turns off saving snapshots (DisableAIDataAnalysis=1)" }
        elseif ($status.Policy_DisableAI -eq 0) { $report += "✅ Policy permits user opt-in to save snapshots (DisableAIDataAnalysis=0)" }
        else { $report += "ℹ️ DisableAIDataAnalysis policy value: $($status.Policy_DisableAI)" }
    } else { $report += "ℹ️ DisableAIDataAnalysis policy not configured (users must opt-in per account)" }

    # Biometrics
    if ($status.BiometricsDisabled) { $report += "❌ Biometrics disabled by policy" }
    elseif (($status.BiometricsGp -eq 1) -or ($status.BiometricsMdm -eq 1)) { $report += "✅ Biometrics enabled" }
    else { $report += "ℹ️ No explicit biometrics policy found (defaults apply)" }

    # TPM
    if ($status.TpmPresent -and $status.TpmReady) { $report += "✅ TPM present and ready" }
    elseif ($status.TpmPresent) { $report += "❌ TPM present but not ready (initialize in TPM.msc or BIOS)" }
    elseif ($status.TpmWmiDetected) { $report += "✅ TPM detected (WMI)" }
    else { $report += "❌ TPM not present or not detected" }

    # Free space
    $fs = $status.FreeSpace
    if ($fs -and $null -ne $fs.FreeGB) {
        if ($fs.BelowPause) { $report += "❌ Very low free space ($($fs.FreeGB) GB). Recall snapshots will pause <25 GB." }
        elseif ($fs.BelowEnable) { $report += "❌ Insufficient free space to enable Recall ($($fs.FreeGB) GB; needs >= 50 GB)" }
        else { $report += "✅ System drive has $($fs.FreeGB) GB free" }
    } else { $report += "ℹ️ Unable to determine system drive free space" }

    return $report
}

### Function: Apply Fixes
Function Repair-RecallIssues {
    param([array]$issues, [pscustomobject]$status)

    if (-not $script:ActionsLog) { $script:ActionsLog = @() }
    $guid = Get-GuidanceMap
    # Show guidance header as part of the solution flow (after user chooses fix option)
    Write-Host "`nGuidance:" -ForegroundColor Cyan

    if ((-not $issues -or $issues.Count -eq 0) -and $status) {
        # Derive issues from status object
        $issues = @()
        if ($status.HelloConfigured -eq $false) { $issues += "❌ Windows Hello not configured (Set up PIN/Face/Fingerprint in Settings > Accounts > Sign-in options)" }
        if ($status.BiometricsDisabled) { $issues += "❌ Biometrics disabled by policy" }
        if ($status.WbioStatus -ne 'Running') { $issues += "❌ Windows Biometric Service not running" }
        if ($status.ESS -eq $false) { $issues += "❌ ESS missing or disabled (Copilot+ PCs require ESS; update BIOS/firmware/drivers or contact OEM)" }
        if (-not $status.DeviceEncryptionEnabled) { $issues += "❌ Device Encryption/BitLocker is not enabled on the system drive (required for Recall)" }
        if ($status.RecallFeatureName -and ($status.RecallFeatureState -ne 'Enabled')) { $issues += "❌ Recall optional component not enabled" }
        if ($status.Policy_AllowRecall -eq 0) { $issues += "❌ Policy blocks Recall component (AllowRecallEnablement=0)" }
        if ($status.Policy_DisableAI -eq 1) { $issues += "❌ Policy turns off saving snapshots (DisableAIDataAnalysis=1)" }
        if ($status.FreeSpace -and $status.FreeSpace.BelowPause) { $issues += "❌ Very low free space ($($status.FreeSpace.FreeGB) GB). Recall snapshots will pause <25 GB." }
        elseif ($status.FreeSpace -and $status.FreeSpace.BelowEnable) { $issues += "❌ Insufficient free space to enable Recall ($($status.FreeSpace.FreeGB) GB; needs >= 50 GB)" }
    }

    foreach ($issue in $issues) {
        switch -Wildcard ($issue) {
            "*Windows Hello not configured*" {
                Write-Host "Enabling Windows Hello..." -ForegroundColor Yellow
                Start-Sleep -Seconds 1
                # Can't auto-setup Hello; show guidance
                Write-Host $guid.Hello -ForegroundColor Yellow
                $script:ActionsLog += "Prompted user to configure Windows Hello (PIN/Face/Fingerprint)."
            }
            "*Biometrics disabled*" {
                if ($DryRun) {
                    Write-Host "(DryRun) Would enable Biometrics via PolicyManager and Group Policy keys." -ForegroundColor DarkYellow
                    Write-Log "DryRun: enable biometrics policies"
                } else {
                    Write-Host "Enabling Biometrics..." -ForegroundColor Yellow
                    try {
                        New-Item -Path "HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\Biometrics" -Force | Out-Null
                        Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\Biometrics" -Name Enabled -Value 1 -Force
                        New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Biometrics" -Force | Out-Null
                        Set-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Biometrics" -Name Enabled -Value 1 -Force
                        $script:ActionsLog += "Enabled Biometrics via PolicyManager and Group Policy keys."
                    } catch {
                        Write-Host "Failed to set Biometrics policy. Try running PowerShell as Administrator." -ForegroundColor Red
                    }
                    Start-Sleep -Milliseconds 400
                }
            }
            "*Windows Biometric Service not running*" {
                if ($DryRun) {
                    Write-Host "(DryRun) Would set WbioSrvc to Automatic and start the service." -ForegroundColor DarkYellow
                    Write-Log "DryRun: start WbioSrvc"
                } else {
                    Write-Host "Starting Windows Biometric Service..." -ForegroundColor Yellow
                    try {
                        Set-Service -Name WbioSrvc -StartupType Automatic -ErrorAction SilentlyContinue
                        Start-Service -Name WbioSrvc -ErrorAction SilentlyContinue
                        $script:ActionsLog += "Set WbioSrvc to Automatic and started the service."
                    } catch {
                        Write-Host "Unable to start Windows Biometric Service. Ensure you have admin rights." -ForegroundColor Red
                    }
                    Start-Sleep -Milliseconds 300
                }
            }
            "*ESS missing or disabled*" {
                Write-Host $guid.ESS -ForegroundColor Yellow
                $script:ActionsLog += "Provided ESS guidance."

                $attempt = if ($TryEnableESS) { 'Y' } elseif ($ApplyAll -or $FixDetected -or $DryRun) { 'N' } else { Read-Host "Attempt registry-based ESS enable now? [Y/N] (Advanced)" }
                if ($attempt.ToUpper() -eq 'Y') {
                    if (-not $script:IsAdmin) {
                        Write-Host "This action requires Administrator rights. Please re-run the script elevated." -ForegroundColor Red
                        $script:ActionsLog += "Skipped ESS registry attempt (not elevated)."
                    } else {
                        try {
                            if ($DryRun) {
                                Write-Host "(DryRun) Would back up LSA and PolicyManager default settings." -ForegroundColor DarkYellow
                                Write-Log "DryRun: backup LSA/PolicyManager"
                            } else {
                                Write-Host "Backing up related registry keys..." -ForegroundColor Cyan
                                $lsaKey = 'HKLM\SYSTEM\CurrentControlSet\Control\Lsa'
                                $pmBase = 'HKLM\SOFTWARE\Microsoft\PolicyManager\default\Settings'
                                $backupDir = Join-Path $env:TEMP ("RecallDoctor_ESSBackup_" + (Get-Date -Format 'yyyyMMdd_HHmmss'))
                                New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
                                $lsaBak = Join-Path $backupDir 'lsa.reg'
                                $pmBak  = Join-Path $backupDir 'policy_settings.reg'
                                & reg.exe export $lsaKey $lsaBak /y | Out-Null
                                & reg.exe export $pmBase $pmBak /y | Out-Null
                                $script:ActionsLog += "Backed up registry to $backupDir"
                                $script:EssBackupPath = $backupDir
                                Write-Log "Backed up registry to $backupDir"
                            }

                            Write-Host "Applying registry changes for ESS and Windows Hello Face prerequisites..." -ForegroundColor Yellow
                            if ($DryRun) {
                                Write-Host "(DryRun) Would set PolicyManager: AllowSignInOptions/Biometrics/FacialFeatures to 1 and LSA EnhancedSignInSecurity=1." -ForegroundColor DarkYellow
                                Write-Log "DryRun: set PolicyManager and LSA ESS values"
                            } else {
                                # Ensure PolicyManager subkeys exist
                                $pmPath = 'HKLM:SOFTWARE\Microsoft\PolicyManager\default\Settings'
                                foreach ($leaf in 'AllowSignInOptions','AllowBiometrics','AllowFacialFeatures') {
                                    $full = Join-Path $pmPath $leaf
                                    if (-not (Test-Path $full)) { New-Item -Path $full -Force | Out-Null }
                                    New-ItemProperty -Path $full -Name 'value' -Value 1 -PropertyType DWord -Force | Out-Null
                                }

                                # Set LSA EnhancedSignInSecurity = 1
                                $lsaPs = 'HKLM:SYSTEM\CurrentControlSet\Control\Lsa'
                                New-ItemProperty -Path $lsaPs -Name 'EnhancedSignInSecurity' -Value 1 -PropertyType DWord -Force | Out-Null

                                # Start biometric service if present
                                try {
                                    Set-Service -Name WbioSrvc -StartupType Automatic -ErrorAction SilentlyContinue
                                    Start-Service -Name WbioSrvc -ErrorAction SilentlyContinue
                                } catch { }

                                $script:ActionsLog += "Applied ESS-related PolicyManager values and LSA EnhancedSignInSecurity=1."
                                $script:RestartRequired = $true
                                Write-Log "Applied ESS-related registry values; restart required. Backup=${script:EssBackupPath}"
                                Write-Host "Changes applied. A restart is required to take effect." -ForegroundColor Green
                            }
                        } catch {
                            Write-Host "Failed to apply ESS registry changes: $($_.Exception.Message)" -ForegroundColor Red
                            $script:ActionsLog += "ESS registry attempt failed: $($_.Exception.Message)"
                            Write-Log "ESS registry attempt failed: $($_.Exception.Message)"
                        }
                    }
                } else {
                    $script:ActionsLog += "User declined ESS registry attempt."
                }
            }
            "*TPM missing or disabled*" {
                Write-Host $guid.TPM -ForegroundColor Yellow
                $script:ActionsLog += "Instructed user to enable TPM in BIOS/UEFI."
            }
            "*TPM present but not ready*" {
                Write-Host $guid.TPM -ForegroundColor Yellow
                $script:ActionsLog += "Instructed user to initialize TPM (TPM.msc/BIOS)."
            }
            "*TPM not present or not detected*" {
                Write-Host $guid.TPM -ForegroundColor Yellow
                $script:ActionsLog += "Instructed user to enable/verify TPM hardware."
            }
            "*Low system drive free space*" {
                Write-Host $guid.FreeSpace50 -ForegroundColor Yellow
                $script:ActionsLog += "Advised user to free up system drive space for Recall."
            }
            "*Very low free space*" {
                Write-Host $guid.FreeSpace25 -ForegroundColor Yellow
                $script:ActionsLog += "Advised user to increase free space above 25 GB."
            }
            "*Insufficient free space to enable Recall*" {
                Write-Host $guid.FreeSpace50 -ForegroundColor Yellow
                $script:ActionsLog += "Advised user to increase free space above 50 GB."
            }
            "*Recall optional component not enabled*" {
                if ($script:IsAdmin) {
                    $fname = Get-RecallFeatureName
                    if (-not $fname) { Write-Host "Recall optional component not found on this build/SKU." -ForegroundColor Yellow; break }
                    if ($DryRun) {
                        Write-Host "(DryRun) Would enable optional feature: $fname" -ForegroundColor DarkYellow
                        Write-Log "DryRun: enable feature $fname"
                    } else {
                        Write-Host "Enabling Recall optional feature ($fname)..." -ForegroundColor Yellow
                        try {
                            Enable-WindowsOptionalFeature -Online -FeatureName $fname -NoRestart -ErrorAction SilentlyContinue | Out-Null
                            $script:ActionsLog += "Enabled Recall optional feature ($fname)."
                            $script:RestartRequired = $true
                            Write-Log "Enabled feature $fname; restart required"
                        } catch {
                            Write-Host "Failed to enable Recall optional feature. Try running as Administrator or update Windows." -ForegroundColor Red
                            Write-Log "Failed to enable feature ${fname}: $($_.Exception.Message)"
                        }
                    }
                } else {
                    Write-Host "Skipping enabling Recall feature (requires Administrator)." -ForegroundColor Yellow
                    $script:ActionsLog += "Skipped enabling Recall optional feature (not elevated)."
                }
            }
            "*Device Encryption/BitLocker is not enabled*" {
                Write-Host $guid.BitLocker -ForegroundColor Yellow
                $script:ActionsLog += "Provided guidance to enable Device Encryption/BitLocker."
            }
            "*Policy blocks Recall component*" {
                Write-Host $guid.PolicyAllow -ForegroundColor Yellow
                $script:ActionsLog += "Advised admin to set AllowRecallEnablement=1."
            }
            "*Policy turns off saving snapshots*" {
                Write-Host $guid.PolicyAI -ForegroundColor Yellow
                $script:ActionsLog += "Advised admin to set DisableAIDataAnalysis=0."
            }
        }
    }
}

### Main Execution
Write-Host "`nChecking Copilot+ PC eligibility..." -ForegroundColor Cyan
Start-Sleep -Milliseconds 300
if (-not (Test-CopilotPC)) {
    Write-Host "`n❌ This device does not meet Copilot+ PC requirements. Recall cannot be enabled here." -ForegroundColor Red
    if ($script:CopilotCheck) {
        if (-not $script:CopilotCheck.BuildOk) { Write-Host "- OS build $($script:CopilotCheck.Build) is below 26100. Update to Windows 11 24H2." -ForegroundColor Yellow }
        if (-not $script:CopilotCheck.RamOk)   { Write-Host "- RAM $($script:CopilotCheck.RamGB) GB; requires >= 16 GB." -ForegroundColor Yellow }
        if (-not $script:CopilotCheck.HasNPU)  { Write-Host "- No NPU detected. Install the latest chipset/NPU drivers or verify your device is a Copilot+ PC." -ForegroundColor Yellow }
    }
    Start-Sleep -Seconds 1
    Write-Host "Exiting gracefully. Please address the above items and re-run this tool." -ForegroundColor Cyan
    exit
}

$script:IsHome = Test-IsHome
$edition = Get-WindowsEdition
Write-Host "`nDetected Windows Edition: $edition" -ForegroundColor Cyan

$status = Get-SystemStatus
$results = Invoke-RecallCheck -status $status

Write-Host "`n=== Recall Doctor Report ===" -ForegroundColor Green
$results | ForEach-Object { Write-Host $_ }

$problems = $results | Where-Object {$_ -like "❌*"}
if ($problems.Count -eq 0) {
    Write-Host "`n🎉 No issues detected. Your PC should support Recall." -ForegroundColor Green
    exit
}

Write-Host "`nIssues detected:" -ForegroundColor Yellow
$problems | ForEach-Object { Write-Host $_ -ForegroundColor Red }

$alreadyApplied = $false
if ($ApplyAll) {
    Write-Log "Non-interactive: ApplyAll"
    Repair-RecallIssues -issues $results -status $status
    $alreadyApplied = $true
} elseif ($FixDetected -or $DryRun) {
    Write-Log "Non-interactive: FixDetected=$FixDetected DryRun=$DryRun"
    Repair-RecallIssues -issues $problems -status $status
    $alreadyApplied = $true
}

if (-not $alreadyApplied) {
    $choice = Read-Host "`nWould you like to (A) Apply all fixes, (D) Fix detected issues only, or (E) Exit? [A/D/E]"
    switch ($choice.ToUpper()) {
        "A" {
            Write-Host "`nWARNING: Applying all fixes may change system settings that are not strictly required. Proceed at your own risk." -ForegroundColor Yellow
            $proceed = Read-Host "Proceed with applying all fixes? (Y/N)"
            if ($proceed.ToUpper() -ne 'Y') {
                Write-Host "Exiting without changes." -ForegroundColor Cyan
                Write-Host "Log file: ${script:LogPath}" -ForegroundColor DarkGray
                exit
            }
            Repair-RecallIssues -issues $results -status $status
        }
        "D" { Repair-RecallIssues -issues $problems -status $status }
        default { Write-Host "Exiting without changes." -ForegroundColor Cyan; Write-Host "Log file: ${script:LogPath}" -ForegroundColor DarkGray; exit }
    }
}

Write-Host "`n✅ Fixes applied where possible." -ForegroundColor Green
Start-Sleep -Milliseconds 300
Write-Host "`n=== Actions Summary ===" -ForegroundColor Green
if ($script:ActionsLog -and $script:ActionsLog.Count -gt 0) {
    $script:ActionsLog | ForEach-Object { Write-Host "• $_" }
} else {
    Write-Host "No changes were made."
}

if ($script:EssBackupPath) {
    Write-Host "ESS backup saved at: ${script:EssBackupPath}" -ForegroundColor DarkGray
    Write-Host "To restore, re-run with -RollbackESSBackup and provide the folder path." -ForegroundColor DarkGray
}
Write-Host "Log file: ${script:LogPath}" -ForegroundColor DarkGray

if ($script:RestartRequired -and -not $DryRun) {
    if ($NoRestartPrompt) {
        Write-Host "A restart is required to complete changes. Please restart when convenient." -ForegroundColor Yellow
    } else {
        $restartChoice = Read-Host "A restart is required. Would you like to restart now? (Y/N)"
        if ($restartChoice -eq "Y") {
            Write-Host "Restarting in 10 seconds... Save your work!" -ForegroundColor Yellow
            Start-Sleep -Seconds 10
            Restart-Computer
        } else {
            Write-Host "Please restart manually later. Run Recall Doctor again after reboot to recheck." -ForegroundColor Cyan
        }
    }
} else {
    Write-Host "No restart required." -ForegroundColor Green
}

Write-Host "Recall Doctor v$($script:ScriptVersion) completed. Log: ${script:LogPath}" -ForegroundColor DarkGray
