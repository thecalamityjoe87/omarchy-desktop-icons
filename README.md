# Desktop Icons

Desktop icons for Omarchy: files and folders from `~/Desktop`, mounted drives,
network mounts, plus Home and Trash — with sorting, icon size, alignment, and
keyboard navigation that covers every feature.

Forked from [desktop-icons](https://github.com/linuts/desktop-icons) by
Alexander Libby, and released under the same MIT license. This fork adds
drag-and-drop arrangement, dropping onto the Trash, rename and delete from the
icon menu, single- or double-click opening, and Omarchy's own icon set.

![Desktop Icons](preview.png)

## The Omarchy way

This is a native Omarchy **plugin**, built the way Omarchy expects plugins to
be built, so it behaves like the built-ins rather than like a bolted-on sidecar:

- **A manifest**: `manifest.json` declares `schemaVersion: 1`, a namespaced id
  (`thecalamityjoe87.desktop-icons`), a `service` kind, and the QML entry point.
  It passes `omarchy plugin validate` and the same checks the marketplace runs.
- **Runs inside the long-running shell**: no second Quickshell process, no
  privileged installers. The plugin shares the shell process, modules, and
  `qs.Ui`/`qs.Commons` styling Omarchy already ships.
- **Lists in the registry**: enable, disable, list, and remove it with the same
  `omarchy plugin` commands as any other plugin:
  `omarchy plugin list --json`.
- **A discoverable keybinding**: like every Omarchy keybinding, the desktop
  focus shortcut lives in your Hyprland config (user-owned, never rewritten by
  the plugin) and appears in the keybindings menu
  (`omarchy menu keybindings` → "Desktop icons").
- **Clean state**: settings persist to `~/.local/state/omarchy/desktop-icons/`,
  never inside the plugin folder, so plugin updates and reloads never lose your
  setup and removal leaves nothing behind.
- **IPC-first**: the shell talks to the plugin over `omarchy-shell`, the same
  channel Omarchy uses for every panel and service.

## Install

```sh
omarchy plugin add https://github.com/thecalamityjoe87/desktop-icons.git --enable
```

## Usage

Icons are drawn on the desktop layer below windows. The desktop shows:

- Files and folders from `~/Desktop`
- Mounted drives under `/run/media/$USER`, `/mnt`, or `/media`
- Network mounts (SSHFS, NFS, SMB/CIFS, Ceph, 9p, WebDAV, rclone)
- **Home** and **Trash** shortcuts

Drag icons to arrange them on a grid: they stay where you put them (saved in
`~/.local/state/omarchy/desktop-icons/positions.json`), dropping one on another
swaps the two, and new files fill the free cells. **Clean Up** in the desktop
menu, or picking a sort order, lines them up again. Drop files or folders on
the **Trash** icon to move them to the trash, from the desktop or dragged in
from Files. Files and folders drag out as real file drags too: drop them in
Files, a browser or a chat app, or on a dock's Trash.

Right-clicking an icon opens the same menu Folio, Omarchy's file manager, shows
for it, with each entry's shortcut on the right:

- **Open With *App*** (or **Open Folder**, or **Extract** for an archive),
  **Open With ›** (every app that opens this type, the default first),
  **Preview** (Folio's previewer), and **Pin**/**Unpin** for folders, which
  adds them to Folio's sidebar
- **Rename…** (edited in place: Enter keeps the new name, Escape cancels),
  **Duplicate** (`name (copy).ext`), **Copy**, **Cut**, **Paste Into Folder**,
  **Copy Path**
- **Compress** (to a `.zip`, with bsdtar), **Make Executable**/**Make Not
  Executable** for your own files, **Open Terminal Here** for folders
- **Trash**, which becomes **Delete…** while Shift is held (or on a
  Shift-click) and deletes for good on a second click

Home, drives and network mounts get the folder entries that don't change the
folder itself. The **Trash** icon keeps its own menu: **Open** and **Empty
Trash…**, which asks for a second click. Nothing is ever overwritten: a name
that's taken gets ` (2)`, ` (3)`… The file actions live in
`bin/desktop-icons-files`.

Copied and cut files go on the clipboard as file URIs, which Folio pastes.
Folio has no way to know a file was cut elsewhere, so pasting a cut file in
Folio copies it; pasting it on the desktop (or into a desktop folder) moves it.

Left-click an item to open it, or double-click if you chose **Open items with
→ Two clicks** in Desktop Settings. Right-click the desktop or an item to open
its menu. Every one of these actions also has a keyboard equivalent —
nothing requires the mouse (see below).

## Keyboard navigation — 100% keyboard-usable

The desktop is fully navigable and operable from the keyboard once focused,
and the desktop menu is keyboard-navigable exactly like Omarchy's own menus.

### Step 1 — focus the desktop

Add a Hyprland binding (once — this is the same pattern all Omarchy
keybindings use). In `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + D", "Desktop icons", "omarchy-shell thecalamityjoe87.desktop-icons toggle")
```

Then reload Hyprland:

```sh
hyprctl reload
```

You can also focus the desktop by clicking it. A click hides no windows, and
the desktop lets go of the keyboard as soon as you click a window or switch
workspaces. The binding shows up in the
Omarchy keybindings menu, so it is discoverable (`SUPER + D → Desktop icons`).

### Step 2 — navigate

With the desktop focused:

| Key            | Action                      |
| -------------- | --------------------------- |
| `SUPER + D`    | Focus the desktop icons     |
| `Tab`          | Next icon                   |
| `Shift+Tab`    | Open the context menu       |
| `←  ↑  ↓  →`   | Move the selection in 2D    |
| `Enter`        | Open the selected item + exit |
| `Esc`          | Leave keyboard navigation   |

The selection moves across the icons in the visible grid, not a flat list, so
arrow keys feel like a real desktop.

While keyboard navigation is active, open windows are parked out of the way in
a hidden `special:desktop-icons` workspace so the desktop is fully visible.
They move back to where they were as soon as you open an item or exit the
mode — no windows are closed, moved across workspaces permanently, or lost.

### Step 3 — drive the menu from the keyboard

The context menu is a full keyboard citizen, mirroring Omarchy's menu
conventions (`PanelKeyCatcher`-style focus handling):

| Key               | Action                          |
| ----------------- | ------------------------------- |
| `Tab` / `↓`       | Next setting row                |
| `Shift+Tab` / `↑` | Previous setting row            |
| `Enter`           | Toggle / apply the highlighted row |
| `Esc`             | Close the menu, keep navigating |

So the entire workflow — focus the desktop, move to an icon, open its menu,
change any setting, close it, keep going — happens without the mouse.

### Cheat sheet

| Context     | Key                     | Action                            |
| ----------- | ----------------------- | --------------------------------- |
| Desktop     | `SUPER + D`             | Focus the desktop icons           |
| Desktop     | `Tab`                   | Next icon                         |
| Desktop     | `Shift+Tab`             | Open the context menu             |
| Desktop     | `← ↑ ↓ →`               | Move the selection in 2D          |
| Desktop     | `Enter`                 | Open the item, leave the mode     |
| Desktop     | `F2`                    | Rename the selected item          |
| Desktop     | `Delete`                | Move the selected item to Trash   |
| Desktop     | `Shift+Delete`          | Delete… (asks to confirm)         |
| Desktop     | `Space`                 | Preview the selected item         |
| Desktop     | `Ctrl+C` / `Ctrl+X`     | Copy / cut the selected item      |
| Desktop     | `Ctrl+V`                | Paste onto the desktop            |
| Desktop     | `Ctrl+Shift+C`          | Copy the selected item's path     |
| Desktop     | `Ctrl+Shift+D`          | Duplicate the selected item       |
| Desktop     | `Ctrl+P`                | Pin or unpin a folder in Folio    |
| Desktop     | `Menu` / `Shift+F10`    | The selected item's menu          |
| Desktop     | `Esc`                   | Leave the mode, restore windows   |
| Desktop     | Left-click icon         | Open (or select, in double-click mode) |
| Desktop     | Double-click icon       | Open the item, in double-click mode |
| Desktop     | Left-click desktop      | Focus the desktop icons           |
| Desktop     | Right-click the desktop | Open the desktop menu             |
| Desktop     | Right-click an icon     | Open the icon's menu              |
| Desktop     | Drag an icon            | Move it, or drop it on Trash      |
| Menu        | `Tab` / `↓`             | Next row                          |
| Menu        | `Shift+Tab` / `↑`       | Previous row                      |
| Menu        | `Enter`                 | Toggle / apply the highlighted row |
| Menu        | `→` / `←`               | Open / close the Open With submenu |
| Menu        | Hold `Shift`            | Trash becomes Delete…             |
| Menu        | `Esc`                   | Close the menu, keep navigating   |

To release the desktop without a keypress:

```sh
omarchy-shell thecalamityjoe87.desktop-icons unfocus
```

## Configure

The desktop menu (right-click the desktop, or `Shift+Tab` while keyboard
navigation is active) keeps to everyday actions:

- **New Folder** and **Clean Up**
- **Sort By ›**: a submenu with Name, Type, Size and Reverse Order
- **Change Background…**
- **Desktop Settings…**: opens the settings dialog

The **Desktop Settings** dialog holds the choices you set once and leave:

- **Arrange**: sort order (Name, Type, Size), reverse order, and alignment
  (left, center, right)
- **Icons**: size (small, medium, large) and whether labels are shown
- **Behavior**: open items with one click or two, and hide the icons while
  any window is on the workspace
- **Show on Desktop**: files in `~/Desktop`, Home folder, Trash, mounted
  drives, and network mounts
- **Rescan Desktop**: re-read `~/Desktop` and the mounts

Changes apply as you make them. `Esc`, **Done**, or a click outside closes it.

Settings persist to `~/.local/state/omarchy/desktop-icons/config.json`.

### IPC

```sh
omarchy-shell thecalamityjoe87.desktop-icons refresh          # rescan
omarchy-shell thecalamityjoe87.desktop-icons focus            # enter keyboard nav
omarchy-shell thecalamityjoe87.desktop-icons unfocus          # leave keyboard nav
omarchy-shell thecalamityjoe87.desktop-icons toggle           # focus/unfocus toggle
omarchy-shell thecalamityjoe87.desktop-icons openSettings     # open Desktop Settings
omarchy-shell thecalamityjoe87.desktop-icons listItems        # dump state as JSON
```

## Remove

```sh
omarchy plugin remove thecalamityjoe87.desktop-icons
```

Remove the plugin's state if you want a clean sweep:

```sh
rm -rf ~/.local/state/omarchy/desktop-icons
```

If you added the `SUPER + D` keybinding above, delete that `o.bind` line and
run `hyprctl reload`.

## License

MIT. See [LICENSE](LICENSE).