# smacs

A lightweight Emacs-like text editor written in [Strada](https://github.com/strada-lang/strada-lang).

## Building

Requires a working Strada compiler.

```bash
make            # Build smacs
make install    # Install to /usr/local (or PREFIX=/path make install)
```

## Usage

```bash
smacs                           # Open with scratch buffer
smacs file.txt                  # Open a file
smacs file1.txt file2.txt       # Open multiple files
smacs -L dump.sql               # Open in chunked Large File Mode (auto >= 16 MB)
smacs --syntax lang.vim file.c  # Load a vim syntax file
```

## Configuration

smacs reads configuration from `/etc/smacsrc` and `~/.smacsrc`. The format
is `key = value`, one per line. Lines starting with `#` are comments.

### Options

| Key | Values | Default | Description |
|-----|--------|---------|-------------|
| `line-numbers` | `on`/`off` | `off` | Show line numbers |
| `word-wrap` | `on`/`off` | `off` | Soft visual word wrap |
| `git-gutter` | `on`/`off` | `on` | Show git diff markers in gutter and branch in status bar (skipped automatically on files >2 MB or systems without git) |
| `tab-width` | 1-16 | 4 | Spaces per tab stop |
| `indent-tabs-mode` | `on`/`off` | `off` | Use real tabs instead of spaces |
| `fill-column` | 1-1000 | 70 | Column width for M-q fill-paragraph |
| `undo-max` | integer | 100 | Maximum undo entries per buffer |
| `which-function-mode` | `on`/`off` | `on` | Show current function name in status bar |
| `syntax` | language name | auto | Override syntax highlighting language |
| `vim-syntax` | path | - | Load a single vim syntax file |
| `syntax-dir` | path | - | Load all vim syntax files from a directory |
| `syntax-ext` | ext:lang | - | Map a file extension to a language |
| `completion-mode` | `on`/`off` | `off` | Enable code completion (`M-TAB` / smart `TAB`) |
| `completion-smart-tab` | `on`/`off` | `on` | Allow `TAB` after identifiers/operators to trigger completion when `completion-mode` is on |
| `completion-auto` | `on`/`off` | `off` | Automatically open completion popup while typing |
| `completion-min-chars` | 1-10 | `2` | Minimum prefix length before auto-popup opens |
| `complete-dir` | path | `~/.smacs/complete` | Directory of `.complete` autocomplete files |
| `large-file-threshold` | size (`16M`, `0`) | `16M` | Auto-enable Large File Mode at/above size (`0` disables) |
| `large-file-chunk-size` | size (`1M`, `4M`) | `1M` | Chunk window size in Large File Mode |

### Example ~/.smacsrc

```
line-numbers = on
tab-width = 4
fill-column = 80
indent-tabs-mode = off

# Load vim syntax files from a directory
syntax-dir = ~/vim-syntax

# Manual extension-to-language mappings
syntax-ext = rs:rust
syntax-ext = ts:typescript

# Autocomplete definitions
complete-dir = ~/.smacs/complete
```

## Code Completion

smacs provides ranked, context-aware code completion triggered by `M-TAB`
(Alt+Tab), smart `TAB` after identifiers/operators, or optional auto-popup
while typing. Completion mode is off by default -- enable it with
`M-x completion-mode`, `--completion-mode`, or `completion-mode = on` in
`~/.smacsrc` (use `M-x completion-auto-mode` or `--completion-auto` for
automatic popups while typing).

Candidates are ranked by match quality (exact prefix, case-insensitive prefix,
then fuzzy subsequence), source priority, and proximity to the cursor from:

1. **Buffer declarations** -- functions, variables, classes, structs, and macros (including `func`/`fn`/`sub`/`def`/`function`, `my`/`our`/`local`/`const`/`let`/`var`, `class`/`struct`/`enum`, `#define`, and C-style signatures), scanning outward from the cursor line
2. **Language definition files** -- `.complete` files in the `complete-dir`
3. **Syntax keywords** -- from built-in highlighting and loaded vim syntax files
4. **Buffer words** -- identifiers from the current and other open buffers

### Completion Definition Files

Place files named `{language}.complete` in `~/.smacs/complete/` (or the
directory set by `complete-dir`). Format:

```
# Comments start with #
keyword: if else while for return func fn my our
type: int str num scalar array hash void
builtin: say print push pop shift unshift length substr
core: core::open core::close core::read core::write
method: new isa can
```

Each line has a category followed by a colon and space-separated words.
Categories are shown as badges (e.g. `[kw]`, `[type]`, `[fn]`, `[meth]`)
in the completion popup. Multiple lines with the same category are combined.

The language name is derived from the filename: `strada.complete` provides
completions when editing `.strada`, `.sa` and `.sm` files, `c.complete` for `.c` files, etc.

### Using Completion

1. Type the beginning of a word (or a member operator like `->` or `.`)
2. Press `M-TAB` (or `ESC` then `TAB`), or `TAB` when `completion-smart-tab` is enabled
3. If one match: inserted immediately
4. If multiple: a popup menu appears with kind badges, a match counter, and a scrollbar
   - `C-n` / `DOWN` / `M-TAB` -- next candidate (wraps around)
   - `C-p` / `UP` -- previous candidate (wraps around)
   - `PGDN` / `C-v` and `PGUP` / `M-v` -- page down/up
   - `TAB` -- expand longest common prefix (or accept if already expanded / navigated)
   - `RET` -- accept selection
   - `ESC` / `C-g` -- dismiss
   - Continue typing (or `Backspace`) to narrow or widen the list

Completion is context-aware: it handles `$variable`/`@array`/`%hash` sigils,
`core::` namespaced functions, `#` preprocessor directives (C/C++/Shell),
hyphenated identifiers (CSS/HTML/Lisp), and `->`/`.` member calls (prioritizing
`method:` definitions and function signatures).

Use `M-x reload-completions` to reload definition files after editing them,
or `M-x load-completions` to load a `.complete` file interactively.

## Syntax Highlighting

smacs has built-in syntax highlighting for C, Strada, Perl, Python,
JavaScript, HTML, CSS, Shell, and Markdown.

Additional languages can be added by loading vim syntax files.

### Loading Vim Syntax Files

There are three ways to load vim syntax files:

**1. syntax-dir (recommended)**

Point `syntax-dir` at a directory containing vim syntax files. smacs supports
both flat directories of `.vim` files and the standard vim plugin layout:

```
my-syntax/
  ftdetect/
    rust.vim        # au BufRead,BufNewFile *.rs setfiletype rust
  syntax/
    rust.vim        # syn keyword, syn match, syn region, hi link ...
```

When a `ftdetect/` subdirectory is present, smacs parses the autocmd lines to
learn which file extensions map to which language. This is how smacs knows that
`.rs` files should use the `rust` syntax definition.

When there is no `ftdetect/` subdirectory, smacs loads `.vim` files directly
from the directory and infers the language name from the filename
(e.g., `python.vim` registers as language `python`).

```
# In ~/.smacsrc
syntax-dir = ~/vim-syntax
```

**2. syntax-ext (manual extension mapping)**

If your syntax files don't include `ftdetect/` data, or you want to add extra
extensions for an existing language, use `syntax-ext`:

```
# In ~/.smacsrc
syntax-ext = rs:rust
syntax-ext = jsx:javascript
syntax-ext = tsx:typescript
syntax-ext = ts:typescript
```

Multiple extensions can map to the same language with separate lines.

**3. vim-syntax (single file)**

Load a single vim syntax file by path:

```
# In ~/.smacsrc
vim-syntax = ~/vim-syntax/rust.vim
```

Or from the command line:

```bash
smacs --syntax rust.vim main.rs
```

Or at runtime with `M-x load-vim-syntax`.

### Supported Vim Syntax Constructs

smacs parses a subset of vim syntax files:

- `syn keyword GroupName word1 word2 ...`
- `syn match GroupName /pattern/`
- `syn region GroupName start=/pat/ end=/pat/`
- `hi def link GroupName HighlightGroup`
- `au BufRead,BufNewFile *.ext setfiletype lang` (in ftdetect files)

Tilde (`~`) is expanded to `$HOME` in all paths.

## Key Bindings

### Movement

| Key | Action |
|-----|--------|
| `C-f` / `RIGHT` | Forward char |
| `C-b` / `LEFT` | Backward char |
| `C-n` / `DOWN` | Next line |
| `C-p` / `UP` | Previous line |
| `C-a` / `HOME` | Beginning of line |
| `C-e` / `END` | End of line |
| `M-f` | Forward word |
| `M-b` | Backward word |
| `C-v` / `PGDN` | Page down |
| `M-v` / `PGUP` | Page up |
| `M-<` | Beginning of buffer |
| `M->` | End of buffer |
| `M-g` | Goto line |

### Editing

| Key | Action |
|-----|--------|
| `C-d` / `DEL` | Delete char |
| `Backspace` | Backward delete char |
| `C-k` | Kill line |
| `C-y` | Yank (paste) |
| `C-w` | Kill region |
| `M-w` | Copy region |
| `C-SPC` | Set mark |
| `M-d` | Kill word forward |
| `M-Backspace` | Kill word backward |
| `M-q` | Fill paragraph |
| `C-_` / `C-/` | Undo |
| `TAB` | Indent / insert tab |

### Search & Replace

| Key | Action |
|-----|--------|
| `C-s` | Incremental search forward |
| `C-r` | Incremental search backward |
| `M-%` | Query replace |

In incremental search, `C-s` with an empty query recalls the last search.
`UP`, `DOWN`, `RET`, and `ESC` all exit the search. `C-g` cancels and
restores the original cursor position.

### Files & Buffers

| Key | Action |
|-----|--------|
| `C-x C-s` | Save file |
| `C-x C-f` | Find file (or open directory in Dired) |
| `C-x d` | Open Dired directory browser |
| `C-x C-j` | Jump to current file in Dired |
| `C-x C-w` | Write file (save as) |
| `C-x b` | Switch buffer |
| `C-x k` | Kill buffer |
| `C-x C-b` | Interactive buffer list (`*Buffers*`) |
| `C-x t` | Create terminal session buffer (`M-x create-terminal`) |
| `C-x RIGHT` | Next buffer |
| `C-x LEFT` | Previous buffer |
| `C-x C-c` | Quit |

### Windows

| Key | Action |
|-----|--------|
| `C-x 2` | Split window horizontally |
| `C-x 3` | Split window vertically |
| `C-x 1` | Delete other windows |
| `C-x o` | Other window |
| `C-o` | Other window (when split) / Open line |

### Other

| Key | Action |
|-----|--------|
| `M-x` | Execute command |
| `C-g` | Cancel / keyboard quit |
| `C-l` | Redraw screen |
| `C-z` | Suspend (return with `fg`) |
| `C-h b` | Show key bindings |
| `C-h k` | Describe key |
| `C-h l` | License / about |

### M-x Commands

`goto-line`, `replace-regexp`, `replace-string`, `set-tab-width`, `tabify`,
`untabify`, `indent-tabs-mode`, `fill-paragraph`, `set-fill-column`,
`count-words`, `count-lines`, `revert-buffer`, `set-syntax`,
`load-vim-syntax`, `what-cursor-position`, `line-numbers-mode`,
`which-function-mode`, `hex-mode`, `completion-mode`,
`completion-auto-mode`, `completion-smart-tab-mode`, `load-completions`,
`reload-completions`, `visual-line-mode`, `word-wrap-mode`, `rgrep`,
`project-search`, `git-status`, `git-diff`, `git-gutter-mode`

### Interactive Buffer List (`*Buffers*`) & Dired

- **`C-x C-b`** (`M-x list-buffers` / `M-x buffer-menu`) opens `*Buffers*`:
  - `RET` / `f`: switch to buffer; `o` / `C-o`: open in other window
  - `s`: save buffer under cursor; `d`: mark `D` for deletion; `u`: unmark; `x`: kill marked buffers; `g`: refresh; `q`: close
- **`C-x d`** (`M-x dired`), `C-x C-j` (`dired-jump`), `C-x C-f <dir> RET`, or `smacs <dir>` opens **Dired**:
  - `RET` / `f`: open file or enter directory; `^`: parent directory; `o` / `C-o`: open in other window; `L`: open in Large File Mode
  - `+`: create directory; `R`: rename/move; `C`: copy file; `d` / `u` / `x`: mark & delete; `.`: toggle dotfiles; `g`: refresh; `q`: close

### Embedded Terminal Buffers (`M-x create-terminal`)

Run `M-x create-terminal` (or `C-x t`) to launch an interactive PTY shell inside a `*terminal*` buffer (multiple sessions become `*terminal<2>*`, etc.).
- All shell keys (`C-c`, `C-d`, `C-r`, `TAB`, arrows, colors, full-screen TUIs) go directly to the terminal.
- `C-x` is the editor prefix (`C-x o` switch window, `C-x b` switch buffer, `C-x 2`/`3` split, `C-x C-x` send literal `C-x`, `C-x y` paste kill ring).
- `C-x [` (`M-x term-copy-mode`) enters scrollback/copy mode (`C-s` search, `C-SPC` + `M-w` copy, `q` or `i` to resume live input).

### Large File Mode

Files at or above `large-file-threshold` (default `16M`), or opened with `-L` /
`--large` or `M-x find-file-large`, open in **Large File Mode** (`(SQL/Large)`
etc. in the status bar). Only one line-aligned chunk (default `1M`) is loaded
into memory at a time; untouched regions stay on disk via a span table, while
modified chunks are tracked in memory and streamed atomically on `C-x C-s` in
4 MB blocks so multi-gigabyte SQL dumps and logs can be searched, edited, and
saved with minimal RAM.

- Moving past the top/bottom of a chunk (`UP`/`DOWN`/`PGUP`/`PGDN`) or pressing
  `C-x [` / `C-x ]` seamlessly loads the previous/next chunk.
- `M-<` and `M->` jump to the start/end of the file in O(1); `M-g` accepts
  percentages (`50%`), byte offsets (`@1048576`, `500M`, `2G`, `0x1000`), or
  chunk line numbers.
- `C-s`, `C-r`, `M-%` (`query-replace`), and `M-x large-replace-all` stream
  across the entire file (press `C-g` to cancel a long scan).

### Hex Mode

Toggle with `M-x hex-mode`. Displays file contents as hex and ASCII side by
side. Press `TAB` to switch between hex and ASCII editing areas.

## License

smacs is free software licensed under the
[GNU General Public License v2](https://www.gnu.org/licenses/old-licenses/gpl-2.0.html).

Copyright (C) 2026 Michael J. Flickinger <mjflick@gnu.org>
