project_root = File.expand_path(__dir__)
backup_root = File.expand_path("~/.local/share/wordpress-lab-backups")
latest_backup = lambda do |pattern|
  Dir.glob(File.join(backup_root, pattern)).select { |p| File.file?(p) && File.size(p) > 0 }.max_by { |p| File.mtime(p) }
end
blog_archive = ENV["WORDPRESS_ARCHIVE"] || latest_backup.call("wordpress-files.*.tar.gz")
database_backup = ENV["WORDPRESS_SQL_BACKUP"] || latest_backup.call("wp_devops.*.sql")
password_file = File.expand_path("~/.config/wordpress-multivm/db-password")
Vagrant.configure("2") do |config|
  config.vm.box = "bento/ubuntu-26.04"
  config.vm.box_version = "202606.01.0"
  config.vm.box_check_update = false
  config.vm.synced_folder ".", "/vagrant", disabled: true
  config.vm.provision "file", source: password_file, destination: "/home/vagrant/.wordpress-db-password"
  # Preserve the existing VM identity and database.
  config.vm.define "default", primary: true do |db|
    db.vm.hostname = "mysql"
    db.vm.network "private_network", ip: "192.168.56.11"
    db.vm.provider "virtualbox" do |vb|
      vb.memory = 2048
      vb.cpus = 1
    end
    if database_backup
      db.vm.provision "file", source: database_backup, destination: "/home/vagrant/.wordpress-db.sql"
    end
    db.vm.provision "shell", path: File.join(project_root, "wordpress-multivm/provision/mysql.sh")
  end
  config.vm.define "wordpress" do |web|
    web.vm.hostname = "wordpress"
    web.vm.network "private_network", ip: "192.168.56.10"
    web.vm.provider "virtualbox" do |vb|
      vb.memory = 1536
      vb.cpus = 1
    end
    if blog_archive
      web.vm.provision "file", source: blog_archive, destination: "/home/vagrant/.wordpress-files.tar.gz"
    end
    web.vm.provision "shell", path: File.join(project_root, "wordpress-multivm/provision/wordpress.sh")
  end
end
