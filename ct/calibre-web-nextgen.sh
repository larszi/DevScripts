#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Lars Zimmermann (larszi)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/new-usemame/Calibre-Web-NextGen

APP="Calibre-Web-NextGen"
var_tags="${var_tags:-media;books}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-2048}"
var_disk="${var_disk:-10}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
var_unprivileged="${var_unprivileged:-1}"
#var_arm64="${var_arm64:-no}" # unset = ask the user; set yes/no only when verified

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -d /opt/calibre-web-nextgen ]]; then
    msg_error "No Calibre-Web-NextGen Installation Found!"
    exit
  fi

  STOPPED=0
  UPDATED=0

  if check_for_gh_release "kepubify" "pgaskin/kepubify"; then
    fetch_and_deploy_gh_release "kepubify" "pgaskin/kepubify" "singlefile" "latest" "/usr/bin" "kepubify-linux-$(arch_resolve "64bit" "arm64")"
    UPDATED=1
  fi

  if check_for_gh_release "calibre" "kovidgoyal/calibre"; then
    if [[ "$STOPPED" -eq 0 ]]; then
      msg_info "Stopping Calibre-Web-NextGen"
      systemctl stop calibre-web-nextgen calibre-web-nextgen-ingest calibre-web-nextgen-metadata calibre-web-nextgen-auto-zipper calibre-web-nextgen-preview-cache calibre-web-nextgen-checksums
      msg_ok "Stopped Calibre-Web-NextGen"
      STOPPED=1
    fi

    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "calibre" "kovidgoyal/calibre" "prebuild" "latest" "/opt/calibre" "calibre-*-$(arch_resolve "x86_64" "arm64").txz"

    msg_info "Configuring Calibre"
    $STD /opt/calibre/calibre_postinstall
    msg_ok "Configured Calibre"
    UPDATED=1
  fi

  if check_for_gh_release "calibre-web-nextgen" "new-usemame/Calibre-Web-NextGen"; then
    if [[ "$STOPPED" -eq 0 ]]; then
      msg_info "Stopping Calibre-Web-NextGen"
      systemctl stop calibre-web-nextgen calibre-web-nextgen-ingest calibre-web-nextgen-metadata calibre-web-nextgen-auto-zipper calibre-web-nextgen-preview-cache calibre-web-nextgen-checksums
      msg_ok "Stopped Calibre-Web-NextGen"
      STOPPED=1
    fi

    NODE_VERSION="22" setup_nodejs
    PYTHON_VERSION="3.13" setup_uv

    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "calibre-web-nextgen" "new-usemame/Calibre-Web-NextGen" "tarball" "latest" "/opt/calibre-web-nextgen"

    msg_info "Updating Calibre-Web-NextGen"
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
    sed -i "s|^CWA_INSTALLED_VERSION=.*|CWA_INSTALLED_VERSION=v$(cat ~/.calibre-web-nextgen)|" /opt/calibre-web-nextgen_data/cwng.env
    msg_ok "Updated Calibre-Web-NextGen"
    UPDATED=1
  fi

  if [[ "$STOPPED" -eq 1 ]]; then
    msg_info "Starting Calibre-Web-NextGen"
    systemctl start calibre-web-nextgen calibre-web-nextgen-ingest calibre-web-nextgen-metadata calibre-web-nextgen-auto-zipper calibre-web-nextgen-preview-cache calibre-web-nextgen-checksums
    msg_ok "Started Calibre-Web-NextGen"
  fi

  if [[ "$UPDATED" -eq 1 ]]; then
    msg_ok "Updated successfully!"
  fi
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Access it using the following URL:${CL}"
echo -e "${GATEWAY}${BGN}http://${IP}:8083${CL}"
