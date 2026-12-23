# i-would-rather-not-use-zscaler-unless-i-really-have-to

Send every outbound TCP connection from a headless Linux host through a corporate PAC proxy, with no `HTTP(S)_PROXY` or `no_proxy` needed.

```
app ──TCP──> nftables REDIRECT ──> ts-warp :12345 ──HTTP CONNECT ip:port──> Alpaca :3128 ──(PAC)──> Proxy / DIRECT
```

- [nftables](config/ts-warp.nft) redirects outbound TCP, except private ranges and Alpaca's own traffic.
- [ts-warp](https://github.com/mezantrop/ts-warp) recovers the original destination and sends it to Alpaca as `CONNECT`.
- [Alpaca](https://github.com/samuong/alpaca) evaluates the PAC file and goes to the Proxy or direct.

> **Limitation:** ts-warp only sees the destination IP, so the PAC is evaluated against an IP. `isInNet()` rules work. `dnsDomainIs()` / `shExpMatch(host, ...)` rules do not, so destinations the PAC sends direct *by domain* go to the Proxy. Add their IP ranges to the `direct` set in `config/ts-warp.nft`. Tools that explicitly set `HTTP(S)_PROXY=http://127.0.0.1:3128` still get full hostname matching.
>
> Workaround for named hosts: have the PAC resolve the name and compare it with the IP, as in [examples/direct-by-name.pac](examples/direct-by-name.pac). `dnsResolve()` returns one address, this only works for hosts with a stable IP. It won't match round-robin or CDN names.

## Layout

```
install.sh                 installer
config/alpaca.service      Alpaca, runs as user "alpaca"
config/ts-warp.service     ts-warp listener
config/ts-warp.ini         ts-warp upstream (Alpaca)
config/ts-warp.nft         redirect rules (table ip tswarp)
config/ts-warp-fw.service  loads/unloads the rules
examples/direct-by-name.pac  PAC snippet: direct routing by DNS name
examples/forwarded.nft     optional: containers / CNI pods
```

## Install

Root, EL 8/9/10 or Ubuntu 20.04+:

```sh
sudo PAC_URL=https://example.com/proxy.pac ./install.sh
```

Testing and validation:

```sh
curl -sI https://www.example.com | head -1
sudo nft list table ip tswarp
journalctl -u alpaca -f          # Successful logs: CONNECT <ip>:443 and the PAC decision
```

The Proxy root CA must be in the system trust store (`/etc/pki/ca-trust/source/anchors/` + `update-ca-trust` on EL, `/usr/local/share/ca-certificates/` + `update-ca-certificates` on Ubuntu). Java, Node and Python may need `NODE_EXTRA_CA_CERTS` / `REQUESTS_CA_BUNDLE`.

## Containers and CNI pods

Forwarded traffic hits `prerouting`, not `output`, this needs an independent rule (see [examples/forwarded.nft](examples/forwarded.nft)). Edit the subnets in the file, then:

```sh
# enable
sudo install -m 0644 examples/forwarded.nft /etc/ts-warp.d/ && sudo systemctl restart ts-warp-fw
# disable
sudo rm /etc/ts-warp.d/forwarded.nft && sudo systemctl restart ts-warp-fw
```

Test: `docker run --rm curlimages/curl -sI https://www.example.com`

- The Proxy CA must also be in each image's trust store.
- Host-network containers behave like host processes.
- Works with iptables/nftables-based CNIs such as Flannel. eBPF datapaths (Cilium) are not supported.
- Port 12345 is blocked from the LAN; only subnets in the `forwarded` set can reach it.

## Notes

- IPv4 TCP only. IPv6 and UDP (QUIC, DNS) are not redirected. If the host has IPv6 egress it bypasses the proxy.
- Alpaca assumes the Proxy authenticates by egress IP. For NTLM/Basic, add `-d <DOMAIN> -u <user>` and `NTLM_CREDENTIALS` via `EnvironmentFile=` (mode 0600) in the service definition.
- Rules live in their own table, so firewalld and ufw reloads don't remove them.
- Remove: `sudo systemctl disable --now ts-warp-fw ts-warp alpaca`.
