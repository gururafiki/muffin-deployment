#!/usr/bin/env python3
"""Every provider the ingestion asks through http-cache has a location there, proxied to the same host.

muffin-ingest reaches a provider at `HTTP_CACHE_URL/<name>`, for the names in its
`settings.CACHE_LOCATIONS`, and refuses any other name. A name listed there with no `location` in
`stack/proxy/nginx.conf` is a 404 from our own proxy that reads as the provider's. The two live in two
repos, so this reads the ingestion's `main`.

    check_cache_locations.py <muffin-ingest checkout>

A location nothing lists is a WARNING, not a failure: a new provider's location ships here before the
code that asks for it.
"""
import ast
import pathlib
import re
import sys

#: Asked by the agent, not by the ingestion (`OPENBB_MCP_URL`).
OTHERS = {"mcp"}


def asked(settings: str) -> dict[str, str]:
    for node in ast.parse(settings).body:
        target = getattr(node, "target", None) or (getattr(node, "targets", None) or [None])[0]
        if getattr(target, "id", None) == "CACHE_LOCATIONS":
            return ast.literal_eval(node.value)
    raise SystemExit("::error::muffin-ingest's settings.py holds no CACHE_LOCATIONS")


def served(conf: str) -> dict[str, set[str]]:
    """location name -> the hosts its blocks proxy to (one provider may have several paths)."""
    out: dict[str, set[str]] = {}
    for m in re.finditer(r"^    location /([a-z-]+)/[^{]*\{(.*?)^    \}", conf, re.M | re.S):
        out.setdefault(m[1], set()).update(re.findall(r'set \$up "([^":]+)', m[2]))
    return {name: hosts for name, hosts in out.items() if hosts}


def problems(asks: dict[str, str], serves: dict[str, set[str]]) -> tuple[list[str], list[str]]:
    wrong = [f"{n}: no location" for n in sorted(set(asks) - set(serves))]
    wrong += [f"{n}: asked for {asks[n]}, proxied to {', '.join(sorted(serves[n]))}"
              for n in sorted(set(asks) & set(serves)) if serves[n] != {asks[n]}]
    return wrong, sorted(set(serves) - set(asks) - OTHERS)


def self_test() -> None:
    conf = ('    location /sec/ {\n        set $up "www.sec.gov";\n    }\n'
            '    location /yahoo/v8/chart {\n        set $up "q2";\n    }\n'
            '    location /yahoo/ {\n        set $up "q2";\n    }\n'
            '    location /mcp/ {\n        set $up "openbb-mcp:8001";\n    }\n')
    serves = served(conf)
    assert problems({"sec": "www.sec.gov", "yahoo": "q2"}, serves) == ([], []), serves
    assert problems({"sec": "www.sec.gov", "yahoo": "q2", "dart": "d"}, serves)[0] == ["dart: no location"]
    assert problems({"sec": "data.sec.gov", "yahoo": "q2"}, serves)[0]
    assert problems({"sec": "www.sec.gov"}, serves)[1] == ["yahoo"]
    print("  self-test passed")


if __name__ == "__main__":
    if "--self-test" in sys.argv:
        self_test()
        sys.exit(0)
    settings = next(pathlib.Path(sys.argv[1]).glob("libs/*/src/muffin_ingest/settings.py"))
    asks = asked(settings.read_text())
    wrong, unused = problems(asks, served(pathlib.Path("stack/proxy/nginx.conf").read_text()))
    if unused:
        print(f"::warning::locations the ingestion does not ask: {', '.join(unused)}")
    if wrong:
        print("::error::" + "; ".join(wrong))
        sys.exit(1)
    print(f"  ok  {len(asks)} providers, each with a location that proxies to its host")
