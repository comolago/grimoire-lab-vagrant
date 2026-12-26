# -*- mode: ruby -*-
# vi: set ft=ruby :

require 'yaml'
require 'fileutils'

vagrantfile_dir = File.dirname(File.expand_path(__FILE__))
config_file = File.join(vagrantfile_dir, "config.yml")

unless File.exist?(config_file)
  raise "Critical error: 'config.yml' does not exist in: #{config_file}"
end
lab_config = YAML.load_file(config_file)

# Plugin management (VirtualBox only)
installed_plugins = `vagrant plugin list`
required_plugins = ["vagrant-disksize", "vagrant-reload", "vagrant-scp"]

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

if !repo_user.to_s.empty? && !repo_pass.to_s.empty?
  require "vagrant/util/downloader"
  module Vagrant
    module Util
      class Downloader
        alias_method :orig_execute_curl, :execute_curl unless method_defined?(:orig_execute_curl)
        def execute_curl(options, subprocess_options, &data_proc)
          if @source.to_s.include?("repo.carcano.ch")
            options = ["--user", "#{ENV['REPO_USER']}:#{ENV['REPO_PASS']}"] + options
          end
          orig_execute_curl(options, subprocess_options, &data_proc)
        end
      end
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

      # --- VIRTUALBOX CONFIGURATION ---
      node.disksize.size = disk_size

      node.vm.provider "virtualbox" do |vb|
        vb.name   = machine['name']
        vb.memory = machine['memory']
        vb.cpus   = machine['cpus']
        vb.customize ["modifyvm", :id, "--vram", "16"]
        vb.customize ["modifyvm", :id, "--audio", "none"]
      end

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

      # --- PROVISIONING (LVM/XFS Disk Growth & Static Routes) ---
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
    end
  end
end
