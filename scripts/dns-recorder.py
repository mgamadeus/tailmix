#!/usr/bin/env python3
"""Read-only recorder for a Mac's name lookups around a change of tailmix's DNS mode.

It changes nothing. Names are asked through the system's own path (getaddrinfo and
gethostbyaddr), because dig, host and nslookup do not see per-zone DNS on macOS. What to
ask is read from the local service's status; the names end up only in the output file,
so keep that file out of the repository.

Usage: python3 -I scripts/dns-recorder.py <out.tsv> [seconds between samples; 0 = one sample] [extra name ...]
Extra names: a name of a routed domain, a name only the local network knows.
See docs/dns-default-route-plan.md, "The recorder".
"""
import json, os, socket, subprocess, sys, time, datetime, re, secrets

TAILMIX = "/usr/local/bin/tailmix"
RESOLVER = "100.127.0.53"

def now():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

def run(cmd, timeout=8):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout).stdout
    except Exception:
        return ""

def lookup(name):
    t = time.monotonic()
    try:
        infos = socket.getaddrinfo(name, None, proto=socket.IPPROTO_TCP)
        addrs = sorted({i[4][0] for i in infos})
        res = ",".join(addrs[:3]) or "empty"
    except socket.gaierror as e:
        res = "ERR:%s" % e.errno
    except Exception as e:
        res = "ERR:%s" % type(e).__name__
    return res, int((time.monotonic() - t) * 1000)

def reverse(ip):
    t = time.monotonic()
    try:
        res = socket.gethostbyaddr(ip)[0]
    except Exception as e:
        res = "ERR:%s" % getattr(e, "errno", type(e).__name__)
    return res, int((time.monotonic() - t) * 1000)

def scutil():
    out = run(["/usr/sbin/scutil", "--dns"])
    first = out.split("DNS configuration (for scoped queries)")[0]
    blocks = re.split(r"\nresolver #\d+\n", "\n" + first)[1:]
    total = len(blocks)
    tailmix = [b for b in blocks if RESOLVER in b]
    unscoped_tailmix = [b for b in tailmix if "domain   :" not in b]
    first_ns = re.search(r"nameserver\[0\] : (\S+)", blocks[0]).group(1) if blocks and "nameserver[0]" in blocks[0] else "-"
    return total, len(tailmix), len(unscoped_tailmix), first_ns

def resolver_dir():
    try:
        names = [n for n in os.listdir("/etc/resolver")]
    except FileNotFoundError:
        return 0, "-"
    newest = max((os.stat(os.path.join("/etc/resolver", n)).st_mtime for n in names), default=0)
    stamp = datetime.datetime.fromtimestamp(newest, datetime.timezone.utc).strftime("%H:%M:%SZ") if newest else "-"
    return len(names), stamp

def lan_server():
    out = run(["/usr/sbin/scutil", "--dns"])
    scoped = out.split("DNS configuration (for scoped queries)")[-1]
    m = re.search(r"nameserver\[0\] : (\S+)", scoped)
    return m.group(1) if m else ""

def direct(server, name="www.apple.com"):
    t = time.monotonic()
    out = run(["/usr/bin/dig", "+time=2", "+tries=1", name, "@" + server], timeout=6)
    m = re.search(r"status: (\w+)", out)
    return (m.group(1) if m else "NO-ANSWER"), int((time.monotonic() - t) * 1000)

def service():
    raw = run([TAILMIX, "status", "--json"])
    try:
        st = json.loads(raw)
    except Exception:
        return "-", "-"
    d = st.get("dnsRoutes") or {}
    zones = {e.get("domain") for k in ("bindings", "imported", "automatic") for e in (d.get(k) or [])
             if e.get("domain") not in (None, ".")}
    err = "yes" if re.search(r'"reconcileError"\s*:\s*"[^"]+"', raw) else "no"
    return len(zones), err

def targets(extra):
    t = []
    try:
        st = json.loads(run([TAILMIX, "status", "--json"]))
    except Exception:
        st = {}
    for i, p in enumerate(st.get("profiles") or []):
        own = (p.get("selfDnsName") or "").rstrip(".")
        if own:
            t.append(("tailnet%d-own-name" % (i + 1), "fwd", own))
            t.append(("tailnet%d-short-name" % (i + 1), "fwd", own.split(".")[0]))
        if own:
            t.append(("tailnet%d-reverse-of-own-name" % (i + 1), "revname", own))
    gw = re.search(r"gateway: (\S+)", run(["/sbin/route", "-n", "get", "default"]))
    if gw:
        t.append(("lan-gateway-reverse", "rev", gw.group(1)))
    t.append(("ordinary", "fwd", "www.apple.com"))
    t.append(("captive", "fwd", "captive.apple.com"))
    t.append(("uncached", "rand", "example.com"))
    t.append(("ordinary-at-tailmix", "direct", RESOLVER))
    lan = lan_server()
    if lan:
        t.append(("ordinary-at-lan-server", "direct", lan))
    for n in extra:
        t.append(("extra", "fwd", n))
    return t

def main():
    out = sys.argv[1]
    every = float(sys.argv[2]) if len(sys.argv) > 2 else 0
    extra = sys.argv[3:]
    ts = targets(extra)
    new = not os.path.exists(out)
    with open(out, "a") as f:
        if new:
            f.write("time\tresolvers\ttailmix\ttailmix_unscoped\tfirst_ns\tfiles\tnewest_file\tzones\treconcile_error\t" +
                    "\t".join("%s\tms" % label for label, _, _ in ts) + "\n")
            f.write("# targets: " + " | ".join("%s=%s" % (l, n) for l, _, n in ts) + "\n")
        while True:
            row = [now()] + [str(x) for x in scutil()] + [str(x) for x in resolver_dir()] + [str(x) for x in service()]
            for label, kind, name in ts:
                if kind == "fwd":
                    res, ms = lookup(name)
                elif kind == "rand":
                    res, ms = lookup(secrets.token_hex(6) + "." + name)
                elif kind == "direct":
                    res, ms = direct(name)
                elif kind == "revname":
                    a, _ = lookup(name)
                    res, ms = reverse(a.split(",")[0]) if not a.startswith("ERR") else (a, 0)
                else:
                    res, ms = reverse(name)
                row += [res, str(ms)]
            f.write("\t".join(row) + "\n"); f.flush()
            if not every:
                break
            time.sleep(every)

if __name__ == "__main__":
    main()
