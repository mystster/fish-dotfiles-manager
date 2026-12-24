# Fish Dotfiles Manager

A simple, robust dotfiles management tool for Fish shell users, leveraging a bare git repository, lazygit, and a custom TUI for managing untracked files.

## Requirements

- **Shell**: `fish`
- **Core**: `git`
- **UI**: `lazygit`, `fzf`, `fd`, `xplr`
- **AI**: `curl`, `jq` (required for Gemini features)
- **Utilities**: `bat` (optional, for preview)

## Features

1.  **Dotfiles Management**: Wraps a bare git repository to manage configuration files from any location.
    -   **Configurable**: Set your preferred dotfiles directory (defaults to `~/.dotfiles.git`).
2.  **Lazygit Integration**: Seamless interface to review changes, stage files, and commit using `lazygit`.
3.  **Unmanaged File Explorer**: 
    -   `dot-add`: Interactive fuzzy finder via `fzf` with automatic filtering of already tracked files and a directory toggle (`Ctrl-R`).
    -   `dot-tui`: Tree-view TUI via `xplr` (with vendored `tree-view.xplr`) to inspect dotfiles status across `$HOME`, toggle tracking/whitelisting with `Space`, and filter by status with `f`.
4.  **Flexible Deployment**: Bootstrap script supports both cloning existing repos and initializing new ones.

## Workflow

- **Command**: `dot` (wraps git)
- **Visual Git**: `dot-lazy` (wraps `lazygit`)
- **Add Files (Fuzzy Finder)**: `dot-add` (launches `fzf`)
- **Manage Files (Tree View)**: `dot-tui` (launches `xplr` with isolated config)

## Installation / Setup

### Prerequisites
Ensure `git`, `fish`, `fzf`, `fd`, `xplr`, `lazygit`, `curl`, and `jq` are installed (the setup script will attempt to install missing packages using `pacman`).

### One-liner Installation

```fish
curl -sL https://raw.githubusercontent.com/mystster/fish-dotfiles-manager/main/setup.fish | fish
```

> **Note**: This will install the dotfiles management tools. You can simply verify the installation and start managing your files.

To install or test a specific feature branch, you can pass the branch name via the `SETUP_BRANCH` environment variable:
```fish
curl -sL https://raw.githubusercontent.com/mystster/fish-dotfiles-manager/feature-branch/setup.fish | env SETUP_BRANCH=feature-branch fish
```

### Interactive Setup
The script will prompt you to:
1.  **Initialize new repository**: Creates a bare repo, whitelisted `.gitignore`, and downloads the necessary tool functions (`dot`, `dot-add`, etc.) from GitHub.
2.  **Clone existing repository**: Clones your repo and sets up the environment.
3.  **Update tools**: Synchronizes local scripts with the latest versions from the repository and removes obsolete files automatically.

## Configuration

The following universal variables can be used to customize the behavior of the tools:

- **`DOTFILES_DEFAULT_PATHS`**: A list of directories (relative to `$HOME`) that `dot-add` scans by default before toggling to a full home search.
  - **Default**: `.config`
  - **Example**: To scan both `.config` and `.ssh` by default:
    ```fish
    set -Ux DOTFILES_DEFAULT_PATHS .config .ssh
    ```
- **`DOTFILES_DIR`**: The location of the bare git repository.
  - **Default**: `~/.dotfiles.git`
- **`GEMINI_API_KEY`**: API key used by `dot-commit-ai` and `dot-ai` (configured via `setup.fish` option `4`).

## Usage

### Managing Files
- **Add new file (fuzzy finder)**: 
  - Run `dot-add`: Fuzzy-find unmanaged files. Toggle between `DOTFILES_DEFAULT_PATHS` and full `$HOME` with `Ctrl-r`.
  - Automatically updates `.gitignore` (un-ignores the file using root-anchored paths) and stages the changes.
- **Manage files (tree view)**:
  - Run `dot-tui`: Launches `xplr` starting at `$HOME` with hidden dotfiles shown by default, using an isolated config (does not modify `~/.config/xplr/`).
  - **Status icons**:
    - `○`: Unmanaged (not whitelisted, not tracked)
    - `✓`: Managed (whitelisted and tracked)
    - `?`: Unusual (whitelisted in `.gitignore`, not tracked)
    - `⚠`: Needs fix (tracked by Git, not whitelisted in `.gitignore`)
  - **Key bindings**: `Space` toggle tracking/whitelisting, `f` cycle filter (`all` / `tracked only` / `issues only`), `o` / `O` expand/collapse directories, `[` / `]` move focus across visible lines, `q` quit.
- **Commit changes**: Run `dot-lazy` (or `dot commit ...`).
- **AI Features**:
  - `dot-commit-ai`: Automatically generates a conventional commit message and asks for confirmation (`y`/`n`/`e`). Falls back to unstaged changes (via `commit -a`) if no staged changes exist.
    - Supports `--out-file <path>` with either `--overwrite` or `--append` for non-interactive integration.
    - Can be triggered directly within `dot-lazy` (via the `I` shortcut), which writes the message to `$(git rev-parse --absolute-git-dir)/LAZYGIT_PENDING_COMMIT` so you can commit with `c` in `lazygit`.
  - `dot-ai "prompt"`: Asks Gemini to generate or modify dotfiles (or suggest a command) based on your prompt (e.g., `dot-ai "alias for ls -la"`).

### AI Integration (Gemini)
To enable AI features:
1.  Run `setup.fish` and select option `4. Configure Gemini API Key`.
2.  Enter your key from [Google AI Studio](https://aistudio.google.com/).

The tool uses `gemini-3-flash-preview` for fast responses (commit messages) and `gemini-3-pro-preview` for complex tasks (dotfile generation). It includes automatic retry logic for transient API issues.

### Manual Git Operations
Use the `dot` command just like `git`:
```fish
dot status
dot add .gitignore
dot commit -m "update config"
dot push
```

## Third-Party Components

- [`tree-view.xplr`](.config/fish/dot-tui/tree-view.xplr/README.md): Vendored from [sayanarijit/tree-view.xplr](https://github.com/sayanarijit/tree-view.xplr) at commit `eeba82a862ca296db253d7319caf730ce1f034c2` under the [MIT License](.config/fish/dot-tui/tree-view.xplr/LICENSE), with a local fix in `open()` to avoid emitting an empty `LogError` on successful directory expansion.
