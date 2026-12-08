#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Lars Zimmermann (larszi)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/new-usemame/Calibre-Web-NextGen

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y \
  build-essential \
  gettext \
  ghostscript \
  imagemagick \
  inotify-tools \
  libasound2t64 \
  libegl1 \
  libgl1 \
  libglx-mesa0 \
  libldap2-dev \
  libmagic1 \
  libnss3 \
  libopengl0 \
  libsasl2-dev \
  libxcb-cursor0 \
  libxcomposite1 \
  libxcursor1 \
  libxdamage1 \
  libxfixes3 \
  libxi6 \
  libxkbcommon0 \
  libxkbfile1 \
  libxrandr2 \
  libxrender1 \
  libxslt1.1 \
  libxtst6 \
  lsof \
  sqlite3 \
  unrar-free \
  xdg-utils \
  xz-utils \
  zip
msg_ok "Installed Dependencies"

NODE_VERSION="22" setup_nodejs
PYTHON_VERSION="3.13" setup_uv

fetch_and_deploy_gh_release "kepubify" "pgaskin/kepubify" "singlefile" "latest" "/usr/bin" "kepubify-linux-$(arch_resolve "64bit" "arm64")"
fetch_and_deploy_gh_release "calibre" "kovidgoyal/calibre" "prebuild" "latest" "/opt/calibre" "calibre-*-$(arch_resolve "x86_64" "arm64").txz"

msg_info "Configuring Calibre"
$STD /opt/calibre/calibre_postinstall
msg_ok "Configured Calibre"

fetch_and_deploy_gh_release "calibre-web-nextgen" "new-usemame/Calibre-Web-NextGen" "tarball" "latest" "/opt/calibre-web-nextgen"

msg_info "Setting up Calibre-Web-NextGen"
$STD uv venv --python 3.13 /opt/calibre-web-nextgen/.venv
$STD uv pip install --python /opt/calibre-web-nextgen/.venv/bin/python -e /opt/calibre-web-nextgen "pyOpenSSL>=24.2.1"
cd /opt/calibre-web-nextgen/frontend || exit
$STD npm ci
$STD npm run build
rm -rf /opt/calibre-web-nextgen/frontend/node_modules
$STD bash /opt/calibre-web-nextgen/scripts/compile_translations.sh
cp /opt/calibre-web-nextgen/root/defaults/policy.xml /etc/ImageMagick-7/policy.xml
cd /opt/calibre-web-nextgen/koreader/plugins || exit
PLUGIN_DIGEST=$(find cwngsync.koplugin -path cwngsync.koplugin/tests -prune -o -type f \( -name "*.lua" -o -name "*.json" \) -print | sort | xargs sha256sum | sha256sum | cut -d' ' -f1)
cat <<EOF >"cwngsync.koplugin/${PLUGIN_DIGEST}.digest"
Plugin files digest: ${PLUGIN_DIGEST}
Build date: $(date)
Files included:
$(find cwngsync.koplugin -path cwngsync.koplugin/tests -prune -o -type f \( -name "*.lua" -o -name "*.json" \) -print | sort)
EOF
$STD zip -r /opt/calibre-web-nextgen/cps/static/koplugin.zip cwngsync.koplugin/ -x 'cwngsync.koplugin/tests/*'
cd /opt/calibre-web-nextgen || exit
rm -rf /opt/calibre-web-nextgen/koreader
chmod +x /opt/calibre-web-nextgen/scripts/services/*.sh
msg_ok "Set up Calibre-Web-NextGen"

msg_info "Configuring Calibre-Web-NextGen"
mkdir -p /opt/calibre-web-nextgen_data/{.cwa_conversion_tmp,metadata_change_logs,cache,.config/calibre-runtime}
mkdir -p /opt/calibre-web-nextgen-library /opt/calibre-web-nextgen-ingest
cat <<EOF >/opt/calibre-web-nextgen_data/client_secrets.json
{}
EOF
cat <<EOF >/opt/calibre-web-nextgen_data/cwng.env
HOME=/opt/calibre-web-nextgen_data
CALIBRE_DBPATH=/opt/calibre-web-nextgen_data
CWA_APP_ROOT=/opt/calibre-web-nextgen
CWA_CALIBRE_LIBRARY_DIR=/opt/calibre-web-nextgen-library
CWA_INGEST_FOLDER=/opt/calibre-web-nextgen-ingest
CWA_TMP_CONVERSION_DIR=/opt/calibre-web-nextgen_data/.cwa_conversion_tmp
CWA_METADATA_CHANGE_LOGS_DIR=/opt/calibre-web-nextgen_data/metadata_change_logs
CACHE_DIR=/opt/calibre-web-nextgen_data/cache
CALIBRE_CONFIG_DIRECTORY=/opt/calibre-web-nextgen_data/.config/calibre-runtime
CWA_PORT_OVERRIDE=8083
CWA_PYTHON=/opt/calibre-web-nextgen/.venv/bin/python
CWA_INSTALLED_VERSION=v$(cat ~/.calibre-web-nextgen)
EOF
set -a
source /opt/calibre-web-nextgen_data/cwng.env
set +a
$STD bash /opt/calibre-web-nextgen/scripts/services/cwa-auto-library.sh
sqlite3 /opt/calibre-web-nextgen_data/app.db "UPDATE settings SET config_kepubifypath=COALESCE(NULLIF(config_kepubifypath,''),'/usr/bin/kepubify'), config_converterpath=COALESCE(NULLIF(config_converterpath,''),'/usr/bin/ebook-convert'), config_binariesdir=COALESCE(NULLIF(config_binariesdir,''),'/usr/bin');"
msg_ok "Configured Calibre-Web-NextGen"

msg_info "Creating Services"
cat <<EOF >/etc/systemd/system/calibre-web-nextgen.service
[Unit]
Description=Calibre-Web-NextGen
After=network.target

[Service]
Type=simple
WorkingDirectory=/opt/calibre-web-nextgen_data
EnvironmentFile=/opt/calibre-web-nextgen_data/cwng.env
Environment=PATH=/opt/calibre-web-nextgen/.venv/bin:/usr/local/bin:/usr/bin:/bin
ExecStartPre=/opt/calibre-web-nextgen/scripts/services/cwa-auto-library.sh
ExecStart=/opt/calibre-web-nextgen/.venv/bin/cps -p /opt/calibre-web-nextgen_data/app.db
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

cat <<EOF >/etc/systemd/system/calibre-web-nextgen-ingest.service
[Unit]
Description=Calibre-Web-NextGen Ingest Watcher
After=calibre-web-nextgen.service
Requires=calibre-web-nextgen.service
PartOf=calibre-web-nextgen.service

[Service]
Type=simple
WorkingDirectory=/opt/calibre-web-nextgen_data
EnvironmentFile=/opt/calibre-web-nextgen_data/cwng.env
Environment=PATH=/opt/calibre-web-nextgen/.venv/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=/opt/calibre-web-nextgen/scripts/services/cwa-ingest-service.sh
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

cat <<EOF >/etc/systemd/system/calibre-web-nextgen-metadata.service
[Unit]
Description=Calibre-Web-NextGen Metadata Change Detector
After=calibre-web-nextgen.service
Requires=calibre-web-nextgen.service
PartOf=calibre-web-nextgen.service

[Service]
Type=simple
WorkingDirectory=/opt/calibre-web-nextgen_data
EnvironmentFile=/opt/calibre-web-nextgen_data/cwng.env
Environment=PATH=/opt/calibre-web-nextgen/.venv/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=/opt/calibre-web-nextgen/scripts/services/metadata-change-detector.sh
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

cat <<EOF >/etc/systemd/system/calibre-web-nextgen-auto-zipper.service
[Unit]
Description=Calibre-Web-NextGen Auto Zipper
After=calibre-web-nextgen.service
Requires=calibre-web-nextgen.service
PartOf=calibre-web-nextgen.service

[Service]
Type=simple
WorkingDirectory=/opt/calibre-web-nextgen_data
EnvironmentFile=/opt/calibre-web-nextgen_data/cwng.env
Environment=PATH=/opt/calibre-web-nextgen/.venv/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=/opt/calibre-web-nextgen/scripts/services/cwa-auto-zipper.sh
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

cat <<EOF >/etc/systemd/system/calibre-web-nextgen-preview-cache.service
[Unit]
Description=Calibre-Web-NextGen Preview Cache Cleanup
After=calibre-web-nextgen.service
Requires=calibre-web-nextgen.service
PartOf=calibre-web-nextgen.service

[Service]
Type=simple
WorkingDirectory=/opt/calibre-web-nextgen_data
EnvironmentFile=/opt/calibre-web-nextgen_data/cwng.env
Environment=PATH=/opt/calibre-web-nextgen/.venv/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=/opt/calibre-web-nextgen/scripts/services/cwa-preview-cache-cleanup.sh
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

cat <<EOF >/etc/systemd/system/calibre-web-nextgen-checksums.service
[Unit]
Description=Calibre-Web-NextGen KOReader Checksum Backfill
After=calibre-web-nextgen.service
Requires=calibre-web-nextgen.service
PartOf=calibre-web-nextgen.service

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=/opt/calibre-web-nextgen_data
EnvironmentFile=/opt/calibre-web-nextgen_data/cwng.env
Environment=PATH=/opt/calibre-web-nextgen/.venv/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=/opt/calibre-web-nextgen/scripts/services/cwa-checksum-backfill.sh

[Install]
WantedBy=multi-user.target
EOF

systemctl enable -q --now \
  calibre-web-nextgen \
  calibre-web-nextgen-ingest \
  calibre-web-nextgen-metadata \
  calibre-web-nextgen-auto-zipper \
  calibre-web-nextgen-preview-cache \
  calibre-web-nextgen-checksums
msg_ok "Created Services"

motd_ssh
customize
cleanup_lxc
