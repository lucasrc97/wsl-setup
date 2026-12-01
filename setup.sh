#!/usr/bin/env bash
# wsl-setup: reproduces a WSL Ubuntu setup (fish + asdf + starship + git + ssh).
# Idempotent: every step checks the current state before acting.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOTFILES="$SCRIPT_DIR/dotfiles"
FISH_DIR="$HOME/.config/fish"
FISH_CONFIG="$FISH_DIR/config.fish"

ALL_STEPS=(apt shell asdf starship git ssh windows)
DRY_RUN=0

# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------
if [[ -t 1 ]]; then
    C_BLUE=$'\e[1;34m' C_GREEN=$'\e[32m' C_YELLOW=$'\e[33m' C_RED=$'\e[31m' C_DIM=$'\e[2m' C_RESET=$'\e[0m'
else
    C_BLUE='' C_GREEN='' C_YELLOW='' C_RED='' C_DIM='' C_RESET=''
fi

step() { printf '\n%s==> %s%s\n' "$C_BLUE" "$*" "$C_RESET"; }
info() { printf '    %s\n' "$*"; }
ok()   { printf '    %s✔ %s%s\n' "$C_GREEN" "$*" "$C_RESET"; }
skip() { printf '    %s↷ %s — already done, skipping%s\n' "$C_YELLOW" "$*" "$C_RESET"; }
warn() { printf '    %s! %s%s\n' "$C_YELLOW" "$*" "$C_RESET" >&2; }
die()  { printf '%sError: %s%s\n' "$C_RED" "$*" "$C_RESET" >&2; exit 1; }

# Runs a command (or just prints it in --dry-run).
run() {
    if (( DRY_RUN )); then
        printf '    %s[dry-run]%s' "$C_DIM" "$C_RESET"
        printf ' %q' "$@"
        printf '\n'
    else
        "$@"
    fi
}

# Runs a shell line (pipes, &&) or just prints it in --dry-run.
run_sh() {
    if (( DRY_RUN )); then
        printf '    %s[dry-run]%s %s\n' "$C_DIM" "$C_RESET" "$1"
    else
        bash -c "$1"
    fi
}

# ---------------------------------------------------------------------------
# Configuration (config.env / config.local.env / environment)
# ---------------------------------------------------------------------------
# Fictitious placeholders used in the versioned config.env.
EXAMPLE_GIT_NAME="Example User"
EXAMPLE_GIT_EMAIL="example@example.com"

CONFIG_KEYS=(APT_PACKAGES ASDF_VERSION GIT_USER_NAME GIT_USER_EMAIL GIT_DEFAULT_BRANCH
             GIT_AUTOCRLF GIT_PULL_REBASE GIT_CORE_EDITOR SSH_KEY STARSHIP_THEME)

load_config() {
    local key file
    local -A from_env=()
    # Variables already set in the environment take precedence over the files.
    for key in "${CONFIG_KEYS[@]}"; do
        if [[ -n "${!key+x}" ]]; then from_env[$key]="${!key}"; fi
    done
    for file in "$SCRIPT_DIR/config.env" "$SCRIPT_DIR/config.local.env"; do
        # shellcheck source=config.env
        if [[ -f "$file" ]]; then source "$file"; fi
    done
    for key in "${!from_env[@]}"; do
        printf -v "$key" '%s' "${from_env[$key]}"
    done
    # Defaults in case something is missing.
    : "${APT_PACKAGES:=build-essential curl git unzip fish keychain}"
    : "${ASDF_VERSION:=v0.20.2}"
    : "${GIT_USER_NAME:=}" "${GIT_USER_EMAIL:=}"
    : "${GIT_DEFAULT_BRANCH:=main}" "${GIT_AUTOCRLF:=input}"
    : "${GIT_PULL_REBASE:=false}" "${GIT_CORE_EDITOR:=nano}"
    : "${SSH_KEY:=$HOME/.ssh/id_ed25519}"
    : "${STARSHIP_THEME:=ask}"
    # Example values from config.env count as "not set".
    if [[ "$GIT_USER_NAME" == "$EXAMPLE_GIT_NAME" ]]; then GIT_USER_NAME=""; fi
    if [[ "$GIT_USER_EMAIL" == "$EXAMPLE_GIT_EMAIL" ]]; then GIT_USER_EMAIL=""; fi
}

# ---------------------------------------------------------------------------
# File helpers
# ---------------------------------------------------------------------------

# Copies src -> dst. If dst exists and differs, saves dst.bak first.
install_file() {
    local src="$1" dst="$2"
    if [[ -f "$dst" ]] && cmp -s "$src" "$dst"; then
        skip "$dst"
        return
    fi
    run mkdir -p "$(dirname "$dst")"
    if [[ -e "$dst" ]]; then
        info "backup: $dst -> $dst.bak"
        run cp -a "$dst" "$dst.bak"
    fi
    run cp "$src" "$dst"
    ok "copied $dst"
}

# Ensures the exact line exists in the file (appended only once).
ensure_line() {
    local line="$1" file="$2"
    if [[ -f "$file" ]] && grep -qxF -- "$line" "$file"; then
        skip "'$line' in $file"
        return
    fi
    if (( DRY_RUN )); then
        run_sh "echo '$line' >> $file"
    else
        mkdir -p "$(dirname "$file")"
        printf '%s\n' "$line" >> "$file"
    fi
    ok "added '$line' to $file"
}

# ---------------------------------------------------------------------------
# Steps
# ---------------------------------------------------------------------------

step_apt() {
    step "1. apt packages"
    local pkgs missing=() p
    read -ra pkgs <<< "$APT_PACKAGES"
    for p in "${pkgs[@]}"; do
        if ! dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q 'install ok installed'; then
            missing+=("$p")
        fi
    done
    if (( ${#missing[@]} == 0 )); then
        skip "packages (${pkgs[*]})"
        return
    fi
    info "missing: ${missing[*]}"
    run_sh "sudo apt update && sudo apt upgrade -y && sudo apt install -y ${missing[*]}"
    ok "packages installed"
}

step_shell() {
    step "2. fish as default shell"
    local fish_path current
    fish_path="$(command -v fish || true)"
    if [[ -z "$fish_path" ]]; then
        if (( DRY_RUN )); then fish_path=/usr/bin/fish; else die "fish not found (run the apt step)"; fi
    fi
    current="$(getent passwd "$USER" | cut -d: -f7)"
    if [[ "$current" == "$fish_path" ]]; then
        skip "default shell is already $fish_path"
        return
    fi
    info "current shell: $current"
    run chsh -s "$fish_path"
    ok "default shell changed to $fish_path (takes effect on next login)"
}

step_asdf() {
    step "3. asdf $ASDF_VERSION"
    local arch asset url tmp
    if command -v asdf >/dev/null && [[ "$(asdf version 2>/dev/null)" == "$ASDF_VERSION"* ]]; then
        skip "asdf $ASDF_VERSION installed"
    else
        case "$(uname -m)" in
            x86_64)  arch=amd64 ;;
            aarch64) arch=arm64 ;;
            *) die "unsupported architecture: $(uname -m)" ;;
        esac
        asset="asdf-${ASDF_VERSION}-linux-${arch}.tar.gz"
        url="https://github.com/asdf-vm/asdf/releases/download/${ASDF_VERSION}/${asset}"
        info "downloading $url"
        if (( DRY_RUN )); then
            run_sh "curl -fsSL $url | tar xz -C <tmp> && sudo install -m 755 <tmp>/asdf /usr/local/bin/asdf"
        else
            tmp="$(mktemp -d)"
            curl -fsSL "$url" | tar xz -C "$tmp"
            sudo install -m 755 "$tmp/asdf" /usr/local/bin/asdf
            rm -rf "$tmp"
        fi
        ok "asdf installed at /usr/local/bin/asdf"
    fi

    install_file "$DOTFILES/fish/conf.d/asdf.fish" "$FISH_DIR/conf.d/asdf.fish"

    # Completions
    local comp="$FISH_DIR/completions/asdf.fish"
    if (( DRY_RUN )) && ! command -v asdf >/dev/null; then
        run_sh "asdf completion fish > $comp"
    elif [[ -f "$comp" ]] && cmp -s <(asdf completion fish) "$comp"; then
        skip "$comp"
    else
        run mkdir -p "$(dirname "$comp")"
        run_sh "asdf completion fish > '$comp'"
        ok "completions at $comp"
    fi

    # Removes the old (pre-0.16) method from config.fish
    local old_re='^[[:space:]]*source[[:space:]]+.*\.asdf/asdf\.fish'
    if [[ -f "$FISH_CONFIG" ]] && grep -qE "$old_re" "$FISH_CONFIG"; then
        run cp -a "$FISH_CONFIG" "$FISH_CONFIG.bak"
        run sed -i -E "\#${old_re}#d" "$FISH_CONFIG"
        ok "removed 'source ~/.asdf/asdf.fish' from config.fish"
    else
        skip "no 'source ~/.asdf/asdf.fish' in config.fish"
    fi
}

step_starship() {
    step "4. starship"
    if command -v starship >/dev/null; then
        skip "starship installed ($(starship --version | head -1))"
    else
        run_sh "curl -sS https://starship.rs/install.sh | sh -s -- -y"
        ok "starship installed"
    fi

    ensure_line 'starship init fish | source' "$FISH_CONFIG"

    # An empty universal variable shows up as "SETUVAR fish_greeting:\x1d" in fish_variables.
    local fish_vars="$FISH_DIR/fish_variables"
    if [[ -f "$fish_vars" ]] && grep -qE '^SETUVAR fish_greeting:(\\x1d)?$' "$fish_vars"; then
        skip "fish_greeting is empty"
    else
        # SHELL=fish so keychain in config.fish (if any) emits fish syntax.
        run env SHELL="$(command -v fish || echo /usr/bin/fish)" fish -c 'set -U fish_greeting'
        ok "fish_greeting disabled"
    fi

    # Custom theme (optional): dotfiles/optional/starship.toml
    if want_starship_theme; then
        install_file "$DOTFILES/optional/starship.toml" "$HOME/.config/starship.toml"
    else
        info "custom theme not applied (starship keeps its default theme or your ~/.config/starship.toml)"
    fi
}

# Decides whether to apply the custom theme: STARSHIP_THEME = ask | yes | no.
want_starship_theme() {
    local answer
    case "${STARSHIP_THEME,,}" in
        yes|y|true|1) return 0 ;;
        no|n|false|0) return 1 ;;
        ask|"") ;;
        *) die "invalid STARSHIP_THEME: '$STARSHIP_THEME' (use ask, yes or no)" ;;
    esac
    if (( DRY_RUN )); then
        info "[dry-run] would ask whether to use the custom theme; showing what 'yes' would do:"
        return 0
    fi
    read -rp "    Use the custom starship theme (dotfiles/optional/starship.toml)? [y/N] " answer || true
    [[ "${answer,,}" =~ ^(y|yes)$ ]]
}

# Sets git config --global key=value only if it differs.
git_set() {
    local key="$1" value="$2"
    if [[ "$(git config --global --get "$key" || true)" == "$value" ]]; then
        skip "git $key = $value"
    else
        run git config --global "$key" "$value"
        ok "git $key = $value"
    fi
}

# Resolves name/email: variable > current git config > prompt.
resolve_git_identity() {
    if [[ -z "$GIT_USER_NAME" ]]; then
        GIT_USER_NAME="$(git config --global --get user.name || true)"
    fi
    if [[ -z "$GIT_USER_EMAIL" ]]; then
        GIT_USER_EMAIL="$(git config --global --get user.email || true)"
    fi
    if (( DRY_RUN )); then
        : "${GIT_USER_NAME:=<will be asked>}" "${GIT_USER_EMAIL:=<will be asked>}"
        return
    fi
    while [[ -z "$GIT_USER_NAME" ]]; do read -rp "    Git user name: " GIT_USER_NAME; done
    while [[ -z "$GIT_USER_EMAIL" ]]; do read -rp "    Git user email: " GIT_USER_EMAIL; done
}

step_git() {
    step "5. git global"
    command -v git >/dev/null || die "git not found (run the apt step)"
    resolve_git_identity
    git_set user.name          "$GIT_USER_NAME"
    git_set user.email         "$GIT_USER_EMAIL"
    git_set init.defaultBranch "$GIT_DEFAULT_BRANCH"
    git_set core.autocrlf      "$GIT_AUTOCRLF"
    git_set pull.rebase        "$GIT_PULL_REBASE"
    git_set core.editor        "$GIT_CORE_EDITOR"
}

step_ssh() {
    step "6. SSH for GitHub"
    local ssh_dir="$HOME/.ssh" ssh_config="$HOME/.ssh/config"
    run mkdir -p "$ssh_dir"
    run chmod 700 "$ssh_dir"

    # Key
    if [[ -f "$SSH_KEY" ]]; then
        skip "key $SSH_KEY exists"
    else
        resolve_git_identity
        info "generating ed25519 key (choose a passphrase)"
        run ssh-keygen -t ed25519 -C "$GIT_USER_EMAIL" -f "$SSH_KEY"
        ok "key generated"
    fi

    # Block in ~/.ssh/config
    if [[ -f "$ssh_config" ]] && grep -qE '^[[:space:]]*Host[[:space:]]+github\.com[[:space:]]*$' "$ssh_config"; then
        skip "'Host github.com' block in $ssh_config"
    else
        local key_ref="${SSH_KEY/#$HOME/\~}"
        local block
        block=$(printf 'Host github.com\n  AddKeysToAgent yes\n  IdentityFile %s\n' "$key_ref")
        if (( DRY_RUN )); then
            info "[dry-run] would append to $ssh_config:"
            printf '%s\n' "$block" | sed 's/^/        /'
        else
            if [[ -s "$ssh_config" ]]; then printf '\n' >> "$ssh_config"; fi
            printf '%s\n' "$block" >> "$ssh_config"
        fi
        ok "'Host github.com' block added"
    fi
    if [[ -f "$ssh_config" ]] || (( DRY_RUN )); then run chmod 600 "$ssh_config"; fi

    # keychain in fish
    ensure_line 'keychain --eval --quiet --noask | source' "$FISH_CONFIG"

    # Already authenticating with GitHub?
    if ssh -T -o BatchMode=yes -o ConnectTimeout=10 git@github.com 2>&1 | grep -q 'successfully authenticated'; then
        skip "ssh -T git@github.com already authenticates"
        return
    fi
    if (( DRY_RUN )); then
        info "[dry-run] would copy ${SSH_KEY}.pub with clip.exe, wait for Enter and test ssh -T git@github.com"
        return
    fi

    if command -v clip.exe >/dev/null; then
        clip.exe < "${SSH_KEY}.pub"
        ok "public key copied to the Windows clipboard"
    else
        warn "clip.exe not found; copy the key below manually:"
        cat "${SSH_KEY}.pub"
    fi
    cat <<'EOF'

    Now on GitHub:
      Settings → SSH and GPG keys → New SSH key
      Key type: Authentication Key → paste the key → Add SSH key

EOF
    read -rp "    Press Enter after adding the key on GitHub... " _
    local out
    out="$(ssh -T git@github.com 2>&1 || true)"
    printf '    %s\n' "$out"
    if grep -q 'successfully authenticated' <<< "$out"; then
        ok "SSH with GitHub is working"
    else
        warn "authentication failed; check the key on GitHub and run: ./setup.sh --only ssh"
    fi
}

step_windows() {
    step "7. Manual steps on Windows (not automated)"
    local distro="${WSL_DISTRO_NAME:-<Distro>}"
    cat <<EOF
    1. Install a Nerd Font (e.g. MesloLGS NF) on Windows and select it in
       Windows Terminal → "$distro" profile → Appearance → Font face.
    2. Windows Terminal → "$distro" profile → Starting directory = ~
       (alternatives: //wsl.localhost/$distro/home/$USER
        or command line: wsl.exe ~ -d $distro)
    3. Optional: make the distro the default
         wsl --set-default $distro
       and make it the default Windows Terminal profile (Settings → Startup).
    4. Run 'exec fish' or reopen the terminal to apply everything.
EOF
}

# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------
usage() {
    cat <<EOF
Usage: ./setup.sh [options]

Without options, runs every step in order: ${ALL_STEPS[*]}

Options:
  --only STEPS    run only the given steps (comma-separated)
                  e.g. --only git   |   --only asdf,starship
  --skip STEPS    run every step except the given ones
  --dry-run       show what would be done without changing anything
  --list          list the steps
  -h, --help      show this help

Configuration: config.env (defaults) and config.local.env (personal, ignored
by git). Environment variables take precedence, e.g.:
  GIT_USER_NAME="Example User" GIT_USER_EMAIL="example@example.com" ./setup.sh --only git
EOF
}

valid_step() {
    local s
    for s in "${ALL_STEPS[@]}"; do [[ "$s" == "$1" ]] && return 0; done
    return 1
}

main() {
    local only="" skip_list="" s
    while (( $# )); do
        case "$1" in
            --only)    [[ $# -ge 2 ]] || die "--only requires a value"; only="$2"; shift 2 ;;
            --only=*)  only="${1#*=}"; shift ;;
            --skip)    [[ $# -ge 2 ]] || die "--skip requires a value"; skip_list="$2"; shift 2 ;;
            --skip=*)  skip_list="${1#*=}"; shift ;;
            --dry-run) DRY_RUN=1; shift ;;
            --list)    printf '%s\n' "${ALL_STEPS[@]}"; exit 0 ;;
            -h|--help) usage; exit 0 ;;
            *) usage >&2; die "unknown option: $1" ;;
        esac
    done

    local steps=()
    if [[ -n "$only" ]]; then
        IFS=',' read -ra steps <<< "$only"
    else
        steps=("${ALL_STEPS[@]}")
    fi
    local skips=()
    if [[ -n "$skip_list" ]]; then IFS=',' read -ra skips <<< "$skip_list"; fi
    for s in "${steps[@]}" "${skips[@]}"; do
        valid_step "$s" || die "unknown step: '$s' (valid: ${ALL_STEPS[*]})"
    done

    [[ "$(id -u)" -ne 0 ]] || die "do not run as root; the script uses sudo when needed"

    load_config
    if (( DRY_RUN )); then printf '%s(--dry-run mode: nothing will be changed)%s\n' "$C_YELLOW" "$C_RESET"; fi

    local x skipped
    for s in "${ALL_STEPS[@]}"; do   # always keep the official order
        [[ " ${steps[*]} " == *" $s "* ]] || continue
        skipped=0
        for x in "${skips[@]}"; do [[ "$x" == "$s" ]] && skipped=1; done
        (( skipped )) && continue
        "step_$s"
    done

    printf '\n%sDone.%s\n' "$C_GREEN" "$C_RESET"
}

main "$@"
