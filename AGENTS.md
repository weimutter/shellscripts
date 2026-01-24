# Repository Guidelines

## Project Structure & Module Organization
- Root-level Bash scripts provide the functionality: `configure_ssh.sh` (SSH hardening), `system_setup.sh` (cross-distro setup), `setup_system.sh` (Ubuntu-focused setup), `software_install.sh` (installer functions), and `user_management.sh` (user/SSH helpers).
- `systemd/` contains optional units for running `ipv6_random_curl.sh` on a timer.
- Documentation lives at `README.md`, `README_system_setup.md`, and `technical_specs.md`.
- There are no separate `src/` or `tests/` directories; keep additions alongside these scripts unless a new module warrants a new file.

## Build, Test, and Development Commands
- `bash configure_ssh.sh -p 2222 -w 1.2.3.4 -y` updates SSH port/keepalive and configures fail2ban.
- `sudo bash system_setup.sh` runs the main interactive setup (swap, software, user creation) across distros.
- `sudo bash setup_system.sh` runs the Ubuntu-oriented menu-based installer (sources `software_install.sh`).
- `software_install.sh` and `user_management.sh` are intended to be sourced, not executed directly.

## Coding Style & Naming Conventions
- Shell: Bash (`#!/bin/bash` or `#!/usr/bin/env bash`), typically with `set -e` or `set -euo pipefail`.
- Functions use `lower_snake_case`; constants and globals are uppercase; use `local` for function variables.
- Follow the existing file's indentation (most scripts use 4 spaces; `configure_ssh.sh` uses 2).
- Quote variables and paths, and keep user-facing prompts concise and explicit.

## Testing Guidelines
- No automated tests are included. Validate changes by running scripts in a disposable VM/container.
- SSH changes: keep an existing session open and test `ssh -p PORT user@host` before closing.
- System setup: confirm swap with `swapon -s`, and verify services with `systemctl status docker nginx`.

## Commit & Pull Request Guidelines
- Use Conventional Commit-style messages (`type: summary`), e.g., `chore: initial commit — project skeleton`.
- PRs should include purpose, affected scripts, commands run, and target distro/version.
- Call out any changes that touch `/etc`, users, firewall rules, or services, and add doc updates when behavior changes.

## Security & Configuration Tips
- These scripts modify system files and require root privileges; review diffs before running.
- Network access is required for package installs and downloads (Docker, Miniconda, NVM).
