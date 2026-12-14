#!/usr/bin/env python3
"""Check a video-prompt brief before you paste it into a video model.

    localcode promptcheck FILE|-  [--model generic]
    localcode promptcheck --text '<brief>'   brief as one argument (real newlines or \n)

The brief must have these labelled lines (the videoprompt agent writes them):
  Subject: / Action: / Setting: / Camera: / Lighting: / Style: / Aspect: / Duration: / Final prompt:
Checks: every label present and non-empty; Aspect and Duration allowed by the model profile;
Final prompt within the profile's character limit, mentions a camera term, has no banned terms
and no negations ("no", "without") that models often turn into the thing they name.
Profiles live in video-models.json next to this file: they are starting values, edit them to
match your tool. Exit 0 = no errors, 1 = errors.
"""
import json, os, re, sys

LABELS = ["Subject", "Action", "Setting", "Camera", "Lighting", "Style", "Aspect", "Duration", "Final prompt"]
CAMERA = ("close-up", "close up", "wide shot", "medium shot", "tracking", "dolly", "pan", "tilt", "handheld", "static",
          "crane", "aerial", "drone", "zoom", "pull back", "push in", "over-the-shoulder", "low angle", "high angle",
          "eye-level", "macro", "establishing", "orbit", "rack focus", "slow motion", "time-lapse")


def profile(name):
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "video-models.json")
    try:
        data = json.load(open(path))
    except (OSError, ValueError):
        data = {}
    return data.get(name) or {"max_chars": 1000, "aspects": ["16:9", "9:16", "1:1"], "min_seconds": 2,
                              "max_seconds": 20, "avoid": []}


def fields(text):
    out = {}
    for lab in LABELS:
        m = re.search(rf"^\W*{re.escape(lab)}\s*\**\s*:\s*\**\s*(.+?)\s*$", text, re.I | re.M)
        if m:
            out[lab] = m.group(1).strip().strip("*").strip()
    # Final prompt may continue on following lines until a blank line.
    m = re.search(r"^\W*Final prompt\s*\**\s*:\s*\**\s*(.+?)(?:\n\s*\n|\Z)", text, re.I | re.M | re.S)
    if m:
        out["Final prompt"] = " ".join(m.group(1).split()).strip("*").strip()
    return out


def check(text, model="generic"):
    p, f = profile(model), fields(text)
    errs, warns = [], []
    for lab in LABELS:
        if not f.get(lab):
            errs.append(f"missing '{lab}:'")
    fp = f.get("Final prompt", "")
    if fp:
        if len(fp) > p["max_chars"]:
            errs.append(f"final prompt is {len(fp)} characters, the profile allows {p['max_chars']}")
        if not any(c in fp.lower() for c in CAMERA):
            errs.append("final prompt names no camera shot or movement")
        for bad in p.get("avoid", []):
            if bad.lower() in fp.lower():
                errs.append(f"final prompt contains avoided term '{bad}'")
        neg = re.findall(r"\b(no|not|without|don't|never)\s+\w+", fp, re.I)
        if neg:
            warns.append("negation in the final prompt (" + ", ".join(sorted({n if isinstance(n, str) else n[0] for n in neg}))
                         + "): say what you want instead of what to avoid")
        if len(fp.split()) < 12:
            warns.append("final prompt is very short; add subject detail, setting and light")
    if f.get("Aspect") and f["Aspect"].replace(" ", "") not in p["aspects"]:
        errs.append(f"aspect '{f['Aspect']}' not in {p['aspects']}")
    if f.get("Duration"):
        m = re.search(r"(\d+(?:\.\d+)?)", f["Duration"])
        if not m:
            errs.append("duration has no number")
        elif not p["min_seconds"] <= float(m.group(1)) <= p["max_seconds"]:
            errs.append(f"duration {m.group(1)}s outside {p['min_seconds']}-{p['max_seconds']}s")
    return errs, warns


def main():
    args = sys.argv[1:]
    model = "generic"
    if "--model" in args:
        i = args.index("--model")
        model = args[i + 1]
        del args[i:i + 2]
    if not args or args[0] in ("-h", "--help"):
        print(__doc__)
        return
    if args[0] == "--text":      # the brief as one argument; agents use this (a pipe would ask for permission)
        text = " ".join(args[1:]).replace("\\n", "\n")
    else:
        text = sys.stdin.read() if args[0] == "-" else open(args[0]).read()
    errs, warns = check(text, model)
    for e in errs:
        print("ERROR  " + e)
    for w in warns:
        print("WARN   " + w)
    print("OK" if not errs else f"{len(errs)} error(s)")
    sys.exit(1 if errs else 0)


if __name__ == "__main__":
    main()
