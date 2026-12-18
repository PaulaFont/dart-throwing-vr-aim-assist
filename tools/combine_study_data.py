"""tools/combine_study_data.py

One row per participant: the VR study (profile, grip, which setting each config number was,
the 3 questions per config, the counted darts, the preferences) next to their answers in the
final Google Form, matched by name.

    python tools/combine_study_data.py --study study_data/from_2026-12-13_17-40 \
        --form "Final Questionnaire (After the VR Part).csv" --out study_data/participants_combined.csv

Config numbers (1.1 ... 3.2) are shuffled per participant, so a "2.2" written in the form
is translated with that participant's own plan (column best_config_refs).
Optional --notes: a CSV "name,note" with a human reading of free-text answers ("the one with
the line" -> predicted arc); it fills best_config_reading. Keep it in study_data/ (names).
The output contains names: keep it in study_data/ (gitignored), don't commit it.
"""
import argparse
import csv
import glob
import json
import os
import re
import unicodedata
from datetime import datetime

CONDITIONS = ["assist_on", "assist_off", "no_trajectory", "centre_guide", "predicted_arc",
              "peak_velocity", "average_velocity"]
LABELS = ["1.1", "1.2", "2.1", "2.2", "2.3", "3.1", "3.2"]
QUESTIONS = ["aim", "natural", "help"]
PREFERENCES = [("assist", "prefer"), ("trajectory", "like_most"), ("trajectory", "like_least"),
               ("velocity", "prefer")]
FORM_COLUMNS = ["form_time", "form_name", "q1_room_liked", "q2_bar_realistic", "q3_immersion",
                "q4_throwing_realistic", "q5_close_to_real_darts", "q6_configs_different",
                "q7_assist_natural", "q8_played_real_darts", "q9_best_config_text", "q10_liked",
                "q11_disliked", "q12_change_or_add"]
CONFIG_REF = re.compile(r"(?<![\d.])([1-3]\.[1-3])(?![\d.])")


def norm(name: str) -> str:
    s = unicodedata.normalize("NFKD", name).encode("ascii", "ignore").decode()
    return " ".join(s.lower().replace(".", " ").split())


def read_csv(path):
    with open(path, encoding="utf-8-sig", newline="") as f:
        return list(csv.reader(f))


def load_participants(study_dir):
    out = []
    for path in sorted(glob.glob(os.path.join(study_dir, "**", "*_session.json"), recursive=True)):
        prefix = path[: -len("_session.json")]
        with open(path, encoding="utf-8") as f:
            session = json.load(f)
        with open(prefix + "_answers.csv", encoding="utf-8", newline="") as f:
            answers = list(csv.DictReader(f))
        with open(prefix + "_throws.csv", encoding="utf-8", newline="") as f:
            throws = list(csv.DictReader(f))
        out.append({"session": session, "answers": answers, "throws": throws})
    return out


def participant_row(p):
    s = p["session"]
    row = {"participant": s["participant"], "name": s["name"], "started": s.get("started", ""),
           "completed": s.get("completed", False),
           "vr_experience": s.get("profile", {}).get("vr_experience", ""),
           "darts_experience": s.get("profile", {}).get("darts_experience", ""),
           "grip_tilt": int(s.get("grip", {}).get("hold_pitch", 0)),
           "grip_turn": int(s.get("grip", {}).get("hold_yaw", 0))}
    label_to_cond = {b["configuration"]: b["condition"] for b in s["blocks"]}
    for label in LABELS:
        row["config_" + label] = label_to_cond.get(label, "")
    for cond in CONDITIONS:
        label = next((l for l, c in label_to_cond.items() if c == cond), "")
        row[cond + "_config"] = label
        for q in QUESTIONS:
            row[f"{cond}_{q}"] = next((a["answer"] for a in p["answers"]
                                       if a["condition"] == cond and a["question"] == q
                                       and a["block"] != "-1"), "")
        darts = [t for t in p["throws"] if t["condition"] == cond and t["phase"] == "test"
                 and t["counted"] == "true"]
        hits = [t for t in darts if t["result"] == "hit"]
        row[cond + "_darts"] = len(darts)
        row[cond + "_board_hits"] = len(hits)
        row[cond + "_mean_dist_cm"] = round(100 * sum(float(t["radial_dist"]) for t in hits) / len(hits), 1) \
            if hits else ""
        row[cond + "_points"] = sum(int(t["points"] or 0) for t in hits)
    for comp, q in PREFERENCES:
        a = next((a for a in p["answers"] if a["comparison"] == comp and a["question"] == q), None)
        key = f"{comp}_{q}"
        row[key] = "" if a is None else ("no preference" if a["answer"] == "none" else a["condition"])
        row[key + "_config"] = "" if a is None else a["answer"]
    # Same config as most AND least liked within a second = one trigger pull answered both
    # questions (the button sits in the same place): the "least liked" answer is not reliable.
    most = next((a for a in p["answers"] if a["question"] == "like_most"), None)
    least = next((a for a in p["answers"] if a["question"] == "like_least"), None)
    row["trajectory_like_least_unreliable"] = bool(
        most and least and most["answer"] == least["answer"]
        and (datetime.fromisoformat(least["time"]) - datetime.fromisoformat(most["time"])).total_seconds() <= 1.5)
    return row, label_to_cond


def match(form_name, participants):
    """Participant for a form name: exact, then participant number, then a unique first-name match."""
    n = norm(form_name)
    if not n:
        return None
    exact = [p for p in participants if norm(p["session"]["name"]) == n]
    if len(exact) == 1:
        return exact[0]
    if n.isdigit():
        num = [p for p in participants if p["session"]["participant"] == int(n)]
        if len(num) == 1:
            return num[0]
    first = [p for p in participants if norm(p["session"]["name"]).split()[0] == n.split()[0]]
    return first[0] if len(first) == 1 else None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--study", required=True)
    ap.add_argument("--form", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--notes", default="")
    args = ap.parse_args()

    participants = load_participants(args.study)
    form = read_csv(args.form)[1:]
    notes = {}
    if args.notes and os.path.exists(args.notes):
        notes = {norm(r[0]): r[1] for r in read_csv(args.notes)[1:] if len(r) >= 2}

    by_number = {}
    unmatched_form = []
    for r in form:
        r = (r + [""] * len(FORM_COLUMNS))[: len(FORM_COLUMNS)]
        p = match(r[1], participants)
        if p is None:
            unmatched_form.append(r[1].strip())
            continue
        if p["session"]["participant"] in by_number:
            print(f"warning: two form answers for participant {p['session']['participant']}; keeping the last")
        by_number[p["session"]["participant"]] = r

    rows = []
    for p in sorted(participants, key=lambda p: p["session"]["participant"]):
        row, label_to_cond = participant_row(p)
        f = by_number.get(row["participant"])
        row["form_filled"] = f is not None
        for col, val in zip(FORM_COLUMNS, f or [""] * len(FORM_COLUMNS)):
            row[col] = " ".join(val.split())   # one line per cell
        refs = CONFIG_REF.findall(row["q9_best_config_text"])
        row["best_config_refs"] = "; ".join(f"{l}={label_to_cond.get(l, '?')}" for l in dict.fromkeys(refs))
        row["best_config_reading"] = notes.get(norm(row["name"]), "")
        rows.append(row)

    with open(args.out, "w", encoding="utf-8-sig", newline="") as f:   # BOM: Excel shows accents
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)
    print(f"{len(rows)} participants, {sum(r['form_filled'] for r in rows)} with a form -> {args.out}")
    missing = [f"{r['participant']} {r['name']}" for r in rows if not r["form_filled"]]
    print("no form:", ", ".join(missing) or "-")
    print("form answers not matched to a participant:", ", ".join(unmatched_form) or "-")


if __name__ == "__main__":
    main()
