"""tools/anonymise_study_data.py

Copies the user study results without names, so they can be shared (study_results/ is in git;
study_data/ with the names is not).

    python tools/anonymise_study_data.py --study study_data/from_2026-12-13_17-40 \
        --combined study_data/participants_combined.csv --out study_results

- raw files become P<number>_answers.csv / _throws.csv / _session.json, with the name
  replaced by P<number> inside them too;
- the combined CSV loses the name and form_name columns;
- any participant's name (or its first word) inside free-text answers becomes "[name]".
"""
import argparse
import csv
import glob
import json
import os
import re


def name_pattern(names):
    words = set()
    for n in names:
        n = n.strip()
        if n:
            words.add(n)
            words.add(n.split()[0])
    words = sorted((w for w in words if len(w) >= 3), key=len, reverse=True)
    return re.compile(r"\b(" + "|".join(re.escape(w) for w in words) + r")\b", re.IGNORECASE)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--study", required=True)
    ap.add_argument("--combined", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()
    raw_out = os.path.join(args.out, "raw")
    os.makedirs(raw_out, exist_ok=True)

    sessions = sorted(glob.glob(os.path.join(args.study, "**", "*_session.json"), recursive=True))
    names = {}
    for path in sessions:
        with open(path, encoding="utf-8") as f:
            s = json.load(f)
        names[s["participant"]] = s["name"]
    hide = name_pattern(list(names.values()))

    for path in sessions:
        prefix = path[: -len("_session.json")]
        with open(path, encoding="utf-8") as f:
            s = json.load(f)
        pid = "P%d" % s["participant"]
        s["name"] = pid
        with open(os.path.join(raw_out, pid + "_session.json"), "w", encoding="utf-8") as f:
            json.dump(s, f, indent=2)
        for kind in ("answers", "throws"):
            with open(f"{prefix}_{kind}.csv", encoding="utf-8", newline="") as f:
                rows = list(csv.reader(f))
            col = rows[0].index("name")
            for r in rows[1:]:
                r[col] = pid
            with open(os.path.join(raw_out, f"{pid}_{kind}.csv"), "w", encoding="utf-8", newline="") as f:
                csv.writer(f).writerows(rows)

    with open(args.combined, encoding="utf-8-sig", newline="") as f:
        rows = list(csv.DictReader(f))
    drop = {"name", "form_name"}
    fields = [k for k in rows[0] if k not in drop]
    for r in rows:
        r["participant"] = "P" + r["participant"]
        for k in fields:
            if k.startswith("q") or k.startswith("best_config"):
                r[k] = hide.sub("[name]", r[k])
    with open(os.path.join(args.out, "participants_combined.csv"), "w", encoding="utf-8-sig", newline="") as f:
        w = csv.DictWriter(f, fieldnames=fields, extrasaction="ignore")
        w.writeheader()
        w.writerows(rows)
    print(f"{len(sessions)} participants anonymised -> {args.out}")


if __name__ == "__main__":
    main()
