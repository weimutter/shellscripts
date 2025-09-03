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

# Source software installation functions
source ./software_install.sh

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
        source ./user_management.sh
        setup_new_user
    fi

    print_message "$GREEN" "System setup completed successfully!"
}

# Start script execution
main