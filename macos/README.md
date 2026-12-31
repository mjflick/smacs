# Smacs for macOS (`libui` Cocoa Edition)

A native macOS Cocoa GUI version of `smacs` built with `StradaGUI::LibUI` from `strada-ui` (`libui-ng`). It embeds the full `smacs` editor engine (`smacs-core --gui`) inside a native macOS `.app` bundle with its own icon, native menu bar, `⌘` shortcuts, Finder & Drag-and-Drop file-open integration, system clipboard sync, and Notepad-friendly defaults.

## Features

- **100% of `smacs` features**: syntax highlighting (built-in + Vim syntax), code completion (`M-TAB`, smart `TAB`, auto-popup), split windows, `*Buffers*`, Dired directory browser, embedded PTY terminals (`C-x t`), Large File Mode, Hex Mode, query-replace, undo/redo, soft word wrap (`M-x visual-line-mode`), project search (`M-x rgrep`), and Git integration (`M-x git-status`, `M-x git-diff`, branch & gutter markers).
- **Native macOS UX & Notepad replacement**:
  - **Native Floating Code Completion Popup** (`NSPanel` + `NSTableView`) with syntax-colored kind badges, bold matched prefixes, theme sync, mouse click-to-accept, and native trackpad scrolling (replacing the terminal ANSI text popup when running in GUI mode).
  - Custom multi-resolution `AppIcon.icns`, standalone ad-hoc signed `Smacs.app` bundle, and **Multiple Windows** (`⇧⌘N` New Window).
  - **Clickable Buffer Tab Bar** with active highlight, dirty indicator (`●`), close (`×`), and new-note (`+`) buttons.
  - **Collapsible Inline Find & Replace Bar** (`⌘F` Find, `⌥⌘F` Find & Replace, `ESC` to dismiss) with Case-Sensitive (`Aa`) and Regex (`.*`) toggles.
  - **Collapsible File Tree Sidebar** (`⌥⌘S`) powered by `NSTableView` for instant project navigation.
  - **Live Markdown Preview Pane** (`⇧⌘M`) powered by `WKWebView`, synced to theme and cursor edits.
  - **Find in Files** (`⇧⌘F`) via `rg` / `grep` into an interactive clickable `*Search*` buffer.
  - **Native `File → Open Recent`** submenu (`~/.smacs-recent`, up to 15 files) and **Session Restore / 30s Auto-Save Backups** (`~/.smacs-session/`).
  - **Drag & Drop** files or folders onto the window (`NSDraggingDestination`), **Native Print / Save-as-PDF** (`⌘P`), and a **Draggable Vertical Scrollbar**.
  - **Native menu bar & `⌘` shortcuts**: `⌘N`, `⇧⌘N`, `⌘O`, `⇧⌘O`, `⌥⌘O`, `⌘S`, `⇧⌘S`, `⌘P`, `⌘W`, `⌘Z`, `⇧⌘Z`, `⌘X`, `⌘C`, `⌘V`, `⌘A`, `⌘F`, `⌥⌘F`, `⇧⌘F`, `⌘L`, `⌥⌘S`, `⇧⌘M`, `⌘=`, `⌘-`, `⌘0`, `⌃⌘F`, `⇧⌘P`, `⌘,`, `⌘Q`.
  - **5 Themes**: `System (Auto)` (follows macOS Dark/Light appearance live), `Dark (Slate)`, `Light (Notepad)`, `Solarized Dark`, `Solarized Light`, plus configurable font/size/cursor/session options saved in `~/.smacs-gui.conf`.
  - Finder document types registered in `Info.plist` (`application:openFiles:` supported) so you can open files from Finder or set `Smacs.app` as your default text editor.

## Building & Installing

Requires `strada`, Xcode Command Line Tools (`clang`, `iconutil`, `codesign`), and `/Users/mflickin/build/strada-ui` (with `libui` built). Note that headless CLI `make` at the top level builds only the zero-UI-dependency `smacs` binary and works on servers without Cocoa or `libui`.

```bash
# Build Smacs.app from the smacs root or macos/ directory:
make -C /Users/mflickin/build/smacs macos

# Launch:
open /Users/mflickin/build/smacs/macos/Smacs.app

# Optional: Install to /Applications:
make -C /Users/mflickin/build/smacs/macos install
```

To use `Smacs.app` as your default macOS Notepad / plain-text editor: in Finder, select any `.txt` (or `.md` / `.strada` / `.sa` / `.sm` / `.c`) file, press `⌘I` (**Get Info**), choose **Smacs.app** under **Open with**, and click **Change All…**.
