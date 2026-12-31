#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
trap 'printf "\nSetup stopped at line %s. Share the last error; credentials are not printed.\n" "$LINENO" >&2' ERR
for tool in vagrant openssl curl tar; do
  command -v "$tool" > /dev/null || { printf 'Missing host command: %s\n' "$tool" >&2; exit 1; }
done
secret_dir="$HOME/.config/wordpress-multivm"
mkdir -p "$secret_dir"
chmod 700 "$secret_dir"
if [[ ! -e "$secret_dir/db-password" ]]; then
  (umask 077; openssl rand -hex 24 > "$secret_dir/db-password")
fi
chmod 600 "$secret_dir/db-password"
[[ "$(<"$secret_dir/db-password")" =~ ^[0-9a-f]{48}$ ]] || { echo 'Unexpected password format; value withheld.' >&2; exit 1; }
backup_dir="$HOME/.local/share/wordpress-lab-backups"
latest_file() {
  local candidate latest=''
  for candidate in "$backup_dir"/$1; do
    [[ -s "$candidate" ]] || continue
    if [[ -z "$latest" || "$candidate" -nt "$latest" ]]; then latest="$candidate"; fi
  done
  [[ -n "$latest" ]] || return 1
  printf '%s\n' "$latest"
}
export WORDPRESS_ARCHIVE="${WORDPRESS_ARCHIVE:-$(latest_file 'wordpress-files.*.tar.gz')}"
export WORDPRESS_SQL_BACKUP="${WORDPRESS_SQL_BACKUP:-$(latest_file 'wp_devops.*.sql')}"
[[ -s "$WORDPRESS_ARCHIVE" && -s "$WORDPRESS_SQL_BACKUP" ]] || { echo "Blog backups are missing from $backup_dir." >&2; exit 1; }
tar -tzf "$WORDPRESS_ARCHIVE" > /dev/null
start_machine() {
  local machine="$1" state
  state="$(vagrant status "$machine" --machine-readable | awk -F, '$3 == "state" { print $4; exit }')"
  if [[ "$state" == running ]]; then
    vagrant reload "$machine" --provision
  else
    vagrant up "$machine" --provider=virtualbox --provision
  fi
}
vagrant validate
printf '\n[1/2] Configuring your existing MySQL VM and database...\n'
start_machine default
printf '\n[2/2] Deploying your blog on the WordPress VM...\n'
start_machine wordpress
ready=false
for attempt in {1..30}; do
  if curl --noproxy '*' -fsS --max-time 10 -o /dev/null http://192.168.56.10/; then
    ready=true
    break
  fi
  sleep 2
done
[[ "$ready" == true ]] || { echo 'Provisioning finished, but the host HTTP check failed.' >&2; exit 1; }
vagrant ssh default -c 'sudo systemctl disable --now apache2'
vagrant status
printf '\nBLOG READY: http://192.168.56.10\nYour existing WordPress login is unchanged.\n'
