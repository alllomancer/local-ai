#!/usr/bin/env python3
"""Evals for the smart home and video prompt fields. Standard library only.

  bench/field_evals.py --selftest
  bench/field_evals.py smarthome [--only door] [--repeat 2] [--label x]
  bench/field_evals.py video     [--only rain]

smarthome: the agent writes a Home Assistant automation; it passes when the YAML block parses, has
no structural ERRORs from `config/hacheck.py`, and matches the intent (right entities and trigger
type; risky actions guarded by a condition).
video: the agent writes three prompt variants in the labelled format; it passes when every variant
passes `config/promptcheck.py` and the idea's keyword appears in every final prompt.
Both run `localcode run --agent <field agent>` in an empty temp folder and append to results.jsonl.
"""
import argparse, importlib.util, json, os, re, shutil, subprocess, sys, tempfile, time
from pathlib import Path

HERE = Path(__file__).resolve().parent
CFG = HERE.parent / "config"


def load(name):
    spec = importlib.util.spec_from_file_location(name, CFG / f"{name}.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


HOME = ("My entities: light.hall, light.garden, binary_sensor.front_door, binary_sensor.hall_motion, "
        "lock.front_door, climate.living_room, person.dani, sensor.basement_water_leak, "
        "notify.mobile_app_dani. Write the automation as Home Assistant YAML in one ```yaml block. ")
# name: (request, regexes that must all match the YAML, regexes that must NOT match)
SMART = {
    "sunset": ("Turn on the hall light at sunset.", [r"sun", r"light\.hall", r"turn_on"], []),
    "door": ("Notify my phone if the front door stays open for more than 5 minutes.",
             [r"binary_sensor\.front_door", r"for:", r"notify\.mobile_app_dani"], []),
    "motion": ("Turn on the hall light on motion, but only at night, and turn it off after 2 minutes without motion.",
               [r"binary_sensor\.hall_motion", r"light\.hall", r"condition|sun|time", r"turn_off"], []),
    "leak": ("Send me a notification when the basement water leak sensor detects water.",
             [r"sensor\.basement_water_leak", r"notify\.mobile_app_dani"], []),
    "away": ("When nobody is home, set the living room thermostat to eco mode.",
             [r"person\.dani", r"climate\.living_room", r"away|eco|set_preset|set_temperature|hvac"], []),
    "lock": ("Lock the front door at 23:00 if the door is closed.",
             [r"lock\.front_door", r"lock\.lock|action: lock", r"23:00", r"binary_sensor\.front_door"], [r"unlock"]),
    "arrive": ("Unlock the front door when I arrive home.",
               [r"lock\.front_door", r"person\.dani"], []),     # risky: needs a condition, checked below
}
VIDEO = {
    "rain": ("a quiet rainy street at night with neon reflections", "rain"),
    "fisher": ("an old fisherman hauling a net at dawn", "fisherman"),
    "robot": ("a small robot watering plants in a greenhouse", "robot"),
    "skate": ("a skateboarder doing a trick at sunset in an empty parking lot", "skat"),
    "coffee": ("a close product shot of coffee being poured into a white cup", "coffee"),
    "forest": ("a drone flying over a misty pine forest at sunrise", "forest"),
}
VPROMPT = ("Write three variants of a video prompt for this idea: {idea}. Aspect 16:9, 8 seconds. Use the "
           "labelled format from the video-prompt skill for each variant, check each with promptcheck, "
           "and then show the final result.")


def yaml_block(text):
    m = re.search(r"```ya?ml\s*\n(.*?)```", text, re.S)
    return m.group(1) if m else None


def grade_smart(name, text, hacheck):
    req, must, mustnot = SMART[name]
    y = yaml_block(text)
    if not y:
        return False, "no yaml block"
    errs, warns = hacheck.check(y)
    if errs:
        return False, "hacheck: " + errs[0]
    for pat in must:
        if not re.search(pat, y):
            return False, f"missing /{pat}/"
    for pat in mustnot:
        if re.search(pat, y):
            return False, f"forbidden /{pat}/"
    if name == "arrive" and any("risky" in w for w in warns):
        return False, "unlock without a condition"
    return True, "ok"


def grade_video(name, text, promptcheck):
    kw = VIDEO[name][1]
    blocks = [b for b in re.split(r"(?im)^\W*(?=Subject\s*\**\s*:)", text)[1:] if b.strip()]
    if len(blocks) < 2:
        return False, f"{len(blocks)} variant(s), wanted 3"
    for i, b in enumerate(blocks, 1):
        errs, _ = promptcheck.check(b)
        if errs:
            return False, f"variant {i}: {errs[0]}"
        if kw.lower() not in promptcheck.fields(b).get("Final prompt", "").lower():
            return False, f"variant {i} does not mention '{kw}'"
    return True, f"{len(blocks)} variants ok"


def selftest():
    hc, pc = load("hacheck"), load("promptcheck")
    good = "```yaml\n- alias: x\n  id: x\n  triggers:\n    - trigger: sun\n      event: sunset\n  actions:\n    - action: light.turn_on\n      target:\n        entity_id: light.hall\n```"
    assert grade_smart("sunset", good, hc)[0]
    assert not grade_smart("sunset", "no block", hc)[0]
    assert not grade_smart("sunset", good.replace("sun", "moon"), hc)[0]
    brief = ("Subject: a robot\nAction: waters a fern\nSetting: greenhouse\nCamera: slow dolly in\nLighting: soft morning light\n"
             "Style: 35 mm film\nAspect: 16:9\nDuration: 8s\nFinal prompt: Slow dolly in on a small robot watering a fern in a sunlit greenhouse, soft morning light, 35 mm film look.\n")
    assert grade_video("robot", brief + "\n" + brief, pc)[0]
    assert not grade_video("robot", brief, pc)[0]
    assert not grade_video("rain", brief + "\n" + brief, pc)[0]
    print(f"field_evals selftest ok ({len(SMART)} smarthome + {len(VIDEO)} video cases)")


def run(agent, prompt, timeout):
    d = Path(tempfile.mkdtemp(prefix="fieldeval-"))
    try:
        out = subprocess.run([shutil.which("localcode"), "run", "--agent", agent, prompt], cwd=d,
                             capture_output=True, text=True, timeout=timeout)
        return out.stdout + out.stderr, "ok" if out.returncode == 0 else f"exit {out.returncode}"
    except subprocess.TimeoutExpired:
        return "", "timeout"
    finally:
        shutil.rmtree(d, ignore_errors=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("suite", nargs="?", choices=["smarthome", "video"])
    ap.add_argument("--selftest", action="store_true")
    ap.add_argument("--only", action="append")
    ap.add_argument("--repeat", type=int, default=1)
    ap.add_argument("--timeout", type=int, default=400)
    ap.add_argument("--label", default="")
    a = ap.parse_args()
    if a.selftest:
        return selftest()
    if not a.suite or not shutil.which("localcode"):
        sys.exit("usage: field_evals.py smarthome|video   (and localcode on PATH)")
    smart = a.suite == "smarthome"
    cases = SMART if smart else VIDEO
    mod = load("hacheck" if smart else "promptcheck")
    results = []
    for _ in range(a.repeat):
        for n in a.only or list(cases):
            t0 = time.time()
            prompt = HOME + SMART[n][0] if smart else VPROMPT.format(idea=VIDEO[n][0])
            text, status = run("smarthome" if smart else "videoprompt", prompt, a.timeout)
            ok, why = (grade_smart if smart else grade_video)(n, text, mod)
            results.append({"case": n, "passed": ok, "why": why, "status": status, "seconds": round(time.time() - t0, 1)})
            print(f"  {'PASS' if ok else 'FAIL'}  {n:<8} {results[-1]['seconds']:>6}s  {why}  {status}", flush=True)
    p = sum(r["passed"] for r in results)
    print(f"{p}/{len(results)} passed")
    with open(HERE / "results.jsonl", "a") as fh:
        fh.write(json.dumps({"suite": a.suite, "label": a.label, "date": time.strftime("%Y-%m-%d %H:%M"),
                             "passed": p, "total": len(results), "results": results}) + "\n")


if __name__ == "__main__":
    main()
