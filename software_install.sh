#!/bin/bash

# Function to install Docker
install_docker() {
    print_message "$GREEN" "Installing Docker..."
    
    # Remove old versions if they exist
    apt-get remove -y docker docker-engine docker.io containerd runc || true
    
    # Install prerequisites
    apt-get update
    apt-get install -y \
        apt-transport-https \
        ca-certificates \
        curl \
        gnupg \
        lsb-release

    # Add Docker's official GPG key
    mkdir -p /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg

    # Set up repository
    echo \
        "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu \
        $(lsb_release -cs) stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null

    # Install Docker
    apt-get update
    apt-get install -y docker-ce docker-ce-cli containerd.io

    # Start and enable Docker service
    systemctl start docker
    systemctl enable docker

    print_message "$GREEN" "Docker installed successfully!"
}

# Function to install Miniconda
install_miniconda() {
    print_message "$GREEN" "Installing Miniconda..."
    
    local miniconda_url="https://repo.anaconda.com/miniconda/Miniconda3-latest-Linux-x86_64.sh"
    local install_path="/opt/miniconda3"
    
    # Download Miniconda installer
    wget -q $miniconda_url -O /tmp/miniconda.sh
    
    # Install Miniconda
    bash /tmp/miniconda.sh -b -p $install_path
    
    # Add to system PATH
    echo "export PATH=$install_path/bin:\$PATH" > /etc/profile.d/miniconda.sh
    
    # Clean up
    rm /tmp/miniconda.sh
    
    print_message "$GREEN" "Miniconda installed successfully!"
}

# Function to install Nginx
install_nginx() {
    print_message "$GREEN" "Installing Nginx..."
    
    apt-get update
    apt-get install -y nginx
    
    # Start and enable Nginx service
    systemctl start nginx
    systemctl enable nginx
    
    print_message "$GREEN" "Nginx installed successfully!"
}

# Function to install Certbot
install_certbot() {
    print_message "$GREEN" "Installing Certbot..."
    
    apt-get update
    apt-get install -y certbot python3-certbot-nginx
    
    print_message "$GREEN" "Certbot installed successfully!"
}

# Function to get latest NVM versions
get_nvm_versions() {
    print_message "$GREEN" "Fetching latest NVM versions..."
    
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