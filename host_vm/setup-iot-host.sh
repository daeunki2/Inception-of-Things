#!/bin/bash

set -euo pipefail

if [ "$(id -u)" -eq 0 ]; then
    echo "Run this script as a normal user."
    exit 1
fi

echo "=== [1/6] Checking nested virtualization ==="

if ! grep -qw vmx /proc/cpuinfo || [ ! -e /dev/kvm ]; then
    echo "Nested virtualization is unavailable."
    exit 1
fi

echo "=== [2/6] Installing system packages ==="

if [ -f /etc/apt/sources.list ]; then
    sudo sed -i '/^deb cdrom:/s/^/#/' /etc/apt/sources.list
fi

sudo apt-get update

sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
    curl \
    wget \
    git \
    gpg \
    ca-certificates \
    build-essential \
    pkg-config \
    spice-vdagent \
    qemu-system-x86 \
    qemu-utils \
    libvirt-daemon-system \
    libvirt-clients \
    libvirt-dev \
    dnsmasq-base

echo "=== [3/6] Configuring libvirt ==="

sudo usermod -aG libvirt,kvm "$USER"
sudo systemctl enable --now libvirtd

echo "=== [4/6] Installing Vagrant ==="

if [ ! -f /usr/share/keyrings/hashicorp.gpg ]; then
    curl -fsSL https://apt.releases.hashicorp.com/gpg \
        | sudo gpg --dearmor \
        -o /usr/share/keyrings/hashicorp.gpg
fi

echo "deb [signed-by=/usr/share/keyrings/hashicorp.gpg] https://apt.releases.hashicorp.com trixie main" \
    | sudo tee /etc/apt/sources.list.d/hashicorp.list >/dev/null

sudo apt-get update
sudo apt-get install -y vagrant

echo "=== [5/6] Installing Vagrant libvirt plugin ==="

vagrant plugin install vagrant-libvirt

echo "=== [6/6] Configuring environment ==="

grep -q '^export VAGRANT_DEFAULT_PROVIDER=' ~/.bashrc \
    || echo 'export VAGRANT_DEFAULT_PROVIDER=libvirt' >> ~/.bashrc

grep -q '^export VAGRANT_NO_PARALLEL=' ~/.bashrc \
    || echo 'export VAGRANT_NO_PARALLEL=yes' >> ~/.bashrc

echo "=== Installation completed ==="

vagrant --version
vagrant plugin list

echo "Log out and log back in before using Vagrant."
