# Technical Specifications

## 1. SWAP Management
- Check existing SWAP using `swapon -s` and `free -m`
- Get physical memory size using `grep MemTotal /proc/meminfo`
- Calculate recommended SWAP size based on RAM:
  * If RAM < 2GB: SWAP = 2x RAM
  * If 2GB < RAM < 8GB: SWAP = 1.5x RAM
  * If RAM > 8GB: SWAP = RAM + 2GB
- Delete existing SWAP if needed using `swapoff` and removing from `/etc/fstab`
- Create new SWAP file using `dd` command
- Set up SWAP using `mkswap` and `swapon`
- Add entry to `/etc/fstab` for persistence

## 2. Software Installation Interface
- Present a multi-select menu for available software:
  * Docker (using official installation script)
  * Miniconda (latest version from official website)
  * Nginx (using package manager)
  * Certbot (using package manager)
  * NVM (from GitHub)
- For NVM installation:
  * Fetch latest releases using `curl` from GitHub API
  * Parse JSON to extract latest 5 versions
  * Present numbered menu for version selection
- Handle dependencies and prerequisites for each software
- Verify installation success for each component

## 3. User Management and SSH Configuration
- Prompt for new username
- Create user with `useradd` command
- Configure sudo access:
  * Add user to sudo group
  * Configure NOPASSWD access in sudoers
- If Docker installed:
  * Add user to docker group
- SSH Key Configuration:
  * Accept public key input
  * Create ~/.ssh directory with correct permissions (700)
  * Add key to authorized_keys with correct permissions (600)
  * Configure SSH to disable password authentication

## 4. Error Handling and Validation
- Verify root/sudo privileges at script start
- Validate SWAP size input
- Check disk space before SWAP creation
- Verify software installation prerequisites
- Handle network connectivity issues
- Validate SSH public key format
- Check for existing user accounts
- Provide clear error messages and recovery options

## 5. Implementation Requirements
- Shell: Bash
- Required commands: dd, mkswap, swapon, useradd, curl, grep
- System compatibility: Linux (Ubuntu/Debian focus)
- Minimum required disk space: 4GB
- Network access for software installation
- Root privileges required