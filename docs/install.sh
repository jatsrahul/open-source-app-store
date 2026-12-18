#!/usr/bin/env bash
# Open Source App Store: one-command setup for an iPhone, run on a Mac.
#
#   bash <(curl -fsSL https://jatsrahul.github.io/open-source-app-store/install.sh)
#   ... --status      only show what is set up on each connected iPhone
#   ... --cli         install LiveContainer + SideStore from the terminal (plumesign) instead of iloader
#
# What it does, for every iPhone plugged into this Mac:
#   1. installs the Mac tools it needs (Homebrew, libimobiledevice, qrencode) if they are missing
#   2. pairs with the iPhone (you tap "Trust" and enter your passcode once)
#   3. checks whether LiveContainer + SideStore is on the phone; if not, installs it, signed with
#      YOUR free Apple ID (iloader, the official SideStore installer, which also places the
#      pairing file SideStore needs to refresh apps on the phone by itself)
#   4. shows a QR code that adds this store to SideStore, so every app and update shows up there
#
# Your Apple ID password goes only to Apple, through iloader / plumesign running on this Mac.
# This script never sees, stores or sends it. Nothing here needs a paid Apple account.
set -uo pipefail

STORE_PAGE="https://jatsrahul.github.io/open-source-app-store/"
STORE_SOURCE="https://jatsrahul.github.io/open-source-app-store/source.json"
LOCALDEVVPN_URL="https://apps.apple.com/app/localdevvpn/id6755608044"
MODE="install"
for a in "$@"; do
  case "$a" in
    --status) MODE="status" ;;
    --cli) MODE="cli" ;;
    -h|--help) sed -n '2,20p' "$0" 2>/dev/null || true; exit 0 ;;
  esac
done

bold() { printf '\033[1m%s\033[0m\n' "$*"; }
ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
bad()  { printf '  \033[31m✗\033[0m %s\n' "$*"; }
info() { printf '  • %s\n' "$*"; }
ask()  { printf '\n  → %s ' "$*"; read -r _ </dev/tty || true; }
qr()   { if command -v qrencode >/dev/null 2>&1; then qrencode -t ANSIUTF8 -m 2 "$1"; fi; printf '  %s\n' "$1"; }

[ "$(uname -s)" = "Darwin" ] || { echo "This setup runs on a Mac (macOS). A Windows version is planned."; exit 1; }

bold "Open Source App Store setup"

# ---- 1. Mac tools ----------------------------------------------------------------------------
need_tools() {
  if ! command -v brew >/dev/null 2>&1; then
    for p in /opt/homebrew/bin/brew /usr/local/bin/brew; do [ -x "$p" ] && eval "$("$p" shellenv)"; done
  fi
  if ! command -v brew >/dev/null 2>&1; then
    info "Installing Homebrew (Apple's command-line tools come with it; it asks for your Mac password)"
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" </dev/tty || { bad "Homebrew didn't install"; exit 1; }
    for p in /opt/homebrew/bin/brew /usr/local/bin/brew; do [ -x "$p" ] && eval "$("$p" shellenv)"; done
  fi
  local missing=()
  command -v idevice_id >/dev/null 2>&1 || missing+=(libimobiledevice)
  command -v ideviceinstaller >/dev/null 2>&1 || missing+=(ideviceinstaller)
  command -v qrencode >/dev/null 2>&1 || missing+=(qrencode)
  if [ "${#missing[@]}" -gt 0 ]; then
    info "Installing ${missing[*]}"
    brew install "${missing[@]}" >/dev/null || { bad "brew install ${missing[*]} failed"; exit 1; }
  fi
  ok "Mac tools ready"
}

# ---- helpers on one iPhone -------------------------------------------------------------------
list_apps() {  # bundle IDs and names of the apps the user installed
  ideviceinstaller -u "$1" list --user 2>/dev/null || ideviceinstaller -u "$1" -l 2>/dev/null
}
has_app() { local apps; apps="$(list_apps "$1")"; grep -qi "$2" <<<"$apps"; }
lc_installed() { has_app "$1" "livecontainer"; }
ss_installed() { has_app "$1" "sidestore"; }

wait_for_devices() {
  local n=0
  while [ -z "$(idevice_id -l 2>/dev/null)" ]; do
    [ $n -eq 0 ] && info "Plug your iPhone into this Mac with a cable and unlock it…"
    n=$((n + 1)); sleep 2
    [ $n -gt 150 ] && { bad "No iPhone found after 5 minutes"; exit 1; }
  done
}

pair() {
  local udid="$1" n=0
  until idevicepair -u "$udid" validate >/dev/null 2>&1; do
    if [ $n -eq 0 ]; then
      info "On the iPhone: tap \"Trust\" and enter your passcode"
    fi
    idevicepair -u "$udid" pair >/dev/null 2>&1 || true
    n=$((n + 1)); sleep 3
    [ $n -gt 60 ] && { bad "The iPhone didn't trust this Mac"; return 1; }
  done
  ok "Paired with $(ideviceinfo -u "$udid" -k DeviceName 2>/dev/null) (iOS $(ideviceinfo -u "$udid" -k ProductVersion 2>/dev/null))"
}

status() {
  local udid="$1"
  bold "$(ideviceinfo -u "$udid" -k DeviceName 2>/dev/null || echo iPhone)"
  if idevicepair -u "$udid" validate >/dev/null 2>&1; then ok "Trusts this Mac"; else bad "Doesn't trust this Mac yet"; fi
  if lc_installed "$udid"; then ok "LiveContainer installed"; else bad "LiveContainer not installed"; fi
  if ss_installed "$udid" || lc_installed "$udid"; then ok "SideStore available"; else bad "SideStore not installed"; fi
  info "Store feed: $STORE_SOURCE"
}

latest_asset() {  # latest_asset <owner/repo> <regex>: download URL of the newest release asset matching
  curl -fsSL "https://api.github.com/repos/$1/releases/latest" | python3 -c '
import json, re, sys
rx = re.compile(sys.argv[1], re.I)
for a in json.load(sys.stdin).get("assets", []):
    if rx.search(a["name"]):
        print(a["browser_download_url"]); break' "$2"
}

install_with_iloader() {
  local udid="$1"
  if [ ! -d /Applications/iloader.app ]; then
    info "Downloading iloader (the official SideStore installer)"
    local url tmp
    url="$(latest_asset nab138/iloader 'darwin.*universal.*\.dmg$')"
    [ -n "$url" ] || { bad "Couldn't find iloader's download. Get it from https://iloader.app"; return 1; }
    tmp="$(mktemp -d)"
    curl -fsSL "$url" -o "$tmp/iloader.dmg" || { bad "Download failed"; return 1; }
    local mnt; mnt="$(hdiutil attach -nobrowse -quiet "$tmp/iloader.dmg" | awk -F'\t' '/\/Volumes\//{print $NF; exit}')"
    cp -R "$mnt"/*.app /Applications/ && hdiutil detach -quiet "$mnt"
    xattr -dr com.apple.quarantine /Applications/iloader.app 2>/dev/null || true
    rm -rf "$tmp"
  fi
  open -a /Applications/iloader.app
  bold "In iloader (it just opened):"
  info "1. Sign in with your Apple ID (a free one is fine; enter the code Apple sends you)"
  info "2. Choose \"LiveContainer + SideStore\" and wait until it says it's done"
  info "Waiting for LiveContainer to appear on the iPhone…"
  local n=0
  until lc_installed "$udid"; do
    sleep 5; n=$((n + 1))
    [ $n -gt 240 ] && { bad "LiveContainer didn't appear within 20 minutes"; return 1; }
  done
  ok "LiveContainer + SideStore installed"
}

install_with_cli() {
  local udid="$1"
  command -v plumesign >/dev/null 2>&1 || brew install plumesign >/dev/null || { bad "plumesign didn't install"; return 1; }
  local url tmp; tmp="$(mktemp -d)"
  url="$(latest_asset LiveContainer/LiveContainer 'sidestore.*\.ipa$')"
  [ -n "$url" ] || { bad "Couldn't find the LiveContainer + SideStore download"; return 1; }
  info "Downloading LiveContainer + SideStore"
  curl -fsSL "$url" -o "$tmp/LiveContainerSideStore.ipa" || { bad "Download failed"; return 1; }
  info "Signing with your Apple ID and installing (plumesign asks for your Apple ID and the code Apple sends)"
  plumesign sign --package "$tmp/LiveContainerSideStore.ipa" --apple-id --register-and-install --udid "$udid" </dev/tty \
    || { bad "plumesign couldn't install it. Run this again without --cli to use iloader."; return 1; }
  rm -rf "$tmp"
  if lc_installed "$udid"; then ok "LiveContainer + SideStore installed"; else bad "Not visible on the phone yet"; return 1; fi
  info "Now open iloader once and use \"Manage pairing file\" so SideStore can refresh apps by itself"
}

setup_phone() {
  local udid="$1"
  pair "$udid" || return 1
  if lc_installed "$udid"; then
    ok "LiveContainer + SideStore already on this iPhone"
  else
    bold "Step: LocalDevVPN (free, from the App Store)"
    info "SideStore uses it to install and refresh apps on the phone. Scan with the iPhone camera:"
    qr "$LOCALDEVVPN_URL"
    ask "Press Enter once LocalDevVPN is installed and switched on…"
    if [ "$MODE" = "cli" ]; then install_with_cli "$udid" || return 1; else install_with_iloader "$udid" || return 1; fi
    bold "On the iPhone, once:"
    info "Settings → General → VPN & Device Management → your Apple ID → Trust"
    info "Settings → Privacy & Security → Developer Mode → On (the iPhone restarts)"
    ask "Press Enter when both are done…"
  fi
  bold "Add the Open Source App Store to SideStore"
  info "Scan this with the iPhone camera and tap \"Add to SideStore\":"
  qr "${STORE_PAGE}#add"
  info "After that, every app in the store and every update shows up in SideStore."
}

need_tools
wait_for_devices
for udid in $(idevice_id -l | sort -u); do
  if [ "$MODE" = "status" ]; then status "$udid"; else setup_phone "$udid"; fi
done
[ "$MODE" = "status" ] || { bold "All set."; info "Run this again any time; it only fixes what's missing (add --status to just check)."; }
