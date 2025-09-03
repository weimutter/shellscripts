#!/bin/bash

# Exit on any error
set -e

# Color definitions
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Function to print colored messages
print_message() {
    local color=$1
    local message=$2
    echo -e "${color}${message}${NC}"
}

# Check if script is run as root
if [[ $EUID -ne 0 ]]; then
    print_message "$RED" "This script must be run as root"
    exit 1
fi

# Detect Linux distribution
detect_distro() {
    if [ -f /etc/os-release ]; then
        . /etc/os-release
        DISTRO=$ID
        VERSION=$VERSION_ID
    elif [ -f /etc/lsb-release ]; then
        . /etc/lsb-release
        DISTRO=$DISTRIB_ID
        VERSION=$DISTRIB_RELEASE
    elif [ -f /etc/debian_version ]; then
        DISTRO="debian"
        VERSION=$(cat /etc/debian_version)
    elif [ -f /etc/redhat-release ]; then
        DISTRO="rhel"
    else
        print_message "$RED" "Unsupported distribution"
        exit 1
    fi
    DISTRO=$(echo "$DISTRO" | tr '[:upper:]' '[:lower:]')
}

# Package manager commands based on distribution
get_pkg_commands() {
    case $DISTRO in
        "ubuntu"|"debian")
            PKG_UPDATE="apt-get update"
            PKG_INSTALL="apt-get install -y"
            PKG_REMOVE="apt-get remove -y"
            ;;
        "centos"|"rhel"|"fedora")
            PKG_UPDATE="dnf check-update"
            PKG_INSTALL="dnf install -y"
            PKG_REMOVE="dnf remove -y"
            ;;
        "opensuse"*|"sles")
            PKG_UPDATE="zypper refresh"
            PKG_INSTALL="zypper install -y"
            PKG_REMOVE="zypper remove -y"
            ;;
        *)
            print_message "$RED" "Unsupported distribution: $DISTRO"
            exit 1
            ;;
    esac
}

# Function to get system memory in GB
get_system_memory() {
    local mem_kb=$(grep MemTotal /proc/meminfo | awk '{print $2}')
    echo "scale=2; $mem_kb / 1024 / 1024" | bc
}

# Function to calculate recommended swap size
calculate_swap_size() {
    local ram_gb=$(get_system_memory)
    local swap_size

    if (( $(echo "$ram_gb < 2" | bc -l) )); then
        swap_size=$(echo "2 * $ram_gb" | bc)
    elif (( $(echo "$ram_gb < 8" | bc -l) )); then
        swap_size=$(echo "1.5 * $ram_gb" | bc)
    else
        swap_size=$(echo "$ram_gb + 2" | bc)
    fi

    echo "${swap_size%.*}" # Remove decimal part
}

# Function to check existing swap
check_swap() {
    local current_swap=$(free -g | grep Swap: | awk '{print $2}')
    local ram_gb=$(get_system_memory)
    local recommended_size=$(calculate_swap_size)

    if [[ $current_swap -eq 0 ]]; then
        print_message "$YELLOW" "No swap detected."
        print_message "$GREEN" "Recommended swap size: ${recommended_size}GB"
        return 1
    else
        print_message "$GREEN" "Current swap size: ${current_swap}GB"
        if (( current_swap < ram_gb )); then
            print_message "$YELLOW" "Current swap is smaller than RAM."
            print_message "$GREEN" "Recommended swap size: ${recommended_size}GB"
            return 2
        fi
        return 0
    fi
}

# Function to setup swap
setup_swap() {
    local size=$1
    local swapfile="/swapfile"

    # Remove existing swap if it exists
    if grep -q "$swapfile" /etc/fstab; then
        swapoff "$swapfile" || true
        sed -i "\|^$swapfile|d" /etc/fstab
    fi

    # Create new swap file
    print_message "$GREEN" "Creating swap file of ${size}GB..."
    dd if=/dev/zero of=$swapfile bs=1G count=$size
    chmod 600 $swapfile
    mkswap $swapfile
    swapon $swapfile
    echo "$swapfile none swap sw 0 0" >> /etc/fstab

    print_message "$GREEN" "Swap setup completed successfully!"
}

# Function to install Docker
install_docker() {
    print_message "$GREEN" "Installing Docker..."
    
    case $DISTRO in
        "ubuntu"|"debian")
            # Remove old versions
            $PKG_REMOVE docker docker-engine docker.io containerd runc || true
            
            # Install prerequisites
            $PKG_UPDATE
            $PKG_INSTALL \
                apt-transport-https \
                ca-certificates \
                curl \
                gnupg \
                lsb-release

            # Add Docker's official GPG key
            mkdir -p /etc/apt/keyrings
            curl -fsSL https://download.docker.com/linux/$DISTRO/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg

            # Set up repository
            echo \
                "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/$DISTRO \
                $(lsb_release -cs) stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null

            $PKG_UPDATE
            $PKG_INSTALL docker-ce docker-ce-cli containerd.io
            ;;

        "centos"|"rhel"|"fedora")
            $PKG_REMOVE docker docker-engine docker.io containerd runc || true
            
            $PKG_INSTALL dnf-plugins-core
            dnf config-manager --add-repo https://download.docker.com/linux/$DISTRO/docker-ce.repo
            $PKG_INSTALL docker-ce docker-ce-cli containerd.io
            ;;

        "opensuse"*|"sles")
            $PKG_REMOVE docker docker-engine docker.io containerd runc || true
            
            # Add Docker repository
            zypper addrepo https://download.docker.com/linux/sles/docker-ce.repo
            $PKG_UPDATE
            $PKG_INSTALL docker-ce docker-ce-cli containerd.io
            ;;
    esac

    # Start and enable Docker service
    systemctl start docker
    systemctl enable docker

    print_message "$GREEN" "Docker installed successfully!"
}

# Function to install Miniconda
install_miniconda() {
    print_message "$GREEN" "Installing Miniconda..."
    
    # Install prerequisites
    case $DISTRO in
        "ubuntu"|"debian")
            $PKG_INSTALL wget bzip2
            ;;
        "centos"|"rhel"|"fedora")
            $PKG_INSTALL wget bzip2
            ;;
        "opensuse"*|"sles")
            $PKG_INSTALL wget bzip2
            ;;
    esac
    
    local miniconda_url="https://repo.anaconda.com/miniconda/Miniconda3-latest-Linux-x86_64.sh"
    local install_path="/opt/miniconda3"
    
    wget -q $miniconda_url -O /tmp/miniconda.sh
    bash /tmp/miniconda.sh -b -p $install_path
    echo "export PATH=$install_path/bin:\$PATH" > /etc/profile.d/miniconda.sh
    rm /tmp/miniconda.sh
    
    print_message "$GREEN" "Miniconda installed successfully!"
}

# Function to install Nginx
install_nginx() {
    print_message "$GREEN" "Installing Nginx..."
    
    case $DISTRO in
        "ubuntu"|"debian")
            $PKG_UPDATE
            $PKG_INSTALL nginx
            ;;
        "centos"|"rhel"|"fedora")
            $PKG_INSTALL nginx
            ;;
        "opensuse"*|"sles")
            $PKG_INSTALL nginx
            ;;
    esac
    
    systemctl start nginx
    systemctl enable nginx
    
    print_message "$GREEN" "Nginx installed successfully!"
}

# Function to install Certbot
install_certbot() {
    print_message "$GREEN" "Installing Certbot..."
    
    case $DISTRO in
        "ubuntu"|"debian")
            $PKG_UPDATE
            $PKG_INSTALL certbot python3-certbot-nginx
            ;;
        "centos"|"rhel"|"fedora")
            $PKG_INSTALL certbot python3-certbot-nginx
            ;;
        "opensuse"*|"sles")
            $PKG_INSTALL certbot python3-certbot-nginx
            ;;
    esac
    
    print_message "$GREEN" "Certbot installed successfully!"
}

# Function to get latest NVM versions
get_nvm_versions() {
    print_message "$GREEN" "Fetching latest NVM versions..."
    
    # Install curl if not present
    if ! command -v curl &> /dev/null; then
        $PKG_INSTALL curl
    fi
    
    # Get latest 5 versions from GitHub API
    local versions=$(curl -s https://api.github.com/repos/nvm-sh/nvm/releases | \
        grep '"tag_name":' | \
        sed -E 's/.*"([^"]+)".*/\1/' | \
        head -n 5)
    
    echo "$versions"
}

# Function to install NVM
install_nvm() {
    print_message "$GREEN" "Installing NVM..."
    
    # Show available versions
    local versions=($(get_nvm_versions))
    
    echo "Available NVM versions:"
    for i in "${!versions[@]}"; do
        echo "$((i+1)). ${versions[i]}"
    done
    
    local choice
    while true; do
        read -p "Select version number (1-${#versions[@]}): " choice
        if [[ $choice =~ ^[1-${#versions[@]}]$ ]]; then
            break
        fi
        print_message "$RED" "Invalid selection. Please try again."
    done
    
    local selected_version="${versions[$((choice-1))]}"
    
    # Install NVM
    curl -o- "https://raw.githubusercontent.com/nvm-sh/nvm/$selected_version/install.sh" | bash
    
    # Add NVM to shell config
    echo 'export NVM_DIR="$HOME/.nvm"' > /etc/profile.d/nvm.sh
    echo '[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"' >> /etc/profile.d/nvm.sh
    echo '[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"' >> /etc/profile.d/nvm.sh
    
    print_message "$GREEN" "NVM version $selected_version installed successfully!"
}

# Function to validate username
validate_username() {
    local username=$1
    if [[ ! $username =~ ^[a-z][-a-z0-9]*$ ]]; then
        print_message "$RED" "Invalid username. Username must start with a letter and contain only lowercase letters, numbers, and hyphens."
        return 1
    fi
    return 0
}

# Function to validate SSH key
validate_ssh_key() {
    local key=$1
    if [[ ! $key =~ ^(ssh-rsa|ssh-ed25519|ecdsa-sha2-nistp256|ecdsa-sha2-nistp384|ecdsa-sha2-nistp521) ]]; then
        print_message "$RED" "Invalid SSH key format."
        return 1
    fi
    return 0
}

# Function to setup new user
setup_new_user() {
    while true; do
        read -p "Enter new username: " username
        if validate_username "$username"; then
            break
        fi
    done

    # Create user with appropriate command based on distro
    case $DISTRO in
        "ubuntu"|"debian"|"opensuse"*|"sles")
            useradd -m -s /bin/bash "$username"
            ;;
        "centos"|"rhel"|"fedora")
            useradd -m -s /bin/bash "$username"
            ;;
    esac
    
    # Add to sudo/wheel group based on distro
    case $DISTRO in
        "ubuntu"|"debian")
            usermod -aG sudo "$username"
            ;;
        "centos"|"rhel"|"fedora"|"opensuse"*|"sles")
            usermod -aG wheel "$username"
            ;;
    esac
    
    # Configure sudo without password
    echo "$username ALL=(ALL) NOPASSWD:ALL" > "/etc/sudoers.d/$username"
    chmod 440 "/etc/sudoers.d/$username"

    # Add to docker group if docker is installed
    if command -v docker &> /dev/null; then
        print_message "$GREEN" "Docker detected, adding user to docker group"
        usermod -aG docker "$username"
    fi

    # Setup SSH key
    while true; do
        read -p "Enter SSH public key: " ssh_key
        if validate_ssh_key "$ssh_key"; then
            break
        fi
    done
    
    # Create SSH directory and set permissions
    local ssh_dir="/home/$username/.ssh"
    mkdir -p "$ssh_dir"
    touch "$ssh_dir/authorized_keys"
    echo "$ssh_key" >> "$ssh_dir/authorized_keys"
    chmod 700 "$ssh_dir"
    chmod 600 "$ssh_dir/authorized_keys"
    chown -R "$username:$username" "$ssh_dir"

    # Configure SSH to use key authentication only
    if ! grep -q "^PasswordAuthentication no" /etc/ssh/sshd_config; then
        sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' /etc/ssh/sshd_config
        systemctl restart sshd
    fi

    print_message "$GREEN" "User $username has been created and configured successfully!"
}

# Function to install selected software
install_software() {
    local install_docker=false
    local install_miniconda=false
    local install_nginx=false
    local install_certbot=false
    local install_nvm=false

    # Display software selection menu
    while true; do
        clear
        echo "Software Installation Menu:"
        echo "1. Docker [${install_docker:+✓}]"
        echo "2. Miniconda [${install_miniconda:+✓}]"
        echo "3. Nginx [${install_nginx:+✓}]"
        echo "4. Certbot [${install_certbot:+✓}]"
        echo "5. NVM [${install_nvm:+✓}]"
        echo "6. Continue with installation"
        read -p "Select an option (1-6): " choice

        case $choice in
            1) install_docker=true ;;
            2) install_miniconda=true ;;
            3) install_nginx=true ;;
            4) install_certbot=true ;;
            5) install_nvm=true ;;
            6) break ;;
            *) print_message "$RED" "Invalid option" ;;
        esac
    done

    # Install selected software
    if $install_docker; then
        install_docker
    fi
    if $install_miniconda; then
        install_miniconda
    fi
    if $install_nginx; then
        install_nginx
    fi
    if $install_certbot; then
        install_certbot
    fi
    if $install_nvm; then
        install_nvm
    fi
}

# Main script execution
main() {
    print_message "$GREEN" "Starting system setup..."
    
    # Detect distribution and set package manager commands
    detect_distro
    get_pkg_commands
    
    print_message "$GREEN" "Detected Linux distribution: $DISTRO $VERSION"
    
    # Check and setup swap
    check_swap
    local swap_status=$?
    
    if [[ $swap_status -ne 0 ]]; then
        read -p "Enter desired swap size in GB [$(calculate_swap_size)]: " swap_size
        swap_size=${swap_size:-$(calculate_swap_size)}
        setup_swap "$swap_size"
    fi

    # Install software
    install_software

    # User management
    read -p "Do you want to add a new user? (y/n): " add_user
    if [[ $add_user =~ ^[Yy]$ ]]; then
        setup_new_user
    fi

    print_message "$GREEN" "System setup completed successfully!"
}

# Start script execution
main