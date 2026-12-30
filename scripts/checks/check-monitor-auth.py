#!/usr/bin/env python3
"""Block monitors that an Authentik login would turn into false results.

An app behind Authentik answers 401 or a login redirect on "/", so a monitor of
it must hit a health path on the container itself, never "/" and never the
protected hostname (forward-auth redirects it to the login page, which is 200).
Rules: docs/conventions/observability.md. Exit 1 on any violation.
"""
import ast
import re
import sys
from pathlib import Path
from urllib.parse import urlparse

import yaml

ROOT = Path(__file__).resolve().parents[2]
AUTHENTIK_TF = ROOT / "terraform/authentik"
FRAGMENTS = ROOT / "docker/services"
KUMA = ROOT / "scripts/setup/setup-uptime-kuma.py"
PROMETHEUS = ROOT / "docker/services/observability/metrics/victoriametrics/prometheus.yml"

APP_URL = re.compile(r'^\s*(?:meta_launch_url|external_host)\s*=\s*"(https?://[^"$]+)"', re.M)
APP_HOST = re.compile(r'\bhost\s*=\s*"([a-z0-9.-]+)"')
HOST_RULE = re.compile(r"Host\(`([^`]+)`\)")


def protected_hosts() -> set[str]:
    hosts = set()
    for tf in AUTHENTIK_TF.glob("*.tf"):
        text = tf.read_text(encoding="utf-8")
        hosts |= {urlparse(u).hostname for u in APP_URL.findall(text)} | set(APP_HOST.findall(text))
    return hosts - oidc_hosts()


def oidc_hosts() -> set[str]:
    """Hosts of local.oidc_apps: the app logs in by itself, so only "/" (its
    login page) is a false result; a health path on the same host is fine."""
    text = (AUTHENTIK_TF / "locals.tf").read_text(encoding="utf-8")
    start = text.find("oidc_apps = {")
    return set(APP_HOST.findall(text[start:])) if start != -1 else set()


def labels_of(service: dict) -> dict:
    labels = service.get("labels") or {}
    if isinstance(labels, list):
        labels = dict(item.split("=", 1) for item in labels if "=" in item)
    return labels


def containers_by_host() -> dict[str, set[str]]:
    result: dict[str, set[str]] = {}
    for fragment in FRAGMENTS.rglob("*.y*ml"):
        try:
            data = yaml.safe_load(fragment.read_text(encoding="utf-8"))
        except yaml.YAMLError:
            continue
        services = data.get("services") if isinstance(data, dict) else None
        if not isinstance(services, dict):
            continue
        for key, svc in services.items():
            if not isinstance(svc, dict):
                continue
            names = {key, svc.get("container_name") or key}
            for label, value in labels_of(svc).items():
                if label.startswith("traefik.http.routers.") and label.endswith(".rule"):
                    for host in HOST_RULE.findall(str(value)):
                        result.setdefault(host, set()).update(names)
    return result


def kuma_urls() -> list[tuple[str, str]]:
    tree = ast.parse(KUMA.read_text(encoding="utf-8"))
    for node in tree.body:
        if isinstance(node, ast.Assign) and any(getattr(t, "id", None) == "MONITORS" for t in node.targets):
            monitors = ast.literal_eval(node.value)
            return [(m[0], m[1]) for m in monitors if str(m[1]).startswith("http")]
    sys.exit(f"{KUMA}: MONITORS not found")


def blackbox_urls() -> list[tuple[str, str]]:
    config = yaml.safe_load(PROMETHEUS.read_text(encoding="utf-8"))
    urls = []
    for job in config.get("scrape_configs", []):
        if job.get("metrics_path") != "/probe":
            continue
        for static in job.get("static_configs", []):
            urls += [(job["job_name"], t) for t in static.get("targets", []) if t.startswith("http")]
    return urls


def main() -> int:
    hosts = protected_hosts()
    oidc = oidc_hosts()
    containers = set().union(*(containers_by_host().get(h, set()) for h in hosts | oidc))
    login_pages = oidc | containers
    errors = []
    for source, (name, url) in [("uptime-kuma", u) for u in kuma_urls()] + [("blackbox", u) for u in blackbox_urls()]:
        parsed = urlparse(url)
        if parsed.hostname in hosts:
            errors.append(f"{source} '{name}': {url} goes through Authentik; monitor the container's health path")
        elif parsed.hostname in login_pages and parsed.path in ("", "/"):
            errors.append(f"{source} '{name}': {url} is behind Authentik; use a health path that needs no login")
    for e in errors:
        print(f"monitor-auth: {e}")
    print(f"monitor-auth: {'FAIL' if errors else 'OK'} ({len(hosts)} protected hosts, {len(containers)} containers)")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
