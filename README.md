<p align="center">
  <img src="AppIcon.iconset/icon_512x512@2x.png" width="160" alt="PullTimer icon">
</p>

<h1 align="center">PullTimer</h1>

<p align="center">A menu bar timer. Pull a cord down to set the time.</p>

---

## How it works

PullTimer shows a dot in the menu bar. It does not show a window or a Dock icon.

### Set a timer

1. Push the dot and drag it down. A cord and a knob follow the pointer.
2. Read the tooltip. It shows the duration and the end time.
3. Drag down more to make the timer longer. The maximum is 12 hours.
4. Release the pointer. The cord moves back to the menu bar.
5. Type a name for the timer. PullTimer also uses this name for the reminder in Reminders.
6. Click **Save** or push Return.

To stop before you save, drag the cord back up to the menu bar. Or push Esc.

### While the timer runs

The dot changes to a countdown, for example `29:41`. If you set more than one timer, the countdown shows the timer that ends first.

PullTimer also adds a reminder to your default list in Reminders. The reminder has the name that you typed and the end time.

### When the time ends

You get one alert. In Settings, select the type of alert:

- **PullTimer alert:** an alert on your Mac only. This is the default.
- **Reminders alert:** an alert on your Mac and your iPhone.

### Cancel a timer

1. Click the menu bar item.
2. Select the timer.
3. Click **Cancel Timer**. PullTimer also removes the reminder.

## Settings

Click the menu bar item, then click **Settings**. You can change these items:

- The colour of the dot and the countdown.
- The sounds and the firework animation.
- The copy in Reminders (on or off).
- The type of alert.
- The automatic update checks.
- Launch at login.

If Reduce Motion is on in your Mac settings, PullTimer does not show the animations.

## Install

You must have macOS 13 or later.

### 1. Copy the app to Applications

1. Go to the [latest release](../../releases/latest).
2. Under **Assets**, click `PullTimer-x.x.dmg` to download it.
3. Open the downloaded `.dmg` file. A window opens.
4. In the window, drag the **PullTimer** icon onto the **Applications** folder icon.

### 2. Open PullTimer for the first time

1. Open the **Applications** folder and double-click **PullTimer**.
2. macOS shows the message *"Apple could not verify PullTimer is free of malware"*. The message has two buttons: **Done** and **Move to Trash**.
3. Click **Done**.

> [!WARNING]
> **Do not click Move to Trash.** This button deletes PullTimer. If you clicked it by mistake, do the steps in part 1 again.

### 3. Allow PullTimer in System Settings

1. Open **System Settings**.
2. Click **Privacy & Security**.
3. Scroll down to the **Security** section.
4. Find the message about PullTimer. Click **Open Anyway**.
5. Type your Mac password or use Touch ID.
6. If macOS asks again, click **Open Anyway**.

A dot shows in the menu bar. PullTimer is now ready.

You do these steps one time only. Updates do not need these steps.

> **Note:** The first time you save a timer, macOS asks if PullTimer can use Reminders. Click **Allow**.

## Updates

PullTimer checks for new versions every 12 hours. When a new version is available, a white mark shows on the menu bar item. Click the menu bar item, then click **Install**. PullTimer does not install an update if you do not agree.

## Privacy

PullTimer does not collect data. It connects only to:

- **Reminders**, to add and remove reminders.
- **GitHub**, to look for updates.

## Uninstall

1. Click the menu bar item, then click **Quit PullTimer**.
2. Move **PullTimer** from **Applications** to the Trash.

## Build from source

```bash
git clone https://github.com/sparkling178/PullTimer.git
cd PullTimer
bash build.sh
```

You must have the Apple Command Line Tools.

## Make a release (maintainers)

1. On GitHub, go to **Releases → Draft a new release**.
2. Make a new tag, for example `v1.1`.
3. Click **Publish release**.

GitHub then builds the app and attaches the files to the release. For the one-time key setup, see `scripts/setup_keys.sh`.

## License

[MIT](LICENSE) © 2026 sparkling178
