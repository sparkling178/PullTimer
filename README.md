<p align="center">
  <img src="AppIcon.iconset/icon_512x512@2x.png" width="160" alt="PullTimer icon">
</p>

<h1 align="center">PullTimer</h1>

<p align="center">A pull-cord timer for the macOS menu bar. Pull down to set it, name it, done.</p>

---

## How it works

1. **Pull.** Press the dot in the menu bar and drag down. A springy cord follows your pointer and a tooltip counts up live: *in 18 min / at 9:59*. The farther you pull, the longer the timer.
2. **Let go.** The cord bounces back with a *tink*, and a small popover appears. Type a name (for example *meeting with Taylor*) and press **Save** (or Return).
3. **Watch it run.** A small firework bursts from the menu bar and the dot becomes a live countdown.
4. **Time's up.** You get one alert: PullTimer's own sound and popover on your Mac, or, if you prefer, a Reminders alert on both your Mac and your iPhone.

Each timer can also be saved to Apple Reminders. Click the menu bar item for running timers, Settings and updates.

**Drag scale:** 1 minute per 5 points for the first hour, then 5-minute steps, up to 12 hours. On a trackpad you feel a light tick every 5 minutes. To cancel while dragging, drag back up to the menu bar.

## Install

Requires macOS 13 Ventura or later, on Apple Silicon or Intel.

1. Download the `.dmg` from the [latest release](../../releases/latest).
2. Open it and drag **PullTimer** into **Applications**.
3. Open PullTimer. The app isn't signed with a paid Apple Developer ID, so macOS blocks it the first time:
   - In the warning, click **Done** (not *Move to Trash*).
   - Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to the PullTimer message. Confirm with your password.

You only do this once. Later versions install through PullTimer's own updater.

If you prefer Terminal, this clears the download block in one step:

```bash
xattr -dr com.apple.quarantine /Applications/PullTimer.app
```

## Updates

PullTimer checks for new versions in the background (every 12 hours). When one is out:

- a small white mark appears on the menu bar item, and
- the menu shows **Update available — Install…**

Click it to see what's new, then **Install Update**. PullTimer downloads the new version, checks its signature, replaces itself and relaunches. Your timers, settings and Reminders permission are kept. Nothing is ever installed without you agreeing.

You can also use **Check for Updates…** in the menu, or turn automatic checks off in **Settings**.

Updates use [Sparkle](https://sparkle-project.org). Every update is signed with the project's private key, and PullTimer refuses any download that doesn't carry that signature.

## Settings

Open the menu bar item, then **Settings…** (⌘,):

- **Theme colour:** seven presets or any custom colour.
- **Effects:** sound effects (tink on release, chime when a timer is set) and the firework. The firework and bounce are toned down automatically when *Reduce Motion* is on in Accessibility settings.
- **Reminders:** save a copy of each timer to Apple Reminders (your default list).
- **When time is up:** *PullTimer alert, Mac only* or *Reminders alert, Mac and iPhone*. Either way you get exactly one alert on the Mac. An iPhone can only be alerted through Reminders.
- **Updates:** automatic checks on or off, or check now.
- **Launch at login.**

## Privacy

PullTimer has no accounts, no analytics and no tracking. It talks to:

- **Apple Reminders**, only if you allow it, to add a reminder for each timer and remove it if you cancel the timer.
- **github.com**, to check for and download updates.

Timers and settings stay on your Mac.

## Uninstall

Quit PullTimer from its menu, then delete `/Applications/PullTimer.app`. To also remove its settings:

```bash
defaults delete io.github.sparkling178.pulltimer
```

## Building from source

```bash
git clone https://github.com/sparkling178/PullTimer.git
cd PullTimer
bash build.sh
```

`build.sh` downloads the Sparkle framework (checksum-verified), compiles a universal app, installs it to `/Applications` and launches it. It needs Apple's free Command Line Tools and opens the installer if they're missing. Local builds are signed ad-hoc, so macOS may ask for Reminders access again after each rebuild.

## For maintainers

### One-time setup

1. Turn on two-factor authentication for the GitHub account.
2. On your Mac, run:

   ```bash
   bash <(curl -fsSL https://raw.githubusercontent.com/sparkling178/PullTimer/main/scripts/setup_keys.sh)
   ```

   This creates the **update key** and the **signing certificate** on your Mac, copies the three secret values to your clipboard one at a time for **Settings → Secrets and variables → Actions**, and writes a backup folder to your Desktop. Store that backup in a password manager and delete the folder. **If these keys are lost, installed copies can't be updated automatically any more.**
3. Put the printed **public** key into `Info.plist` as `SUPublicEDKey` and commit it.

### Making a release

Tag a version: from the command line, or on GitHub under **Releases → Draft a new release → choose a tag → `v1.2` → Publish**.

```bash
git tag v1.2
git push origin v1.2
```

GitHub Actions then builds a universal app, signs it with the PullTimer certificate, makes the DMG and the signed update package, writes `appcast.xml` and publishes the release. Installed copies offer the update at their next check.

Every push to `main` also runs a **Build check**, so code that doesn't compile is caught before a release.

## License

[MIT](LICENSE) © 2026 sparkling178
