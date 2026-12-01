#!/usr/bin/env python3
"""Validate the fg_desk macro table against the looks' real manifests.

WHY THIS EXISTS. The desk's macro bank is declarative data: each entry names a
parameter and carries its min, max and DEFAULT, and the default is what the RST
pad writes. There is no host binding that reads a parameter's default, min or
max - `sentinel.get` returns a bare scalar - so the table cannot be derived at
run time and has to be checked offline instead. It has gone stale twice, and a
stale default means RST silently restores the wrong value.

The node -> module mapping is taken from the PROJECT FILE, never guessed from
names: G26_axial is drawn by modules/fg_plates, which no naming rule produces.

    python docs/check_desk.py          # report
    python docs/check_desk.py --fix    # rewrite defaults from the manifests

Exit code is 1 when anything is wrong, so it can gate a change.
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOOKS_LUAU = os.path.join(ROOT, "scripts", "packages", "desk_looks.luau")
FALLBACK = os.path.join(ROOT, "scripts", "fg_desk.luau")


def load_map():
    """node id -> module folder, from the saved project."""
    proj = os.path.join(ROOT, "fairground_techno.sentinel")
    with open(proj, encoding="utf-8") as fh:
        doc = json.load(fh)
    out = {}
    for p in doc.get("pipelines", []):
        pd = (p.get("parameters") or {}).get("project_dir")
        if pd:
            out[p["id"]] = pd.replace("\\", "/").split("/")[-1]
    return out


def load_manifest_params(module):
    """param name -> {min,max,default} for one module folder."""
    import yaml
    path = os.path.join(ROOT, "modules", module, "manifest.yaml")
    if not os.path.exists(path):
        return None
    with open(path, encoding="utf-8") as fh:
        doc = yaml.safe_load(fh)
    out = {}
    for p in doc.get("parameters") or []:
        if isinstance(p, dict) and "name" in p:
            out[p["name"]] = p
    return out


ENTRY = re.compile(
    r'\{\s*"(?P<label>[^"]*)"\s*,\s*"(?P<param>[^"]*)"\s*,'
    r'\s*(?P<min>-?[\d.]+)\s*,\s*(?P<max>-?[\d.]+)\s*,\s*(?P<def>-?[\d.]+)\s*\}'
)
BANK_START = re.compile(r'\["(?P<node>[A-Za-z0-9_]+)"\]\s*=\s*\{')


def read_table(path):
    """Split the table on bank STARTS, not on whole banks.

    A regex for a whole bank cannot be trusted here, because the entries are
    themselves brace-delimited: a lazy `.*?}` runs to the end of the table and
    folds every entry into whichever look comes first. That is exactly what the
    first version of this script did - it reported 104 macros on one look and
    101 false "NO SUCH PARAMETER" errors. Taking each bank as the text between
    one start and the next has no such failure mode.
    """
    with open(path, encoding="utf-8") as fh:
        src = fh.read()
    starts = [(m.start(), m.end(), m.group("node")) for m in BANK_START.finditer(src)]
    banks = {}
    for i, (_, body_at, node) in enumerate(starts):
        end = starts[i + 1][0] if i + 1 < len(starts) else len(src)
        rows = [mm.groupdict() for mm in ENTRY.finditer(src[body_at:end])]
        if rows:
            banks[node] = rows
    return src, banks


def main():
    fix = "--fix" in sys.argv
    path = LOOKS_LUAU if os.path.exists(LOOKS_LUAU) else FALLBACK
    src, banks = read_table(path)
    nodemap = load_map()
    problems, checked, fixes = [], 0, []

    for node in sorted(banks):
        module = nodemap.get(node)
        if not module:
            problems.append("%s: not a node in the saved project" % node)
            continue
        params = load_manifest_params(module)
        if params is None:
            problems.append("%s: modules/%s/manifest.yaml missing" % (node, module))
            continue
        for i, row in enumerate(banks[node], 1):
            checked += 1
            name = row["param"]
            tag = "%s macro %d (%s/%s)" % (node, i, module, name)
            p = params.get(name)
            if p is None:
                problems.append("%s: NO SUCH PARAMETER" % tag)
                continue
            lo, hi = p.get("min"), p.get("max")
            dv = p.get("default")
            rmin, rmax, rdef = float(row["min"]), float(row["max"]), float(row["def"])
            if lo is not None and rmin < float(lo) - 1e-9:
                problems.append("%s: min %g below manifest min %g" % (tag, rmin, float(lo)))
            if hi is not None and rmax > float(hi) + 1e-9:
                problems.append("%s: max %g above manifest max %g" % (tag, rmax, float(hi)))
            if isinstance(dv, (int, float)):
                if abs(rdef - float(dv)) > 1e-6:
                    problems.append("%s: DEFAULT %g but manifest says %g"
                                    % (tag, rdef, float(dv)))
                    fixes.append((row, float(dv)))

    print("checked %d macro entries across %d looks" % (checked, len(banks)))
    if fix and fixes:
        for row, want in fixes:
            old = ('{ "%s", "%s", %s, %s, %s }'
                   % (row["label"], row["param"], row["min"], row["max"], row["def"]))
            # Rewrite tolerating the original spacing.
            pat = re.compile(
                r'\{\s*"%s"\s*,\s*"%s"\s*,\s*%s\s*,\s*%s\s*,\s*%s\s*\}'
                % tuple(re.escape(x) for x in
                        (row["label"], row["param"], row["min"], row["max"], row["def"])))
            new = '{"%s","%s",%s,%s,%s}' % (row["label"], row["param"],
                                            row["min"], row["max"], repr(want))
            src, n = pat.subn(new, src, count=1)
            if n:
                print("  fixed %s/%s default -> %g" % (row["param"], row["label"], want))
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(src)
        print("rewrote", os.path.relpath(path, ROOT))
        return 0

    if problems:
        print("\n%d PROBLEM(S):" % len(problems))
        for p in problems:
            print("  " + p)
        return 1
    print("all macro entries agree with their manifests")
    return 0


if __name__ == "__main__":
    sys.exit(main())
