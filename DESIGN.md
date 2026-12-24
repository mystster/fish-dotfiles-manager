# Design & Architecture Document

This document summarizes the architecture, design decisions, and technical background of the Fish Dotfiles Manager. It is intended to help future developers (and AI agents) understand the context and rationale behind the implementation.

## 1. Overview
The goal of this tool is to provide a robust, shell-integrated way to manage dotfiles on an **Arch Linux + Fish** environment. It uses a **Bare Git Repository** approach to track configuration files located anywhere in the home directory without needing symlinks.

## 2. Core Concepts

### Bare Git Repository
Instead of a traditional git repo with a `.git` folder inside a working directory, we use a "bare" repository (located at `~/.dotfiles.git` by default) and treat `$HOME` as the work tree.
- **Command**: `dot` is an alias/function for `git --git-dir=$HOME/.dotfiles.git --work-tree=$HOME`.

### Whitelist Strategy
To avoid polluting the repository with unrelated home directory files, we adopt a **Whitelist** strategy:
- The `.gitignore` file initially contains:
    ```
    *
    !*/
    ```
- **`*`**: Ignores everything by default.
- **`!*/`**: Un-ignores directories. This is **critical** because Git cannot track a file if its parent directory is ignored. This allows Git to traverse the directory tree.
- Only files explicitly "added" are tracked by appending `!/path/to/file` (anchored to the repository root) to `.gitignore`. The leading slash is used to prevent ambiguous matches in subdirectories.

## 3. Technology Stack & Dependencies

| Category | Tool | Usage |
| :--- | :--- | :--- |
| **Shell** | `fish` | The primary shell environment. Scripts utilize fish syntax and autoloading features. |
| **VCS** | `git` | Core version control. |
| **TUI (Git)** | `lazygit` | Visual interface for committing, staging, and reviewing changes. |
| **TUI (Files)** | `fzf` | Interactive fuzzy finder used by `dot-add` to browse *unmanaged* files and add them to the repo. |
| **TUI (Tree)** | `xplr`, `tree-view.xplr` | Tree-view explorer used by `dot-tui` (isolated config, vendored plugin) to inspect status and toggle tracking. |
| **Utilities** | `fd`, `bat`, `sort` | High-performance file searching, syntax-highlighted previews, and organized listing. |
| **AI Integration** | `curl`, `jq` | Used to communicate with Google Gemini API safely. |
| **Package Manager** | `pacman` | Used in `setup.fish` to verify and install dependencies (`git`, `lazygit`, `fzf`, `fd`, `xplr`, `curl`, `jq`; Arch Linux specific). |

## 4. Architecture & Components

The file structure mirrors the standard Fish configuration layout to enable function autoloading upon installation.

### Directory Structure
```
repo_root/
├── setup.fish                              # Bootstrap/Installation/Update script
├── .config/
│   └── fish/
│       ├── dot-tui/
│       │   ├── init.lua                    # Isolated xplr config for dot-tui (xplr 1.0+)
│       │   └── tree-view.xplr/             # Vendored plugin (sayanarijit/tree-view.xplr)
│       │       ├── init.lua
│       │       ├── LICENSE
│       │       └── README.md
│       └── functions/
│           ├── dot.fish                    # Core git wrapper
│           ├── dot-lazy.fish               # Lazygit wrapper
│           ├── dot-lazy.yml                # Lazygit custom command config (dot-commit-ai integration)
│           ├── dot-add.fish                # Interactive file addition (fzf-based)
│           ├── dot-tui.fish                # Interactive tree-view manager (xplr-based)
│           ├── dot-commit-ai.fish          # AI commit message generator (Gemini Flash)
│           ├── dot-ai.fish                 # AI dotfile generator/assistant (Gemini Pro)
│           ├── _dot_add_helper.fish        # Helper logic (whitelist & git-add)
│           ├── _dot_remove_helper.fish     # Helper logic (git rm --cached & whitelist removal)
│           └── _dot_gemini_api.fish        # Shared Gemini API client with retry logic
```

### Key Functions
- **`dot`**: Wraps `git`. Configures completions to wrap `git` so tab-completion works.
- **`dot-lazy`**: Opens `lazygit` with the correct git-dir/work-tree context and `$HOME/.config/fish/functions/dot-lazy.yml`.
- **`dot-add`**: Launches an interactive `fzf` TUI to find and add unmanaged files.
    - **Hybrid Sorting**: Initial listing is alphabetical (A-Z); searching re-sorts by fuzzy relevance.
    - **Directory Toggle**: `Ctrl-R` switches between `DOTFILES_DEFAULT_PATHS` (default: `.config`) and a full `$HOME` search.
    - **Automatic Filtering**: Always excludes files already tracked by the Git repository.
    - Updates `.gitignore` to whitelist the files using root-anchored paths (`!/filename`).
    - Stages the target files and the updated `.gitignore` in the Git repository.
- **`dot-tui`**: Launches `xplr` (v1.0+) with an isolated config (`--config`, does not touch `~/.config/xplr/`) and `tree-view.xplr` to manage dotfiles in a tree view.
    - **Hidden Files**: Sets `xplr.config.general.show_hidden = true` so dotfiles (e.g., `.config`, `.gitignore`) are visible on startup.
    - **4-State Status Icons**: Compares `git ls-files` (passed via `DOT_TRACKED_FILE`) with `!/...` entries in `~/.gitignore` (passed via `DOT_GITIGNORE_FILE`) to display `○` (unmanaged), `✓` (managed), `?` (whitelisted but untracked), and `⚠` (tracked but not whitelisted).
    - **Filtering Without Breaking Tree Indices**: `f` cycles `all` → `tracked` → `issues`. Non-matching rows are kept in the tree, stripped of inner ANSI codes, and repainted `Dim` + `DarkGray`.
    - **Non-blocking Toggle via FIFO**: `Space` writes `add\n<rel>\n` or `remove\n<rel>\n` to a named pipe (`DOT_ACTION_PIPE`). A background `fish --no-config` listener reads pairs using `read -l --line` inside an outer `while test -p` loop, prepends `$script_dir` to `fish_function_path`, receives `DOTFILES_DIR` explicitly, and redirects helper output to `/dev/null` so the TUI is not corrupted.
    - **Environment Isolation**: `DOT_TRACKED_FILE`, `DOT_GITIGNORE_FILE`, and `DOT_ACTION_PIPE` are passed via `env` to `xplr` so they do not leak into the caller's shell.
- **`_dot_add_helper` / `_dot_remove_helper`**:
    - `_dot_add_helper`: Ensures `~/.gitignore` exists, appends root-anchored `!/path` if absent, and stages the target files and `.gitignore`.
    - `_dot_remove_helper`: Runs `git rm --cached --` for tracked files (keeping files on disk), removes exact matching whitelist entries using literal `grep -Fxq` / `grep -Fxv` (avoiding regex escaping bugs with `.` etc.), and stages `.gitignore`.
- **`_dot_gemini_api`**: Calls the Gemini REST API via `curl` and `jq`, retrying up to 3 times (2s delay) for transient errors.
- **`dot-commit-ai`**: Generates conventional commit messages using `gemini-3-flash-preview`. Falls back to unstaged changes (`commit -a`) if the staging area is empty.
    - Supports interactive confirmation (`y`/`n`/`e`) as well as `--out-file <path>` with `--overwrite` or `--append`.
    - `dot-lazy.yml` binds `I` to run `dot-commit-ai --out-file "$(git rev-parse --absolute-git-dir)/LAZYGIT_PENDING_COMMIT" --overwrite` for seamless `lazygit` integration.
- **`dot-ai`**: Generates or modifies dotfiles (or suggests commands) using `gemini-3-pro-preview`.
    - **Context Awareness**: Includes up to 50 tracked paths (`dot ls-tree -r --name-only HEAD`), plus the first 50 lines of `.config/fish/config.fish` (when the prompt mentions `fish`/`alias`) and `.gitconfig` (when the prompt mentions `git`).
    - **Safety**: Requests strict JSON (`{file, content, explanation}` or `file: "COMMAND"`) and asks for user confirmation before applying changes; calls `dot-add` after creating/updating a file.

### Configuration
- **`DOTFILES_DIR`**: Stores the location of the bare repo (`set -q DOTFILES_DIR; or set -Ux DOTFILES_DIR $HOME/.dotfiles.git`).
- **`DOTFILES_DEFAULT_PATHS`**: List of directories relative to `$HOME` that `dot-add` scans initially (default: `.config`).
- **`GEMINI_API_KEY`**: Universal variable storing the Gemini API key (configured via `setup.fish` option `4`).

## 5. Design Decisions & Policies

### TUI Selection: `fzf` (`dot-add`) and `xplr` (`dot-tui`)
Initially, `broot` was chosen for tree-style exploration. Based on user feedback and efficiency, the project transitioned to a custom **`fzf`** TUI (`dot-add`) using "Hybrid Sorting" and a "Delayed Filter" (via `psub`).
Later, to support inspecting both managed/unmanaged status and problematic states (`?`, `⚠`) across the directory tree, **`dot-tui`** was added alongside `dot-add` using **`xplr` 1.0+** with an isolated configuration and the **`tree-view.xplr`** plugin.

### Vendoring `tree-view.xplr`
`tree-view.xplr` is vendored directly under `.config/fish/dot-tui/tree-view.xplr/` (with its `.git` directory removed) rather than managed as a `git submodule` or cloned at runtime:
- **Upstream**: `https://github.com/sayanarijit/tree-view.xplr` at commit `eeba82a862ca296db253d7319caf730ce1f034c2` (MIT License; `LICENSE` included).
- **Why?**: It consists of a single small Lua file (~19KB), `xplr` v1.0 is in maintenance mode, vendoring integrates cleanly with `setup.fish`'s GitHub Raw single-file download model (where submodules are not expanded), and it allows carrying small local patches directly.
- **Local Patch**: In `open()`, initialized `err = nil` instead of `""` because empty strings are truthy in Lua and caused an empty `LogError` entry on successful directory expansion.
- **Loading**: `init.lua` loads the plugin via `dofile(script_dir .. "tree-view.xplr/init.lua")` (handling the fact that `xplr`'s embedded Lua returns `debug.getinfo(1, "S").source` without a leading `@`).

### Tool Update & Automated Cleanup Strategy
`setup.fish` serves as both an installer and a maintenance tool.
- **Centralized Management**: Managed tools (including `dot-tui` and vendored `tree-view.xplr` files) and obsolete tools are defined in lists.
- **Update Logic**: Option `3. Update tools` synchronizes local scripts with the latest GitHub versions.
- **Automated Cleanup**: The script automatically removes legacy files (like `dot-add-fzf.fish` or `broot.conf.hjson`) and handles Git index purging, ensuring the user's environment stays clean and synchronized with the project's evolution.

### Setup Script Branch Detection
To prevent hardcoding the repository branch in `setup.fish` while supporting the one-liner installation workflow, the script dynamically determines the download branch. By default, it uses `main`. It also checks for the `SETUP_BRANCH` environment variable to allow manual overrides, and detects if it is executed within the `fish-dotfiles-manager` repository to automatically use the current local branch. This ensures seamless branch testing and tool updates during development.

## 6. User-Requested Policies
- **Minimize User Input**: Automated setup with reasonable defaults.
- **Robust Variables**: Use universal variables (`-Ux`) to preserve configuration across shell sessions.
- **Directory Politeness**: Use `pushd`/`popd` instead of `cd` in functions to respect the user's working directory stack.
- **Verification Before Commit**: Detailed explanation and approval required before making non-trivial changes to the repository.
- **Documentation Synchronization**: README.md and DESIGN.md must be updated simultaneously upon completion of any code changes or bug fixes to ensure documentation stays in sync with the implementation.

## 7. Future Improvements
- Support for multiple package managers (beyond `pacman`).
- Validation of repository configuration during the update process.
