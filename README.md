# Recall Doctor

A PowerShell 7+ command-line tool to diagnose and resolve Windows Recall setup issues on Windows 11 (24H2+) Copilot+ PCs.

It checks for required services, policies, security features (ESS, TPM, BitLocker/Device Encryption), free space thresholds, and optional components, then provides actionable guidance and optional fixes.

## Features
- Diagnose Windows Recall readiness in a single run
- Clear pass/fail report with guidance
- Optional automated fixes for common issues
- Handles ESS prerequisites and offers safe registry backup/rollback for ESS changes
- Helpful dry-run mode to preview changes
- Color output with configurable modes
- Detailed action log and restart detection

## Requirements
- Windows 11 24H2 (Build >= 26100) or later
- PowerShell 7+
- Administrator rights for fix operations (diagnostics can run without admin)

## Quick Start
```powershell
# Run a diagnostic-only pass
pwsh -NoLogo -NoProfile -File .\RecallDoctor.ps1

# Preview what fixes would be applied (no changes)
pwsh -NoLogo -NoProfile -File .\RecallDoctor.ps1 -DryRun -FixDetected

# Apply only detected fixes (may require admin)
pwsh -NoLogo -NoProfile -File .\RecallDoctor.ps1 -FixDetected

# Apply all fixes (will prompt with warning and confirmation)
pwsh -NoLogo -NoProfile -File .\RecallDoctor.ps1 -ApplyAll
```

## Parameters
- `-ApplyAll`
  - Apply all available fixes. Prompts with a warning and Y/N confirmation.
- `-FixDetected`
  - Apply only the fixes related to detected problems.
- `-TryEnableESS`
  - Offers an advanced registry-based attempt to enable Enhanced Sign-in Security (creates a backup first).
- `-DryRun`
  - Do not change system state; prints intended actions.
- `-NoRestartPrompt`
  - Suppress restart prompts after changes.
- `-LogPath <path>`
  - Optional custom path for the log file.
- `-RollbackESSBackup <dir>`
  - Restore registry from a prior ESS backup made by this tool.
- `-NoBanner`
  - Skip the startup banner (useful for automation/logs).
- `-Color <auto|always|never>`
  - Control color output. Honors `NO_COLOR` env var. When color is disabled, all color flags are ignored.

## What It Checks
- Windows version and Copilot+ PC suitability (NPU, RAM, CPUs, system drive capacity)
- Windows Biometric Service (WbioSrvc) running state
- Windows Hello configured status
- ESS (Enhanced Sign-in Security) presence via event logs
- Device Encryption/BitLocker status (system drive)
- Recall optional component installed/enabled
- Policies related to Recall (`AllowRecallEnablement`, `DisableAIDataAnalysis`)
- Free space thresholds (>= 50 GB to enable; snapshots pause < 25 GB)
- TPM presence and readiness

## Guidance and Fix Flow
- The tool lists issues first.
- After you choose a fix option, it prints guidance as part of the solution phase.
- For TPM and other non-automatable items, it always prints clear guidance.

## Safety
- Many operations require administrator rights. The tool detects elevation and skips privileged actions when not elevated.
- `-DryRun` lets you preview actions.
- For ESS registry modifications, the tool automatically exports related keys before changes and can restore from that backup.
- Selecting `-ApplyAll` shows a warning; you must confirm before proceeding.

## Logging
- A timestamped log is written (by default) under a ProgramData logs directory or your specified `-LogPath`.
- An actions summary is printed at the end of execution.

## Make It a Command
For a standalone CLI feel without packaging, add a simple .cmd shim to your PATH:
```bat
@echo off
pwsh -NoLogo -NoProfile -ExecutionPolicy Bypass -File "C:\Users\shiva\CascadeProjects\recalldoctor\RecallDoctor.ps1" %*
```
Place this as `%USERPROFILE%\bin\recalldoctor.cmd` and add `%USERPROFILE%\bin` to your PATH.

## Distribution (Planned)
- Scoop (portable) and winget (portable) manifests for easy installation.

## License
Apache-2.0 — see `LICENSE` and `NOTICE`.
