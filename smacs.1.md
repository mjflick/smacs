smacs(1) -- lightweight Emacs-like text editor

# SYNOPSIS

`smacs` [*file* ...]
`smacs` [`-L` | `--large`] [`--chunk-size` *size*] [`--completion-mode`] [`--completion-auto`] [*file* ...]
`smacs` [`--syntax` *file.vim*] [*file* ...]

# DESCRIPTION

**smacs** is a lightweight Emacs-like text editor written in Strada. It
provides familiar Emacs key bindings, multiple buffers, split windows,
incremental search, syntax highlighting, and a hex editing mode.

# OPTIONS

*file*
: Open one or more files. If no files are given, smacs starts with a
  scratch buffer.

`--syntax` *file.vim*
: Load a vim syntax file for additional syntax highlighting.

`-L`, `--large`
: Open files in chunked Large File Mode without reading the entire file into memory.

`--chunk-size` *size*
: Set chunk window size for Large File Mode (e.g. `512K`, `1M`, `4M`). Default: `1M`.

`--completion-mode`
: Enable code completion (`M-TAB` / smart `TAB`).

`--completion-auto`
: Enable code completion with automatic popup while typing.

`--complete` *file.complete*
: Load a `.complete` completion definition file.

# CONFIGURATION

smacs reads settings from `/etc/smacsrc` and `~/.smacsrc` on startup.
The format is `key = value`, one per line. Lines beginning with `#` are
comments. Tilde (`~`) is expanded to `$HOME` in paths.

## General Options

`line-numbers` = `on` | `off`
: Show line numbers in the gutter. Default: `off`.

`tab-width` = *N*
: Number of spaces per tab stop (1-16). Default: `4`.

`indent-tabs-mode` = `on` | `off`
: Use real tab characters instead of spaces. Default: `off`.

`fill-column` = *N*
: Column width for `M-q` fill-paragraph (1-1000). Default: `70`.

`undo-max` = *N*
: Maximum undo entries per buffer. Default: `100`.

`which-function-mode` = `on` | `off`
: Show current function name in the status bar. Default: `on`.

`large-file-threshold` = *size*
: Automatically open files at or above *size* in Large File Mode (`0` disables). Default: `16M`.

`large-file-chunk-size` = *size*
: Chunk window size in Large File Mode. Default: `1M`.

## Code Completion Options

`completion-mode` = `on` | `off`
: Enable code completion via `M-TAB` / smart `TAB`. Default: `off`. Can also
  be toggled at runtime with `M-x completion-mode`.

`completion-smart-tab` = `on` | `off`
: Allow `TAB` after identifiers/operators to trigger completion when
  `completion-mode` is enabled. Default: `on`.

`completion-auto` = `on` | `off`
: Automatically open the completion popup while typing. Default: `off`.

`completion-min-chars` = *N*
: Minimum prefix characters before auto-popup triggers (1-10). Default: `2`.

`complete-dir` = *path*
: Directory containing `.complete` definition files. Each file is named
  `{language}.complete` and contains lines of `category: word1 word2 ...`.
  Default: `~/.smacs/complete` (loaded automatically if it exists).

## Syntax Highlighting Options

`syntax` = *language*
: Override the auto-detected syntax highlighting language.

`vim-syntax` = *path*
: Load a single vim syntax file.

`syntax-dir` = *path*
: Load all vim syntax files from a directory. Supports both flat
  directories of `.vim` files and the standard vim plugin layout with
  `ftdetect/` and `syntax/` subdirectories. When `ftdetect/` files are
  present, file extension mappings are automatically registered from
  autocmd lines (e.g., `au BufRead,BufNewFile *.rs setfiletype rust`).

`syntax-ext` = *ext*:*language*
: Map a file extension to a syntax language name. Multiple entries can
  map different extensions to the same language. Example:

    syntax-ext = rs:rust
    syntax-ext = ts:typescript
    syntax-ext = tsx:typescript

# KEY BINDINGS

## Movement

`C-f`, `RIGHT`
: Forward character.

`C-b`, `LEFT`
: Backward character.

`C-n`, `DOWN`
: Next line.

`C-p`, `UP`
: Previous line.

`C-a`, `HOME`
: Beginning of line.

`C-e`, `END`
: End of line.

`M-f`
: Forward word.

`M-b`
: Backward word.

`C-v`, `PGDN`
: Page down.

`M-v`, `PGUP`
: Page up.

`M-<`
: Beginning of buffer.

`M->`
: End of buffer.

`M-g`
: Goto line number.

## Editing

`C-d`, `DEL`
: Delete character.

`Backspace`
: Backward delete character.

`C-k`
: Kill to end of line.

`C-y`
: Yank (paste) from kill ring.

`C-w`
: Kill region.

`M-w`
: Copy region.

`C-SPC`
: Set mark.

`M-d`
: Kill word forward.

`M-Backspace`
: Kill word backward.

`M-q`
: Fill paragraph to fill-column width.

`C-_`, `C-/`
: Undo.

`M-TAB`
: Code completion (requires `completion-mode` to be enabled). Shows a
  ranked popup with kind badges, match count, and scrollbar. Navigate with
  `C-n`/`C-p`/`PGUP`/`PGDN`, expand common prefix with `TAB`, accept with
  `RET`/`TAB`, dismiss with `ESC`/`C-g`. When `completion-smart-tab` is on,
  `TAB` after an identifier or `->`/`.`/`::` also triggers completion.

## Search & Replace

`C-s`
: Incremental search forward. Press `C-s` again with an empty query to
  recall the last search. `UP`, `DOWN`, `RET`, and `ESC` exit the
  search. `C-g` cancels and restores the cursor position.

`C-r`
: Incremental search backward.

`M-%`
: Query replace.

## Files & Buffers

`C-x C-s`
: Save file.

`C-x C-f`
: Find (open) file, or open a directory in Dired. Starts in the directory of the current file.

`C-x d`
: Open Dired directory browser (`RET` opens file/subdir, `^` parent dir, `+` mkdir, `R` rename, `C` copy, `d`/`x` mark and delete, `.` toggle dotfiles, `q` quit).

`C-x C-j`
: Jump to the current file's parent directory in Dired.

`C-x C-w`
: Write file (save as).

`C-x b`
: Switch buffer. Suggests the last viewed buffer as default.

`C-x C-b`
: Open interactive `*Buffers*` list (`RET` switch, `o` other window, `s` save, `d`/`x` mark and kill, `u` unmark, `q` quit).

`C-x t`
: Create a PTY terminal session buffer (same as `M-x create-terminal`).

`C-x k`
: Kill buffer.

`C-x RIGHT`
: Next buffer.

`C-x LEFT`
: Previous buffer.

`C-x C-c`
: Quit.

## Windows

`C-x 2`
: Split window horizontally.

`C-x 3`
: Split window vertically.

`C-x 1`
: Delete other windows.

`C-x o`
: Switch to other window.

## Other

`M-x`
: Execute a named command.

`C-g`
: Cancel current operation.

`C-l`
: Redraw screen.

`C-z`
: Suspend smacs (resume with `fg`).

`C-h b`
: Show key bindings help.

`C-h k`
: Describe key.

`C-h l`
: Show license and about information.

## M-x Commands

`goto-line`, `replace-regexp`, `replace-string`, `set-tab-width`,
`tabify`, `untabify`, `indent-tabs-mode`, `fill-paragraph`,
`set-fill-column`, `count-words`, `count-lines`, `revert-buffer`,
`set-syntax`, `load-vim-syntax`, `what-cursor-position`,
`line-numbers-mode`, `which-function-mode`, `dired`, `dired-jump`,
`buffer-menu`, `create-terminal`, `term-copy-mode`, `large-file-mode`,
`find-file-large`, `large-replace-all`, `hex-mode`,
`completion-mode`, `completion-auto-mode`, `completion-smart-tab-mode`,
`load-completions`, `reload-completions`, `visual-line-mode`,
`word-wrap-mode`, `rgrep`, `project-search`, `git-status`, `git-diff`,
`git-gutter-mode`

# HEX MODE

Toggle hex mode with `M-x hex-mode`. Displays file contents as
hexadecimal and ASCII side by side. Press `TAB` to switch between hex
and ASCII editing areas. `M-g` prompts for a hex offset to jump to.
`C-x C-s` saves the raw binary data back to the file.

# FILES

`/etc/smacsrc`
: System-wide configuration file.

`~/.smacsrc`
: Per-user configuration file.

# AUTHOR

Michael J. Flickinger <mjflick@gnu.org>

# LICENSE

GNU General Public License v2 or later.
See `COPYING` for the full license text.
