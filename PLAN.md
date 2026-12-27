# Reminders Menu Bar — Plan & Design System

A minimalist macOS menu bar app for Apple Reminders with **three styles** and **six color schemes**, all in **light and dark**.

## 1. Design Direction

### Skins

Settings has three short rows, and `ThemePalettes.swift` holds the exact color tokens for every combination.

1. **Style** sets layout, type and ornament.
   - **Clear** (default): translucent macOS panel, checkboxes take their list's color. It has one color scheme, so the Color row is hidden.
   - **Classic**: centered serif title, a single hairline frame, thin round checkboxes.
   - **Art Nouveau**: brass double frame, botanical flourishes, rosette checkboxes.
2. **Color** applies to Classic and Art Nouveau, and is remembered when switching styles.
3. **Appearance**: `Auto` (follows macOS, default), `Light` or `Dark`.

| Color | Light | Dark | Art Nouveau frame and flourishes |
| --- | --- | --- | --- |
| **Parchment** (default) | Warm ivory, brass | Olive black | Brass, sage leaves |
| **Porcelain** | Cool white, cobalt | Midnight blue | Silver blue, blue leaves |
| **Sage** | Soft grey-green, forest | Deep forest | Soft brass, green leaves |
| **Rosewood** | Powder rose, burgundy | Dark wine | Rose gold, rose petals |
| **Iris** | Pale lilac, aubergine | Deep violet | Violet, lilac petals |
| **Onyx** | Neutral white, bronze | Near black | Champagne, grey leaves |

- None of these settings changes the order of elements, wording or behavior.
- List badges are computed, except in Parchment, which has hand-picked values: the list's own color mixed into the canvas (background) and ink (text).
- Heading fonts all ship with macOS (SF Pro, New York, Didot), so none need bundling.
- In Swift, model this as two independent values: a style (layout choices) and a color scheme (tokens, with a light and a dark instance). Views read the active pair through one `Theme` value in the environment.

### Art Nouveau reference

The rest of this section describes the Art Nouveau style in Parchment only.

Reference aesthetic: warm ivory/parchment popover with a thin antique-brass double frame, delicate corner botanical flourishes, a serif `REMINDERS` header, and a calm, airy task list using clean system sans-serif typography.

### Color Palette (Art Nouveau, Light)

| Token | Hex | Usage |
| --- | --- | --- |
| `surfaceCanvas` | `#F7F3EA` | Main popover background |
| `surfaceElevated` | `#FCF9F3` | Quick-add field, active list tab pill |
| `surfaceTrack` | `#E9E3D7` | Segmented list tab bar track |
| `accentGold` | `#B99D6B` | Outer/inner frame border, rosette checkboxes, flourishes |
| `accentGoldSoft` | `#D7C49C` | Row dividers, tendril accents, hover rings |
| `botanicalSage` | `#8F9C77` | Corner vine leaves, completed check tint |
| `botanicalCream` | `#E3D0A2` | Corner petal fills |
| `textPrimary` | `#434139` | Reminder titles, header lettering |
| `textSecondary` | `#7D7667` | Times, footer count, icons |
| `textCompleted` | `#9A9386` | Completed titles (with strikethrough) |

### Softened List Badge Colors (`All` view)

Native `EKCalendar.cgColor` hues are desaturated and blended toward warm parchment so every Apple Reminders list feels cohesive:

- **Home / Green**: `#DCE6D2` bg / `#4F6041` text
- **Studio / Yellow**: `#F0E0B2` bg / `#6E5825` text
- **Personal / Pink**: `#EBD1D1` bg / `#6E4646` text
- **Design / Orange**: `#F0CEBE` bg / `#734935` text
- **Fallback**: `blend(calendarColor, #F7F3EA, 0.72)` for background, darkened ink for text

### Typography

- **Header (`REMINDERS`)**: Uppercase serif with flared terminals and generous tracking (`tracking: 0.14em`). Candidates: bundled *Cormorant Garamond* / *Cinzel* or native macOS *New York* / *Didot*.
- **Body / Controls**: Native **SF Pro** (`Font.system(...)`) so small text stays razor-sharp in the menu bar popover.

### Ornament Budget

To preserve modern minimalism, Art Nouveau detail is intentionally concentrated at structural edges:
1. Outer double-line antique-gold border + four corner botanical flourishes
2. Symmetrical scroll flourishes flanking `REMINDERS`
3. Subtle corner twig accents on the quick-add input and active list pill
4. Plain hairline dividers between reminder rows, with no ornament
5. Hollow gold rosette checkbox (incomplete) / muted sage check circle (completed)
6. A plain to-do list icon in the menu bar (`checklist`), the same in every style

## 2. Core Features (v1)

- **Menu bar shell**: `NSStatusItem` + `NSPopover` (gives the native pointed popover arrow, right-click menu for Refresh/Quit, and full control over the warm parchment appearance). Runs with `LSUIElement = true` (no Dock icon).
- **Header category switcher** (click the top serif `REMINDERS` header):
  - Opens a menu of smart categories, each with a live item count. With none chosen the title reads `Reminders` and every reminder shows. Choosing the active category again clears it:
    - **Today** — Due today + overdue incomplete reminders
    - **Scheduled** — All incomplete reminders with a due date, sorted chronologically
    - **Completed** — Full completed history (bypasses the 15-second auto-hide so older completed items can be viewed or unchecked)
  - While Settings is open, clicking the title closes Settings instead. Settings save as you change them.
- **Dynamic list tabs**:
  - The `All` tab always brings back every reminder, so it also clears the active category. It is highlighted only while nothing narrows the list.
  - Populated from `EKEventStore.calendars(for: .reminder)` and filter *within* the active broad category.
  - Optional leading `All` tab (user-configurable in Settings).
  - The tabs share the full width of the strip. When the names need more room, usually from about six lists on, the strip scrolls sideways.
  - Drag a list's tab to change the order. `All` stays first, and new lists join at the end. The order is saved in this app only, because EventKit can neither read nor change the order in Apple Reminders.
  - When viewing a specific list, omit the redundant pastel list pill on each row; show pills in `All` view.
  - **Drag-and-drop**: Drag a reminder's row onto a list's tab to move it to that list. Drag it up or down to change the order, and a line shows where it lands. Nothing changes until the drop, and dropping anywhere else cancels. All tabs and categories share one order, saved in this app only, and new reminders join at the end. The rules of a category come first: Scheduled stays in order of date, so there only reminders of the same rank can trade places, and checked-off reminders stay at the bottom.
  - **Sorting**: Settings sorts the reminders of every list once, by due date, priority, title or newest first. That rewrites the shared order above, so reminders can be dragged anywhere afterwards and nothing snaps back. New reminders still join at the end. Until the next drag up or down, or until the app quits, the same menu can undo the sort.
- **Context-aware quick-add**: Typing into `+ Add a reminder...` drops down a compact **inline options drawer** right beneath the input (Date, Time, Notification, Repeat, Priority, List, Notes). Until an option is set, emptying the field closes the drawer again. Defaults adapt automatically to the active category and list tab (e.g., `Today` -> today's date, `Scheduled` -> tomorrow). Pressing Return or clicking **Add** saves immediately and collapses the drawer.
- **Times in the title**: `in 2h`, `in 30m`, `in 1h 30m` and longer spellings count from the moment of adding. `tomorrow 9am`, `today 18:00`, `9am tomorrow` and `at 18:00` name a time. `at` without a day means the next time the clock shows it, so tomorrow if it has passed today. Either way the words set the due time and a notification, and leave the title. This works in both add fields. The recognized time shows before the reminder is added, with a button that keeps the words in the title. In the add field, a date or time set by hand wins.
- **Quick add from any app**: `⌃⌥R` opens a small window over the app in front, with the text and the list it goes to. The list starts as the default list and can be changed in its menu or with `↑` and `↓`. `Return` adds the reminder and closes the window. It has no date unless the title names a time, because Apple Reminders sends its Today Notification for reminders that are due today without a time. `Esc` discards it. Clicking elsewhere closes the window but keeps the text.
  - The shortcut can be changed in Settings. It uses Carbon's `RegisterEventHotKey`, which needs no permission. Apple documents that watching key events globally needs Accessibility access, so there is no double tap of a modifier key.
- **Sub-reminders**: Under All and Today they show indented below their parent, as in Apple Reminders. An arrow on the parent hides them, and the app remembers that. If the parent isn't in view, for example because only the sub-reminder is due today, it is a row like any other. Scheduled and Completed go by date, so nothing is indented there.
  - Dragging a parent up or down takes its sub-reminders along. It can't move to another list here, only in Apple Reminders, and the app says so (see note below). A sub-reminder can be dragged up or down only among those of the same parent. Dragged onto another list, it leaves its parent, because Apple Reminders keeps both in one list.
  - Sorting sorts the sub-reminders of each parent among themselves. A pomodoro for one reminder goes through the visible rows from top to bottom, and skips hidden sub-reminders.
  - Deleting a parent deletes its sub-reminders, as in Apple Reminders. Checking it off leaves them open, unlike in Apple Reminders.
- **Reminder rows**:
  - **Checkbox only** toggles completion (`EKReminder.isCompleted`): clicking the rosette marks the reminder done (or unchecks it) without expanding the editor.
  - **Clicking the reminder text / metadata** expands a compact **inline dropdown editor directly underneath that row** (no modal popup, minimal mouse travel) with:
    - Title (`EKReminder.title`), edited in the row itself. Opening the details puts the cursor at its end.
    - Notes (`EKReminder.notes`)
    - List selector (`EKReminder.calendar`)
    - Due date & optional due time (`EKReminder.dueDateComponents`)
    - Notification / alert (`EKAlarm(relativeOffset:)`: None, at time, 5/15/30 min before, 1 hr before, 1 day before)
    - Repeat (`EKRecurrenceRule`: Never, Daily, Weekdays, Weekends, Weekly, Every 2 weeks, Monthly, Every 3 or 6 months, Yearly). It needs a date, as in Apple Reminders.
    - Priority (`EKReminder.priority`: None, Low, Medium, High)
    - Delete, Cancel, and Save actions. Delete works with one click, without asking, and shows **Undo** above the footer for 6 seconds. EventKit can't restore a reminder, so the app hides it at once and deletes it in Apple Reminders when Undo goes away, another reminder is deleted, or the app quits.
  - Only one inline editor is open at a time; pressing `Esc` collapses it. Clicking empty space closes it too and drops unsaved changes, but while the calendar or a menu is open it closes only that. With unsaved changes, opening another reminder, tab, or category asks to save or cancel first.
  - Clicking empty space also leaves the add field and folds its details. The text and details stay, and come back with the next click on the field.
  - Not done yet: on macOS 26, clicking empty space does nothing while a text field is being edited, because SwiftUI doesn't report that click there. It works on macOS 15.
  - Save writes only the details that changed. Alerts and repeat rules that match none of the choices show as `Custom` and are kept, and alerts at a fixed time move with the due date.
  - Show due date/time inline when present (`9:30 AM`, `Tomorrow`, etc.), plus a subtle bell (notification) indicator when set.
  - **15-second auto-hide for completed items**: outside the `Completed` category, newly completed reminders drop softly to the bottom of the list with a subtle countdown hairline for **15 seconds** (so you can still uncheck/undo easily), then fade out of the list view while remaining completed in Apple Reminders. On launch, only reminders with `completionDate` within the last 15 seconds appear.
- **Live sync**: Observe `.EKEventStoreChanged` to stay updated with Apple Reminders and iCloud.
- **Footer**: `[ Per-list Art Nouveau progress bar ]` · `[ Pomodoro timer pill ]` · `[ Settings gear ]`.
  - **Per-list progress bar**: Tracks `completed / total` for the active list and category. Of the completed reminders, only those checked off today count (including items that already auto-hid after 15 seconds), so the bar starts fresh each day. Each list has rounds: once everything in it is checked off, the next reminder created in or moved to that list starts a new bar at zero. `All` adds up the lists' current rounds. In `Completed` it covers the whole history. Completing a reminder launches a **luminous light-spirit wisp** from the rosette checkbox that arcs down to the progress bar tip and dissolves in a soft golden shimmer as the bar advances.
  - **Pomodoro timer** (sits between the progress bar and Settings): One pill, `▶ 25:00`, that starts, pauses and resumes in the same spot and fills up as time passes. A cup appears in it during breaks. A stop button, **End**, appears to its left while a session or break is under way, and resets the timer. Icons rather than words leave more room for the progress bar. Tooltips and VoiceOver name them.
    - Focus sessions and breaks follow each other by themselves until **End**. If the Mac slept past the end of a break by more than a minute, the next session waits for a click.
    - The time left also shows to the left of the menu bar icon, which turns into a cup during breaks and a pause sign while paused. The right-click menu has the same controls.
    - When a pomodoro or a break is over, a sound plays and a card in the top right corner stays until it is closed or the timer moves on. Clicking it opens the popover. It is the app's own window, because Do Not Disturb hides macOS notifications and their banners disappear after 5 seconds.
    - A number beside the timer counts the pomodoros finished today. Ones ended early don't count.
    - Optionally turns on Do Not Disturb during focus (see note below).
    - **One reminder** mode, chosen in Settings: a play button beside each reminder starts the timer on it, and the visible list is the queue. The main button takes the first reminder if none was chosen. Checking the reminder off passes the running timer on to the next one below. If the time runs out first, the card asks: **Done** checks it off, **Continue** (or no answer) goes on with it after the break, and **Switch** opens the popover.
    - In that mode a line above the footer names the reminder and takes an optional estimate. The progress bar shows one segment for each pomodoro instead of the list, and pomodoros beyond the estimate add segments in the warning color. Counts and estimates are saved in this app only.
    - The popover hangs from an invisible window over the icon, so it stays in place when the time appears or disappears. Hanging from the icon itself, it moved along with the button on macOS 15.
- **Settings**:
  - **Style**, **Color** and **Appearance** (see section 1).
  - **Sounds**: one volume slider for every sound, silent at its lowest position. It plays a sample when let go. Checking off plays a short tick, or a rising chord when that fills the progress bar, and the timer rings when a phase ends.
  - **Updates**: Shows the version, looks for a newer one when Settings opens, and installs it with one click (see note below).
  - **Default list** for new reminders while no list is selected. Until one is chosen, or if it is missing, the Reminders app's default applies.
  - **Quick add** shortcut and **Start at login** (off by default), because the shortcut works only while the app runs.
  - Not built yet: visible list tabs.
  - **Pomodoro & Do Not Disturb**: Whether a pomodoro is for the whole list (the default) or one reminder. Focus/break minutes (`15/5`, `25/5` and `50/10` as presets, or exact minutes to type: 1 to 180 of focus and 1 to 60 of break, from the next session on) and one **Do Not Disturb during Pomodoro** switch, which turns it on for the focus sessions and off for the breaks. Switching it on checks for the two shortcuts, and offers ready-made ones if they are missing (see note below).

## 3. Technical Architecture

```text
Reminders-Menubar-Own/
├── project.yml                         # XcodeGen spec -> generates .xcodeproj on Mac
├── .github/workflows/build.yml         # CI build & unit tests on an Intel Mac, and the updates
├── .github/workflows/theme.yml         # Theme tests and pictures, which need a graphics chip
├── Sources/
│   ├── App/
│   │   ├── RemindersMenuBarApp.swift   # Entry point, lifecycle, permissions prompt
│   │   ├── StatusBarController.swift   # NSStatusItem with the time left, NSPopover, right-click menu
│   │   ├── QuickAddController.swift    # Quick add window over other apps
│   │   ├── FloatingPanel.swift         # Rounded window over other apps, for quick add and the timer's cards
│   │   ├── GlobalHotKey.swift          # Its keyboard shortcut
│   │   └── PomodoroAlerts.swift        # Sound and card when a phase ends
│   ├── Data/
│   │   ├── ReminderModels.swift        # Sendable view models (ReminderCategory, ReminderItem, ReminderList, AlertOption)
│   │   ├── ReminderRow.swift           # Sub-reminders under their parents
│   │   ├── RemindersDataSource.swift   # Protocol for Live vs Mock stores
│   │   ├── ProgressRounds.swift        # Which finished reminders the progress bar still counts
│   │   ├── LiveRemindersStore.swift    # EventKit wrapper + .EKEventStoreChanged observer
│   │   ├── MockRemindersStore.swift    # #if DEBUG sample data for Xcode Previews & safe UI testing
│   │   ├── PomodoroController.swift    # Timer state, focus/break cycle
│   │   ├── ReminderTimer.swift         # Ties the timer to one reminder: queue, estimate, segments
│   │   ├── QuickAddSettings.swift      # Default list and shortcut
│   │   ├── TimePhrase.swift            # Finds "in 2h" or "tomorrow 9am" in a title
│   │   ├── QuickAddEntry.swift         # What is typed in the quick add window
│   │   ├── KeyCombination.swift        # A shortcut: keys, name, what is allowed
│   │   ├── LoginItem.swift             # Start at login
│   │   ├── FocusSwitcher.swift         # Do Not Disturb through the shortcuts command
│   │   └── FocusShortcutFile.swift     # Makes, signs and opens the two ready-made shortcuts
│   ├── Theme/
│   │   ├── RGBColor.swift              # Color math: blending, contrast
│   │   ├── Theme.swift                 # Style, color and appearance choices, and the resolved theme
│   │   ├── ThemePalettes.swift         # Color tokens for every scheme, light and dark
│   │   ├── ThemeSettings.swift         # Saves the choices
│   │   ├── BadgeColors.swift           # List badge colors per theme
│   │   ├── VectorArt.swift             # Draws SVG paths
│   │   └── Ornaments.swift             # SwiftUI shapes/vectors for the Art Nouveau artwork
│   └── Views/
│       ├── PopoverRootView.swift       # Framed layout (header switcher, quick-add, list tabs, rows, footer)
│       ├── CategoryMenuView.swift      # Title menu for Today / Scheduled / Completed, or the way out of Settings
│       ├── QuickAddBar.swift           # Input + collapsible inline options drawer
│       ├── TimePhraseChip.swift        # The recognized time, and the way to keep it as text
│       ├── QuickAddWindowView.swift    # Content of the quick add window
│       ├── AddSettings.swift           # Default list, quick add shortcut, start at login
│       ├── ListTabBar.swift            # Scrollable pill strip + drag-and-drop destinations
│       ├── ReminderDrag.swift          # The dragged reminder, and where it would land
│       ├── Scroller.swift              # Scrolls while something is held at an edge
│       ├── ReminderRowView.swift       # Draggable row, rosette checkbox, expandable inline editor, countdown hairline
│       ├── EmptySpaceClicks.swift # Tells empty space from controls, open menus and the calendar
│       ├── UndoBar.swift         # Undo for a few seconds after a delete
│       ├── ReminderDetailsFields.swift # Shared inline editor fields (date/time, alert, priority, list, notes)
│       ├── PomodoroControls.swift      # Footer timer pill (start/pause/resume), End and today's count
│       ├── ReminderTimerViews.swift    # The timer's reminder, its segments, and the button in each row
│       ├── PomodoroCard.swift          # What the timer's cards say
│       └── SettingsView.swift          # Style, color and appearance now. Later: List visibility
└── Tests/
    └── ReminderLogicTests.swift        # Pure Swift tests (category + list filtering, 15s grace window, badge softening)
```

### Important macOS Notes

- **macOS 14+ Permissions**: `LiveRemindersStore` calls `EKEventStore.requestFullAccessToReminders()` on first launch, with `NSRemindersFullAccessUsageDescription` in `Info.plist`. Under the Hardened Runtime it would also need the `com.apple.security.personal-information.calendars` entitlement, which covers reminders too.
- **No Dock Icon**: `LSUIElement = true` in `Info.plist`.
- **Which reminders a build shows**: Release uses Apple Reminders. Debug, which also hosts the tests, uses the sample data.
- **Distribution**: Direct download without the App Sandbox. For now the app is signed ad hoc, with the fixed requirement in `signing.requirements`, so that macOS keeps the Reminders permission across updates. The requirement names only the bundle identifier, so another program on the same Mac could claim that identifier and reuse the permission. Before sharing the app with others, turn on the Hardened Runtime, sign with Developer ID and notarize. The Mac App Store would require the sandbox and is not a v1 target.
- **Updates**: Every push to `main` publishes a GitHub release named `build-<run number>`, and the app compares that number with its own.
  - The user sees a version such as `1.2` instead, which is the release's title. `.github/next-version.sh` adds one to the newest release's version. For a new first number, change `MARKETING_VERSION` in `project.yml`.
  - Installed versions look for `RemindersMenuBar.zip` with `RemindersMenuBar.app` inside, and keep the file name they have. So the file is never renamed, and `InfoPlist.strings` makes Finder and macOS show **Reminders Menu Bar**.
  - The project is public, so the app needs no access key. If it became private again, the update button would stop working.
  - The ad hoc app signature doesn't prove where an update comes from. CI therefore signs each archive with the key in the `UPDATE_SIGNING_KEY` repository secret, and the app checks it against `Sources/Resources/update-public-key.pem` before unpacking. If that key is lost or replaced, the next version has to be installed by hand.
  - The app also refuses an update that is not newer, or that doesn't meet its own signing requirement, because it would lose the Reminders permission.
- **Flagged is not in v1**: Public `EventKit` does not expose Apple Reminders' native `flagged` boolean. The AppleScript route took about 11 seconds per read on macOS 15.8.5, even for a single flag. Do not store flags only in the app, because they would disagree with Reminders. Revisit if a fast supported route appears.
- **Other details EventKit leaves out**: tags, sections, images, the URL shown in Reminders, and "When Messaging a Person". Editing a reminder here leaves them alone. Alerts for a place are available but not offered yet; existing ones show as `Custom`.
- **Sub-reminders use a private route**: Public EventKit doesn't tell which reminder is the parent. `EKReminder.parentReminderIdentifier` asks the ReminderKit object behind the reminder instead. If a macOS update removes one of the steps, every reminder shows at the left edge. If one keeps its name but changes its meaning, it could crash, so run the Live Reminders check on new macOS versions. It passed on macOS 15.8.3. EventKit refuses to save a parent in another list than its sub-reminders. If those move too, it cuts their link to the parent and can't restore it, so the app doesn't move them at all.
- **macOS Focus**: No public API for switching Focus was found, so the app runs shortcuts with `/usr/bin/shortcuts run "<name>"` (exit code 0 on success, 1 on error). Switching both ways worked from Terminal on macOS 15.8.5; repeat the check from the signed app.
  - The shortcuts are named `Focus On` and `Focus Off`: one turns Do Not Disturb on, the other off, never a toggle. The app writes both files, signs them on the user's Mac with `shortcuts sign` (needs an iCloud account, and worked on macOS 15.8.5) and opens them one after the other, so the user only clicks **Add Shortcut** twice.
  - The user can delete them at any time, so the app checks for them at launch and when a shortcut fails. If they are missing, a line above the footer says so and leads to the setup in Settings.
  - Do Not Disturb is the default because every Mac has it. A user who wants another Focus edits the shortcuts.
  - Turn Focus off when the timer is paused, reset or finished.
  - Save a marker when the app turns Focus on. If the marker is still there at the next launch, turn Focus off.
  - Not done yet: if a Focus was already on when the timer started, leave it alone for that session. `INFocusStatusCenter` reports only whether one is on, and needs the user's permission. Until then, the timer turns that Focus off too.
- **Shared Vector Assets**: Botanical flourishes, scroll dividers and rosette checkboxes are SVG paths, which `VectorArt.swift` draws with SwiftUI.

## 4. Development & Testing Workflow

1. **Design**: `theme.yml` keeps a picture of every theme and screen, made with sample reminders.
2. **Automated build verification (GitHub Actions)**: `build.yml` tests every pull request on an Intel Mac with macOS 15. A push to `main` publishes an update, and repeats the tests only if no pull request has passed them with exactly the same files. `theme.yml` runs the theme tests on Apple silicon, and doesn't hold up updates.
3. **Interactive testing (on Mac)**:
   - Use `MockRemindersStore` in Xcode Previews (`#Preview`) for zero-risk UI iteration without permission prompts.
   - Switch to `LiveRemindersStore` with a scratch `"Test"` list in Apple Reminders to test real CRUD and live iCloud/app sync.
