---
name: testflight
description: Deploy an iOS app to TestFlight from Codex using a local macOS machine or a remote Mac build host over SSH. Use when Codex needs to prepare or run a TestFlight release flow, bump the iOS build number, optionally sync web assets for Capacitor or Ionic style projects, archive and export an IPA, and upload a build to App Store Connect.
---

# TestFlight Deploy

Use the bundled scripts instead of rebuilding the deployment flow by hand.

## Quick Start

1. Create or inspect the project's `.testflight.env` file with `examples/.testflight.env.example`.
2. Copy `scripts/deploy-testflight.sh` into the target app repository or Mac build host as `deploy-testflight.sh`.
3. Make the deploy script executable on the Mac.
4. Run the skill helper in dry-run mode before the first real deployment.
5. Run the real deployment only after SSH access, signing assets, and API credentials are confirmed.

## Prefer These Entry Points

- Use `scripts/run-testflight.ps1` from PowerShell, especially on Windows.
- Use `scripts/run-testflight.sh` from Bash shells on macOS or Linux.
- Use the example env file to discover required variables instead of guessing names.
- Keep secrets in `.testflight.env` and avoid echoing them back into the transcript.

## Workflow

- Treat `TF_MAC_HOST` as local execution when it is empty or `local`.
- Treat any other `TF_MAC_HOST` value as an SSH target for remote builds.
- Let the helper scripts expand paths such as `~/my-app`; do not rewrite them manually unless the user asks.
- Require `TF_PROJECT_DIR`, `TF_API_KEY`, `TF_API_ISSUER`, and `TF_TEAM_ID` before a real deploy.
- Require `TF_SYNC_SOURCE` and `TF_SYNC_DEST` when sync mode is requested.
- Copy `scripts/deploy-testflight.sh` into the target project when the project does not already have an equivalent deploy helper.
- Prefer automatic build-number bumping unless the user explicitly asks for a specific build number.

## Validation

- Run `-DryRun` or `--dry-run` first when checking a new configuration.
- Verify SSH connectivity before a remote deployment that will archive or upload.
- Expect the remote Mac to have Xcode, signing certificates, provisioning access, and the deploy script in place.
- Expect the deploy script template to assume `ios/App`, `App.xcodeproj`, and scheme `App` unless the env file overrides them.
