#!/bin/bash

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

    # Create user
    useradd -m -s /bin/bash "$username"
    
    # Add to sudo group
    usermod -aG sudo "$username"
    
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