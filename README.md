# codex-testflight-skill

Codex-native TestFlight deployment skill.

The actual skill lives at `skills/testflight/` so it can be installed with the preinstalled `skill-installer` skill or copied directly into `~/.codex/skills/testflight`.

Adapted from the Claude-oriented repository at `KewkLW/claude-testflight-skill`.

## Install

### Direct copy

PowerShell:

```powershell
./install.ps1
```

Bash:

```bash
./install.sh
```

### From GitHub with the preinstalled installer

```bash
python ~/.codex/skills/.system/skill-installer/scripts/install-skill-from-github.py \
  --repo KewkLW/codex-testflight-skill \
  --path skills/testflight
```

Restart Codex after installation so the skill is reloaded.

## What is included

- `skills/testflight/SKILL.md`: Codex skill metadata and workflow instructions
- `skills/testflight/scripts/run-testflight.sh`: Bash runner for local macOS or remote SSH deployment
- `skills/testflight/scripts/run-testflight.ps1`: PowerShell runner for Windows-friendly orchestration
- `skills/testflight/scripts/deploy-testflight.sh`: Deploy script template to place in the target app repo or on the Mac build host
- `skills/testflight/examples/.testflight.env.example`: Environment file template

## Typical setup

1. Install the skill.
2. Copy `skills/testflight/scripts/deploy-testflight.sh` into the iOS project or Mac build host as `deploy-testflight.sh`.
3. Copy `skills/testflight/examples/.testflight.env.example` into the project root as `.testflight.env`.
4. Fill in the project paths, App Store Connect credentials, and optional sync settings.
5. Run the helper script in dry-run mode before the first real deployment.

PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File "$HOME/.codex/skills/testflight/scripts/run-testflight.ps1" `
  -EnvFile "C:\path\to\.testflight.env" `
  -DryRun
```

Bash:

```bash
~/.codex/skills/testflight/scripts/run-testflight.sh \
  --env-file /path/to/.testflight.env \
  --dry-run
```

## Notes

- The Codex version fixes path-handling problems in the original Claude skill so values like `~/my-app` work consistently.
- Secrets stay in `.testflight.env`; do not commit that file.
- Remote mode assumes the target Mac already has Xcode, signing assets, and SSH access configured.
