#!/bin/sh
# Sets up "tell me when it's done" notifications to your phone, kept on
# your own Mac:
#
#   1. an ntfy server on 127.0.0.1:2586, built from source (needs Go), started at login
#   2. `tailscale serve` on port 8443, so only your tailnet reaches it
#   3. a random secret topic, saved in the app's defaults
#   4. `th-notify` in ~/.local/bin
#
# Message text stays on the Mac. iOS only lets apps with Apple's push key
# wake the phone, so ntfy.sh relays a wake-up holding a message id, and the
# ntfy app then fetches the text from your Mac over Tailscale.
#
# Run again any time; it keeps the existing topic.
set -eu

domain=fi.slemppa.TerminalHandler
port=2586
https_port=8443
support="$HOME/Library/Application Support/TerminalHandler/ntfy"
agent="$HOME/Library/LaunchAgents/fi.slemppa.ntfy.plist"
here=$(cd "$(dirname "$0")" && pwd)

# Homebrew's ntfy on macOS is client only (built with `noserver`), so the
# server is built from the tagged source with ntfy's own macOS target.
ntfy_version=v2.38.3
ntfy="$support/ntfy"
if ! "$ntfy" serve --help >/dev/null 2>&1; then
  command -v go >/dev/null || { echo "Installing Go with Homebrew…"; brew install go; }
  echo "Building the ntfy $ntfy_version server…"
  src="$support/src"
  rm -rf "$src"
  mkdir -p "$support"
  git clone -q --depth 1 --branch "$ntfy_version" https://github.com/binwiederhier/ntfy.git "$src"
  (cd "$src" && make -s cli-darwin-server)
  install -m 755 "$src/dist/ntfy_darwin_server/ntfy" "$ntfy"
  rm -rf "$src"
fi

tailscale=$(command -v tailscale || echo /Applications/Tailscale.app/Contents/MacOS/Tailscale)
host=$("$tailscale" status --json | /usr/bin/python3 -c 'import json,sys; print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))')
base_url="https://$host:$https_port"

topic=$(defaults read "$domain" notifyTopic 2>/dev/null || true)
if [ -z "$topic" ]; then
  topic="th-$(LC_ALL=C tr -dc 'a-z0-9' </dev/urandom | head -c 24)"
  defaults write "$domain" notifyTopic "$topic"
fi

mkdir -p "$support"
cat >"$support/server.yml" <<EOF
base-url: "$base_url"
listen-http: "127.0.0.1:$port"
behind-proxy: true
upstream-base-url: "https://ntfy.sh"
cache-file: "$support/cache.db"
cache-duration: "24h"
EOF

mkdir -p "$(dirname "$agent")"
cat >"$agent" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>fi.slemppa.ntfy</string>
  <key>ProgramArguments</key>
  <array>
    <string>$ntfy</string><string>serve</string>
    <string>--config</string><string>$support/server.yml</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardErrorPath</key><string>$support/ntfy.log</string>
  <key>StandardOutPath</key><string>$support/ntfy.log</string>
</dict>
</plist>
EOF
launchctl bootout "gui/$(id -u)/fi.slemppa.ntfy" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$agent"

"$tailscale" serve --bg --https="$https_port" "http://127.0.0.1:$port" >/dev/null

mkdir -p "$HOME/.local/bin"
install -m 755 "$here/th-notify" "$HOME/.local/bin/th-notify"

for _ in 1 2 3 4 5 6 7 8 9 10; do
  curl -fsS -m 2 "http://127.0.0.1:$port/v1/health" >/dev/null 2>&1 && break
  sleep 0.5
done

cat <<EOF

Done. On the iPhone:
  1. Install "ntfy" from the App Store and allow notifications.
  2. Tap + → "Use another server" → $base_url
  3. Topic: $topic

Then try:  th-notify "Hello from the Mac"
EOF
