# Contributing to Recall Doctor

Thanks for your interest in contributing! We welcome issues and pull requests from the community.

- Please read and follow our Code of Conduct: CODE_OF_CONDUCT.md
- By contributing, you agree that your contributions will be licensed under the Apache License 2.0.

## Getting Started
- Requirements: PowerShell 7+
- Fork the repo and create a topic branch from `main` (e.g., `feature/short-topic`, `fix/subject`)
- Keep PRs focused and small when possible; open an issue to discuss larger changes first

## Branching & Workflow
- Preferred branches:
  - `main` – production-ready
  - `feature/*` – new features
  - `fix/*` – bug fixes
- Rebase or merge-main regularly to keep your branch current

## Commit Messages (Conventional Commits)
Use the format: `type(scope): description`
- Types: `feat`, `fix`, `docs`, `style`, `refactor`, `test`, `chore`
- Examples:
  - `feat(checks): detect Recall optional feature name automatically`
  - `fix(ess): guard against missing biometrics event log`
  - `docs(readme): clarify -ApplyAll behavior`

## Developer Certificate of Origin (DCO)
All commits must be signed off. You can sign off with `git commit -s`.

The sign-off line adds this to your commit message:
```
Signed-off-by: Your Name <your.email@example.com>
```
> **Note:** Make sure the name and email match your Git config (`git config user.name` and `git config user.email`), and that the email matches the one connected to your GitHub account. You may use a no-reply email from GitHub connected to your account for this purpose. See https://docs.github.com/en/account-and-profile/how-tos/setting-up-and-managing-your-personal-account-on-github/managing-email-preferences/setting-your-commit-email-address

## Testing Your Changes
Before opening a PR, please run through these checks:
- Diagnostic-only run (no flags) and confirm the report looks correct
- Preview detected fixes only (no changes):
  - `pwsh -NoLogo -NoProfile -File .\RecallDoctor.ps1 -DryRun -FixDetected`
- Preview all available fixes (no changes):
  - `pwsh -NoLogo -NoProfile -File .\RecallDoctor.ps1 -DryRun -ApplyAll`
- If applying changes, confirm elevation (Admin) and run:
  - Detected fixes: `pwsh -NoLogo -NoProfile -File .\RecallDoctor.ps1 -FixDetected`
  - All fixes: `pwsh -NoLogo -NoProfile -File .\RecallDoctor.ps1 -ApplyAll`
- Validate logs were written and that restart prompts behave as expected
- Ensure color output behaves with `-Color` and when `NO_COLOR` is set

## Coding Guidelines
- Keep output user-friendly; use the provided `Write-Host` wrapper to respect color settings
- Add useful logging via `Write-Log`; avoid secrets or personal data in logs
- Prefer safe, reversible changes; for ESS registry changes ensure backups are created (already handled in script)
- Update `README.md` and any relevant docs if behavior changes

## Pull Requests
- Reference related issues and describe the change clearly
- Include screenshots of output when UI/UX changes are relevant
- Keep commits atomic and messages descriptive
- Address review feedback promptly; tests or extra logging may be requested for tricky paths

## License
By contributing, you agree that your contributions are licensed under the Apache License, Version 2.0. See `LICENSE` and `NOTICE`.
