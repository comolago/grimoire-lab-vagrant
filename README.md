# Advanced Vagrant Lab v2.0.0 (Cross-Platform Hypervisor & Ansible Provisioning)

A clean, production-grade, cross-platform lab architecture combining **declarative YAML infrastructure definitions**, **automatic hypervisor selection** (**VirtualBox** on Linux/macOS x86, **Hyper-V** on native Windows), and **Ansible** for configuration management.

## Evolution: From v1.0.0 to v2.0.0

* **v1.0.0 — Decoupling Infrastructure from Ruby:** Built as the first step toward modernizing legacy Vagrant setups and preparing a clean migration path to modern infrastructure tools, v1.0.0 extracted all VM topology, networking, and storage definitions out of the Ruby `Vagrantfile` into a declarative `config.yml`, relying exclusively on VirtualBox and minimal shell scripts.
* **v2.0.0 — Completing the Circle (Multi-Platform & Ansible):** This release takes the architecture to full cross-platform maturity:
  * **Native Hypervisor Performance Everywhere:** The engine automatically selects **VirtualBox** on Linux and macOS (x86) and **Hyper-V** on Windows. On Windows hosts where **WSL2** is active, Windows enables its native hypervisor layer, which forces VirtualBox into slow nested/emulated execution ("turtle mode") and severely degrades VM performance. Running natively on Hyper-V completely eliminates this bottleneck.
  * **Configuration Management via Ansible:** OS and application provisioning logic has been moved out of shell scripts into structured **Ansible** playbooks and roles. Ansible runs natively on Linux/macOS and inside **WSL2** on Windows, seamlessly wired to Vagrant's generated SSH configuration (`.vagrant/ssh.config`).

---

## Vagrant End-of-Life (EOL) and HCP Registry Shutdown

With **Vagrant reaching End-of-Life (EOL)**, HashiCorp will no longer publish official boxes and is shutting down the **HCP Vagrant Registry on December 31, 2026** (after halting new box submissions on October 1, 2026). Meanwhile, the official HashiCorp OS package repositories (`https://rpm.releases.hashicorp.com/RHEL/hashicorp.repo` and `https://apt.releases.hashicorp.com`) **remain active** so you can still install the Vagrant CLI, even though the binary itself will no longer receive new feature updates or patches.

While planning your migration away from Vagrant, you can still pull official or community-maintained boxes directly from upstream mirrors using either `box_server_url` (for Vagrant API-compatible registries) or `box_url` (for static JSON metadata or direct `.box` artifacts):

| Distribution | Upstream Availability | `config.yml` Key | Reference URL / Endpoint |
| :--- | :--- | :--- | :--- |
| **AlmaLinux** | **Official Vagrant API Registry** maintained by the AlmaLinux Cloud SIG (all releases) | `box_server_url` | `https://vagrant.almalinux.org` |
| **Oracle Linux** | **Official Static JSON Catalogs** hosted by Oracle (OL 7, 8, 9, and 10) | `box_url` | `https://oracle.github.io/vagrant-projects/boxes/oraclelinux/8.json` or `https://oracle.github.io/vagrant-projects/boxes/oraclelinux/9.json` or `https://oracle.github.io/vagrant-projects/boxes/oraclelinux/10.json` |
| **Rocky Linux** | **Direct `.box` Artifacts** on official download mirrors (no API catalog, direct VirtualBox/Libvirt images) | `box_url` | `https://dl.rockylinux.org/pub/rocky/9/images/x86_64/` *(e.g. `Rocky-9-Vagrant-Vbox.latest.x86_64.box`)* |
| **Fedora** | **Direct `.box` Artifacts** on Fedora Cloud mirrors (primarily Libvirt, occasionally VirtualBox) | `box_url` | `https://download.fedoraproject.org/pub/fedora/linux/releases/<ver>/Cloud/x86_64/images/` |
| **Ubuntu** | **Discontinued by Canonical** starting with 24.04 LTS; legacy archives remain available up to 22.04 LTS only | `box_url` | `https://ubuntu.com` *(up to 22.04; use community `bento/*` or custom builds for 24.04+)* |
| **Debian** | **No Official External Catalog** maintained after HCP Registry; rely on community builds (e.g., Chef Bento) or custom boxes | `box_url` | Community releases (e.g., `bento/debian-*` on GitHub) or self-hosted HTTP |

## Why This Architecture Matters During the Transition

Even though the central box registry is shutting down, the Vagrant CLI continues to work locally and third-party registries will remain available for the foreseeable future. Teams and educators therefore have a practical window to keep existing labs operational while evaluating modern alternatives—and this repository's declarative design makes it immediately useful during this phase:

* **Third-Party Vagrant API Mirrors (`box_server_url`):** Upstream communities like the **AlmaLinux Cloud SIG** maintain full Vagrant-compatible box registries (`https://vagrant.almalinux.org`). By setting `box_server_url` in `config.yml`, your VMs can pull official images directly from third-party catalogs just like before.
* **Self-Hosted HTTP Repositories (`box_url`):** You can host custom `.box` artifacts and a static `metadata.json` descriptor on any standard HTTP/HTTPS server (Nginx, Apache, S3, Nexus, Artifactory) without needing to implement the full Vagrant Cloud API—simply point `box_url` to your `metadata.json` endpoint.
* **Configurable HTTP Basic Authentication:** The engine patches Vagrant's underlying `curl` downloader (`Vagrant::Util::Downloader`) to transparently inject credentials (`REPO_USER` / `REPO_PASS`) exclusively for the target host configured via `repo_auth_host` (or `REPO_HOST`), preventing credential leaks to third-party mirrors.
* **Easy Migration Path to Modern Tools:** Because your lab topology lives in `config.yml` and your configuration lives in standard Ansible playbooks, migrating to **Lima**, **Incus**, or **OpenTofu/Terraform** becomes straightforward.

---

## Key Features & Patterns Demonstrated

* **Declarative Topology (`config.yml`):** Full separation between infrastructure data and the Ruby execution engine (`Vagrantfile`). Supports bridged DHCP interfaces (`has_public`), port forwarding (`forwarded_ports`), persistent NetworkManager static routes (`static_route`), parameterized init scripts (`env`), and static file deployments with custom ownership and permissions (`files`).
* **Cross-Platform Provider Engine:** Automatically selects `hyperv` on Windows and `virtualbox` on Linux/macOS (unless overridden via `VAGRANT_DEFAULT_PROVIDER`). On Windows, automatically provisions Hyper-V Internal switches (`priv-net`), assigns host gateway IPs (`192.168.60.1`), resizes VHDX disks, and configures static guest IPs on `eth1`.
* **Self-Bootstrapping Plugins:** Automatic detection and installation of required Vagrant plugins (`vagrant-reload`, `vagrant-scp`, plus `vagrant-disksize` on VirtualBox).
* **Hybrid Box Sourcing:** Per-VM support for both API-compliant registries (`box_server_url`) and static HTTP `metadata.json` descriptors (`box_url`), supporting both anonymous and Basic-Auth-protected servers.
* **Dynamic Storage Expansion:** Automated virtual disk resizing via `vagrant-disksize` (defaulting to `100GB` in `config.yml`) combined with guest-side partition and LVM/XFS online expansion (`growpart`, `lvresize`, `xfs_growfs`).
* **Automated Ansible SSH Wiring:** Post-`up` and post-`reload` triggers automatically export portable SSH connection blocks into `.vagrant/ssh.config` (translating Windows drive paths to `/mnt/<drive>/...` for WSL2 compatibility) and clean them up on `vagrant destroy`.

---

## Example Scenario: Lab Architecture

The default `config.yml` defines a two-node AlmaLinux 9 scenario showcasing both box-sourcing strategies side by side:

| VM Name | FQDN | RAM / vCPU | Private IP (`priv-net`) | Box Source Strategy |
| :--- | :--- | :--- | :--- | :--- |
| `vagrant-node01` | `ca-us1-wrk001.az-a.s1.carcano.home.arpa` | 2 GB / 2 | `192.168.60.21` | `box_server_url` (`https://vagrant.almalinux.org`) |
| `vagrant-node02` | `ca-us1-wrk002.az-b.s1.carcano.home.arpa` | 2 GB / 2 | `192.168.60.22` | `box_url` (HTTP `metadata.json` mirror) |

---

## Project Structure

```text
.
├── Vagrantfile                           # Cross-platform engine (VirtualBox / Hyper-V, triggers, SSH export)
├── config.yml                            # Centralized lab topology, resources, networks, and box sources
└── ansible/                              # Configuration management layer
    ├── ansible.cfg                       # Points SSH to ../.vagrant/ssh.config
    ├── requirements.yml                  # External Ansible roles/collections
    ├── inventory/
    │   ├── hosts.ini                     # Maps node01/node02 -> vagrant-node01/vagrant-node02
    │   └── group_vars/
    │       └── all/
    │           └── vars.yml              # Global variables (base_packages, NTP servers, etc.)
    └── playbooks/
        ├── site.yml                 # Base OS configuration, /etc/hosts, packages, and timesync
        └── templates/
            └── hosts.j2                  # Dynamic /etc/hosts Jinja2 template
```

---

### Reference `config.yml`

```yaml
---
settings:
  host_fqdn_base: "carcano.home.arpa"
  primary_disk_size: "100GB"
  repo_auth_host: "repo.carcano.ch"

machines:
  - name: "vagrant-node01"
    hostname: "ca-us1-wrk001.az-a.s1"
    box: "almalinux/9"
    box_server_url: "https://vagrant.almalinux.org"
    memory: 2048
    cpus: 2
    has_public: false
    #forwarded_ports:
      #- guest: 8080
        #host: 8080
        #host_ip: "127.0.0.1"
    networks:
      - ip: "192.168.60.21"
        net_name: "priv-net"

  - name: "vagrant-node02"
    hostname: "ca-us1-wrk002.az-b.s1"
    box: "almalinux/9"
    box_url: "https://repo.carcano.ch/vgboxes/grimoire/al9/metadata.json"
    memory: 2048
    cpus: 2
    has_public: false
    networks:
      - ip: "192.168.60.22"
        net_name: "priv-net"
```

---

## Self-Hosting Boxes via Plain HTTP (`metadata.json`)

When using `box_url`, Vagrant does not require a dynamic API backend. You only need to serve your `.box` archive alongside a static `metadata.json` file over HTTP/HTTPS:

```json
{
  "name": "almalinux/9",
  "description": "AlmaLinux 9 mirror on private repository",
  "versions": [
    {
      "version": "9.9.20261130",
      "providers": [
        {
          "name": "virtualbox",
          "architecture": "amd64",
          "url": "https://repo.carcano.ch/vgboxes/grimoire/al9/almalinux-9-9.9.20261130-amd64-virtualbox.box",
          "checksum_type": "sha256",
          "checksum": "30A176062D0B6650EFF6A718A6E4373A75C2E2621BBD1C390A32D19184C7C9F8"
        }
      ]
    }
  ]
}
```

---

## Prerequisites & Software Installation

* **Hardware:** CPU with hardware virtualization enabled (`Intel VT-x` / `AMD-V`), at least 8 GB RAM (16 GB recommended for multi-node expansion), and 30 GB free disk space.
* **Software:**  HashiCorp Vagrant (installed from HashiCorp's official package repositories, which remain online for existing releases). Depending on the platform, Oracle VirtualBox (7.1 or 7.2) or Microsoft Hyper-V. Please refer to the installation procedure described below.

### Windows (Hyper-V & Vagrant)

> **Important:** Both enabling Hyper-V and installing/running Vagrant with the Hyper-V provider require launching **PowerShell as Administrator**.

1. **Enable Hyper-V** in an elevated PowerShell window (a system reboot will be required):
   ```powershell
   Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All -All
   ```
2. **Install Vagrant** using `winget` in an elevated PowerShell window:
   ```powershell
   winget install --id Hashicorp.Vagrant -e
   ```
3. Restart your terminal as Administrator and verify the installation:
   ```powershell
   vagrant --version
   ```

### Windows — Optional: WSL2 & Ansible Setup

> **Note:** Setting up WSL2 is **only required if you intend to run Ansible** from your Windows host to provision and manage the VMs.

1. **Configure WSL2 memory limits** by creating `%USERPROFILE%\.wslconfig` from an elevated PowerShell window:
   ```powershell
   $path = Join-Path $HOME '.wslconfig'

   @'
   [wsl2]
   memory=3GB

   [experimental]
   autoMemoryReclaim=gradual
   '@ | Set-Content -LiteralPath $path -Encoding utf8
   ```
2. **Install WSL2** (installs Ubuntu by default):
   ```powershell
   wsl --install
   ```
   When prompted to create your default Unix account, **use the exact same username as your Windows user** (for example, `marco`):
   ```text
   Create a default Unix user account: marco
   New password:
   Retype new password:
   passwd: password updated successfully
   usermod: no changes
   ```
3. **Enable Linux file metadata on Windows mounts** inside WSL2 so OpenSSH enforces strict permissions (`0600`) on Vagrant's private keys stored under `/mnt/c/...`:
   ```bash
   sudo tee /etc/wsl.conf > /dev/null << 'EOF'
   [automount]
   options = "metadata,umask=22,fmask=33"
   EOF
   ```
4. **Install Ansible** inside WSL2 from the official PPA:
   ```bash
   sudo apt update
   sudo apt install -y software-properties-common
   sudo add-apt-repository --yes --update ppa:ansible/ansible
   sudo apt install -y ansible
   ```
5. **Restart WSL2** from PowerShell so `/etc/wsl.conf` and `.wslconfig` take effect:
   ```powershell
   wsl --shutdown
   ```
   Then launch WSL2 again:
   ```powershell
   wsl
   ```

### Linux — Red Hat-based (RHEL / AlmaLinux / Rocky Linux)
1. Install Vagrant from the official HashiCorp repository:
   ```bash
   sudo dnf install -y dnf-plugins-core
   sudo dnf config-manager --add-repo https://rpm.releases.hashicorp.com/RHEL/hashicorp.repo
   sudo dnf install -y vagrant
   ```
2. Install VirtualBox and kernel headers:
   ```bash
   sudo dnf install -y epel-release
   sudo dnf install -y kernel-devel kernel-headers gcc make perl elfutils-libelf-devel
   sudo dnf config-manager --add-repo https://download.virtualbox.org/virtualbox/rpm/el/virtualbox.repo
   sudo dnf install -y VirtualBox-7.1
   ```
3. Add your user to `vboxusers`:
   ```bash
   sudo usermod -aG vboxusers $USER
   newgrp vboxusers
   vagrant --version && VBoxManage --version
   ```
4. Install Ansible:
   ```bash
   sudo dnf install -y ansible-core
   ```
### Linux — Debian-based (Ubuntu / Debian)
1. Install Vagrant from the official HashiCorp repository:
   ```bash
   wget -O - https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg

   echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(grep -oP '(?<=UBUNTU_CODENAME=).*' /etc/os-release || lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/hashicorp.list
   sudo apt update && sudo apt install -y vagrant
   ```
2. Install VirtualBox and required build packages *(note: for VirtualBox 7.1/7.2, use the official Oracle APT repository if your distro ships an older release)*:
   ```bash
   sudo apt install -y virtualbox virtualbox-ext-pack build-essential dkms linux-headers-$(uname -r)
   ```
3. Add your user to the `vboxusers` group, refresh your session, and verify:
   ```bash
   sudo usermod -aG vboxusers $USER
   newgrp vboxusers
   vagrant --version && VBoxManage --version
   ```
4. Install Ansible:
   ```bash
   sudo apt install -y software-properties-common
   sudo add-apt-repository --yes --update ppa:ansible/ansible
   sudo apt install -y ansible
   ```

---

## Usage

### 1. Repository Credentials (Optional — Only for Protected `box_url` Servers)
The example endpoint `repo.carcano.ch/vgboxes/` is publicly accessible over HTTPS and does not require authentication (Vagrant will emit a non-blocking warning if `REPO_USER` and `REPO_PASS` are unset and proceed with an anonymous download).

If you point `box_url` to a private repository protected by HTTP Basic Auth, set `repo_auth_host` under `settings` in `config.yml` (or override it via `REPO_HOST`) so `Vagrant::Util::Downloader` only sends credentials to that specific domain, then export `REPO_USER` and `REPO_PASS` in your current shell session before running `vagrant up`:

* **Windows (Administrator PowerShell):**
  ```powershell
  $env:REPO_USER = "your-username"
  $env:REPO_PASS = "your-password"
  # Optional override for settings.repo_auth_host:
  # $env:REPO_HOST = "repo.example.com"
  ```

* **Linux / macOS (Bash/Zsh):**
  ```bash
  export REPO_USER="your-username"
  export REPO_PASS="your-password"
  # Optional override for settings.repo_auth_host:
  # export REPO_HOST="repo.example.com"
  ```

### 2. Spin Up the Lab
Start the entire environment (on Windows, run this from **PowerShell as Administrator**):
```bash
vagrant up
```
This lights up the entire environment, but you can limit to a single VM such as `vagrant up vagrant-node01`


*(On the first run, Vagrant automatically installs any missing plugins, creates the private network switch on Hyper-V if needed, boots all VMs, and exports SSH connection parameters to `.vagrant/ssh.config`).*

### 3. Install Ansible role dependencies
Once `vagrant up` has completed on your host terminal, open your Linux/macOS terminal (or **WSL2** on Windows), change to the  `ansible/` directory inside your local copy of this git repo:
```bash
cd /mnt/c/Users/<your-windows-user>/<path-to-repo>/ansible
ansible-galaxy role install -r requirements.yml -p ./roles --no-deps
```

### 4. Verify Ansible Connectivity

You can now verify connectivity across all nodes:
```bash
ansible -m ping all
```

### 5. Provision the Nodes with Ansible
Configuration management is executed via Ansible playbooks from inside the `ansible/` directory. Run the bootstrap playbook to validate `eth1` networking, generate `/etc/hosts` across all cluster nodes, install base sysadmin packages defined in `inventory/group_vars/all/vars.yml`, and configure NTP/chrony synchronization:
```bash
ansible-playbook playbooks/site.yml
```

### 6. Manage & Access VMs
* **Connect via SSH:**
  ```bash
  vagrant ssh vagrant-node01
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

### Windows (Hyper-V + WSL2): Ansible `ping` Times Out to `192.168.60.x`
* **Cause:** Windows Defender Firewall may block traffic routed between the `vEthernet (WSL)` interface and the `vEthernet (priv-net)` internal Hyper-V switch.
* **Fix:** Run the following command in an **Administrator PowerShell** window to allow traffic on the lab private subnet:
  ```powershell
  New-NetFirewallRule -DisplayName "WSL2 to Hyper-V Lab" -Direction Inbound -InterfaceAlias "vEthernet (WSL)" -RemoteAddress 192.168.60.0/24 -Action Allow
  ```

### WSL2: `UNPROTECTED PRIVATE KEY FILE` SSH Error
* **Cause:** `/etc/wsl.conf` does not have `metadata` enabled, causing files on `/mnt/c/` to appear with `0777` permissions.
* **Fix:** Ensure `/etc/wsl.conf` contains `options = "metadata,umask=22,fmask=33"`, run `wsl --shutdown` in PowerShell, and reopen WSL2.

### VirtualBox Error: `VERR_ALREADY_EXISTS` when renaming VM directory
* **Cause:** A previous aborted `vagrant up` left an orphaned VM folder inside `~/VirtualBox VMs/` (or `C:\Users\<username>\VirtualBox VMs\`).
* **Fix:** Ensure the VM is not registered in the VirtualBox GUI, remove the leftover folder (e.g., `rm -rf ~/VirtualBox\ VMs/vagrant-node01`), and re-run `vagrant up`.

### Linux: VirtualBox kernel driver not loaded (`VERR_VM_DRIVER_NOT_INSTALLED`)
* **Cause:** The host kernel was updated and the VirtualBox kernel module (`vboxdrv`) was not rebuilt, or Secure Boot is blocking unsigned kernel modules.
* **Fix:** Rebuild the kernel modules:
  ```bash
  sudo /sbin/vboxconfig
  ```
  *(If Secure Boot is enabled in UEFI/BIOS, either disable Secure Boot or sign the `vboxdrv` module with a MOK key).*

### Box Download Fails with HTTP 401 / 403
* **Cause:** Your custom `box_url` server requires HTTP Basic Auth, but `REPO_USER` or `REPO_PASS` are missing in the current terminal session, or `repo_auth_host` (`REPO_HOST`) does not match your repository's hostname.
* **Fix:** Verify `settings.repo_auth_host` in `config.yml` (or export `REPO_HOST`) and export `REPO_USER` and `REPO_PASS` in the same terminal window where you run `vagrant up`.

---

## License

This project is licensed under the [MIT License](LICENSE).
