# Advanced Vagrant Lab (Declarative YAML & Custom Box Repositories)

A clean, lightweight Vagrant lab environment demonstrating **production-grade Vagrant patterns** on VirtualBox. Originally developed as a reference architecture over the years, this project completely decouples infrastructure topology from provisioning logic by moving all configuration into a declarative `config.yml` file while keeping the `Vagrantfile` as a pure, reusable Ruby execution engine.

To keep the repository focused strictly on Vagrant's core mechanics without adding external configuration management overhead (such as Ansible or Puppet), provisioning is intentionally kept minimal using standard shell scripts (`resources/<vm>/init/`).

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
* **Easy Migration Path to Modern Tools:** Because your lab topology, network layout, and bootstrap scripts live in a clean, declarative YAML structure (`config.yml`) rather than tangled Ruby code, you can easily reshape and translate these definitions into whatever tool you choose to adopt next—such as **Lima**, **Incus**, or **OpenTofu/Terraform**.




---

## Key Features & Patterns Demonstrated

* **Declarative Topology (`config.yml`):** Full separation between infrastructure data and the Ruby execution engine (`Vagrantfile`). Beyond the basic settings shown below, the engine natively supports bridged DHCP interfaces (`has_public`), port forwarding (`forwarded_ports`), persistent NetworkManager static routes (`static_route`), parameterized init scripts (`env`), and static file deployments with custom ownership and permissions (`files`).
* **Self-Bootstrapping Plugins:** Automatic detection and installation of required Vagrant plugins (`vagrant-disksize`, `vagrant-reload`, `vagrant-scp`) before execution.
* **Hybrid Box Sourcing:** Per-VM support for both API-compliant registries (`box_server_url`) and static HTTP `metadata.json` descriptors (`box_url`), supporting both anonymous and Basic-Auth-protected servers.
* **Dynamic Storage Expansion:** Automated virtual disk resizing via `vagrant-disksize` (defaulting to `100GB` in `config.yml`) combined with guest-side partition and LVM/XFS online expansion (`growpart`, `lvresize`, `xfs_growfs`).
* **Minimalist Shell Provisioning:** Ordered execution of host-specific shell scripts (`resources/<vm>/init/`) with `/vagrant` synced folders disabled by default and SSH agent forwarding enabled.

---

## Example Scenario: Lab Architecture

The default `config.yml` defines a two-node AlmaLinux 9 scenario showcasing both box-sourcing strategies side by side:

| VM Name | FQDN | RAM / vCPU | Private IP (`priv-net`) | Box Source Strategy |
| :--- | :--- | :--- | :--- | :--- |
| `vagrant-node01` | `ca-us1-wrk001.az-a.s1.carcano.home.arpa` | 2 GB / 2 | `192.168.60.21` | `box_server_url` (`https://vagrant.almalinux.org`) |
| `vagrant-node02` | `ca-us1-wrk002.az-b.s1.carcano.home.arpa` | 2 GB / 2 | `192.168.60.22` | `box_url` (HTTP `metadata.json` mirror) |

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
    init:
      - hostnames.sh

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
    init:
      - hostnames.sh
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
* **Software:** Oracle VirtualBox (7.1 or 7.2) and HashiCorp Vagrant (installed from HashiCorp's official package repositories, which remain online for existing releases).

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
3. Add your user to the `vboxusers` group, refresh your session, and verify:
   ```bash
   sudo usermod -aG vboxusers $USER
   newgrp vboxusers
   vagrant --version && VBoxManage --version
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
---

## Project Structure

```text
.
├── Vagrantfile                  # Declarative engine (YAML parser, plugin bootstrap, downloader patch)
├── config.yml                   # Centralized lab topology, resources, networks, and box sources
└── resources/
    └── <vm-name>/
        ├── init/                # Simple shell scripts executed in order during provisioning
        └── files/               # Optional configuration files copied into the guest OS
```

---

## Usage

### 1. Repository Credentials (Optional — Only for Protected `box_url` Servers)
The example endpoint `repo.carcano.ch/vgboxes/` is publicly accessible over HTTPS and does not require authentication (Vagrant will emit a non-blocking warning if `REPO_USER` and `REPO_PASS` are unset and proceed with an anonymous download).

If you point `box_url` to a private repository protected by HTTP Basic Auth, set `repo_auth_host` under `settings` in `config.yml` (or override it via `REPO_HOST`) so `Vagrant::Util::Downloader` only sends credentials to that specific domain, then export `REPO_USER` and `REPO_PASS` in your current shell session before running `vagrant up`:

* **Linux / macOS (Bash/Zsh):**
  ```bash
  export REPO_USER="your-username"
  export REPO_PASS="your-password"
  # Optional override for settings.repo_auth_host:
  # export REPO_HOST="repo.example.com"
  ```
* **Windows (PowerShell):**
  ```powershell
  $env:REPO_USER = "your-username"
  $env:REPO_PASS = "your-password"
  # Optional override for settings.repo_auth_host:
  # $env:REPO_HOST = "repo.example.com"
  ```

### 2. Spin Up the Lab
Start the entire environment (or specify a single VM such as `vagrant up vagrant-node01`):
```bash
vagrant up
```
*(On the first run, Vagrant will automatically install any missing plugins and re-execute the command).*

### 3. Manage & Access VMs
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
