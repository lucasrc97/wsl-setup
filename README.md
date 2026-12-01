# wsl-setup

A script that reproduces my **WSL Ubuntu** setup on a clean install:
fish + asdf + starship + git + SSH for GitHub.

**Tested on:** Ubuntu 26.04 LTS on WSL2, with fish 4.2.1, asdf v0.20.2 and starship 1.27.0.
The script automates exactly the steps that were done and validated manually in that environment.

The script is **idempotent**: you can run it again without duplicating anything. Every step checks
the current state and prints `already done, skipping` when there is nothing to do.

## What the script does

| # | Step       | What happens |
|---|------------|--------------|
| 1 | `apt`      | `apt update`, `apt upgrade` and installs `build-essential curl git unzip fish keychain` with a single `apt install` (only the missing packages). |
| 2 | `shell`    | Sets fish as the default shell (`chsh`), if it isn't already. |
| 3 | `asdf`     | Installs asdf (Go version, prebuilt binary from GitHub Releases) into `/usr/local/bin`, copies `conf.d/asdf.fish` (shims on PATH via `set -gx --prepend`), generates fish completions and removes the old `source ~/.asdf/asdf.fish` from `config.fish`. |
| 4 | `starship` | Installs starship, adds `starship init fish \| source` to `config.fish`, disables the fish greeting and, **if you want**, applies the custom theme (`dotfiles/optional/starship.toml`). |
| 5 | `git`      | Configures `user.name`, `user.email`, `init.defaultBranch`, `core.autocrlf`, `pull.rebase` and `core.editor`. |
| 6 | `ssh`      | Generates `~/.ssh/id_ed25519` (if missing), ensures the `Host github.com` block in `~/.ssh/config`, adds `keychain --eval --quiet --noask \| source` to `config.fish`, copies the public key with `clip.exe` and tests `ssh -T git@github.com`. |
| 7 | `windows`  | Only prints the manual steps on the Windows side. |

Files in `dotfiles/` are copied to their destination. If a different file already exists there, it
is saved first as `<file>.bak`.

## Layout

```
.
├── setup.sh                     # main script (bash)
├── config.env                   # variables: apt packages, asdf version, git, theme (fictitious data)
└── dotfiles/
    ├── fish/conf.d/asdf.fish    # → ~/.config/fish/conf.d/asdf.fish
    └── optional/
        └── starship.toml        # optional theme → ~/.config/starship.toml
```

## Running on a new distro

A new distro has no SSH key yet, so clone over **HTTPS**:

```bash
sudo apt update && sudo apt install -y git
git clone https://github.com/<your-user>/wsl-setup.git
cd wsl-setup
./setup.sh --dry-run   # optional: shows what will be done
./setup.sh
```

The script asks for your `sudo` password (apt, asdf, starship), your user password (`chsh`), your
git name and email (if not configured yet), whether you want the custom starship theme, and the
SSH key passphrase.

Once the SSH key is on GitHub, you can switch the clone's remote to SSH:

```bash
git remote set-url origin git@github.com:<your-user>/wsl-setup.git
```

## Flags

```
./setup.sh                        # every step, in order
./setup.sh --only git             # a single step
./setup.sh --only asdf,starship   # several steps (always in the official order)
./setup.sh --skip ssh             # every step except the given ones
./setup.sh --dry-run              # show what would be done, change nothing
./setup.sh --list                 # list the steps
./setup.sh --help
```

Steps: `apt`, `shell`, `asdf`, `starship`, `git`, `ssh`, `windows`.

## Configuration (`config.env`)

All variables live in [`config.env`](config.env):

| Variable             | Default                                         |
|----------------------|-------------------------------------------------|
| `APT_PACKAGES`       | `build-essential curl git unzip fish keychain`  |
| `ASDF_VERSION`       | `v0.20.2`                                       |
| `GIT_USER_NAME`      | `Example User` (fictitious) → uses current git config or asks |
| `GIT_USER_EMAIL`     | `example@example.com` (fictitious) → same       |
| `GIT_DEFAULT_BRANCH` | `main`                                          |
| `GIT_AUTOCRLF`       | `input`                                         |
| `GIT_PULL_REBASE`    | `false`                                         |
| `GIT_CORE_EDITOR`    | `nano`                                          |
| `SSH_KEY`            | `~/.ssh/id_ed25519`                             |
| `STARSHIP_THEME`     | `ask` (prompt), `yes` or `no`                   |

Precedence: **environment variable > `config.local.env` > `config.env`**.

Real names and emails are never stored in the repo: `config.env` only holds fictitious values,
which the script treats as "not set". To avoid typing them, use one of these:

```bash
# environment variables
GIT_USER_NAME="Your Name" GIT_USER_EMAIL="you@example.com" ./setup.sh

# or a config.local.env (listed in .gitignore)
cat > config.local.env <<'EOF'
GIT_USER_NAME="Your Name"
GIT_USER_EMAIL="you@example.com"
EOF
```

## Starship theme (optional)

The theme lives separately in [`dotfiles/optional/starship.toml`](dotfiles/optional/starship.toml)
(a blue block prompt with user, directory, branch and language versions, with the time on the
right; requires a Nerd Font). During setup the script asks whether you want to apply it. To skip
the question:

```bash
STARSHIP_THEME=yes ./setup.sh --only starship   # apply
STARSHIP_THEME=no  ./setup.sh                   # don't apply
```

If a different `~/.config/starship.toml` already exists, it is saved as `starship.toml.bak`.

To change the asdf version, edit `ASDF_VERSION` (the downloaded asset is
`asdf-<version>-linux-amd64.tar.gz`, or `linux-arm64` on ARM).

## Manual steps on Windows

These steps are not automated (the script only lists them at the end):

1. **Font:** install a Nerd Font (I use **MesloLGS NF**) and select it in
   Windows Terminal → distro profile → Appearance → Font face.
   Without it, the prompt icons show up as boxes.
2. **Starting directory:** Windows Terminal → distro profile → Starting directory = `~`.
   Alternatives: `//wsl.localhost/<Distro>/home/<user>` or command line
   `wsl.exe ~ -d <Distro>`.
3. **Optional:** make the distro the default for WSL and for the Terminal:
   ```powershell
   wsl --set-default <Distro>
   ```
   and Windows Terminal → Settings → Startup → Default profile.
4. Run `exec fish` or reopen the terminal.

## Uninstalling / reinstalling the distro

In Windows **PowerShell** (replace `<Distro>` with the name, e.g. `Ubuntu-26.04`; list them with
`wsl -l -v`):

```powershell
# 1. Backup (optional but recommended)
wsl --export <Distro> D:\backup\<Distro>.tar

# 2. Shut down WSL
wsl --shutdown

# 3. Remove the distro (DELETES all of its files)
wsl --unregister <Distro>

# 4. Install it again
wsl --install -d <Distro>

# 5. Make it the default
wsl --set-default <Distro>
```

Then, inside the new distro, follow [Running on a new distro](#running-on-a-new-distro).

To restore the backup instead of starting from scratch:
`wsl --import <Distro> D:\WSL\<Distro> D:\backup\<Distro>.tar`.

## Notes

- The default shell only changes on the next login: close and reopen the terminal.
- On the first SSH connection to GitHub, ssh asks whether you trust the host; check the fingerprint
  at <https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/githubs-ssh-key-fingerprints>.
- `keychain` starts the ssh-agent when the terminal opens without asking for anything; the
  passphrase is only requested on the first use of the key.
