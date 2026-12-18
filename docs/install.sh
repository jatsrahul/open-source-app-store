#!/usr/bin/env bash
# Open Source App Store: one-command setup for an iPhone, run on a Mac.
#
#   bash <(curl -fsSL https://jatsrahul.github.io/open-source-app-store/install.sh)
#   ... --status      only show what is set up on each connected iPhone
#   ... --cli         install LiveContainer + SideStore from the terminal (plumesign) instead of iloader
#
# Works with a cable or over Wi-Fi. The first time, the iPhone has to trust this Mac over a cable
# (Apple's rule); the script then turns on its Wi-Fi connection, so after that you can keep it
# unlocked on the same Wi-Fi as the Mac and no cable is needed.
#
# What it does, for every iPhone it finds (cable or Wi-Fi):
#   1. installs the Mac tools it needs (Homebrew, libimobiledevice, qrencode, plumesign) if missing
#   2. pairs with the iPhone (you tap "Trust" and enter your passcode once, with a cable)
#   3. checks whether LiveContainer + SideStore is on the phone; if not, installs it, signed with
#      YOUR free Apple ID (iloader, the official SideStore installer, which also places the
#      pairing file SideStore needs to refresh apps on the phone by itself)
#   4. shows a QR code that adds this store to SideStore, so every app and update shows up there
#
# Your Apple ID password goes only to Apple, through iloader / plumesign running on this Mac.
# It is never shown, saved or sent anywhere else. Nothing here needs a paid Apple account.
set -uo pipefail

STORE_PAGE="https://jatsrahul.github.io/open-source-app-store/"
STORE_SOURCE="https://jatsrahul.github.io/open-source-app-store/source.json"
LOCALDEVVPN_URL="https://apps.apple.com/app/localdevvpn/id6755608044"
PLUMESIGN_URL="https://github.com/claration/impactor/releases/latest/download/plumesign-macos-universal"
TOOLS_DIR="$HOME/.oss-store/bin"
LC_PAIRING_PATH="/Documents/SideStore/Documents/ALTPairingFile.mobiledevicepairing"
MODE="install"
WIFI_UDIDS=" "   # iPhones reached over Wi-Fi (no cable), space-separated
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
sub()  { printf '      - %s\n' "$*"; }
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

need_plumesign() {  # the command-line signer from Impactor (not in Homebrew)
  export PATH="$TOOLS_DIR:$PATH"
  command -v plumesign >/dev/null 2>&1 && return 0
  info "Downloading plumesign (the command-line SideStore installer)"
  mkdir -p "$TOOLS_DIR"
  curl -fsSL "$PLUMESIGN_URL" -o "$TOOLS_DIR/plumesign" || { bad "plumesign download failed"; return 1; }
  chmod +x "$TOOLS_DIR/plumesign"
  xattr -d com.apple.quarantine "$TOOLS_DIR/plumesign" 2>/dev/null || true
  plumesign --version >/dev/null 2>&1 || { bad "plumesign doesn't run on this Mac"; return 1; }
}

# ---- helpers on one iPhone -------------------------------------------------------------------
on_wifi() { case "$WIFI_UDIDS" in *" $1 "*) return 0 ;; esac; return 1; }
dev() {  # dev <udid> <tool> [args...]: runs a libimobiledevice tool on that iPhone, over Wi-Fi if needed
  local udid="$1" tool="$2"; shift 2
  if on_wifi "$udid"; then "$tool" -u "$udid" -n "$@"; else "$tool" -u "$udid" "$@"; fi
}
list_apps() {  # bundle IDs and names of the apps the user installed
  dev "$1" ideviceinstaller list --user 2>/dev/null
}
has_app() { local apps; apps="$(list_apps "$1")"; grep -qi "$2" <<<"$apps"; }
lc_installed() { has_app "$1" "livecontainer"; }
ss_installed() { has_app "$1" "sidestore"; }

usb_udids()  { idevice_id -l 2>/dev/null | awk '{print $1}' | sort -u; }
wifi_udids() { idevice_id -n 2>/dev/null | awk '{print $1}' | sort -u; }

find_devices() {  # fills DEVICES (cable first) and WIFI_UDIDS (only those with no cable)
  local usb wifi u
  usb="$(usb_udids)"; wifi="$(wifi_udids)"
  DEVICES="$usb"; WIFI_UDIDS=" "
  for u in $wifi; do
    grep -qx "$u" <<<"$usb" && continue
    DEVICES="$(printf '%s\n%s' "$DEVICES" "$u")"; WIFI_UDIDS="$WIFI_UDIDS$u "
  done
  DEVICES="$(sed '/^$/d' <<<"$DEVICES")"
}

wifi_tips() {
  info "No iPhone found yet. Either plug it in with a cable, or for Wi-Fi:"
  sub "it has trusted this Mac before and \"Show this iPhone when on Wi-Fi\" is on in Finder"
  sub "it is unlocked, screen on, on the same Wi-Fi as this Mac (not mobile data)"
  local vpns; vpns="$(scutil --nc list 2>/dev/null)"
  if grep -q "(Connected)" <<<"$vpns"; then
    sub "a VPN is on here; if the iPhone still doesn't show up, switch the VPN off for a minute"
  fi
}

wait_for_devices() {
  local n=0
  find_devices
  while [ -z "$DEVICES" ]; do
    [ $n -eq 0 ] && info "Looking for your iPhone (cable or Wi-Fi)…"
    [ $n -eq 5 ] && wifi_tips
    n=$((n + 1)); sleep 2
    [ $n -gt 150 ] && { bad "No iPhone found after 5 minutes"; exit 1; }
    find_devices
  done
}

device_label() {
  local name ver
  name="$(dev "$1" ideviceinfo -k DeviceName 2>/dev/null)"; ver="$(dev "$1" ideviceinfo -k ProductVersion 2>/dev/null)"
  printf '%s (iOS %s, %s)' "${name:-iPhone}" "${ver:-?}" "$(on_wifi "$1" && echo Wi-Fi || echo cable)"
}

wifi_sync_on() {
  [ "$(dev "$1" ideviceinfo -q com.apple.mobile.wireless_lockdown -k EnableWifiConnections 2>/dev/null)" = "true" ]
}

pair() {
  local udid="$1" n=0
  if on_wifi "$udid"; then
    # Over Wi-Fi the iPhone only shows up once it trusts this Mac; a new trust needs a cable.
    if dev "$udid" idevicepair validate >/dev/null 2>&1; then ok "Paired with $(device_label "$udid")"; return 0; fi
    bad "This iPhone no longer trusts this Mac. Plug it in once with a cable and run this again."
    return 1
  fi
  until idevicepair -u "$udid" validate >/dev/null 2>&1; do
    if [ $n -eq 0 ]; then
      info "On the iPhone: tap \"Trust\" and enter your passcode"
    fi
    idevicepair -u "$udid" pair >/dev/null 2>&1 || true
    n=$((n + 1)); sleep 3
    [ $n -gt 60 ] && { bad "The iPhone didn't trust this Mac"; return 1; }
  done
  ok "Paired with $(device_label "$udid")"
  enable_wifi_sync "$udid"
}

enable_wifi_sync() {  # same switch as Finder's "Show this iPhone when on Wi-Fi", so next time no cable is needed
  local udid="$1" venv="$HOME/.oss-store/venv"
  wifi_sync_on "$udid" && { ok "Wi-Fi connection already on"; return 0; }
  info "Turning on Wi-Fi connection to this Mac (so next time no cable is needed)"
  if [ ! -x "$venv/bin/pymobiledevice3" ]; then
    { python3 -m venv "$venv" && "$venv/bin/pip" install -q pymobiledevice3; } >/dev/null 2>&1 || true
  fi
  "$venv/bin/pymobiledevice3" lockdown wifi-connections --udid "$udid" on >/dev/null 2>&1 || true
  if wifi_sync_on "$udid"; then
    ok "Wi-Fi connection on: next time, keep the iPhone unlocked on the same Wi-Fi as this Mac"
  else
    info "To skip the cable next time: in Finder, select this iPhone, tick \"Show this iPhone when on Wi-Fi\", click Apply"
    open -a Finder 2>/dev/null || true
  fi
}

status() {
  local udid="$1"
  bold "$(device_label "$udid")"
  if dev "$udid" idevicepair validate >/dev/null 2>&1; then ok "Trusts this Mac"; else bad "Doesn't trust this Mac yet"; fi
  if wifi_sync_on "$udid"; then ok "Reachable over Wi-Fi (no cable needed)"; else bad "Wi-Fi sync off: Finder → this iPhone → \"Show this iPhone when on Wi-Fi\""; fi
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

lc_bundle_id() { list_apps "$1" | grep -i livecontainer | head -1 | awk -F', *' '{gsub(/"/,"",$1); print $1}'; }

place_pairing_file() {  # lets SideStore (inside LiveContainer) refresh apps on the phone by itself
  local udid="$1" bid; bid="$(lc_bundle_id "$udid")"
  [ -n "$bid" ] || { bad "Couldn't find LiveContainer on the phone to give it the pairing file"; return 1; }
  if plumesign device -u "$udid" --pairing --pairing-path "$LC_PAIRING_PATH" --pairing-app-identifier "$bid" </dev/tty; then
    ok "Pairing file placed in SideStore"
  else
    bad "Couldn't place the pairing file. Open iloader once and use \"Manage pairing file\"."
  fi
}

install_with_cli() {
  local udid="$1"
  need_plumesign || return 1
  local url tmp; tmp="$(mktemp -d)"
  url="$(latest_asset LiveContainer/LiveContainer 'sidestore.*\.ipa$')"
  [ -n "$url" ] || { bad "Couldn't find the LiveContainer + SideStore download"; return 1; }
  info "Downloading LiveContainer + SideStore"
  curl -fsSL "$url" -o "$tmp/LiveContainerSideStore.ipa" || { bad "Download failed"; return 1; }
  local accounts; accounts="$(plumesign account list 2>&1)"
  if ! grep -q "@" <<<"$accounts"; then
    bold "Sign in with your Apple ID (a free one is fine)"
    info "Type your Apple ID email, then your password, then the code Apple sends to your devices."
    info "They are passed straight to Apple's sign-in: never shown, saved or sent anywhere else."
    local email pw; printf '  Apple ID email: '; read -r email </dev/tty
    printf '  Apple ID password (hidden while you type): '; read -rs pw </dev/tty; echo
    # The password goes to plumesign on its input (never on the command line or the screen);
    # the code Apple sends is then typed straight into plumesign.
    {
      printf '%s\n' "$pw"
      local line  # then the code Apple sends ("sms" asks for a text message, then the code)
      while IFS= read -r line </dev/tty; do printf '%s\n' "$line"; [ "$line" = sms ] || break; done
    } | plumesign account login -u "$email" 2>&1 | grep --line-buffered -v -E 'DEBUG|Enter password' || true
    pw=""
    accounts="$(plumesign account list 2>&1)"
    grep -q "@" <<<"$accounts" || { bad "Apple sign-in didn't work (Apple's server can be busy: wait a minute and run this again)."; return 1; }
    ok "Signed in to Apple"
  fi
  info "Signing with your Apple ID and installing on the iPhone"
  plumesign sign --package "$tmp/LiveContainerSideStore.ipa" --apple-id --register-and-install --udid "$udid" </dev/tty \
    || { bad "plumesign couldn't install it. Plug the iPhone in and run this again."; return 1; }
  rm -rf "$tmp"
  if lc_installed "$udid"; then ok "LiveContainer + SideStore installed"; else bad "Not visible on the phone yet"; return 1; fi
  place_pairing_file "$udid"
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
    info "Not in your country's App Store? Press Enter anyway: installing works without it; only refreshing on the phone needs it."
    ask "Press Enter once LocalDevVPN is installed and switched on (or to skip it for now)…"
    # Over Wi-Fi the terminal route does everything (iloader's window looks for a cable).
    if [ "$MODE" = "cli" ] || on_wifi "$udid"; then install_with_cli "$udid" || return 1; else install_with_iloader "$udid" || return 1; fi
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
failed=0
for udid in $DEVICES; do
  if [ "$MODE" = "status" ]; then status "$udid"; else setup_phone "$udid" || failed=1; fi
done
[ "$MODE" = "status" ] && exit 0
if [ "$failed" = 0 ]; then
  bold "All set."; info "Run this again any time; it only fixes what's missing (add --status to just check)."
else
  bold "Not finished: see the ✗ above, fix it and run this again (it picks up where it stopped)."; exit 1
fi
