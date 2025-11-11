#!/usr/bin/env bash
# deploy_camhack.sh
# Copies current directory to /var/www/html/camhack, starts Apache, and prints the URL.
# Usage: sudo ./deploy_camhack.sh

set -euo pipefail

SRC_DIR="$(pwd)"
DEST_DIR="/var/www/html/camhack"

echo "Source: $SRC_DIR"
echo "Destination: $DEST_DIR"

# Create destination (with parent dirs) and copy files
echo "Creating destination directory (if needed) and syncing files..."
mkdir -p "$DEST_DIR"
# Use rsync if available (preserves perms, excludes nothing), otherwise fallback to cp -a
if command -v rsync >/dev/null 2>&1; then
  rsync -a --delete "$SRC_DIR"/ "$DEST_DIR"/
else
  # cp -a will copy recursively and preserve attributes
  cp -a "$SRC_DIR"/. "$DEST_DIR"/
fi
echo "Files copied."

# Determine web server user (common options) so we can set ownership
APACHE_USER=""
if id www-data >/dev/null 2>&1; then
  APACHE_USER="www-data"
elif id apache >/dev/null 2>&1; then
  APACHE_USER="apache"
elif id http >/dev/null 2>&1; then
  APACHE_USER="http"
fi

if [ -n "$APACHE_USER" ]; then
  echo "Setting ownership to $APACHE_USER:$APACHE_USER for $DEST_DIR"
  chown -R "$APACHE_USER":"$APACHE_USER" "$DEST_DIR" || true
else
  echo "No common apache user found (www-data/apache/http). Skipping chown."
fi

# Try to find the apache service name
APACHE_SERVICE=""
# Common unit/service names
for svc in apache2 httpd httpd.service apache2.service; do
  if systemctl list-unit-files --type=service 2>/dev/null | grep -qi "^${svc}\b"; then
    APACHE_SERVICE="$svc"
    break
  fi
  # also check if the service exists (some systems show 'httpd' without .service)
  if systemctl status "$svc" >/dev/null 2>&1; then
    APACHE_SERVICE="$svc"
    break
  fi
done

# If systemctl didn't work or didn't find, fallback to checking existence of init scripts
if [ -z "$APACHE_SERVICE" ]; then
  if [ -x /etc/init.d/apache2 ]; then
    APACHE_SERVICE="/etc/init.d/apache2"
  elif [ -x /etc/init.d/httpd ]; then
    APACHE_SERVICE="/etc/init.d/httpd"
  fi
fi

# Start or restart apache
if [ -n "$APACHE_SERVICE" ]; then
  echo "Attempting to start/restart Apache using: $APACHE_SERVICE"
  if command -v systemctl >/dev/null 2>&1; then
    # use systemctl to enable & restart
    systemctl enable "$APACHE_SERVICE" 2>/dev/null || true
    systemctl restart "$APACHE_SERVICE"
  else
    # fallback to service or init script
    if command -v service >/dev/null 2>&1; then
      service "$APACHE_SERVICE" restart || service "$APACHE_SERVICE" start || true
    else
      "$APACHE_SERVICE" restart || "$APACHE_SERVICE" start || true
    fi
  fi
  echo "Apache restart command executed."
else
  echo "Could not detect apache service name (apache2/httpd). Please start Apache manually."
fi

# Try to determine an IP address to build the URL. Try multiple strategies.
USER_IP=""

# 1) try hostname -I (local network)
if command -v hostname >/dev/null 2>&1; then
  ip_candidate="$(hostname -I 2>/dev/null || true)"
  if [ -n "$ip_candidate" ]; then
    # take the first address
    USER_IP="$(echo "$ip_candidate" | awk '{print $1}')"
  fi
fi

# 2) if still empty, try ip route get (works on many systems)
if [ -z "$USER_IP" ] && command -v ip >/dev/null 2>&1; then
  ip_candidate="$(ip route get 1.1.1.1 2>/dev/null | awk '/src/ {for(i=1;i<NF;i++) if($i=="src") print $(i+1)}')"
  if [ -n "$ip_candidate" ]; then
    USER_IP="$ip_candidate"
  fi
fi

# 3) try curl to external service (if network available)
if [ -z "$USER_IP" ] && command -v curl >/dev/null 2>&1; then
  USER_IP="$(curl -s https://ipinfo.io/ip || true)"
fi

# 4) try dig (if installed)
if [ -z "$USER_IP" ] && command -v dig >/dev/null 2>&1; then
  USER_IP="$(dig +short myip.opendns.com @resolver1.opendns.com || true)"
fi

# fallback to localhost
if [ -z "$USER_IP" ]; then
  USER_IP="127.0.0.1"
fi

# Final URL (assume http; if you run HTTPS adjust accordingly)
URL="http://${USER_IP}/camhack/index.php"

echo
echo "=========================================="
echo "Deployment finished."
echo "Open this URL in your browser (from a machine that can reach the server):"
echo "  $URL"
echo "=========================================="
