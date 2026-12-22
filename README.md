# Dockfold

Group related apps in the macOS Dock with colored outlines. Each icon stays clickable, and the outlines follow the Dock as it slides in and out. Dockfold also puts minimized windows from different apps in one list.

![Dockfold showing two minimized windows and two color-coded app groups above an example Dock](docs/preview.png)

Click the Dockfold icon to open the list, or Control-click it to restore a window or launch a grouped app from the menu.

## Download

[Download Dockfold 1.1.0](https://github.com/asenju/Dockfold/releases/tag/v1.1.0) for Apple silicon Macs with macOS 14 or later. Unzip it and move Dockfold to Applications.

Apple hasn’t notarized this build, so macOS blocks it the first time and says it can’t verify that Dockfold is free of malware. Close that message, open **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. macOS asks you to confirm once more, then opens Dockfold.

## Build and run

You’ll need macOS 14 or later, Swift 5.10 or newer, and the macOS SDK.

**The default install replaces any existing copy at `/Applications/Dockfold.app`.** To compile without installing or opening the app, run `swift build`. To install and open Dockfold, run this command from the project directory.

```sh
./script/build_and_run.sh
```

Use `./script/build_and_run.sh --build` to install without quitting or opening the app. Use `--verify` to check that it stays running.

The build signs with an Apple Development certificate when your keychain has one, so Accessibility access carries over to later builds. Without one it uses an ad hoc signature, and macOS asks you to grant access again after each rebuild. Set `CODE_SIGN_IDENTITY` to choose another identity, or to `-` for ad hoc.

To test packaging without installing or opening Dockfold, run `./script/build_and_run.sh --package`. It builds for this Mac’s architecture, verifies the extracted app’s signature and saves a versioned ZIP in `dist/`. Move any existing ZIP with the same name before rerunning. The app is ad hoc signed and has no Apple notarization.

## Restore a minimized window

1. In Dockfold, click **Open Accessibility**. Enable Dockfold in **System Settings > Privacy & Security > Accessibility**. If it isn't listed, add the built app with the plus button.
2. To hide the separate minimized-window tiles, turn on **Minimize windows into application icon** in [Desktop & Dock](https://support.apple.com/guide/mac-help/mchlp1119/mac). macOS minimizes each window into its own app icon. Dockfold lists them together and shows the count on its icon.
3. Minimize a window in another app with Command-M. Click Dockfold and select the window to bring it back. Command-R refreshes the list.

Dockfold checks for minimized windows about every two seconds. Some apps don't expose their windows through Accessibility. Closing Dockfold's window keeps it running. Command-Q quits it.

## Settings

Choose **Dockfold > Settings** (Command-comma) or click the gear in the Dockfold window.

- **Hide Dockfold from the Dock** moves Dockfold to the menu bar. The icon there shows the number of minimized windows and opens the same menu as the Dock icon, plus **Settings** and **Quit Dockfold**.
- **Open Dockfold at login** starts Dockfold in the background when you log in, without opening its window. The outlines only show while Dockfold is running.
- **Compact window** uses smaller icons and tighter spacing in the Dockfold window.
- **Style** and **Thickness** set how the outlines are drawn: a box around each group or a line under it, in three weights.
- **Show group names on hover** shows a group’s name by the Dock while the pointer is over the group.
- **Gap between groups** lets you choose no gap, a narrow gap or a wide gap. Choose **Arrange Dock** to preview the change, then **Apply spacing** to update your pins.
- **Arrange the Dock after editing a group** applies the layout each time you save or remove a group. It is off at first because it restarts the Dock.
- **Restore an earlier Dock** lists the pins Dockfold backed up before each change, by date. The oldest is **Before Dockfold**, your Dock before Dockfold first changed it. Anything you pinned or removed since the date you pick changes back too. Dockfold backs up the current pins first, so you can undo a restore the same way.

## Group apps

Choose **New group**, name it, pick one of the six colors or any other from the color well, and tick apps under **In your Dock**. For apps outside the Dock, drop them from Finder into the editor or use **Add apps**. On Macs with Codex, Claude or T3 Code installed, the starter group includes the apps Dockfold can find.

Choose **Arrange Dock** and review the groups. If some of their apps aren't pinned yet, the preview lists them all, and **Pin these too** adds them to the end of their group in the same change. **Apply spacing** places each group at its first pinned app, maintains the order of its members and sets the gap beside each group to the width chosen in Settings. The gap is narrow unless you change it. It unpins matching Dockfold folder shortcuts from the file side. Each app can belong to one group when arranging the Dock.

This uses an undocumented macOS spacer setting. Dockfold backs up the two pin lists in `~/Library/Application Support/Dockfold/Backups/` before writing changes and briefly restarting the Dock. It never deletes a backup. The layout stays in place when Dockfold quits. After editing a group or the gap width, choose **Arrange Dock** again. Gaps beside a group change to the chosen width. Other gaps stay in place. Drag any unwanted gap out of the Dock to remove it.

### Colored outlines

![Animated example of two app groups using boxes and underlines as the Dock hides and reappears](docs/outlines.gif)

This illustration uses sample apps to show the two outline styles and how they move with the Dock.

Keep Dockfold running and turn on **Outline groups in the Dock**. The outlines use each group’s color. Click the pencil beside a group to change it. Each outline sits above the Dock and lets clicks pass through to the icons. It follows the visible edge when the Dock slides in or out.

With Accessibility enabled, Dockfold reads the icon positions. Without it, Dockfold estimates them from your pins and the visible size of the Dock. Magnification and unusual Dock layouts can make the estimate less accurate. The outlines disappear when you turn them off or quit Dockfold. The gaps remain.

### Folder shortcuts

For a single folder shortcut instead, choose **Folder** and drag the colored folder to the Dock beside the Trash. You can also choose **Show in Finder** and drag the selected folder from there. Control-click the [Dock folder](https://support.apple.com/guide/mac-help/use-folders-in-the-dock-mchl231f08fb/mac) and choose **Display as > Folder** to show its color and **View content as > Grid** to see the apps.

Each folder contains Finder aliases. Editing a group updates the folder. Removing a group leaves the exported folder and the original applications in place. Running apps keep their own Dock icons.

## Privacy and permissions

App groups work without Accessibility. If you grant access, Dockfold reads minimized window titles, restores the window you select and reads Dock icon positions. Window titles stay in memory and appear in the window list and menus.

With outlines enabled, Dockfold checks pointer movement near the screen edge and reads Dock window geometry to follow auto-hide. It doesn't save pointer activity, capture screen images or send data over the network.

Dockfold stores group names, application paths, exported Finder aliases and pin backups under `~/Library/Application Support/Dockfold/`. Keep that folder private. **Apply spacing**, **Pin these too** and **Restore an earlier Dock** change your Dock pins. If you turn on **Arrange the Dock after editing a group**, saving or removing a group can change them too.

If you report an issue, remove window titles, personal paths and unrelated app icons from any screenshots or logs you share.

## Tests

`swift test` runs the window logic, Dock layout, outline geometry, persistence and Finder alias tests. For live window checks, run `./script/build_and_run.sh --test` in a graphical Mac session. The test launches a temporary helper that minimizes its own window and exits when Dockfold restores it. The restore test skips if the runner lacks Accessibility access. A second test checks that clicks reach a moving window underneath an outline.

## License

[MIT](LICENSE)
