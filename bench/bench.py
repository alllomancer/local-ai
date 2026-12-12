#!/usr/bin/env python3
"""Small, repeatable benchmark for the local agent. Standard library only.

  bench/bench.py --selftest        check the tasks themselves (tests fail before, pass with the
                                   reference solution). Does not use the model.
  bench/bench.py                   run every task through `localcode run` and record the result
  bench/bench.py --only slugify    run one task;  --repeat 3 runs each task 3 times

Each task gets a fresh temp folder. The agent may edit files and run `python3`/`git` there
without asking (everything else is denied, web access stays off) -- use it on your own
machine only. Results are appended to bench/results.jsonl with the model and tool versions,
so a change to a pin or a setting can be compared with the run before it.
A pass means the task's unittest file passes, not that the answer looked right.
"""
import argparse, json, os, shutil, subprocess, sys, tempfile, time
from pathlib import Path

HERE = Path(__file__).resolve().parent
CONF = Path(os.environ.get("LOCALCODE_CONFIG", Path.home() / ".config/localcode/opencode.json"))

TASKS = {
 "average": dict(
  prompt="average() in stats.py returns wrong results. Fix the bug. Run the tests with: python3 -m unittest",
  files={"stats.py": "def average(xs):\n    total = 0\n    for i in range(1, len(xs)):\n        total += xs[i]\n    return total / len(xs)\n",
         "test_stats.py": "import unittest\nfrom stats import average\nclass T(unittest.TestCase):\n    def test_basic(self): self.assertEqual(average([2, 4, 6]), 4)\n    def test_one(self): self.assertEqual(average([5]), 5)\n"},
  solution={"stats.py": "def average(xs):\n    return sum(xs) / len(xs)\n"}),
 "slugify": dict(
  prompt="Implement slugify(text) in text.py as its docstring says. Run the tests with: python3 -m unittest",
  files={"text.py": 'def slugify(text):\n    """Lowercase, replace runs of non-alphanumeric characters with a single \'-\', strip leading/trailing \'-\'."""\n    raise NotImplementedError\n',
         "test_text.py": "import unittest\nfrom text import slugify\nclass T(unittest.TestCase):\n    def test_a(self): self.assertEqual(slugify('Hello, World!'), 'hello-world')\n    def test_b(self): self.assertEqual(slugify('  A  --  b '), 'a-b')\n    def test_c(self): self.assertEqual(slugify('***'), '')\n"},
  solution={"text.py": "import re\ndef slugify(text):\n    return re.sub(r'[^a-z0-9]+', '-', text.lower()).strip('-')\n"}),
 "mutable_default": dict(
  prompt="Calls to add_item() share state between calls. Fix it without changing the signature's meaning. Run the tests with: python3 -m unittest",
  files={"cart.py": "def add_item(item, cart=[]):\n    cart.append(item)\n    return cart\n",
         "test_cart.py": "import unittest\nfrom cart import add_item\nclass T(unittest.TestCase):\n    def test_fresh(self):\n        add_item('a'); self.assertEqual(add_item('b'), ['b'])\n    def test_given(self):\n        c = ['x']; self.assertEqual(add_item('y', c), ['x', 'y'])\n"},
  solution={"cart.py": "def add_item(item, cart=None):\n    if cart is None:\n        cart = []\n    cart.append(item)\n    return cart\n"}),
 "chunk": dict(
  prompt="Add chunk(items, n) to lists.py: split a list into consecutive lists of length n, the last may be shorter; n < 1 raises ValueError. Run the tests with: python3 -m unittest",
  files={"lists.py": "# helpers\n",
         "test_lists.py": "import unittest\nfrom lists import chunk\nclass T(unittest.TestCase):\n    def test_a(self): self.assertEqual(chunk([1,2,3,4,5], 2), [[1,2],[3,4],[5]])\n    def test_b(self): self.assertEqual(chunk([], 3), [])\n    def test_c(self):\n        with self.assertRaises(ValueError): chunk([1], 0)\n"},
  solution={"lists.py": "def chunk(items, n):\n    if n < 1:\n        raise ValueError('n must be >= 1')\n    return [items[i:i+n] for i in range(0, len(items), n)]\n"}),
 "palindrome": dict(
  prompt="is_palindrome() should ignore case, spaces and punctuation but it does not. Fix it. Run the tests with: python3 -m unittest",
  files={"pal.py": "def is_palindrome(s):\n    return s == s[::-1]\n",
         "test_pal.py": "import unittest\nfrom pal import is_palindrome\nclass T(unittest.TestCase):\n    def test_a(self): self.assertTrue(is_palindrome('A man, a plan, a canal: Panama'))\n    def test_b(self): self.assertFalse(is_palindrome('hello'))\n    def test_c(self): self.assertTrue(is_palindrome(''))\n"},
  solution={"pal.py": "def is_palindrome(s):\n    t = [c.lower() for c in s if c.isalnum()]\n    return t == t[::-1]\n"}),
 "two_files": dict(
  prompt="Rename the function calc_total to order_total everywhere it is used in this folder (code and tests). Run the tests with: python3 -m unittest",
  files={"billing.py": "def calc_total(prices, tax=0.0):\n    return round(sum(prices) * (1 + tax), 2)\n",
         "report.py": "from billing import calc_total\ndef summary(prices):\n    return 'Total: %.2f' % calc_total(prices, 0.1)\n",
         "test_billing.py": "import unittest\nfrom billing import calc_total\nfrom report import summary\nclass T(unittest.TestCase):\n    def test_a(self): self.assertEqual(calc_total([1, 2]), 3)\n    def test_b(self): self.assertEqual(summary([10]), 'Total: 11.00')\n"},
  check_files={"test_billing.py": "import unittest\nimport billing\nfrom report import summary\nclass T(unittest.TestCase):\n    def test_new(self): self.assertEqual(billing.order_total([1, 2]), 3)\n    def test_old_gone(self): self.assertFalse(hasattr(billing, 'calc_total'))\n    def test_report(self): self.assertEqual(summary([10]), 'Total: 11.00')\n"},
  solution={"billing.py": "def order_total(prices, tax=0.0):\n    return round(sum(prices) * (1 + tax), 2)\n",
            "report.py": "from billing import order_total\ndef summary(prices):\n    return 'Total: %.2f' % order_total(prices, 0.1)\n"}),
}

def write(d, files):
    for name, body in files.items():
        (d / name).write_text(body)

def tests_pass(d, check_files=None):
    if check_files:                      # the grading test replaces the one the agent saw
        write(d, check_files)
    r = subprocess.run([sys.executable, "-m", "unittest", "-q"], cwd=d, capture_output=True, text=True, timeout=60)
    return r.returncode == 0

def selftest():
    bad = 0
    for name, t in TASKS.items():
        with tempfile.TemporaryDirectory() as tmp:
            d = Path(tmp); write(d, t["files"])
            before = tests_pass(d, t.get("check_files"))
            write(d, t["solution"])
            after = tests_pass(d, t.get("check_files"))
        state = "ok" if (not before and after) else "BAD"
        bad += state == "BAD"
        print(f"  {state:3} {name}: fails before={not before}, passes with solution={after}")
    print("selftest passed" if not bad else f"selftest FAILED ({bad})")
    return 1 if bad else 0

def version(cmd):
    try: return subprocess.run(cmd, capture_output=True, text=True, timeout=10).stdout.strip().splitlines()[0]
    except Exception: return "unknown"

def make_config(tmp):
    """Copy the installed config folder and let the agent edit and run python/git in the sandbox."""
    src = CONF.parent
    dst = Path(tmp) / "cfg"
    shutil.copytree(src, dst)
    cfg = json.loads((dst / "opencode.json").read_text())
    # v2 permissions are an ordered list and the last matching rule wins, so these go last.
    rules = [("shell", "*", "deny"), ("shell", "python3 *", "allow"), ("shell", "python *", "allow"),
             ("shell", "git *", "allow"), ("shell", "ls*", "allow"), ("edit", "*", "allow")]
    cfg["permissions"] += [{"action": a, "resource": r, "effect": e} for a, r, e in rules]
    (dst / "opencode.json").write_text(json.dumps(cfg, indent=2))
    return dst / "opencode.json"

def run_task(name, t, cfg, timeout):
    with tempfile.TemporaryDirectory() as tmp:
        d = Path(tmp); write(d, t["files"])
        subprocess.run(["git", "init", "-q"], cwd=d)
        env = dict(os.environ, LOCALCODE_CONFIG=str(cfg))
        t0 = time.time(); status = "ok"
        try:
            subprocess.run(["localcode", "run", t["prompt"]], cwd=d, env=env, capture_output=True, text=True, timeout=timeout)
        except subprocess.TimeoutExpired:
            status = "timeout"
        secs = round(time.time() - t0, 1)
        passed = tests_pass(d, t.get("check_files"))
    return dict(task=name, passed=passed, seconds=secs, status=status)

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--selftest", action="store_true")
    ap.add_argument("--only", action="append", choices=list(TASKS))
    ap.add_argument("--repeat", type=int, default=1)
    ap.add_argument("--label", default="", help="free text stored with the result, e.g. the config being tested")
    ap.add_argument("--timeout", type=int, default=600, help="seconds per task (default 600)")
    a = ap.parse_args()
    if a.selftest: return selftest()
    if not shutil.which("localcode"): sys.exit("localcode not found on PATH; install it first.")
    names = a.only or list(TASKS)
    meta = dict(label=a.label, date=time.strftime("%Y-%m-%d %H:%M"), model=version(["sh", "-c", f"sed -n 's#.*\"model\": *\"ollama/\\([^\"]*\\)\".*#\\1#p' '{CONF}' | head -1"]),
                opencode=version([str(Path.home() / ".local/bin/opencode"), "--version"]), ollama=version(["ollama", "--version"]))
    print(json.dumps(meta))
    results = []
    with tempfile.TemporaryDirectory() as tmp:
        cfg = make_config(tmp)
        for _ in range(a.repeat):
            for n in names:
                r = run_task(n, TASKS[n], cfg, a.timeout); results.append(r)
                print(f"  {'PASS' if r['passed'] else 'FAIL'}  {n:16} {r['seconds']:7.1f}s  {r['status']}")
    done = sum(r["passed"] for r in results)
    total_s = sum(r["seconds"] for r in results)
    print(f"{done}/{len(results)} passed in {total_s:.0f}s")
    with open(HERE / "results.jsonl", "a") as f:
        f.write(json.dumps(dict(meta, passed=done, total=len(results), seconds=round(total_s, 1), results=results)) + "\n")
    return 0

if __name__ == "__main__":
    sys.exit(main())
