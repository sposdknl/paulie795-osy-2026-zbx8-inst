IMAGE_NAME = "bento/debian-13"

Vagrant.configure("2") do |config|
  config.vm.box = IMAGE_NAME
  config.vm.hostname = "debian13-podzimek"
  config.ssh.insert_key = false

  config.vm.network "forwarded_port", guest: 80, host: 8080, host_ip: "127.0.0.1"

  config.vm.provider "virtualbox" do |vb|
    vb.name = "spos-zabbix8-debian13-podzimek"
    vb.memory = 4096
    vb.cpus = 2
  end

  config.vm.provision "file", source: "Zabbix/export/sposdk.cz_hosts.yaml", destination: "/tmp/sposdk.cz_hosts.yaml"
  config.vm.provision "shell", path: "scripts/install-zabbix-server.sh"
  config.vm.provision "shell", path: "scripts/configure-hosts.sh"
end