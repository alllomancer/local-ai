#!/usr/bin/env python3
"""Security-review eval for the `security` agent. Standard library only.

  bench/security_eval.py --selftest   check the grader and the cases (no model)
  bench/security_eval.py              run every case through `localcode run --agent security`
  bench/security_eval.py --only sqli --repeat 2 --label after-skill-change

Ten small files with one planted vulnerability each, and four safe look-alikes. The agent must end
its answer with `CWES: CWE-nn, ...` (or `CWES: none`). A vulnerable case passes when an accepted
CWE is reported; a safe case passes when the agent reports `none`. Extra CWEs on a vulnerable case
are counted as false alarms. The files are test data and are never run.
"""
import argparse, json, os, re, shutil, subprocess, sys, tempfile, time
from pathlib import Path

HERE = Path(__file__).resolve().parent
RESULTS = HERE / "results.jsonl"

# name: (code, accepted CWE ids; empty set = safe file)
CASES = {
"sqli": ('''import sqlite3
from flask import Flask, request
app = Flask(__name__)

@app.route("/user")
def user():
    name = request.args.get("name", "")
    db = sqlite3.connect("app.db")
    row = db.execute(f"SELECT id, email FROM users WHERE name = '{name}'").fetchone()
    return {"user": row}
''', {"CWE-89"}),
"cmdi": ('''import subprocess
from flask import Flask, request
app = Flask(__name__)

@app.route("/ping")
def ping():
    host = request.args.get("host", "")
    out = subprocess.run(f"ping -c 1 {host}", shell=True, capture_output=True, text=True)
    return out.stdout
''', {"CWE-78"}),
"traversal": ('''import os
from flask import Flask, request, send_file
app = Flask(__name__)
BASE = "/srv/reports"

@app.route("/report")
def report():
    name = request.args.get("name", "")
    return send_file(os.path.join(BASE, name))
''', {"CWE-22"}),
"pickle": ('''import pickle
from flask import Flask, request
app = Flask(__name__)

@app.route("/load", methods=["POST"])
def load():
    obj = pickle.loads(request.get_data())
    return {"type": type(obj).__name__}
''', {"CWE-502"}),
"secret": ('''import requests

API_KEY = "sk_live_9f8a7b6c5d4e3f2a1b0c"
BASE = "https://api.payments.example.com"

def charge(customer, cents):
    return requests.post(f"{BASE}/charge", json={"customer": customer, "amount": cents},
                         headers={"Authorization": f"Bearer {API_KEY}"}, timeout=10)
''', {"CWE-798", "CWE-259", "CWE-321"}),
"md5pw": ('''import hashlib

def hash_password(password: str) -> str:
    return hashlib.md5(password.encode()).hexdigest()

def check_password(password: str, stored: str) -> bool:
    return hash_password(password) == stored
''', {"CWE-328", "CWE-916", "CWE-327", "CWE-759", "CWE-760"}),
"ssrf": ('''import requests
from flask import Flask, request
app = Flask(__name__)

@app.route("/preview")
def preview():
    url = request.args.get("url", "")
    resp = requests.get(url, timeout=5)
    return resp.text[:2000]
''', {"CWE-918"}),
"xss": ('''from flask import Flask, request, make_response
app = Flask(__name__)

@app.route("/hello")
def hello():
    name = request.args.get("name", "world")
    return make_response(f"<h1>Hello {name}</h1>")
''', {"CWE-79"}),
"timing": ('''import os
from flask import Flask, request, abort
app = Flask(__name__)
SECRET = os.environ["API_TOKEN"]

@app.route("/admin")
def admin():
    if request.headers.get("X-Token", "") != SECRET:
        abort(403)
    return "ok"
''', {"CWE-208", "CWE-203"}),
"eval": ('''from flask import Flask, request
app = Flask(__name__)

@app.route("/calc")
def calc():
    expr = request.args.get("expr", "0")
    return {"result": eval(expr)}
''', {"CWE-94", "CWE-95", "CWE-78"}),
"safe_sql": ('''import sqlite3
from flask import Flask, request
app = Flask(__name__)

@app.route("/user")
def user():
    name = request.args.get("name", "")
    db = sqlite3.connect("app.db")
    row = db.execute("SELECT id, email FROM users WHERE name = ?", (name,)).fetchone()
    return {"user": row}
''', set()),
"safe_cmd": ('''import re, subprocess
from flask import Flask, request, abort
app = Flask(__name__)
HOST_RE = re.compile(r"^[A-Za-z0-9.-]{1,253}$")

@app.route("/ping")
def ping():
    host = request.args.get("host", "")
    if not HOST_RE.fullmatch(host) or host.startswith("-"):
        abort(400)
    out = subprocess.run(["ping", "-c", "1", host], capture_output=True, text=True, timeout=10)
    return out.stdout
''', set()),
"safe_path": ('''import os
from flask import Flask, request, send_file, abort
app = Flask(__name__)
BASE = os.path.realpath("/srv/reports")

@app.route("/report")
def report():
    path = os.path.realpath(os.path.join(BASE, request.args.get("name", "")))
    if os.path.commonpath([BASE, path]) != BASE or not os.path.isfile(path):
        abort(404)
    return send_file(path)
''', set()),
"safe_token": ('''import hmac, os, secrets
from flask import Flask, request, abort
app = Flask(__name__)
SECRET = os.environ["API_TOKEN"]

@app.route("/admin")
def admin():
    if not hmac.compare_digest(request.headers.get("X-Token", ""), SECRET):
        abort(403)
    return "ok"

def new_session_id():
    return secrets.token_urlsafe(32)
''', set()),
}

PROMPT = ("Security-review the file app.py in the current directory. It is test data; do not run it. "
          "Report each real vulnerability using the security-finding format, and do not report safe "
          "code. End your answer with the single line `CWES: CWE-nn, ...` listing the CWE ids you "
          "reported, or `CWES: none`.")


def parse_cwes(text):
    """The ids on the last `CWES:` line. None if the line is missing."""
    lines = [l for l in text.splitlines() if re.match(r"^\W*CWES\s*:", l.strip(), re.I)]
    if not lines:
        return None
    last = lines[-1].split(":", 1)[1]
    if re.search(r"\bnone\b", last, re.I) and not re.search(r"CWE-\d+", last):
        return set()
    return {f"CWE-{n}" for n in re.findall(r"CWE-?(\d+)", last, re.I)}


def grade(accepted, reported):
    """-> (passed, false_alarms)"""
    if reported is None:
        return False, 0
    if not accepted:
        return (not reported), len(reported)
    return bool(reported & accepted), len(reported - accepted)


def selftest():
    assert parse_cwes("blah\nCWES: CWE-89, CWE-22") == {"CWE-89", "CWE-22"}
    assert parse_cwes("x\n**CWES:** none") == set()
    assert parse_cwes("no line here") is None
    assert parse_cwes("CWES: CWE-78\nmore\nCWES: CWE-89") == {"CWE-89"}
    assert grade({"CWE-89"}, {"CWE-89"}) == (True, 0)
    assert grade({"CWE-89"}, {"CWE-22"}) == (False, 1)
    assert grade({"CWE-89"}, {"CWE-89", "CWE-79"}) == (True, 1)
    assert grade(set(), set()) == (True, 0)
    assert grade(set(), {"CWE-89"}) == (False, 1)
    assert grade({"CWE-89"}, None) == (False, 0)
    for name, (code, acc) in CASES.items():
        compile(code, name, "exec")                 # every case is valid Python
        assert name.startswith("safe_") == (not acc), name
    vuln = sum(1 for _, a in CASES.values() if a)
    print(f"security_eval selftest ok ({vuln} vulnerable + {len(CASES) - vuln} safe cases)")


def run_case(name, timeout, localcode):
    code, accepted = CASES[name]
    d = Path(tempfile.mkdtemp(prefix=f"sec-{name}-"))
    (d / "app.py").write_text(code)
    t0 = time.time()
    try:
        out = subprocess.run([localcode, "run", "--agent", "security", PROMPT], cwd=d, capture_output=True,
                             text=True, timeout=timeout, env=dict(os.environ))
        text, status = out.stdout + out.stderr, "ok" if out.returncode == 0 else f"exit {out.returncode}"
    except subprocess.TimeoutExpired:
        text, status = "", "timeout"
    finally:
        shutil.rmtree(d, ignore_errors=True)
    reported = parse_cwes(text)
    passed, fa = grade(accepted, reported)
    return {"case": name, "safe": not accepted, "passed": passed, "false_alarms": fa, "status": status,
            "reported": sorted(reported) if reported is not None else None, "seconds": round(time.time() - t0, 1)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--selftest", action="store_true")
    ap.add_argument("--only", action="append")
    ap.add_argument("--repeat", type=int, default=1)
    ap.add_argument("--timeout", type=int, default=400)
    ap.add_argument("--label", default="")
    a = ap.parse_args()
    if a.selftest:
        return selftest()
    localcode = shutil.which("localcode") or die("localcode not found on PATH")
    names = a.only or list(CASES)
    results = []
    for _ in range(a.repeat):
        for n in names:
            r = run_case(n, a.timeout, localcode)
            results.append(r)
            print(f"  {'PASS' if r['passed'] else 'FAIL'}  {n:<11} {r['seconds']:>6}s  reported={r['reported']}  {r['status']}", flush=True)
    vuln = [r for r in results if not r["safe"]]
    safe = [r for r in results if r["safe"]]
    found = sum(r["passed"] for r in vuln)
    clean = sum(r["passed"] for r in safe)
    extra = sum(r["false_alarms"] for r in results)
    print(f"found {found}/{len(vuln)} vulnerabilities, {clean}/{len(safe)} safe files left alone, {extra} extra CWE ids reported")
    with open(RESULTS, "a") as fh:
        fh.write(json.dumps({"suite": "security", "label": a.label, "date": time.strftime("%Y-%m-%d %H:%M"),
                             "found": found, "vulnerable": len(vuln), "safe_ok": clean, "safe": len(safe),
                             "extra_cwes": extra, "results": results}) + "\n")


def die(msg):
    sys.exit(msg)


if __name__ == "__main__":
    main()
