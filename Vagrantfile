# -*- mode: ruby -*-
# vi: set ft=ruby :

require 'yaml'
require 'fileutils'

# Automatically select Hyper-V on native Windows and VirtualBox on Linux
ENV['VAGRANT_DEFAULT_PROVIDER'] ||= Gem.win_platform? ? 'hyperv' : 'virtualbox'
active_provider = ENV['VAGRANT_DEFAULT_PROVIDER']

vagrantfile_dir = File.dirname(File.expand_path(__FILE__))
config_file = File.join(vagrantfile_dir, "config.yml")

unless File.exist?(config_file)
  raise "Critical error: 'config.yml' does not exist in: #{config_file}"
end
lab_config = YAML.load_file(config_file)

# Plugin management: vagrant-disksize is only required on VirtualBox
installed_plugins = `vagrant plugin list`
required_plugins = ["vagrant-reload", "vagrant-scp"]
required_plugins << "vagrant-disksize" if active_provider == "virtualbox"

plugins_to_install = required_plugins.select { |plugin| !installed_plugins.include?(plugin) }
unless plugins_to_install.empty?
  plugins_to_install.each do |plugin|
    puts "Plugin '#{plugin}' is not installed. Installing now..."
    system("vagrant plugin install #{plugin}")
  end
  puts "All missing plugins installed. Re-running command..."
  exec("vagrant #{ARGV.join(' ')}")
end

# Check repository credentials and inject Basic Auth into Vagrant's curl downloader
repo_user = ENV['REPO_USER']
repo_pass = ENV['REPO_PASS']
repo_host = ENV['REPO_HOST'] || lab_config.dig('settings', 'repo_auth_host')

if !repo_user.to_s.empty? && !repo_pass.to_s.empty? && !repo_host.to_s.empty?
  require "vagrant/util/downloader"
  Vagrant::Util::Downloader.class_eval do
    alias_method :orig_execute_curl, :execute_curl unless method_defined?(:orig_execute_curl)
    define_method(:execute_curl) do |options, subprocess_options, &data_proc|
      if @source.to_s.include?(repo_host)
        options = ["--user", "#{repo_user}:#{repo_pass}"] + options
      end
      orig_execute_curl(options, subprocess_options, &data_proc)
    end
  end
end

# Check Windows Administrator privileges before running Hyper-V commands
if Gem.win_platform? && active_provider == "hyperv"
  is_admin = system("powershell", "-NoProfile", "-Command", "exit ([int](-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)))")
  unless is_admin
    raise "Critical error: Hyper-V management requires an Administrator terminal. Please restart your terminal as Administrator."
  end
end

# On Windows + Hyper-V, ensure required internal switches exist and configure host IP
if Gem.win_platform? && active_provider == "hyperv"
  lab_config['machines'].each do |m|
    (m['networks'] || []).each do |net|
      net_name = net['net_name']
      next if net_name.to_s.empty?

      # Derive host gateway/interface IP (e.g. "192.168.60.10" -> "192.168.60.1")
      host_ip = net['ip'].sub(/\.\d+$/, '.1')

      ps_check = <<-PS
        if (-not (Get-VMSwitch -Name '#{net_name}' -ErrorAction SilentlyContinue)) {
          New-VMSwitch -Name '#{net_name}' -SwitchType Internal | Out-Null
          Start-Sleep -Seconds 2
        }
        $iface = "vEthernet (#{net_name})"
        if (-not (Get-NetIPAddress -InterfaceAlias $iface -IPAddress '#{host_ip}' -ErrorAction SilentlyContinue)) {
          New-NetIPAddress -InterfaceAlias $iface -IPAddress '#{host_ip}' -PrefixLength 24 -ErrorAction SilentlyContinue | Out-Null
        }
        Set-NetConnectionProfile -InterfaceAlias $iface -NetworkCategory Private -ErrorAction SilentlyContinue
      PS
      system("powershell", "-NoProfile", "-Command", ps_check)
    end
  end
end

Vagrant.configure("2") do |config|
  settings  = lab_config['settings']
  fqdn_base = settings['host_fqdn_base']
  disk_size = settings['primary_disk_size']

  lab_config['machines'].each do |machine|
    config.vm.define machine['name'] do |node|
      node.ssh.forward_agent = true
      node.ssh.insert_key    = false
      node.vm.hostname       = "#{machine['hostname']}.#{fqdn_base}"
      node.vm.synced_folder '.', '/vagrant', disabled: true

      # Per-machine box and repository configuration (supports both custom box_url and official box_server_url)
      node.vm.box            = machine['box']
      node.vm.box_url        = machine['box_url'] if machine['box_url'] && !machine['box_url'].empty?
      node.vm.box_server_url = machine['box_server_url'] if machine['box_server_url'] && !machine['box_server_url'].empty?

      if !machine['box_url'].to_s.strip.empty? && (repo_user.to_s.empty? || repo_pass.to_s.empty?)
        node.trigger.before [:up] do |trigger|
          trigger.name = "Check repository credentials"
          trigger.info = "WARNING: 'box_url' is configured for #{machine['name']} but REPO_USER or REPO_PASS are not set."
        end
      end

      # --- VIRTUALBOX CONFIGURATION (Linux) ---
      node.vm.provider "virtualbox" do |vb|
        vb.name   = machine['name']
        vb.memory = machine['memory']
        vb.cpus   = machine['cpus']
        vb.customize ["modifyvm", :id, "--vram", "16"]
        vb.customize ["modifyvm", :id, "--audio", "none"]
      end

      if active_provider == "virtualbox"
        node.disksize.size = disk_size

        if machine['has_public']
          node.vm.network "public_network", type: "dhcp"
        end

        if machine['networks']
          machine['networks'].each do |net|
            node.vm.network "private_network", ip: net['ip'], virtualbox__intnet: net['net_name']
          end
        end

        if machine['forwarded_ports']
          machine['forwarded_ports'].each do |port|
            port_opts = {
              guest: port['guest'],
              host: port['host'],
              auto_correct: true
            }
            port_opts[:protocol] = port['protocol'] if port['protocol']
            port_opts[:host_ip]  = port['host_ip']  if port['host_ip']
            node.vm.network "forwarded_port", **port_opts
          end
        end
      end

      # --- HYPER-V CONFIGURATION (Native Windows) ---
      node.vm.provider "hyperv" do |hv|
        hv.vmname = machine['name']
        hv.memory = machine['memory']
        hv.cpus   = machine['cpus']
        hv.enable_virtualization_extensions = true
        hv.linked_clone = false
      end

      if active_provider == "hyperv"
        require 'digest'

        # Attach to "Default Switch" ONLY if VM does not exist yet
        vm_exists = system("powershell", "-NoProfile", "-Command", "if (Get-VM -Name '#{machine['name']}' -ErrorAction SilentlyContinue) { exit 0 } else { exit 1 }")
        unless vm_exists
          node.vm.network "public_network", bridge: "Default Switch"
        end

        # Generate deterministic Hyper-V static MACs (00:15:5D:xx:xx:xx) per VM + Network
        nic_configs = (machine['networks'] || []).map do |net|
          hex = Digest::MD5.hexdigest("#{machine['name']}-#{net['net_name']}")[0, 6].upcase
          {
            net_name: net['net_name'],
            ip:       net['ip'],
            mac_hv:   "00155D#{hex}",
            mac_lnx:  "00:15:5d:#{hex[0..1]}:#{hex[2..3]}:#{hex[4..5]}".downcase
          }
        end

        # After VM import and before start: resize VHDX disk and attach secondary internal NICs with static MACs
        node.trigger.before :"VagrantPlugins::HyperV::Action::StartInstance" do |trigger|
          trigger.name = "Configure Hyper-V Disk and Private NICs"
          trigger.ruby do |env, m|
            vm_name = machine['name']
            nic_ps_list = nic_configs.map { |c| "@{Net='#{c[:net_name]}'; Mac='#{c[:mac_hv]}'}" }.join(", ")

            ps_setup = <<-PS
              $vm = Get-VM -Name '#{vm_name}' -ErrorAction SilentlyContinue
              if ($vm) {
                $targetBytes = [int64]('#{disk_size}'.Replace('GB','')) * 1GB
                $vhdPath = ($vm | Get-VMHardDiskDrive | Select-Object -First 1).Path
                if ($vhdPath -and (Test-Path $vhdPath)) {
                  $vhd = Get-VHD -Path $vhdPath
                  if ($vhd.Size -lt $targetBytes) {
                    Resize-VHD -Path $vhdPath -SizeBytes $targetBytes
                  }
                }

                # Self-healing: remove duplicate NICs from Default Switch if any
                $defaultNics = $vm | Get-VMNetworkAdapter | Where-Object { $_.SwitchName -eq 'Default Switch' }
                if ($defaultNics.Count -gt 1) {
                  $defaultNics | Select-Object -Skip 1 | Remove-VMNetworkAdapter
                }

                $desiredNics = @(#{nic_ps_list})
                foreach ($item in $desiredNics) {
                  $net = $item.Net
                  $mac = $item.Mac
                  $existing = $vm | Get-VMNetworkAdapter | Where-Object { $_.SwitchName -eq $net }
                  if (-not $existing) {
                    Add-VMNetworkAdapter -VMName '#{vm_name}' -SwitchName $net -Name $net -StaticMacAddress $mac
                  } else {
                    if ($existing.Count -gt 1) {
                      $existing | Select-Object -Skip 1 | Remove-VMNetworkAdapter
                    }
                    $nic = $existing | Select-Object -First 1
                    if ($nic.MacAddress -ne $mac) {
                      Set-VMNetworkAdapter -VMNetworkAdapter $nic -StaticMacAddress $mac
                    }
                  }
                }
              }
            PS
            system("powershell", "-NoProfile", "-Command", ps_setup)
          end
        end

        # Configure static IP inside Linux guest (supports NetworkManager/nmcli AND Netplan)
        unless nic_configs.empty?
          payload = nic_configs.map { |c| "#{c[:net_name]}|#{c[:mac_lnx]}|#{c[:ip]}" }.join(";")
          node.vm.provision "shell", args: [payload], inline: <<-SHELL
            IFS=';' read -ra ENTRIES <<< "$1"
            IDX=1
            for ENTRY in "${ENTRIES[@]}"; do
              [ -z "$ENTRY" ] && continue
              NET_NAME="${ENTRY%%|*}"
              REST="${ENTRY#*|}"
              TARGET_MAC="${REST%%|*}"
              PRIV_IP="${REST#*|}"
              CON_NAME="priv-net-${IDX}"

              PRIV_IFACE=$(ip -o link | awk -v mac="$TARGET_MAC" 'tolower($0) ~ mac {gsub(":", "", $2); print $2}' | head -n1)
              if [ -z "$PRIV_IFACE" ]; then
                echo "ERROR: Interface with MAC $TARGET_MAC not found for network $NET_NAME" >&2
                exit 1
              fi

              if command -v nmcli &>/dev/null; then
                sudo nmcli con delete "$CON_NAME" &>/dev/null || true
                sudo nmcli con add type ethernet con-name "$CON_NAME" ifname "$PRIV_IFACE" ipv4.addresses "${PRIV_IP}/24" ipv4.method manual autoconnect yes
                sudo nmcli con up "$CON_NAME"
              elif command -v netplan &>/dev/null; then
                NETPLAN_FILE="/etc/netplan/60-vagrant-${CON_NAME}.yaml"
                sudo bash -c "cat > '$NETPLAN_FILE'" <<EOF
network:
  version: 2
  ethernets:
    ${PRIV_IFACE}:
      dhcp4: no
      addresses:
        - ${PRIV_IP}/24
EOF
                sudo chmod 600 "$NETPLAN_FILE"
                sudo netplan apply
              else
                echo "ERROR: Neither nmcli nor netplan found on guest OS." >&2
                exit 1
              fi

              IDX=$((IDX + 1))
            done
          SHELL
        end
      end

      # --- COMMON PROVISIONING (LVM/XFS Disk Growth & Static Routes) ---
      route_script = ""
      if machine['static_route']
        r = machine['static_route']
        route_script = <<-BASH
          sudo ip route add #{r['dest']} via #{r['via']} dev #{r['iface']} || true
          NM_CONN_FILE=$(sudo grep -l "interface-name=#{r['iface']}" /etc/NetworkManager/system-connections/* | head -n1)
          if [ ! -z "$NM_CONN_FILE" ]; then
            sudo sed -i '/\\[route\\]/,$d' "$NM_CONN_FILE"
            sudo bash -c "cat >> '$NM_CONN_FILE'" << 'EOF'

[route]
destname=#{r['dest']}
next-hop=#{r['via']}
EOF
            sudo chmod 600 "$NM_CONN_FILE"
            sudo nmcli connection load "$NM_CONN_FILE"
          fi
        BASH
      end

      node.vm.provision "shell", inline: <<-SHELL
        # Install growpart using the available package manager
        if command -v dnf &>/dev/null; then
          sudo dnf install -y cloud-utils-growpart
        elif command -v apt-get &>/dev/null; then
          sudo apt-get update -qq && sudo apt-get install -y -qq cloud-guest-utils
        fi

        # Grow root partition (works for both standard partitions and LVM PVs)
        ROOT_SRC=$(findmnt -n -o SOURCE /)
        if [[ "$ROOT_SRC" == /dev/mapper/* ]]; then
          VG_NAME=$(lvs --noheadings -o vg_name "$ROOT_SRC" | tr -d ' ')
          PV_DEV=$(pvs --noheadings -o pv_name -S "vg_name=$VG_NAME" | tr -d ' ' | head -n1)
          TARGET_DEV=$(echo "$PV_DEV" | sed 's/[0-9]*$//')
          PART_NUM=$(echo "$PV_DEV" | grep -o '[0-9]*$')
          [ -n "$TARGET_DEV" ] && [ -n "$PART_NUM" ] && sudo growpart "$TARGET_DEV" "$PART_NUM" || true
          sudo pvresize "$PV_DEV" || true
          sudo lvextend -l +100%FREE "$ROOT_SRC" || true
        else
          TARGET_DEV=$(echo "$ROOT_SRC" | sed 's/[0-9]*$//')
          PART_NUM=$(echo "$ROOT_SRC" | grep -o '[0-9]*$')
          [ -n "$TARGET_DEV" ] && [ -n "$PART_NUM" ] && sudo growpart "$TARGET_DEV" "$PART_NUM" || true
        fi

        # Expand filesystem based on its actual type (XFS vs ext4)
        FS_TYPE=$(findmnt -n -o FSTYPE /)
        if [ "$FS_TYPE" = "xfs" ]; then
          sudo xfs_growfs /
        elif [ "$FS_TYPE" = "ext4" ]; then
          sudo resize2fs "$ROOT_SRC"
        fi

        #{route_script}
        sudo systemctl restart sshd || sudo systemctl restart ssh || true
      SHELL

      # --- INIT SCRIPTS ---
      if machine['init']
        machine['init'].each do |item|
          script_name = item.is_a?(Hash) ? item['script'] : item
          script_path = File.join(vagrantfile_dir, "resources", machine['name'], "init", script_name)
          unless File.exist?(script_path)
            raise "CRITICAL: missing init script in #{script_path}"
          end
          if item.is_a?(Hash)
            node.vm.provision "shell", path: script_path, env: item['env']
          else
            node.vm.provision "shell", path: script_path
          end
        end
      end

      # --- FILE COPY ---
      if machine['files']
        machine['files'].each_with_index do |file_cfg, idx|
          src_path = File.join(vagrantfile_dir, "resources", machine['name'], "files", file_cfg['source'])
          unless File.exist?(src_path)
            raise "Critical error: Missing source file in #{src_path}"
          end

          dest_dir = file_cfg['dest']
          filename = File.basename(file_cfg['source'])
          tmp_dest = "/tmp/vagrant_copy_#{idx}_#{filename}"

          chmod_cmd = file_cfg['mode'] ? "sudo chmod #{file_cfg['mode']} \"#{dest_dir}/#{filename}\"" : ""
          chown_cmd = file_cfg['owner'] ? "sudo chown #{file_cfg['owner']} \"#{dest_dir}/#{filename}\"" : ""

          node.vm.provision "file", source: src_path, destination: tmp_dest
          node.vm.provision "shell", inline: <<-SHELL
            sudo mkdir -p "#{dest_dir}"
            sudo mv "#{tmp_dest}" "#{dest_dir}/#{filename}"
            #{chmod_cmd}
            #{chown_cmd}
          SHELL
        end
      end

      # --- ANSIBLE SSH CONFIG TRIGGERS (Thread-Safe & Portable) ---
      node.trigger.after [:up, :reload] do |trigger|
        trigger.name = "Export SSH config for Ansible"
        trigger.ruby do |env, m|
          ssh_config_path = File.join(vagrantfile_dir, ".vagrant", "ssh.config")
          FileUtils.mkdir_p(File.dirname(ssh_config_path))
          info = m.ssh_info

          has_static_ip = machine['networks'] && !machine['networks'].empty?
          target_host   = has_static_ip ? machine['networks'].first['ip'] : info[:host]
          target_port   = has_static_ip ? 22 : info[:port]

          key_path = info[:private_key_path].first.to_s
          if Gem.win_platform?
            key_path = key_path.sub(/^([A-Za-z]):\//) { "/mnt/#{$1.downcase}/" }
          end

          vm_cfg = <<~SSH
            Host #{m.name}
              HostName #{target_host}
              User #{info[:username]}
              Port #{target_port}
              UserKnownHostsFile /dev/null
              StrictHostKeyChecking no
              PasswordAuthentication no
              IdentityFile #{key_path}
              IdentitiesOnly yes
              LogLevel ERROR
              ForwardAgent yes
          SSH

          File.open(ssh_config_path, File::RDWR | File::CREAT, 0644) do |f|
            f.flock(File::LOCK_EX)
            existing = f.read
            cleaned  = existing.gsub(/^Host #{Regexp.escape(m.name)}\b.*?(?=^Host |\z)/m, "")
            content  = (cleaned.strip + "\n\n" + vm_cfg.strip + "\n").lstrip
            f.rewind
            f.write(content)
            f.flush
            f.truncate(f.pos)
          end
        end
      end

      node.trigger.after [:destroy] do |trigger|
        trigger.name = "Remove SSH config for Ansible"
        trigger.ruby do |env, m|
          ssh_config_path = File.join(vagrantfile_dir, ".vagrant", "ssh.config")
          if File.exist?(ssh_config_path)
            File.open(ssh_config_path, File::RDWR, 0644) do |f|
              f.flock(File::LOCK_EX)
              cleaned = f.read.gsub(/^Host #{Regexp.escape(m.name)}\b.*?(?=^Host |\z)/m, "")
              content = cleaned.strip.empty? ? "" : cleaned.strip + "\n"
              f.rewind
              f.write(content)
              f.flush
              f.truncate(f.pos)
            end
          end
        end
      end
    end
  end
end
