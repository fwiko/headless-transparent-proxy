#!/usr/bin/env bash
# Install Alpaca + ts-warp and redirect all outbound host TCP through them.
# Usage: sudo PAC_URL=https://example/proxy.pac ./install.sh
# Supports EL (dnf) and Ubuntu (apt), x86_64 and aarch64.
set -euo pipefail

ALPACA_VERSION=${ALPACA_VERSION:-v2.0.13}
PAC_URL=${PAC_URL:?set PAC_URL to your proxy PAC file}

[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }
cd "$(dirname "$0")"

case $(uname -m) in
  x86_64)  arch=amd64 ;;
  aarch64) arch=arm64 ;;
  *) echo "unsupported architecture" >&2; exit 1 ;;
esac

if command -v dnf >/dev/null; then
  dnf install -y git gcc make nftables curl
else
  apt-get update && apt-get install -y git build-essential nftables curl
fi

# Alpaca
curl -fsSL -o /usr/local/bin/alpaca \
  "https://github.com/samuong/alpaca/releases/download/$ALPACA_VERSION/alpaca_${ALPACA_VERSION}_linux-$arch"
chmod 0755 /usr/local/bin/alpaca
id alpaca &>/dev/null || useradd --system --no-create-home --shell /usr/sbin/nologin alpaca

# ts-warp
src=$(mktemp -d)
trap 'rm -rf "$src"' EXIT
git clone --depth 1 https://github.com/mezantrop/ts-warp "$src"
(cd "$src" && ./configure && make && make install)

# Config and services
sed "s|@PAC_URL@|$PAC_URL|" config/alpaca.service > /etc/systemd/system/alpaca.service
install -m 0644 config/ts-warp.service config/ts-warp-fw.service /etc/systemd/system/
install -m 0644 config/ts-warp.ini /usr/local/etc/ts-warp.ini
install -m 0644 config/ts-warp.nft /etc/ts-warp.nft
install -d /etc/ts-warp.d

nft -c -f /etc/ts-warp.nft
systemctl daemon-reload
systemctl enable --now alpaca ts-warp ts-warp-fw
echo "Done. Verify with: curl -sI https://www.example.com (no proxy vars set)"
