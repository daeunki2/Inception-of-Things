# Host VM Setup

This directory contains the scripts required to create and configure a Debian 13 virtual machine for the Inception of Things project using KVM, libvirt and Vagrant.

## 1. Virtual Machine Configuration

| Component | Configuration |
|---|---|
| Operating system | Debian 13 (Trixie) |
| VM name | iot-kvm |
| Hypervisor | KVM / QEMU |
| Libvirt connection | qemu:///session |
| CPU | 8 vCPUs |
| RAM | 10 GiB |
| Disk | 80 GiB (sparse QCOW2) |
| Network | User-mode networking |
| Desktop environment | XFCE |
| Nested virtualization | Enabled |
| Vagrant provider | libvirt |

## 2. File Structure

```text
host_vm/
├── create-iot-kvm.sh
├── preseed.cfg
├── setup-iot-host.sh
└── README.md
```

- `create-iot-kvm.sh`: Creates the virtual machine and starts the Debian installation.
- `preseed.cfg`: Automates the Debian installation and system configuration.
- `setup-iot-host.sh`: Installs and configures Vagrant, KVM and libvirt inside the virtual machine.

## 3. Prerequisites

Run the following commands on the physical machine:

```bash
free -h
nproc
df -h /sgoinfre
ls -l /dev/kvm
cat /sys/module/kvm_intel/parameters/nested
```

Nested virtualization must be enabled. The last command should return `Y`.

The physical machine must also provide the following commands:

```bash
virsh
virt-install
virt-viewer
openssl
```

Make sure sufficient memory and disk space are available before creating the virtual machine.

## 4. Create the Host VM

At 42, use `/sgoinfre` to store the virtual machine instead of the home directory.

Copy the `host_vm` directory into your personal storage directory.

```bash
cp -r host_vm /sgoinfre/goinfre/Perso/$USER/
cd /sgoinfre/goinfre/Perso/$USER/host_vm
```

Run the installation script:

```bash
bash create-iot-kvm.sh
```

Enter a password when prompted.

The script automatically creates the virtual disk and installs Debian 13 using the preseed configuration.

After installation, open the virtual machine:

```bash
virt-viewer -c qemu:///session iot-kvm
```

## 5. Configure the Host VM

Log in to the virtual machine using the configured username and password.

Run the following command **inside the virtual machine** as a normal user:

```bash
cd ~
bash setup-iot-host.sh
```

This script installs:

- QEMU / KVM
- libvirt
- Vagrant
- Vagrant libvirt plugin
- Required system packages

After installation, log out and log back in to apply the group permissions and environment variables.

Verify the installation:

```bash
vagrant --version
vagrant plugin list
virsh -c qemu:///system list --all
ls -l /dev/kvm
```

## 6. Clone Your Project Repository

Inside the host VM, generate an SSH key if necessary:

```bash
ssh-keygen -t ed25519
cat ~/.ssh/id_ed25519.pub
```

Register the public key on GitHub or the 42 Intra, depending on your repository.

Clone your own project repository:

```bash
git clone <repository-url> ~/iot
cd ~/iot
```

If a specific branch is required:

```bash
git switch <branch-name>
```

The host VM installation is independent of the project repository.

Make sure your project's Vagrantfiles support the `libvirt` provider.

For parts using Vagrant:

```bash
vagrant up --provider=libvirt
```

## 7. Custom Configuration

### Username

The default username is `daeunki2`.

To use a different username, replace all occurrences of `daeunki2` in:

- `create-iot-kvm.sh`
- `preseed.cfg`

Make sure the username, home directory and file ownership remain consistent.

### Hardware Resources

Modify the following options in `create-iot-kvm.sh` according to the physical machine's available resources:

```bash
--memory 10240
--vcpus 8
--disk path="$DISK",size=80,format=qcow2,bus=virtio,sparse=yes
```

The current configuration was tested with P1, P2, P3 and Bonus.

Reducing the available memory may affect GitLab and the Bonus VM.

### Project Repository

No changes to the host VM installation scripts are required when using a different Git repository.

Simply clone the desired repository inside the host VM.

Project-specific settings, such as VM names, IP addresses, GitOps repository URLs and Vagrant providers, must be configured separately in the project files if necessary.

## 8. VM Management

Run these commands on the physical machine.

### List virtual machines

```bash
virsh -c qemu:///session list --all
```

### Start the virtual machine

```bash
virsh -c qemu:///session start iot-kvm
```

### Open the virtual machine

```bash
virt-viewer -c qemu:///session iot-kvm
```

### Shut down the virtual machine

```bash
virsh -c qemu:///session shutdown iot-kvm
```

Alternatively, run the following command inside the virtual machine:

```bash
sudo poweroff
```

Shutting down the virtual machine preserves installed packages, configuration files and project data.

## 9. Important Notes

- Run `create-iot-kvm.sh` on the physical machine.
- Run `setup-iot-host.sh` inside the host VM.
- Do not run `setup-iot-host.sh` as root.
- Docker, K3d and Argo CD are installed separately by the project scripts.
- Do not commit generated QCOW2 disk images or private SSH keys.
- VM registration may be specific to the physical machine. When switching computers, verify the libvirt registration before starting the VM.
