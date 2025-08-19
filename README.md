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

### Interactive diagnostic run (shows report, then prompts A/D/E)
```powershell
pwsh -NoLogo -NoProfile -File .\RecallDoctor.ps1
```

### Preview detected fixes only (no changes)
```powershell
pwsh -NoLogo -NoProfile -File .\RecallDoctor.ps1 -DryRun -FixDetected
```

### Preview all available fixes (no changes)
```powershell
pwsh -NoLogo -NoProfile -File .\RecallDoctor.ps1 -DryRun -ApplyAll
```

### Apply only detected fixes (non-interactive; may require admin)
```powershell
pwsh -NoLogo -NoProfile -File .\RecallDoctor.ps1 -FixDetected
```

### Apply all fixes (non-interactive; no confirmation when used as a parameter; may require admin)
```powershell
pwsh -NoLogo -NoProfile -File .\RecallDoctor.ps1 -ApplyAll
```
Note: The interactive menu option "A" shows a warning and asks for confirmation; the `-ApplyAll` parameter does not.

## Parameters (optional, for automation purposes. Recommend to run without parameters for interactive use)
- `-ApplyAll`
  - Apply all available fixes. When used as a parameter, runs non-interactively without confirmation. The interactive menu option shows a warning and asks for Y/N confirmation.
- `-FixDetected`
  - Apply only the fixes related to detected problems.
- `-TryEnableESS`
  - Forces an advanced registry-based attempt to enable Enhanced Sign-in Security (creates a backup first). Requires Administrator rights. Without this flag, the tool prompts interactively; in non-interactive modes (`-ApplyAll`, `-FixDetected`, or `-DryRun`) it auto-declines the attempt.
- `-DryRun`
  - Do not change system state; prints intended actions.
- `-NoRestartPrompt`
  - Suppress restart prompts after changes.
- `-LogPath <path>`
  - Optional custom path for the log file.
- `-RollbackESSBackup`
  - Prompts for a backup folder and restores ESS-related registry keys (expects `lsa.reg` and `policy_settings.reg`).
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
- Interactive option "A" shows a warning and asks for confirmation; the `-ApplyAll` parameter runs non-interactively without confirmation.

## Logging
- A timestamped log is written (by default) under a ProgramData logs directory or your specified `-LogPath`.
- An actions summary is printed at the end of execution.

## Make It a Command
For a standalone CLI feel without packaging, add a simple .cmd shim to your PATH:
```bat
@echo off
pwsh -NoLogo -NoProfile -ExecutionPolicy Bypass -File "<path_to_script>\RecallDoctor.ps1" %*
```
Place this as `%USERPROFILE%\bin\recall-doctor.cmd` and add `%USERPROFILE%\bin` to your PATH.

## Contributing
We welcome issues and pull requests! For anything non-trivial, please open an issue to discuss the approach before starting.

- **Prereqs**: PowerShell 7+. Use a feature branch (e.g., `feature/short-topic`) from `main`.
- **Conventional commits**: `type(scope): description`
  - Types: `feat`, `fix`, `docs`, `style`, `refactor`, `test`, `chore`
  - Example: `fix(checks): handle missing WbioSrvc gracefully`
- **DCO sign-off**: Include a Signed-off-by line in each commit (or use `git commit -s`).
  ```text
  Signed-off-by: Your Name <your.email@example.com>
  ```
- **Before submitting**:
  - Run a diagnostic pass and (if changing fix logic) a `-DryRun` preview.
  - No secrets in code/logs; keep changes consistent with Apache-2.0.
  - Update README if user-visible behavior changes.

## Distribution (Planned)
- Scoop (portable) and winget (portable) manifests for easy installation.

## License
Apache-2.0 — see `LICENSE` and `NOTICE`.
