#!/usr/bin/env python3
"""Structural check for Home Assistant YAML (automations), run before anything is applied.

    localcode hacheck FILE.yaml        check a file (or `-` for stdin)
    localcode hacheck --text '<yaml>'   check YAML given as one argument (real newlines or \n)

Not a replacement for Home Assistant's own check (`ha core check`, or Developer tools > YAML >
Check configuration). It catches what small models get wrong: invalid YAML, an automation without
a trigger or action, mixed old/new key names, malformed entity ids, unquoted `on`/`off` states,
and risky actions (unlock, disarm, open garage) with no condition. Exit 0 = no errors (warnings
are printed), 1 = errors. Uses Ruby's YAML parser, which ships with macOS; nothing leaves the Mac.
"""
import json, re, subprocess, sys

ENTITY = re.compile(r"^[a-z_]+\.[a-z0-9_]+$")
RISKY = ("lock.unlock", "lock.open", "alarm_control_panel.alarm_disarm", "cover.open_cover",
         "homeassistant.restart", "shell_command.")
TRIGGER_KEYS = ("trigger", "triggers")
ACTION_KEYS = ("action", "actions")


def load(text):
    prog = "require 'yaml'; require 'json'; require 'date'; puts JSON.generate(YAML.safe_load(STDIN.read, aliases: true, permitted_classes: [Date, Time, Symbol]))"
    p = subprocess.run(["ruby", "-e", prog], input=text, capture_output=True, text=True)
    if p.returncode != 0:
        msg = (p.stderr.strip().splitlines() or ["YAML did not parse"])[0]
        return None, [f"YAML does not parse: {msg[:160]}"]
    return json.loads(p.stdout), []


def walk(node, path=""):
    if isinstance(node, dict):
        for k, v in node.items():
            yield from walk(v, f"{path}.{k}")
    elif isinstance(node, list):
        for i, v in enumerate(node):
            yield from walk(v, f"{path}[{i}]")
    else:
        yield path, node


def entity_ids(node):
    found = []
    if isinstance(node, dict):
        for k, v in node.items():
            if k == "entity_id":
                found += v if isinstance(v, list) else [v]
            else:
                found += entity_ids(v)
    elif isinstance(node, list):
        for v in node:
            found += entity_ids(v)
    return [e for e in found if isinstance(e, str)]


def check_automation(a, label):
    errs, warns = [], []
    if not isinstance(a, dict):
        return [f"{label}: not a mapping"], warns
    t = next((a[k] for k in TRIGGER_KEYS if k in a), None)
    act = next((a[k] for k in ACTION_KEYS if k in a), None)
    if t in (None, [], {}):
        errs.append(f"{label}: no trigger (`triggers:` or `trigger:`)")
    if act in (None, [], {}):
        errs.append(f"{label}: no action (`actions:` or `action:`)")
    if not a.get("alias") and not a.get("id"):
        warns.append(f"{label}: no alias or id")
    # Old (`platform:` / `service:`) and new (`trigger:` / `action:`) syntax both work, but not mixed.
    triggers = t if isinstance(t, list) else [t] if t else []
    old = any(isinstance(x, dict) and "platform" in x for x in triggers)
    new = any(isinstance(x, dict) and "trigger" in x for x in triggers)
    if old and new:
        errs.append(f"{label}: triggers mix `platform:` and `trigger:` styles")
    for x in triggers:
        if isinstance(x, dict) and not ("platform" in x or "trigger" in x):
            errs.append(f"{label}: a trigger has neither `trigger:` nor `platform:` (got keys {sorted(x)})")
    for eid in entity_ids(a):
        if not ENTITY.match(eid) and "{{" not in eid:
            errs.append(f"{label}: '{eid}' is not a valid entity id (domain.object_id, lowercase)")
    for path, val in walk(a):
        if val is True and re.search(r"\.(to|from|state)$", path):
            warns.append(f"{label}: {path} is boolean true; quote it: \"on\"")
        if val is False and re.search(r"\.(to|from|state)$", path):
            warns.append(f"{label}: {path} is boolean false; quote it: \"off\"")
    text = json.dumps(act)
    if any(r in text for r in RISKY) and not a.get("condition") and not a.get("conditions"):
        warns.append(f"{label}: risky action ({next(r for r in RISKY if r in text)}) with no condition; add presence or time guard")
    return errs, warns


def check(text):
    data, errs = load(text)
    warns = []
    if errs:
        return errs, warns
    items = data if isinstance(data, list) else [data]
    if isinstance(data, dict) and "automation" in data:
        items = data["automation"] if isinstance(data["automation"], list) else [data["automation"]]
    if not items or items == [None]:
        return ["file is empty"], warns
    for i, a in enumerate(items, 1):
        e, w = check_automation(a, f"automation {i}" + (f" ({a.get('alias')})" if isinstance(a, dict) and a.get("alias") else ""))
        errs += e
        warns += w
    return errs, warns


def main():
    args = sys.argv[1:]
    if not args or args[0] in ("-h", "--help"):
        print(__doc__)
        return
    if args[0] == "--text":      # the YAML as one argument; agents use this (a pipe would ask for permission)
        text = " ".join(args[1:]).replace("\\n", "\n")
    else:
        text = sys.stdin.read() if args[0] == "-" else open(args[0]).read()
    errs, warns = check(text)
    for e in errs:
        print("ERROR  " + e)
    for w in warns:
        print("WARN   " + w)
    print("OK" if not errs else f"{len(errs)} error(s)")
    sys.exit(1 if errs else 0)


if __name__ == "__main__":
    main()
