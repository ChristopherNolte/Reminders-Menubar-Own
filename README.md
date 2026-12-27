<p align="center">
  <img src="Sources/Resources/Assets.xcassets/AppIcon.appiconset/icon-256.png" width="128" alt="App icon">
</p>

<h1 align="center">Reminders Menu Bar</h1>

<p align="center">Your Apple Reminders in the Mac's menu bar, with a Pomodoro timer.</p>

<p align="center">
  <a href="https://github.com/ChristopherNolte/Reminders-Menubar-Own/releases/latest/download/RemindersMenuBar.dmg"><b>Download for macOS 14 or later</b></a>
</p>

![The app in Clear, light and dark, and in Art Nouveau](docs/images/styles.png)

## What it does

- **Reminders**: See, add, edit, check off and delete reminders without opening the Reminders app. Changes sync both ways.
- **Lists**: Switch lists with tabs, which you can drag into your own order. The title filters by Today, Scheduled or Completed.
- **Sub-reminders**: Show indented under their parent. The arrow beside it hides them.
- **Your order**: Drag reminders up or down. Settings can sort them once by due date, priority, title or newest first, and you can still drag them afterwards.
- **Quick add**: Press `⌃⌥R` in any app, type and press Return. You can choose another shortcut.
- **Times in the title**: "Call the bank tomorrow 9am" or "Take out the bread in 30m" sets the due time and a notification.
- **Pomodoro timer**: Focus and break times of your choice, with the time left in the menu bar and a count of today's pomodoros. A pomodoro can be for a whole list or for one reminder at a time. It can turn on Do Not Disturb while you focus.
- **Progress bar**: Fills up as you finish a list, with a sound and a small celebration.
- **Styles**: Clear, Classic and Art Nouveau, with six color schemes for the last two, in light and dark.

![Adding a reminder with details, and editing one](docs/images/details.png)

## Install

1. [Download the disk image](https://github.com/ChristopherNolte/Reminders-Menubar-Own/releases/latest/download/RemindersMenuBar.dmg), open it, and drag the app to **Applications**.
2. Open the app. macOS blocks it the first time, because it isn't notarized by Apple. Open **System Settings**, then **Privacy & Security**, scroll down and click **Open Anyway**.
3. Allow access to your reminders when macOS asks.

The app has no window or Dock icon. Click the to-do list icon in the menu bar to open it, and right-click the icon to quit.

## Updates

Settings shows the version and looks for a newer one. One click installs it. The app only accepts updates signed with this project's key.

## Privacy

Your reminders stay in Apple Reminders. The app has no account and collects nothing. It connects to the internet only to look for updates and download them from GitHub.

## Limits

Apple doesn't let other apps read flags, tags, sections or images of reminders, so they don't show here. Editing a reminder leaves them alone.

Sub-reminders show under their parent, but there is no official way to read that link. If a macOS update breaks it, they show like any other reminder. New ones have to be made in Apple Reminders.

## Build it yourself

You need Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
xcodegen generate
open RemindersMenuBar.xcodeproj
```

Debug builds show sample reminders and never touch your own. Release builds use Apple Reminders.

| Path | Contents |
| --- | --- |
| `Sources/App` | Menu bar icon, windows, sounds and timer cards |
| `Sources/Data` | Reminders, timer, quick add and updates |
| `Sources/Theme`, `Sources/Views` | Styles and screens |
| `Tests` | Unit tests and theme pictures |
| `docs` | Sources of the app icon and sounds, and the pictures above |
| `PLAN.md` | Design and technical notes |

Every change to `main` that passes the tests is published as a new version.
