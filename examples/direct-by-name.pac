// Example PAC for use behind ts-warp.
// ts-warp sends Alpaca "CONNECT <ip>:<port>", so `host` is always an IP and dnsDomainIs()/shExpMatch(host, "*.example.com") never match.
// Resolve names first and compare the result with `host`.

var direct = [
  "gitlab.domain.local",
  "registry.domain.local",
];

function FindProxyForURL(url, host) {
  for (var i = 0; i < direct.length; i++) {
    if (host == dnsResolve(direct[i])) return "DIRECT";
  }
  return "PROXY proxy.domain.local:80";
}
