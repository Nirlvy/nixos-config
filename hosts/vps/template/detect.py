"""Turn a read-only Linux inventory into a candidate local.nix on the admin host."""

import ipaddress
import json
import re
import sys
from pathlib import Path


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def one(items, name):
    require(len(items) == 1, f"Expected one {name}, found {len(items)}. Configure it manually.")
    return items[0]


def address(value):
    # Reject scope IDs. These strings become literals in local.nix.
    require(re.fullmatch(r"[0-9a-fA-F:.]+", value), "Expected a numeric IP address.")
    return ipaddress.ip_address(value)


def network(links, routes, routes6, resolvers, methods):
    route = one(routes, "IPv4 default route")
    nic = one([i for i in links if i["ifname"] == route["dev"]], "default interface")
    mac = nic["address"]
    require(nic["link_type"] == "ether" and not nic.get("master")
            and not nic.get("linkinfo", {}).get("info_kind")
            and re.fullmatch(r"[0-9a-f]{2}(:[0-9a-f]{2}){5}", mac)
            and mac != "00:00:00:00:00:00", "Expected a simple Ethernet interface.")
    require(all(i is nic or not any(a["scope"] == "global" for a in i["addr_info"])
                for i in links), "Multiple routed interfaces. Configure networking manually.")
    addrs = [a for a in nic["addr_info"] if a["scope"] == "global"]
    addr = one([a for a in addrs if a["family"] == "inet"], "global IPv4 address")
    ip = ipaddress.IPv4Interface((addr["local"], addr["prefixlen"]))
    gw = ipaddress.IPv4Address(route["gateway"])
    require(not addr.get("peer") and route.get("prefsrc", str(ip.ip)) == str(ip.ip),
            "Point-to-point or unexpected source IP. Configure networking manually.")

    # A reachable machine alone is not evidence that DHCP will work after boot.
    modes = {m for dev, m in methods if dev == nic["ifname"]}
    if route.get("protocol") in ("dhcp", "static"):
        modes.add(route["protocol"])
    if addr.get("dynamic") or addr.get("protocol") == "dhcp":
        modes.add("dhcp")
    mode = one(sorted(modes), "unambiguous IPv4 mode (dhcp or static)")
    require(mode in ("dhcp", "static"), "Unsupported IPv4 mode.")
    v6 = [a for a in addrs if a["family"] == "inet6" and not a.get("temporary")]
    lines = []
    static = mode == "static"
    if mode == "dhcp":
        lines.append("networking.useDHCP = true;")
    else:
        dns = []
        for item in resolvers.split():
            server = address(item)
            if not (server.is_loopback or server.is_unspecified or server.is_link_local
                    or server.is_multicast or str(server) in dns):
                dns.append(str(server))
        require(ip.network.prefixlen < 32 and gw in ip.network and ip.ip != gw,
                "Off-link gateway or /32. Configure the provider routes manually.")
        require(any(":" not in s for s in dns), "No usable IPv4 DNS. Set nameservers manually.")
        lines += [
            f'networking.interfaces.vpswan0.ipv4.addresses = [{{ address = "{ip.ip}"; prefixLength = {ip.network.prefixlen}; }}];',
            f'networking.defaultGateway = {{ address = "{gw}"; interface = "vpswan0"; }};',
            'networking.nameservers = [ ' + " ".join(map(json.dumps, dns)) + ' ];',
        ]

    if v6 or routes6:
        a6 = one(v6, "global IPv6 address")
        r6 = one(routes6, "IPv6 default route")
        require(r6["dev"] == nic["ifname"], "IPv6 uses a different interface.")
        if not a6.get("dynamic"):
            static = True
            ip6 = ipaddress.IPv6Interface((address(a6["local"]), a6["prefixlen"]))
            gw6 = address(r6["gateway"])
            require(gw6.version == 6, "Invalid IPv6 gateway.")
            require(gw6.is_link_local or gw6 in ip6.network, "Off-link IPv6 gateway.")
            lines += [
                f'networking.interfaces.vpswan0.ipv6.addresses = [{{ address = "{ip6.ip}"; prefixLength = {ip6.network.prefixlen}; }}];',
                f'networking.defaultGateway6 = {{ address = "{gw6}"; interface = "vpswan0"; }};',
            ]
        else:
            require(r6.get("protocol") == "ra", "Verify dynamic IPv6 manually.")

    if static:
        lines.insert(0, 'systemd.network.links."10-vps-wan" = { '
                     f'matchConfig.MACAddress = "{mac}"; linkConfig.Name = "vpswan0"; }};')
    return "\n  ".join(lines)


def main():
    source = Path(sys.argv[1]).read_text()
    public = sys.argv[2]
    require(re.fullmatch(r"[\w.@+-]+ [A-Za-z0-9+/]+=*", public), "Invalid OpenSSH public key.")
    # NUL framing keeps iproute2 JSON separate from plain text without requiring
    # jq or Python on the original VPS. Never splice shell output into Nix code.
    disk, size, aliases, links, routes, routes6, dns, hints = sys.stdin.read().split("\0")
    require(re.fullmatch(r"/dev/[a-zA-Z0-9]+", disk) and int(size) > 0, "Invalid root disk.")
    ids = [x for x in aliases.splitlines()
           if re.fullmatch(r"/dev/disk/by-id/[a-zA-Z0-9_:+.-]+", x) and ".." not in x]
    paths = ids + [disk]
    interfaces, defaults, defaults6 = map(json.loads, (links, routes, routes6))
    require(defaults, "No IPv4 default route.")
    require(all(isinstance(data, list) for data in (interfaces, defaults, defaults6)),
            "Invalid iproute2 output.")
    tag = "  # Detected network. Remove this comment to manage it manually.\n"
    if "  # @network@\n" in source or tag in source:
        block = network(interfaces, defaults, defaults6, dns,
                        [line.split() for line in hints.splitlines()])
        rendered = tag + "  " + block + "\n"
        if tag in source:
            require(rendered in source, "Network changed. Review local.nix or start in a fresh directory.")
        else:
            source = source.replace("  # @network@\n", rendered)
    source = source.replace("  # @disk@\n", f'  disko.devices.disk.main.device = "{paths[0]}";\n')
    source = source.replace("    # @key@\n", f'    "{public}"\n')
    json.dump({
        "local": source, "paths": paths, "bytes": int(size), "ipv4": defaults, "ipv6": defaults6,
        "interfaces": {
            i["ifname"]: {
                "mac": i.get("address"),
                "addresses": [a["local"] + "/" + str(a["prefixlen"])
                              for a in i["addr_info"] if a["scope"] == "global"],
            } for i in interfaces if i["ifname"] != "lo"
        },
    }, sys.stdout)


if __name__ == "__main__":
    try:
        main()
    except (KeyError, ValueError, TypeError) as error:
        raise SystemExit(f"Unsupported disk or network inventory ({error}). Check local.nix manually.")
