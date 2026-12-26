# Advanced Vagrant Lab (Declarative YAML & Private Artifacts)

A multi-node AlmaLinux 9 lab environment demonstrating **advanced Vagrant patterns** on VirtualBox. Instead of duplicating Ruby blocks, this project decouples infrastructure topology from provisioning logic using a centralized YAML configuration file, automatic plugin management, dynamic disk resizing, and authenticated downloads from private artifact repositories.

---

## Key Features & Patterns Demonstrated

* **Declarative Topology (`config.yml`):** Full separation between infrastructure data (VMs, resources, networks, port forwards, init scripts, file copies) and the Ruby provisioning engine (`Vagrantfile`).
* **Self-Bootstrapping Plugins:** Automatic detection and installation of required Vagrant plugins (`vagrant-disksize`, `vagrant-reload`, `vagrant-scp`) before execution.
* **Private Artifact Repository Support:** Transparent HTTP Basic Authentication injected directly into Vagrant's `curl` downloader (`Vagrant::Util::Downloader`) for both `metadata.json` and `.box` files, alongside support for custom `box_server_url` endpoints.
* **Dynamic Storage Expansion:** Automated virtual disk resizing via `vagrant-disksize` combined with guest-side partition and LVM/XFS online expansion (`growpart`, `lvresize`, `xfs_growfs`).
* **Modular Provisioning Pipeline:** Ordered execution of host-specific initialization scripts (`resources/<vm>/init/`), static file deployments (`resources/<vm>/files/`), and persistent NetworkManager static routing.

---

## Lab Architecture

| VM Name | FQDN | Role | RAM / vCPU | Private IP (`priv-net`) | Exposed Host Ports |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `vagrant-station` | `ca-um0-ctl001.az-a.m0.carcano.home.arpa` | Control Node / Hub | 3 GB / 4 | `192.168.60.10` | `8080`, `8443`, `3000`, `3001` |
| `vagrant-runner01` | `ca-uc1-bld001.az-a.c1.carcano.home.arpa` | Build Server | 3 GB / 2 | `192.168.60.11` | — |
| `vagrant-node01` | `ca-us1-wrk001.az-a.s1.carcano.home.arpa` | Worker Node 1 | 2 GB / 2 | `192.168.60.21` | — |
| `vagrant-node02` | `ca-us1-wrk002.az-b.s1.carcano.home.arpa` | Worker Node 2 | 2 GB / 2 | `192.168.60.22` | — |

---

## Prerequisites & Software Installation

* **Hardware:** CPU with hardware virtualization enabled (`Intel VT-x` / `AMD-V`), at least 16 GB RAM, and 40 GB free disk space.
* **Software:** [Oracle VirtualBox](https://virtualbox.org) (7.x) and [HashiCorp Vagrant](https://hashicorp.com).

### Linux — Red Hat-based (RHEL / AlmaLinux / Rocky Linux)
1. Install Vagrant from the official HashiCorp repository:
   ```bash
   sudo dnf install -y dnf-plugins-core
   sudo dnf config-manager --add-repo https://hashicorp.com
   sudo dnf install -y vagrant
   ```
2. Install VirtualBox and kernel headers:
   ```bash
   sudo dnf install -y epel-release
   sudo dnf install -y kernel-devel kernel-headers gcc make perl elfutils-libelf-devel
   sudo dnf config-manager --add-repo https://virtualbox.org
   sudo dnf install -y VirtualBox-7.1
   ```
3. Add your user to the `vboxusers` group and verify:
   ```bash
   sudo usermod -aG vboxusers $USER
   vagrant --version && VBoxManage --version
   ```

### Linux — Debian-based (Ubuntu / Debian)
1. Install Vagrant from the official HashiCorp repository:
   ```bash
   wget -O - https://hashicorp.com | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
   echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://hashicorp.com $(grep -oP '(?<=UBUNTU_CODENAME=).*' /etc/os-release || lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/hashicorp.list
   sudo apt update && sudo apt install -y vagrant
   ```
2. Install VirtualBox and required build packages:
   ```bash
   sudo apt install -y virtualbox virtualbox-ext-pack build-essential dkms linux-headers-$(uname -r)
   ```
3. Add your user to the `vboxusers` group and verify:
   ```bash
   sudo usermod -aG vboxusers $USER
   vagrant --version && VBoxManage --version
   ```

---

## Project Structure

```text
.
├── Vagrantfile                  # Declarative engine (YAML parser, plugin bootstrap, downloader patch)
├── config.yml                   # Centralized lab topology, resources, networks, and box sources
└── resources/
    └── <vm-name>/
        ├── init/                # Ordered shell scripts executed during provisioning
        └── files/               # Configuration files copied into the guest OS
```

---

## Usage

### 1. Repository Credentials (Optional)
If any machine in `config.yml` uses `box_url` pointing to a private repository protected by HTTP Basic Auth, export `REPO_USER` and `REPO_PASS` in your current shell session before running `vagrant up`:

* **Linux / macOS (Bash/Zsh):**
  ```bash
  export REPO_USER="your-username"
  export REPO_PASS="your-password"
  ```
* **Windows (PowerShell):**
  ```powershell
  \$env:REPO_USER = "your-username"
  \$env:REPO_PASS = "your-password"
  ```

> **Course Credentials Note:** Personal `REPO_USER` and `REPO_PASS` credentials for the private artifact repository must be requested directly from **Marco Antonio Carcano**, who issues them individually for the sole duration of the course. If `box_url` is omitted or commented out in `config.yml`, Vagrant automatically uses `box_server_url` to fetch official AlmaLinux 9 boxes.

### 2. Spin Up the Lab
Start the entire environment (or specify a single VM name):
```bash
vagrant up
```
*(On the first run, Vagrant will automatically install any missing plugins and re-execute the command).*

### 3. Manage & Access VMs
* **Connect via SSH:**
  ```bash
  vagrant ssh vagrant-station
  ```
* **Check VM status:**
  ```bash
  vagrant status
  ```
* **Destroy the lab:**
  ```bash
  vagrant destroy -f
  ```

---

## Troubleshooting

### VirtualBox Error: `VERR_ALREADY_EXISTS` when renaming VM directory
* **Cause:** A previous aborted `vagrant up` left an orphaned VM folder inside `~/VirtualBox VMs/` (or `C:\Users\<username>\VirtualBox VMs\`).
* **Fix:** Ensure the VM is not registered in the VirtualBox GUI, remove the leftover folder (e.g., `rm -rf ~/VirtualBox\ VMs/vagrant-runner01`), and re-run `vagrant up`.

### Linux: VirtualBox kernel driver not loaded (`VERR_VM_DRIVER_NOT_INSTALLED`)
* **Cause:** The host kernel was updated and the VirtualBox kernel module (`vboxdrv`) was not rebuilt, or Secure Boot is blocking unsigned kernel modules.
* **Fix:** Rebuild the kernel modules:
  ```bash
  sudo /sbin/vboxconfig
  ```
  *(If Secure Boot is enabled in UEFI/BIOS, either disable Secure Boot or sign the `vboxdrv` module with a MOK key).*

### Box Download Fails with HTTP 401 / 403
* **Cause:** `REPO_USER` or `REPO_PASS` environment variables are missing or not exported in the current terminal session.
* **Fix:** Export both variables in the same terminal window where you run `vagrant up`.
