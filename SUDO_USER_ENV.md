# Sudo User Environment (`sudo_user_env` role)

Role `roles/sudo_user_env/` is included automatically at the end of `main.yml` on Linux (tag `sudo-user-env`). It gives `sudo` access to your user CLI tools, mise tools, scripts, dotfile aliases and Neovim/LazyVim setup **without** littering `/home/<you>` with root-owned files and **without** breaking system `python3`, `git` or `node` under `sudo`.

Run just this part of the playbook any time with:

```bash
ansible-playbook main.yml --tags sudo-user-env -K
```

## Quick Start (after running playbook)

Open a **new** terminal (or run `exec zsh`) so updated `.shellrc` aliases load:

```bash
# Works directly — plain sudo uses expanded secure_path (keeps HOME=/root)
sudo terraform version
sudo kubectl get nodes
sudo nvim /etc/hosts

# Alias expansion from YOUR interactive zsh/bash (alias sudo='sudo '):
sudo nv /etc/hosts          # expands 'nv' -> 'nvim' only when 'nv' is right after sudo

# Root login shell (full user mise shims, OMZ plugins, .shellrc aliases; HOME still /root):
sudo -i

# Opt-in passthrough of YOUR current PATH and HOME (see warning below):
senv ansible-playbook --version
```

## What Gets Configured

| Piece | What it does | Where |
| --- | --- | --- |
| Sudoers drop-in | Sets `secure_path` and `env_keep` (`EDITOR VISUAL SUDO_EDITOR TERM COLORTERM` only); validated by `visudo` | `/etc/sudoers.d/10-sudo-user-env` |
| Mise shim wrappers | Root-owned symlinks → root-owned `sh` dispatcher → your mise shims with root-safe `MISE_*` env | `/usr/local/libexec/sudo-user-env-shim`, `/usr/local/libexec/sudo-user-env-shims/` |
| Root mise data | Root-local `MISE_DATA_DIR`/`cache`/`state`, with `installs` symlinked to your mise `installs` | `/root/.local/share/mise-sudo/` |
| Root shell files | Source `/root/.sudo-user-env.sh` + your `.shellrc` and OMZ plugins; keep `HOME=/root`, root history and root OMZ cache | `/root/.zshenv`, `.zshrc`, `.bashrc`, `.bash_profile` (`backup: true`) |
| Neovim bridge | Shares your config and plugin/LSP dirs; keeps root state/cache local; blocks root auto-installs | `/root/.config/nvim`, `/root/.local/share/nvim/...`, `sudo-guard.lua`, `lazy.lua` patches |
| `.shellrc` edits | Adds `alias sudo='sudo '`, `senv()`, guards `opam` init so root skips it | `~/dotfiles/shellrc/.shellrc/02-aliases.sh`, `99-init.sh` |

Playbook `files/dotfiles/shellrc/.shellrc/02-aliases.sh` and `99-init.sh` ship pre-matched to the role's output (byte-identical `blockinfile` block and opam guard); at runtime the role edits the live `~/dotfiles` copies so later dotfile copy/stow runs neither undo nor re-trigger changes.

## How PATH Works (and why `sudo python3` differs from `python3` in `sudo -i`)

`secure_path` order:

1. System dirs first: `/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin`.
2. Mise wrapper farm: `/usr/local/libexec/sudo-user-env-shims` (only if mise detected).
3. Your existing bin dirs: `~/.local/bin`, `~/bin`, `~/.opam/default/bin`, `~/Go/bin`, `~/go/bin`.
4. Homebrew `bin` and `sbin` for each prefix with `bin/brew` (`/home/linuxbrew/.linuxbrew` and `~/.linuxbrew` by default).

Consequences:

- Plain `sudo python3` / `sudo git` / `sudo node` run **system** binaries (or `/usr/sbin/python3` on usr-merge, same file). If you want the user mise `python3`, run `senv python3` or use `sudo -i`.
- Tools only in mise (`terraform`, `kubectl`, `helm`, `go` if not installed by pacman, etc.) resolve via the farm after system dirs.
- `~/.cargo/bin` is **not** in `secure_path` (rustup proxies look for `/root/.rustup` under root). It is added at the end of root interactive `PATH` only.
- Inside root **interactive** shells (`sudo -i`, `sudo zsh`, `sudo bash`), `.sudo-user-env.sh` prepends mise shims and user bin dirs, so `python3`/`node` there resolve via mise. Plain non-interactive `sudo <cmd>` does not source rc files and always uses `secure_path`.

## Mise Isolation Details

- `MISE_DATA_DIR=/root/.local/share/mise-sudo` (`0700`), with `installs` symlinked to your `~/.local/share/mise/installs` (`follow: false` — root never `chown`s into your tree).
- `MISE_CACHE_DIR=/root/.cache/mise-sudo`, `MISE_STATE_DIR=/root/.local/state/mise-sudo` — mise state/lockfiles never touch `/home/<you>`.
- `MISE_CONFIG_DIR=<your home>/.config/mise` and `MISE_TRUSTED_CONFIG_PATHS=<your home>` — reads your tool pins and avoids root `mise trust` prompts/writes.
- `MISE_AUTO_INSTALL=false`, `MISE_POETRY_AUTO_INSTALL=0`, `MISE_POETRY_VENV_AUTO=0`, `PYTHONDONTWRITEBYTECODE=1` — root never auto-installs tools or writes `.pyc` files into your installs.
- Farm reconciles links in a single idempotent script and prunes only symlinks pointing to the dispatcher. `sudo_user_env_mise: false` removes farm and dispatcher cleanly.

## Alias Limits and `senv` Warning

`alias sudo='sudo '` relies on shell trailing-space alias expansion. It only expands the **word immediately after `sudo`**:

- `sudo nv file` works (`nv` → `nvim`).
- `sudo -A nv`, `sudo -E nv`, `sudo -u root nv` do **not** expand `nv` (the flag is the next word). Run `sudo nv` or `senv nv` instead.
- Non-interactive shells and scripts never expand aliases (`sh -c`, `ssh host ...`, Ansible `shell`/`command`) — intentional, nothing breaks.
- You must be in an interactive zsh/bash shell sourcing `02-aliases.sh` (covered by these dotfiles).

`senv` runs `command sudo env PATH="$PATH" HOME="$HOME" PYTHONDONTWRITEBYTECODE=1 "$@"`:

- Useful when root needs your project `.venv` or caller `PATH` for a one-off read/run command.
- **Never use `senv` for installs**: not `senv pip install`, `senv uv pip install`, `senv poetry install`, `senv mise install`, `senv npm install -g` or `senv cargo install`. Those run as root with `HOME=/home/<you>` and create root-owned files that later break normal user runs.

## Neovim Layout and Safety Guards

| Path on root side | Kind | Purpose |
| --- | --- | --- |
| `/root/.config/nvim` | symlink → `~/.config/nvim` | Shares config, plugins spec, `lazy-lock.json`, `lazyvim.json` (root resolves plugins from exact same config path) |
| `/root/.local/share/nvim` | real dir (`0700`) | Root-local data root |
| `.../nvim/lazy`, `lazy-rocks`, `mason`, `site` | symlinks into your data subdirs | Reuses installed plugins, LSP servers, formatters, rocks, treesitter parsers |
| `/root/.local/state/nvim` | real dir (`0700`) | Root shada, undo, swap — never written into your state dir |
| `/root/.cache/nvim` | real dir (`0700`) | Root cache — never shared |

Root-specific write guards:

- `lazy.lua` is patched idempotently (`(vim.uv or vim.loop).getuid()`):
  - bootstrap clone block skipped when uid is `0`;
  - `install.missing` becomes false for root;
  - `checker.enabled` becomes false for root (no background plugin git fetches as root).
  - User (non-root) values stay `true`. All link/patch operations preserve `owner`/`group` of your files and use `follow: false` on symlinks.
- `~/.config/nvim/lua/plugins/sudo-guard.lua` (no-op for non-root users) sets `PYTHONDONTWRITEBYTECODE=1`, clears `ensure_installed` for `mason.nvim`, `mason-nvim-dap.nvim`, `mason-tool-installer.nvim` (also disables its auto-update/run-on-start) and `nvim-treesitter`, and wraps `mason-lspconfig.setup` to pass `ensure_installed = {}` while leaving `automatic_enable` intact — so already-installed LSPs like `lua_ls` still attach and work for `sudo nvim`, with zero auto-installs.
- Pre-existing root nvim config/dirs are moved (never deleted) into `/root/.sudo-user-env-backup/` via `mv --backup=numbered -T`.

## Auto-Detection (Safe on Headless Servers and Non-Mise Hosts)

Nothing is hardcoded to a specific username (`~` comes from `getent` passwd lookup for the resolved user). Role probes with `become: true`:

- **mise**: `sudo_user_env_mise: auto` (default) enables farm only when `<user_home>/.local/share/mise/shims` is a directory. On non-mise hosts, farm/dispatcher are absent and no `MISE_*` vars are set.
- **Homebrew**: included only for prefixes where `<prefix>/bin/brew` exists (`bin`/`sbin` added only if dirs exist).
- **Neovim**: skipped entirely unless `<user_home>/.config/nvim` exists; `lazy.lua` patches skipped unless that file exists.
- **Oh My Zsh**: root `.zshrc` loads OMZ only if `<user_home>/.oh-my-zsh/oh-my-zsh.sh` exists, intersects your `plugins=(...)` with installed plugin dirs (excluding `ohmyzsh-full-autoupdate`, `auto-update` and nonexistent plugins), sets `ZSH_CACHE_DIR=/root/.cache/oh-my-zsh` and `ZSH_DISABLE_COMPFIX=true` (skips root-vs-user ownership audit noise, cache stays root-local), and disables OMZ auto-update. Without OMZ, `.shellrc` still loads and works cleanly.
- **Target user**: resolved in order `sudo_user_env_user` → `ansible_facts.user_id` (if non-root) → `SUDO_USER` → `username` var. Asserts target user is non-root, home exists, is owned by non-root uid, is not `/` and is not `/root`.

## Variables

| Variable | Default | Purpose |
| --- | --- | --- |
| `sudo_user_env_enabled` | `true` | Master toggle for applying layers (does not uninstall already-deployed files) |
| `sudo_user_env_sudoers_enabled` | `true` | Manage sudoers drop-in |
| `sudo_user_env_nvim_enabled` | `true` | Manage Neovim sharing when config exists |
| `sudo_user_env_shell_enabled` | `true` | Manage root rc files and `.shellrc` updates |
| `sudo_user_env_aliases_enabled` | `true` | Manage `alias sudo` / `senv` in `02-aliases.sh` |
| `sudo_user_env_mise` | `auto` | `auto`, `true` or `false` (false removes farm/dispatcher) |
| `sudo_user_env_user` | `""` | Explicit target username (set this if running playbook under `sudo` as root) |
| `sudo_user_env_home` | `""` | Explicit target home override |
| `sudo_user_env_sudoers_file` | `/etc/sudoers.d/10-sudo-user-env` | Drop-in path (no `.` in filename or sudo ignores it) |
| `sudo_user_env_shim_dispatcher` | `/usr/local/libexec/sudo-user-env-shim` | Dispatcher binary path |
| `sudo_user_env_shim_dir` | `/usr/local/libexec/sudo-user-env-shims` | Farm symlink dir |
| `sudo_user_env_homebrew_prefixes` | `[/home/linuxbrew/.linuxbrew, <user_home>/.linuxbrew]` | Candidate Homebrew prefixes |
| `sudo_user_env_nvim_shared_dirs` | `[lazy, lazy-rocks, mason, site]` | Shared data subdirectories |

Example overrides in `config.yml` (if desired):

```yaml
sudo_user_env_mise: auto
# sudo_user_env_user: "myuser"
```

## Verification Commands

```bash
# 1. Sudoers syntax OK
sudo visudo -c

# 2. Plain sudo: root HOME, system python3, user tools and brew tools reachable
cd / && sudo sh -c 'echo HOME=$HOME; command -v python3 nvim usertool 2>/dev/null; true'

# 3. Root interactive shell: aliases, senv, root cache/history, mise auto-install off
sudo zsh -lic 'echo HOME=$HOME ZSH_CACHE_DIR=$ZSH_CACHE_DIR HISTFILE=$HISTFILE; alias nv; whence -w senv; mise settings get auto_install' </dev/null

# 4. Root nvim headless check: config shared, state/cache root-local, installs/checker off
sudo nvim --headless \
  -c 'lua local c=require("lazy.core.config"); print(vim.uv.getuid(), vim.uv.fs_realpath(vim.fn.stdpath("config")), vim.fn.stdpath("state"), c.options.install.missing, c.options.checker.enabled)' \
  -c 'qa!'

# 5. Confirm zero root-owned files leaked into user config/plugin/state trees
sudo find ~/.local/share/mise ~/.oh-my-zsh ~/.config/nvim ~/.local/share/nvim \
  ~/.local/state/nvim ~/.cache/nvim ~/dotfiles/shellrc -user root
```

Expected Neovim output line for root: `0 /home/<you>/.config/nvim /root/.local/state/nvim false false`, and step 5 prints nothing.

## Rollback

`sudo_user_env_enabled: false` stops managing tasks on subsequent runs, but does not delete already deployed files. To remove manually:

```bash
sudo rm -f /etc/sudoers.d/10-sudo-user-env
sudo visudo -c

# Restore backed-up root rc files from /root/.*~ (e.g. .zshrc.<pid>.<date>~), or remove these:
sudo rm -f /root/.sudo-user-env.sh /root/.zshenv /root/.zshrc /root/.bashrc /root/.bash_profile

# Remove mise farm/dispatcher and root-local mise-sudo metadata
sudo rm -rf /usr/local/libexec/sudo-user-env-shims
sudo rm -f /usr/local/libexec/sudo-user-env-shim
sudo rm -rf /root/.local/share/mise-sudo /root/.cache/mise-sudo /root/.local/state/mise-sudo

# Unlink root nvim symlinks WITHOUT trailing slash (trailing slash writes/deletes inside /home/<you>!)
sudo unlink /root/.config/nvim
sudo unlink /root/.local/share/nvim/lazy
sudo unlink /root/.local/share/nvim/lazy-rocks
sudo unlink /root/.local/share/nvim/mason
sudo unlink /root/.local/share/nvim/site
# Restore old root nvim dirs from /root/.sudo-user-env-backup/ if you had root-specific ones.

sudo rm -f ~/.config/nvim/lua/plugins/sudo-guard.lua
# Revert lazy.lua patches and 02-aliases.sh / 99-init.sh blocks via git checkout or manual edit.
```

## Notes

- Root's old `/root/.local/share/mise` (if you ran mise as root before) is not used by this role and not deleted by it. Remove it yourself only after verifying you do not need root-only tool installs in it.
- Do not `chown -R` across `/root/.local/share/mise-sudo` — its `installs` entry is a symlink to your user mise `installs`.
- Never use Vimscript `vim.fn.geteuid()` in Neovim Lua (does not exist); role uses `(vim.uv or vim.loop).getuid()`, which returns `0` under sudo.
