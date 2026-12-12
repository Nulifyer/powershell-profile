# Project picker

Press <kbd>Ctrl</kbd>+<kbd>Alt</kbd>+<kbd>P</kbd> in any app to open a list of every project on your machine. Type a few letters, press <kbd>Enter</kbd>, and the project opens in your editor.

![The project picker](images/project-picker.png)

The shortcut runs through [PowerToys](https://learn.microsoft.com/windows/powertoys/) Keyboard Manager. You add it there once; `profile-setup` prints the steps (see [Setting up the shortcut](#setting-up-the-shortcut)). The picker opens in about 50 ms.

## Opening projects

| Key | Opens |
|-----|-------|
| <kbd>Enter</kbd> or double-click | Your editor (`code` unless you set another, see [Settings](#settings)) |
| <kbd>Ctrl</kbd>+<kbd>E</kbd> | Windows Terminal in the project folder |
| <kbd>Ctrl</kbd>+<kbd>O</kbd> | The folder in your default file manager |
| <kbd>Ctrl</kbd>+<kbd>Y</kbd> | Nothing; copies the path instead |

Projects you open move to the top of the list next time. All keys are in [Keybindings](keybindings.md#project-picker).

## What counts as a project

- Every folder directly inside `~\Projects` (or `%Z_PROJECTS_ROOT%`). A folder that only *contains* projects, such as `~\Projects\work`, lists the projects inside it instead.
- Any folder under your home folder that contains one of: `.git`, `.hg`, `.svn`, `.jj`, `.vscode`, `.idea`, `.devcontainer`, `package.json`, `deno.json`, `go.mod`, `Cargo.toml`, `pyproject.toml`, `composer.json`, `Gemfile`, `mix.exs`, `pubspec.yaml`, `pom.xml`, `build.gradle`, `CMakeLists.txt`, `flake.nix`, `build.zig`, a `*.sln` file, or a Unity `ProjectSettings` folder.

The search skips dependency and build folders (`node_modules`, `bin`, `obj`, `target`, `dist`, `vendor`, …), the inside of dot-folders such as `.cache`, Windows library folders (Downloads, Pictures, Music, …), OneDrive, junctions and symbolic links. It never opens files, so it doesn't download OneDrive files on demand. A dot-folder that is itself a project, such as a git clone at `~\.agents`, is still listed.

The list refreshes in the background when the picker starts and whenever you open it more than two minutes after the last refresh. Press <kbd>Ctrl</kbd>+<kbd>R</kbd> in the picker to refresh right away.

To search more places, add them to `roots=` in the settings file. A folder in `roots=` that is itself a project is listed as one.

## From the shell

The `z` commands use the same list:

```powershell
z api          # jump to "api" (exact name, then prefix, then partial match)
z <Tab>        # complete project names
zi             # pick with fzf
zopen api      # open in your editor
```

When two projects share a name, <kbd>Tab</kbd> offers their full paths.

## Settings

Settings live in `%APPDATA%\projpick\config.ini`. The picker creates the file, with every option commented out, the first time it starts. After changing it, restart the picker:

```powershell
project-picker --quit; project-picker
```

(`project-picker` is available as a command in the shell; the program itself is `bin\project-picker.exe` in the profile folder. It starts the first time you press the shortcut. Setup also starts it after each build, unless setup is running as administrator.)

| Setting | Default | Meaning |
|---------|---------|---------|
| `editor` | `%Z_PROJECT_EDITOR%`, else `code` | Command for <kbd>Enter</kbd>. `{path}` is replaced with the project folder; if it's missing, the folder is added at the end. Example: `editor=nvim-qt "{path}"` |
| `terminal` | `wt.exe -d "{path}"` | Command for <kbd>Ctrl</kbd>+<kbd>E</kbd> |
| `projects` | `%Z_PROJECTS_ROOT%`, else `~\Projects` | Folder whose subfolders are all projects |
| `roots` | | More folders to search, separated by `;`, e.g. `D:\src;E:\work` |
| `font` | your terminal font | Font for the picker. By default it uses the font you chose with `font`, or Segoe UI if that isn't installed |
| `font_size` | `15` | Font size in pixels at 100% scaling |
| `rows` | `10` | Visible rows |
| `monitor` | `cursor` | Where to open: `cursor`, `active` (the focused window's monitor) or `primary` |
| `priority` | `normal` | `high` runs the picker at high priority. Measurements showed no benefit, so it's off by default |

Colors follow your [theme](themes.md) automatically.

## Command line

| Command | Description |
|---------|-------------|
| `project-picker` | Show the picker (starts it if it isn't running) |
| `project-picker --quit` | Stop it until the next press of the shortcut |
| `project-picker --daemon` | Start it in the background without showing it |
| `project-picker --scan` | Search for projects now and print a summary |
| `project-picker --list` | Print the project list (`name<TAB>path`) |
| `project-picker --version` | Print the version |

To turn the picker off for good, untick **Project picker** in `profile-setup`, then remove its shortcut in PowerToys.

## Setting up the shortcut

`project-picker.exe` doesn't watch the keyboard: it has no global hotkey, no keyboard hook, and never simulates key presses. Endpoint protection such as CrowdStrike treats those as signs of a keylogger. PowerToys Keyboard Manager, which is signed by Microsoft, owns the shortcut instead.

The picker also avoids other things endpoint protection looks for. It:

- never writes the registry or registers itself to start at sign-in;
- never starts a hidden shell. Programs it opens get a normal window; a `.cmd` or `.bat` editor command without a matching `.exe` runs in a minimized console;
- never reads the clipboard. <kbd>Ctrl</kbd>+<kbd>Y</kbd> only writes the project path to it;
- carries version information and an application manifest, like any installed program.

Setup doesn't change PowerToys settings for you. Until the shortcut exists, `profile-setup` prints these steps after it builds the picker:

1. Install PowerToys if you don't have it: `winget install Microsoft.PowerToys`.
2. Open PowerToys Settings > **Keyboard Manager** and turn it on.
3. Select **Remap a shortcut** > **Add shortcut remapping**.
4. **Shortcut**: <kbd>Ctrl</kbd>+<kbd>Alt</kbd>+<kbd>P</kbd> (or any keys you like). **Action**: **Start App**.
5. **App**: `bin\project-picker.exe` in the profile folder (setup prints the full path).
6. **Args**: `--show`. **If running**: **Show Window**.

**If running: Show Window** matters: PowerToys then brings the running picker to the front instead of starting a second copy.

If you set up the shortcut before the picker was renamed, it still points at `bin\projpick.exe`. Setup notices and tells you to change its **App** to `bin\project-picker.exe`.

Limits that come from PowerToys:

- The shortcut works only while PowerToys is running. Setup tells you if PowerToys isn't set to start at sign-in (PowerToys > General > **Run at startup**).
- Over administrator windows it works only when PowerToys runs as administrator.
- The press that starts the picker opens it without focus: PowerToys starts it in a way that doesn't let it take focus. After that, Windows refuses focus only now and then (2 of 30 presses in testing). Either way the picker still opens on top; click it, or press the shortcut again. [Starting at sign-in](#starting-at-sign-in) avoids the first case.

## If Ctrl+Alt+P doesn't work

- **PowerToys isn't running.** Start it, and turn on **Run at startup** in PowerToys > General.
- **The shortcut isn't set up, or points at the old `bin\projpick.exe`.** Run `profile-setup`; it prints the steps. See [Setting up the shortcut](#setting-up-the-shortcut).
- **Another remap already uses <kbd>Ctrl</kbd>+<kbd>Alt</kbd>+<kbd>P</kbd>.** Give the picker other keys in Keyboard Manager.
- **A project doesn't open, and the picker says it couldn't start the command.** The picker uses the PATH it started with, so an editor installed since then isn't found. Run `project-picker --quit`, then press the shortcut again. (`profile-setup` restarts the picker for you.)
- **The picker was started from an administrator terminal.** It then runs as administrator, Windows blocks the shortcut from reaching it, and everything it opens runs as administrator too. Run `project-picker --quit` in an administrator terminal, then press the shortcut.
- **The picker doesn't open.** Run `project-picker`. If it doesn't stay running, check `%LOCALAPPDATA%\projpick\projpick.log`.
- **It isn't installed.** Run `profile-setup` and tick **Project picker**.

Shortcuts never work on the sign-in screen, the lock screen, or a UAC prompt; Windows doesn't allow it.

## Why it's fast

- The picker stays running after it first starts. Its window is created once and is only shown and hidden, so opening it doesn't start a program or a terminal, and the list is already in memory. The first press after sign-in starts it, which takes a little longer.
- The background search runs at low CPU and disk priority, so it never competes with you.

## Starting at sign-in

The picker doesn't start itself at sign-in. If you want it running before the first press, add it to your Startup folder yourself:

1. Press <kbd>Win</kbd>+<kbd>R</kbd>, type `shell:startup`, and press <kbd>Enter</kbd>.
2. Create a shortcut there to `bin\project-picker.exe` in the profile folder, with the argument `--daemon`.
