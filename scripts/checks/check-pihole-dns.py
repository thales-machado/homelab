#!/usr/bin/env python3
"""Validate pihole-dns.yaml before it reaches Pi-hole.

Every push of that file is applied to the LAN's DNS by the sync workflow, so a
bad record here breaks name resolution for the whole house. Exit 1 on any error.
Rules: docs/conventions/dns.md and the LAN plan in docs/architecture/network.md.
"""
import ipaddress
import re
import sys
from pathlib import Path

import yaml

DEFAULT = Path(__file__).resolve().parents[2] / "docker/services/platform/networking/pi-hole/config/pihole-dns.yaml"
LAN = ipaddress.ip_network("192.168.15.0/24")
DHCP_POOL = (ipaddress.ip_address("192.168.15.20"), ipaddress.ip_address("192.168.15.119"))
SUFFIX = ".lan.thalespm.me"
# Public names that also resolve locally (split horizon): inside the house they
# reach Traefik, outside they reach only what the Cloudflare Tunnel routes.
# Each one is a decision (docs/conventions/dns.md), so the list lives here.
SPLIT_HORIZON = {"auth.thalespm.me", "n8n.thalespm.me"}
LABEL = re.compile(r"^[a-z0-9]([a-z0-9-]*[a-z0-9])?$")
BANNER = re.compile(r"^\s*# --- (.+) ---\s*$")
DOMAIN_LINE = re.compile(r"^\s*-\s*domain:\s*(\S+)\s*$")


def check(path: Path) -> list[str]:
    text = path.read_text(encoding="utf-8")
    errors = []
    try:
        data = yaml.safe_load(text)
    except yaml.YAMLError as e:
        return [f"invalid YAML: {e}"]
    records = (data or {}).get("records")
    if not isinstance(records, list) or not records:
        return ["no 'records' list"]

    seen = {}
    for i, r in enumerate(records, 1):
        where = f"record {i}"
        if not isinstance(r, dict) or set(r) != {"domain", "ip"}:
            errors.append(f"{where}: must have exactly 'domain' and 'ip', got {r!r}")
            continue
        domain, ip = str(r["domain"]), str(r["ip"])
        where = f"{where} ({domain})"
        if domain in SPLIT_HORIZON:
            pass
        elif not domain.endswith(SUFFIX) or not all(LABEL.match(p) for p in domain[: -len(SUFFIX)].split(".")):
            errors.append(f"{where}: domain must be lowercase labels ending in {SUFFIX} (or be in SPLIT_HORIZON)")
        if domain in seen:
            errors.append(f"{where}: duplicate of record {seen[domain]}")
        seen.setdefault(domain, i)
        try:
            addr = ipaddress.ip_address(ip)
        except ValueError:
            errors.append(f"{where}: invalid IP {ip!r}")
            continue
        if addr not in LAN:
            errors.append(f"{where}: {ip} is outside {LAN}")
        elif DHCP_POOL[0] <= addr <= DHCP_POOL[1]:
            errors.append(f"{where}: {ip} is in the DHCP pool, it can change")

    banner, group = None, []
    for line in text.splitlines() + ["# --- end ---"]:
        b = BANNER.match(line)
        if b:
            if group != sorted(group):
                errors.append(f"banner '{banner}': not in alphabetical order, expected {', '.join(sorted(group))}")
            banner, group = b.group(1), []
            continue
        d = DOMAIN_LINE.match(line)
        if d:
            if banner is None:
                errors.append(f"{d.group(1)}: record before the first '# --- Category ---' banner")
            group.append(d.group(1))
    return errors


def main() -> int:
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT
    errors = check(path)
    for e in errors:
        print(f"{path.name}: {e}", file=sys.stderr)
    if not errors:
        print(f"{path.name}: OK")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
