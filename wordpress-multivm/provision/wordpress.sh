#!/usr/bin/env bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
web_root=/var/www/wordpress
password_file=/home/vagrant/.wordpress-db-password
archive=/home/vagrant/.wordpress-files.tar.gz
[[ -s "$password_file" ]] || { echo 'Database password upload is missing.' >&2; exit 1; }
chmod 600 "$password_file"
[[ ! -f "$archive" ]] || chmod 600 "$archive"
db_password="$(<"$password_file")"
[[ "$db_password" =~ ^[0-9a-f]{48}$ ]] || { echo 'Unexpected password format; value withheld.' >&2; exit 1; }
apt-get update
apt-get install -y apache2 libapache2-mod-php php php-cli php-mysql php-curl php-gd php-mbstring php-xml php-zip php-intl curl ca-certificates ufw
work_dir="$(mktemp -d)"
trap 'rm -rf -- "$work_dir"' EXIT
if [[ ! -f "$web_root/wp-settings.php" ]]; then
  [[ ! -e "$web_root" ]] || { echo 'Unexpected existing web directory; refusing to overwrite.' >&2; exit 1; }
  [[ -s "$archive" ]] || { echo 'WordPress archive upload is missing.' >&2; exit 1; }
  tar -xzf "$archive" -C "$work_dir" --no-same-owner
  [[ -f "$work_dir/html/wp-settings.php" ]] || { echo 'Expected html/ WordPress files in archive.' >&2; exit 1; }
  mv "$work_dir/html" "$web_root"
fi
if [[ ! -x /usr/local/bin/wp ]]; then
  curl -fsSL --retry 3 https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar -o "$work_dir/wp"
  php "$work_dir/wp" --info > /dev/null
  install -m 755 "$work_dir/wp" /usr/local/bin/wp
fi
chown -R www-data:www-data "$web_root"
find "$web_root" -type d -exec chmod 755 {} +
find "$web_root" -type f -exec chmod 644 {} +
chmod 640 "$web_root/wp-config.php"
wp_blog() {
  sudo -u www-data /usr/local/bin/wp --path="$web_root" --skip-plugins --skip-themes "$@"
}
wp_blog config set DB_NAME wp_devops --type=constant --quiet
wp_blog config set DB_USER wp_blog --type=constant --quiet
wp_blog config set DB_PASSWORD "$db_password" --type=constant --quiet
wp_blog config set DB_HOST 192.168.56.11 --type=constant --quiet
unset db_password
connected=false
for attempt in {1..30}; do
  if php -r '
    $password = trim(file_get_contents("/home/vagrant/.wordpress-db-password"));
    try { new PDO("mysql:host=192.168.56.11;dbname=wp_devops", "wp_blog", $password); }
    catch (Throwable $e) { exit(1); }
  ' > /dev/null 2>&1; then
    connected=true
    break
  fi
  sleep 2
done
[[ "$connected" == true ]] || { echo 'WordPress cannot connect to MySQL at 192.168.56.11:3306.' >&2; exit 1; }
new_url=http://192.168.56.10
old_home="$(wp_blog option get home)"
old_site="$(wp_blog option get siteurl)"
for old_url in "$old_site" "$old_home"; do
  if [[ "$old_url" =~ ^https?:// ]] && [[ "$old_url" != "$new_url" ]]; then
    wp_blog search-replace "$old_url" "$new_url" --all-tables-with-prefix --skip-columns=guid --quiet
  fi
done
wp_blog option update home "$new_url" --quiet
wp_blog option update siteurl "$new_url" --quiet
for setting in WP_HOME WP_SITEURL; do
  if wp_blog config has "$setting" --type=constant; then
    wp_blog config set "$setting" "$new_url" --type=constant --quiet
  fi
done
wp_blog config set FORCE_SSL_ADMIN false --raw --type=constant --quiet
wp_blog core update-db --quiet
chmod 640 "$web_root/wp-config.php"
cat > /etc/apache2/sites-available/wordpress.conf <<'APACHE'
<VirtualHost *:80>
    ServerName 192.168.56.10
    DocumentRoot /var/www/wordpress
    DirectoryIndex index.php
    <Directory /var/www/wordpress>
        Options FollowSymLinks
        AllowOverride All
        Require all granted
    </Directory>
    ErrorLog ${APACHE_LOG_DIR}/wordpress-error.log
    CustomLog ${APACHE_LOG_DIR}/wordpress-access.log combined
</VirtualHost>
APACHE
printf 'ServerName 192.168.56.10\n' > /etc/apache2/conf-available/servername.conf
a2enconf servername
a2enmod rewrite
a2dissite 000-default.conf
a2ensite wordpress.conf
wp_blog rewrite flush --hard --quiet
ufw allow 22/tcp
ufw allow 80/tcp
ufw --force enable
apache2ctl configtest
systemctl enable apache2
systemctl restart apache2
curl -fsS -o /dev/null http://127.0.0.1/
rm -f -- "$password_file" "$archive"
echo 'Your existing blog is ready at http://192.168.56.10'
