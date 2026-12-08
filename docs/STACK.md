# STACK.md

## Project

wsl-setup: one idempotent script that reproduces a WSL Ubuntu setup (fish, asdf, starship, git, SSH for GitHub) on a clean install.

## Kickoff Decisions

Recorded from the existing repository on 2026-12-08; no kickoff was run.

- Preset: script. Project size: small (`docs/STACK.md`). Target: Ubuntu on WSL2.
- No tests, no build. Check with `./setup.sh --dry-run`.
- README: English, detailed (steps, flags, configuration, manual Windows steps).

## Stack

- Bash, so it runs on a clean distro before fish exists; the shell it installs is fish.

## Sources

- Tool versions and defaults: `config.env`. Steps and flags: `setup.sh --help`.

## Conventions

- Every step is idempotent: it checks the current state first and prints `already done, skipping`.
- Steps run in the fixed order of `ALL_STEPS` in `setup.sh`, also with `--only`.
- Every change goes through `run` or `run_sh`, so `--dry-run` shows it without changing anything.
- A dotfile that would overwrite a different existing file saves it as `<file>.bak` first.
- Configuration precedence: environment variable, then `config.local.env` (ignored by git), then `config.env`.

## Do Not Use

- Real names, emails or keys in `config.env`: it holds fictitious values that the script treats as not set; personal values go in `config.local.env` or the environment.
