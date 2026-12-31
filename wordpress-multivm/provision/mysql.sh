#!/usr/bin/env bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
password_file=/home/vagrant/.wordpress-db-password
sql_backup=/home/vagrant/.wordpress-db.sql
[[ -s "$password_file" ]] || { echo 'Database password upload is missing.' >&2; exit 1; }
chmod 600 "$password_file"
[[ ! -f "$sql_backup" ]] || chmod 600 "$sql_backup"
db_password="$(<"$password_file")"
[[ "$db_password" =~ ^[0-9a-f]{48}$ ]] || { echo 'Unexpected database password format; value withheld.' >&2; exit 1; }
apt-get update
apt-get install -y mysql-server ufw
systemctl enable --now mysql
# Preserve existing data and the localhost account.
mysql <<SQL
CREATE DATABASE IF NOT EXISTS wp_devops CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS 'wp_blog'@'192.168.56.10' IDENTIFIED BY '${db_password}';
ALTER USER 'wp_blog'@'192.168.56.10' IDENTIFIED BY '${db_password}';
GRANT ALL PRIVILEGES ON wp_devops.* TO 'wp_blog'@'192.168.56.10';
SQL
table_count="$(mysql -Nse "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='wp_devops';")"
# Import only into an empty database; never overwrite existing tables.
if [[ "$table_count" == 0 ]]; then
  [[ -s "$sql_backup" ]] || { echo 'Empty database and no SQL backup uploaded.' >&2; exit 1; }
  mysql wp_devops < "$sql_backup"
fi
ufw allow 22/tcp
ufw insert 1 allow in proto tcp from 192.168.56.10 to 192.168.56.11 port 3306
ufw insert 2 deny in proto tcp from any to 192.168.56.11 port 3306
ufw --force enable
mysql_config=/etc/mysql/mysql.conf.d/mysqld.cnf
if grep -Eq '^[[:space:]]*bind-address[[:space:]]*=' "$mysql_config"; then
  sed -i -E 's/^[[:space:]]*bind-address[[:space:]]*=.*/bind-address = 192.168.56.11/' "$mysql_config"
else
  printf '\n[mysqld]\nbind-address = 192.168.56.11\n' >> "$mysql_config"
fi
systemctl restart mysql
systemctl is-active --quiet mysql
[[ "$(mysql -Nse 'SELECT @@bind_address;')" == 192.168.56.11 ]] || { echo 'MySQL bind-address was overridden by another configuration.' >&2; exit 1; }
rm -f -- "$password_file" "$sql_backup"
unset db_password
echo 'MySQL ready at 192.168.56.11; wp_devops preserved; WordPress access configured.'
