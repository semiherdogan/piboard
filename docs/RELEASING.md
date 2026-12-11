# Releasing PiBoard

Releases are built by `.github/workflows/release.yml` in [`semiherdogan/piboard`](https://github.com/semiherdogan/piboard). It runs `scripts/release.sh`, creates the GitHub Release `v<version>` with `PiBoard-<version>.zip`, and publishes the Sparkle feed to the `gh-pages` branch.

GitHub Pages is enabled for `gh-pages`, so the feed is live at `https://semiherdogan.github.io/piboard/appcast.xml` (the `SUFeedURL` in `project.yml`).

Releases are arm64 only (`ARCHS: arm64` in `project.yml`) to match the bundled Node runtime; `scripts/fetch-node.sh` already detects x86_64, but supporting Intel would need a separate universal packaging step.

Runner requirements: Xcode 27 plus the Metal Toolchain component, because SwiftTerm ships a Metal shader. The workflow installs it with `xcodebuild -downloadComponent MetalToolchain` (about 840 MB) and skips the download when `xcrun -f metal` already resolves.

## Runbook: beta release

The routine path, start to finish in about 5 minutes of work plus 3 to 5 minutes of CI. Everything else in this file is background.

For a coding agent asked to cut a version: run steps 1 to 5, report the run URL from `gh run list -R semiherdogan/piboard -w release.yml -L 1 --json url -q '.[0].url'`, and stop. Never wait for, poll or watch the run; step 6 is the user's. If `gh release list` is not permitted, read the latest version from the live feed instead: `curl -s https://semiherdogan.github.io/piboard/appcast.xml | rg -o '<title>[0-9.]+</title>' | head -1`. Local tags lag behind the ones the workflow creates, so run `git fetch --tags origin` before step 3 when `v<last version>` is missing locally.

1. Check that `main` is pushed and was tested locally. The workflow skips tests, so `make test` and `make ui-test` must have passed on the pushed commit.

   ```sh
   git status -sb   # expect "## main...origin/main" with no ahead/behind and no changes
   ```

2. Find the last release and pick the next version. Betas bump the patch number (0.6.13 after 0.6.12).

   ```sh
   gh release list -R semiherdogan/piboard -L 1
   ```

3. List what changed since then.

   ```sh
   git log --oneline v<last version>..origin/main
   ```

4. Write the release notes as Markdown in a temporary file, for example `$TMPDIR/piboard-notes.md`. They become the GitHub Release body and the Sparkle update window text (`sparkle:format="markdown"`), so write for users, in English, in the template below. Drop empty sections; refactors and test-only changes stay out.

   ```markdown
   ### New
   - **Task Details sheet.** Double-click a card without a live session to edit it in a sheet.

   ### Changed
   - The side inspector is gone; the toolbar button opens Task Details for the selected card.

   ### Fixed
   - Wheel scrolling keeps working when Select Text Without Shift is on.
   ```

5. Start the workflow.

   ```sh
   gh workflow run release.yml -R semiherdogan/piboard \
     -f version=<version> -f channel=beta -f ref=main \
     -f notes="$(cat "$TMPDIR/piboard-notes.md")"
   ```

6. Optional, by hand: follow it, then check the result.

   ```sh
   gh run list -R semiherdogan/piboard -w release.yml -L 1    # run id
   gh run watch <run id> -R semiherdogan/piboard
   gh release view v<version> -R semiherdogan/piboard         # prerelease, zip and .delta assets
   curl -s https://semiherdogan.github.io/piboard/appcast.xml | rg -A4 "<title><version></title>"
   ```

If the run fails before "Create GitHub Release", fix the cause and start it again with the same version. If the GitHub Release `v<version>` already exists, use the next version instead. A stable release is the same flow with `channel=stable`.

## One-time setup

1. Create the GitHub repo `semiherdogan/piboard` and push `main`.
2. Sparkle EdDSA key pair. One already exists: the public key is in `project.yml` and the private key is in the maintainer's login Keychain and in the `SPARKLE_PRIVATE_KEY` secret. Generate a new pair only when rotating keys (after `make build`, so the Sparkle artifact exists):

   ```sh
   build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys
   ```

   The private key is stored in your login Keychain; the command prints the public key.
3. After rotating, put the new public key into `project.yml` (`SUPublicEDKey`) and commit it. Installed apps only accept updates signed with the key they were built with, so rotation breaks the update path for existing installs.
4. After rotating, export the private key and store it as the repository secret `SPARKLE_PRIVATE_KEY`:

   ```sh
   build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys -x sparkle_private_key.txt
   ```

   Paste the file contents into the secret, then delete the file. Back up the key: losing it means existing installs can never verify another update.
5. Run the workflow once (step "Cutting a release"). It creates the `gh-pages` branch.
6. In repo Settings > Pages, set the source to "Deploy from a branch", branch `gh-pages`, folder `/ (root)`.

### Optional: Developer ID signing and notarization

Requires a paid Apple Developer account. When `DEVELOPER_ID_CERT_P12_BASE64` is set, the workflow signs with Developer ID; notarization and stapling run when the three API key secrets are also set.

| Secret | Value |
| --- | --- |
| `DEVELOPER_ID_CERT_P12_BASE64` | `base64 -i DeveloperID.p12` of the exported "Developer ID Application" certificate and key |
| `DEVELOPER_ID_CERT_PASSWORD` | Password of that `.p12` |
| `APPLE_TEAM_ID` | Your 10 character Team ID |
| `APPLE_API_KEY_ID` | App Store Connect API key ID |
| `APPLE_API_ISSUER_ID` | App Store Connect API issuer ID |
| `APPLE_API_KEY_P8` | Contents of the `AuthKey_<id>.p8` file |

## Cutting a release

1. Actions > Release > Run workflow.
2. Fill in `version` (for example `0.2.0`), `channel` (`beta` marks the GitHub Release as a prerelease and the appcast item as Sparkle channel `beta`), `ref`, and optional `notes` (Markdown, embedded in the appcast; template in the runbook above).
3. Signing or notarization failures stop the job before the release and appcast are published. The workflow sets `SKIP_TESTS=1`: tests are run locally (`make test`, `make ui-test`) before every push, and the pty tests are timing-sensitive on the shared runner.

`CFBundleVersion` is `BUILD_NUMBER_BASE` (100) plus the workflow run number, so it always increases.

### Example: the first betas

The flow above produced three betas on 2026-10-06, all with `channel` `beta`:

| Version | Build | GitHub Release |
| --- | --- | --- |
| 0.1.0 | 102 | `v0.1.0`, prerelease |
| 0.1.1 | 103 | `v0.1.1`, prerelease |
| 0.1.2 | 104 | `v0.1.2`, prerelease |

Each run appended an item to the same `appcast.xml`, so an older install with the Beta channel selected is offered the newest beta through Sparkle. A Stable install ignores all three.

## Feed layout

Both channels share one feed, `appcast.xml`. Moving the feed to Cloudflare Pages or R2 is a possible future alternative to GitHub Pages; only `SUFeedURL` and the publish step would change. Beta items carry `<sparkle:channel>beta</sparkle:channel>`. Sparkle ignores them unless the app's channel picker is set to Beta. `release.sh` downloads the published feed first, and `generate_appcast` keeps its existing items, so no `releases/` folder is needed on `gh-pages`. Sparkle keeps the newest 3 items per branch by default.

`release.sh` also downloads the previous two release archives from GitHub Releases, and `generate_appcast` builds `.delta` files against them. The deltas are uploaded to the new GitHub Release next to the zip, and Sparkle falls back to the full zip when no delta matches the installed build. The first release after enabling this still downloads the full zip, because no delta exists yet for the installed build. `generate_appcast` rewrites every rescanned archive's URL under the new `--download-url-prefix`, so `release.sh` rebuilds each previous zip URL from its file name (`v<version>/PiBoard-<version>.zip`) instead of trusting the feed, and after generation rewrites the zip enclosures back to their own version folders. Deltas stay under the new version, where they are uploaded.

## Website

The website shares the `gh-pages` branch with `appcast.xml`. `.github/workflows/site.yml` builds it with `scripts/build-site.sh` and deploys it after every successful Release run (to refresh the changelog from GitHub Releases), on pushes to `main` that change the site, and by hand. The deploy never deletes files from the branch and refuses to touch `appcast.xml` or `.nojekyll`: they are excluded from the copy and checked again before the push. As a consequence, a site file that is renamed or removed stays published until someone deletes it from `gh-pages` by hand. A site push that lands in the same seconds as a release's appcast publish can make one of the two pushes fail; the site retries from a fresh clone up to three times, and if a push still fails, re-run the failed workflow.

## Free Apple account: what users see

Without Developer ID the app is ad-hoc signed and not notarized:

- First launch: on first open, macOS shows "PiBoard Not Opened" because it cannot verify the app. Open System Settings > Privacy & Security, click Open Anyway next to the PiBoard message, and confirm. This happens because releases are ad-hoc signed without a paid Apple Developer account. It is needed once per install.
- Updates still work: Sparkle verifies every download against the EdDSA public key embedded in the app, independent of Apple signing.

### Ad-hoc builds and hardened runtime

`release.sh` turns off the hardened runtime (`ENABLE_HARDENED_RUNTIME=NO`) for ad-hoc builds. The hardened runtime enables library validation, which only loads libraries signed with the app's Team ID or by Apple. An ad-hoc signature has no Team ID, so dyld refuses to load `Sparkle.framework` and the app aborts at launch. Debug builds hide this because the `get-task-allow` entitlement relaxes the check. The hardened runtime is only required for notarization, which ad-hoc builds cannot get anyway. Developer ID builds keep it on: there the app and the embedded frameworks share the Developer ID Team ID.

As a guard, the script fails an ad-hoc build whose signature still carries the `runtime` flag, and launches the built app for 3 seconds before packaging; if it dies, the release fails and the latest crash report's termination reason is printed. Set `SKIP_LAUNCH_CHECK=1` to skip the launch test in an emergency.

## Local dry run

```sh
make release-dry-run
```

This builds an ad-hoc signed `0.0.0` (build 1) beta into `build/release/PiBoard-0.0.0.zip`. Unit tests run first (`PiBoardTests` only; the monkey UI test is not part of a release); `SKIP_TESTS=1` skips them. With `SPARKLE_PRIVATE_KEY` unset, the appcast step is skipped and the run still succeeds. Run `scripts/release.sh --help` for all options.
