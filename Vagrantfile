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
        # Attach to "Default Switch" ONLY if VM does not exist yet
        vm_exists = system("powershell", "-NoProfile", "-Command", "if (Get-VM -Name '#{machine['name']}' -ErrorAction SilentlyContinue) { exit 0 } else { exit 1 }")
        unless vm_exists
          node.vm.network "public_network", bridge: "Default Switch"
        end

        # After VM import and before start: resize VHDX disk and attach secondary internal NIC
        node.trigger.before :"VagrantPlugins::HyperV::Action::StartInstance" do |trigger|
          trigger.name = "Configure Hyper-V Disk and Private NIC"
          trigger.ruby do |env, m|
            vm_name = machine['name']
            net_names = (machine['networks'] || []).map { |n| n['net_name'] }.join(",")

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
                $nets = '#{net_names}'.Split(',') | Where-Object { $_ -ne '' }
                foreach ($net in $nets) {
                  $existing = $vm | Get-VMNetworkAdapter | Where-Object { $_.SwitchName -eq $net }
                  if (-not $existing) {
                    Add-VMNetworkAdapter -VMName '#{vm_name}' -SwitchName $net -Name $net
                  } elseif ($existing.Count -gt 1) {
                    $existing | Select-Object -Skip 1 | Remove-VMNetworkAdapter
                  }
                }
              }
            PS
            system("powershell", "-NoProfile", "-Command", ps_setup)
          end
        end

        # Configure static IP inside AlmaLinux strictly on eth1
        if machine['networks'] && !machine['networks'].empty?
          priv_ip = machine['networks'].first['ip']
          node.vm.provision "shell", inline: <<-SHELL
            if ip link show eth1 &>/dev/null; then
              nmcli con delete "priv-net" &>/dev/null || true
              nmcli con add type ethernet con-name "priv-net" ifname "eth1" ipv4.addresses "#{priv_ip}/24" ipv4.method manual autoconnect yes
              nmcli con up "priv-net"
            fi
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
        sudo dnf install -y cloud-utils-growpart
        TARGET_DEV=$(lsblk -l | grep 'part /$' | awk '{print "/dev/"$1}' | sed 's/[0-9]*//g' | head -n1)
        PART_NUM=$(lsblk -l | grep 'part /$' | awk '{print $1}' | grep -o '[0-9]*$' | head -n1)
        if [ ! -z "$TARGET_DEV" ] && [ ! -z "$PART_NUM" ]; then
          sudo growpart $TARGET_DEV $PART_NUM || true
        fi
        if vgs vg_main &>/dev/null; then
          sudo lvresize -l+100%FREE /dev/vg_main/lv_root
          sudo xfs_growfs /
        fi
        #{route_script}
        sudo systemctl restart sshd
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

      # --- ANSIBLE SSH CONFIG TRIGGERS (Portable Project-Local) ---
      node.trigger.after [:up, :reload] do |trigger|
        trigger.name = "Export SSH config for Ansible"
        trigger.ruby do |env, m|
          ssh_config_path = File.join(vagrantfile_dir, ".vagrant", "ssh.config")
          FileUtils.mkdir_p(File.dirname(ssh_config_path))
          info = m.ssh_info

          # Prefer static private IP if defined (bypasses Hyper-V Default Switch isolation from WSL2)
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
          existing = File.exist?(ssh_config_path) ? File.read(ssh_config_path) : ""
          cleaned = existing.gsub(/^Host #{Regexp.escape(m.name)}\b.*?(?=^Host |\z)/m, "")
          File.binwrite(ssh_config_path, (cleaned.strip + "\n\n" + vm_cfg.strip + "\n").lstrip)
        end
      end

      node.trigger.after [:destroy] do |trigger|
        trigger.name = "Remove SSH config for Ansible"
        trigger.ruby do |env, m|
          ssh_config_path = File.join(vagrantfile_dir, ".vagrant", "ssh.config")
          if File.exist?(ssh_config_path)
            cleaned = File.read(ssh_config_path).gsub(/^Host #{Regexp.escape(m.name)}\b.*?(?=^Host |\z)/m, "")
            File.binwrite(ssh_config_path, cleaned.strip.empty? ? "" : cleaned.strip + "\n")
          end
        end
      end
    end
  end
end
