#!/usr/bin/env python3
"""Analysis of the two VR dart user studies.

Reads  study_results/user_study.csv  and  study_results/assist_study.csv
Writes stats.json, figures/*.png (300 dpi), ANALYSIS.md
Optional: python3 analyse_study.py --pdf   (needs pandoc and wkhtmltopdf)

Only the csv module, numpy, scipy and matplotlib are used. Deterministic
(fixed seeds, no clock). Every number in ANALYSIS.md is computed here.
"""
import csv
import json
import math
import os
import subprocess
import sys
from collections import Counter

import numpy as np
from scipy import stats

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = HERE  # the CSV files sit next to this script
FIG = os.path.join(HERE, "figures")
NAN = float("nan")
SEED = 20261218

# Okabe-Ito colour-blind-safe palette
BLUE, ORANGE, GREEN, VERMIL, SKY, PINK, YELLOW, GREY = (
    "#0072B2", "#E69F00", "#009E73", "#D55E00", "#56B4E9", "#CC79A7", "#F0E442", "#777777")

TRAJ = ["no_trajectory", "centre_guide", "predicted_arc"]
SPEED = ["peak_velocity", "average_velocity"]
TRAJ_LABEL = {"no_trajectory": "No line", "centre_guide": "Centre guide", "predicted_arc": "Predicted arc"}
SPEED_LABEL = {"peak_velocity": "Peak speed", "average_velocity": "Average speed"}


# ----------------------------------------------------------------------------
# Loading
# ----------------------------------------------------------------------------
def fnum(x):
    x = (x or "").strip()
    try:
        return float(x)
    except ValueError:
        return NAN


def load(name):
    with open(os.path.join(DATA, name), newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def col(rows, key):
    return np.array([fnum(r[key]) for r in rows], dtype=float)


def pnum(r):
    return int(r["participant"][1:])


# ----------------------------------------------------------------------------
# Statistics helpers
# ----------------------------------------------------------------------------
def describe(x):
    x = np.asarray(x, dtype=float)
    x = x[~np.isnan(x)]
    if len(x) == 0:
        return dict(n=0)
    q1, med, q3 = np.percentile(x, [25, 50, 75])  # linear interpolation
    return dict(n=int(len(x)), mean=float(x.mean()), sd=float(x.std(ddof=1)) if len(x) > 1 else NAN,
                median=float(med), q1=float(q1), q3=float(q3), iqr=float(q3 - q1),
                min=float(x.min()), max=float(x.max()))


def exact_signed_rank(d):
    """Exact two-sided Wilcoxon signed-rank test with tied ranks.

    Zero differences are dropped. Sign patterns are enumerated by dynamic
    programming over doubled (integer) mid-ranks, so ties are handled exactly.
    Returns W+ (sum of ranks of positive differences), W-, n used, p, and the
    matched-pairs rank-biserial correlation r = (W+ - W-) / (W+ + W-).
    """
    d = np.asarray(d, dtype=float)
    d = d[d != 0]
    n = len(d)
    if n == 0:
        return dict(n_nonzero=0, w_plus=NAN, w_minus=NAN, p=1.0, r=NAN)
    ranks = stats.rankdata(np.abs(d))
    wp = float(ranks[d > 0].sum())
    wm = float(ranks[d < 0].sum())
    r2 = [int(round(2 * v)) for v in ranks]
    total = sum(r2)
    counts = [0] * (total + 1)
    counts[0] = 1
    for v in r2:
        for s in range(total, v - 1, -1):
            if counts[s - v]:
                counts[s] += counts[s - v]
    obs = abs(2 * int(round(2 * wp)) - total)
    num = sum(c for s, c in enumerate(counts) if abs(2 * s - total) >= obs)
    p = num / float(2 ** n)
    return dict(n_nonzero=int(n), w_plus=wp, w_minus=wm, p=float(min(1.0, p)),
                r=float((wp - wm) / (wp + wm)), ties=bool(len(set(np.abs(d))) < n))


def paired_tests(a, b):
    """a - b, complete pairs only. Wilcoxon exact (primary) plus cross-checks."""
    a = np.asarray(a, float)
    b = np.asarray(b, float)
    ok = ~(np.isnan(a) | np.isnan(b))
    a, b = a[ok], b[ok]
    d = a - b
    out = dict(n=int(len(d)), a=describe(a), b=describe(b), diff=describe(d))
    w = exact_signed_rank(d)
    out["wilcoxon"] = w
    try:
        sw = stats.wilcoxon(a, b, zero_method="wilcox", method="approx", correction=False)
        out["wilcoxon_normal_p"] = float(sw.pvalue)
        sc = stats.wilcoxon(a, b, zero_method="wilcox", method="approx", correction=True)
        out["wilcoxon_normal_cc_p"] = float(sc.pvalue)
    except ValueError:
        out["wilcoxon_normal_p"] = NAN
        out["wilcoxon_normal_cc_p"] = NAN
    if len(d) > 1 and d.std(ddof=1) > 0:
        t = stats.ttest_rel(a, b)
        out["ttest"] = dict(t=float(t.statistic), df=int(len(d) - 1), p=float(t.pvalue),
                            dz=float(d.mean() / d.std(ddof=1)))
    else:
        out["ttest"] = dict(t=NAN, df=int(len(d) - 1), p=NAN, dz=NAN)
    # exact sign test on the raw differences (zeros dropped)
    npos, nneg = int((d > 0).sum()), int((d < 0).sum())
    out["sign"] = dict(n_pos=npos, n_neg=nneg, n_zero=int((d == 0).sum()),
                       p=float(stats.binomtest(npos, npos + nneg, 0.5).pvalue) if npos + nneg else 1.0)
    return out


def sign_flip_perm(a, b):
    """Exact paired permutation test on the mean difference (2^n sign flips)."""
    d = np.asarray(a, float) - np.asarray(b, float)
    n = len(d)
    obs = abs(d.sum())
    cnt = 0
    for mask in range(2 ** n):
        s = 0.0
        for i in range(n):
            s += d[i] if (mask >> i) & 1 else -d[i]
        if abs(s) >= obs - 1e-9:
            cnt += 1
    return cnt / float(2 ** n)


def holm(ps):
    order = np.argsort(ps)
    m = len(ps)
    adj = [0.0] * m
    run = 0.0
    for rank, i in enumerate(order):
        v = (m - rank) * ps[i]
        run = max(run, v)
        adj[i] = min(1.0, run)
    return adj


def friedman_block(arrs):
    """Friedman test on complete cases, Kendall's W, pairwise Wilcoxon with Holm."""
    M = np.array(arrs, dtype=float).T
    M = M[~np.isnan(M).any(axis=1)]
    n, k = M.shape
    out = dict(n=int(n), k=int(k), desc=[describe(M[:, j]) for j in range(k)])
    try:
        f = stats.friedmanchisquare(*[M[:, j] for j in range(k)])
        chi, p = float(f.statistic), float(f.pvalue)
    except ValueError:
        chi, p = NAN, NAN
    out["friedman"] = dict(chi2=chi, df=int(k - 1), p=p, kendall_w=float(chi / (n * (k - 1))) if n else NAN)
    pairs = []
    for i in range(k):
        for j in range(i + 1, k):
            t = exact_signed_rank(M[:, i] - M[:, j])
            pairs.append(dict(i=i, j=j, **t))
    adj = holm([x["p"] for x in pairs])
    for x, a in zip(pairs, adj):
        x["p_holm"] = a
    out["pairs"] = pairs
    return out


def spearman(x, y):
    x = np.asarray(x, float)
    y = np.asarray(y, float)
    ok = ~(np.isnan(x) | np.isnan(y))
    if ok.sum() < 4 or np.ptp(x[ok]) == 0 or np.ptp(y[ok]) == 0:
        return dict(n=int(ok.sum()), rho=NAN, p=NAN)
    r = stats.spearmanr(x[ok], y[ok])
    return dict(n=int(ok.sum()), rho=float(r.statistic), p=float(r.pvalue))


def binom(k, n):
    if n == 0:
        return dict(k=k, n=n, p=NAN)
    return dict(k=int(k), n=int(n), p=float(stats.binomtest(int(k), int(n), 0.5).pvalue))


def multinomial_uniform_exact(counts):
    """Exact two-sided multinomial test of equal category probabilities."""
    k = len(counts)
    n = sum(counts)

    def logp(c):
        return math.lgamma(n + 1) - sum(math.lgamma(v + 1) for v in c) - n * math.log(k)

    obs = logp(counts)
    tot = 0.0

    def rec(i, left, cur):
        nonlocal tot
        if i == k - 1:
            c = cur + [left]
            lp = logp(c)
            if lp <= obs + 1e-9:
                tot += math.exp(lp)
            return
        for v in range(left + 1):
            rec(i + 1, left - v, cur + [v])

    rec(0, n, [])
    return float(min(1.0, tot))


def bootstrap_ci_mean_diff(d, reps=20000):
    rng = np.random.default_rng(SEED)
    d = np.asarray(d, float)
    idx = rng.integers(0, len(d), size=(reps, len(d)))
    m = d[idx].mean(axis=1)
    return [float(np.percentile(m, 2.5)), float(np.percentile(m, 97.5))]


# ----------------------------------------------------------------------------
# Free-text coding (done by hand, by reading q9-q12 of each participant)
# ----------------------------------------------------------------------------
THEMES = [
    ("T1", "Throw is inconsistent or hard to control",
     "Same movement gives different results, throw hard to control, dart height or speed reacts in an unexpected way, or practice throws felt different from counted throws. Asked for or complained about in any of q9, q11, q12.",
     ["P22", "P24", "P26", "P31", "P33", "P35"]),
    ("T2", "Physics or gravity not realistic",
     "Comments on gravity, the dart flight or physics (uneven gravity, darts did not follow physics, improve throwing physics).",
     ["P30", "P39", "P43"]),
    ("T3", "Aim line has problems",
     "The drawn line does not match the real flight, points somewhere else, is jumpy or needs work. Only comments that clearly refer to the line.",
     ["P22", "P26", "P29", "P38", "P41"]),
    ("T4", "Aim line helps or is liked",
     "Says the line, the guide or the white arc helped or was liked.",
     ["P26", "P28", "P35", "P36", "P37", "P38", "P42", "P43"]),
    ("T5", "Wants practice, calibration or instructions",
     "Asks for more tries before the counted darts, a calibration phase or instructions on how to throw.",
     ["P22", "P34", "P36"]),
    ("T6", "Settings hard to tell apart or remember",
     "Says the configurations felt alike or were hard to distinguish or remember.",
     ["P31", "P38", "P40"]),
    ("T7", "Wants real hands or pinch to throw",
     "Asks to see the real hand pose or to throw with a pinch gesture instead of the controller.",
     ["P35", "P38"]),
    ("T8", "Liked room, graphics or atmosphere",
     "Positive comment on the bar, the graphics, the atmosphere or immersion.",
     ["P25", "P27", "P28", "P32", "P33", "P34"]),
    ("T9", "Liked the sounds",
     "Positive comment on the sound effects.",
     ["P22", "P25", "P26"]),
    ("T10", "Said it was fun or enjoyable",
     "General positive comment such as fun, enjoyable, excellent, interesting, good.",
     ["P22", "P26", "P29", "P30", "P31", "P34", "P35", "P37", "P38", "P39", "P40", "P41", "P43"]),
    ("T11", "Other single requests",
     "P26 more game content (real board, games); P27 music too loud; P37 room too bright; P42 left-handed mode.",
     ["P26", "P27", "P37", "P42"]),
]
AMBIGUOUS = {"P32": "Wrote 'aim assistance sometimes was confusing'. Could mean the line or the excluded assist, so it is not coded.",
             "P40": "Asked about an 'anti aim assist'. Refers to the excluded part or to the lines, so it is not coded.",
             "P30": "Mentions 'aim assist' when describing the no-line setting. Only the comment on gravity (T2) is used."}


# ----------------------------------------------------------------------------
# Main computation
# ----------------------------------------------------------------------------
def compute():
    u = load("user_study.csv")
    a = load("assist_study.csv")
    S = {}
    # ---- data checks ----------------------------------------------------
    chk = {}
    chk["study1_n"] = len(u)
    chk["study2_n"] = len(a)
    chk["study1_ids"] = [r["participant"] for r in u]
    chk["study2_ids"] = [r["participant"] for r in a]
    chk["all_darts_5"] = bool(all(fnum(r[f"{c}_darts"]) == 5 for r in u for c in TRAJ + SPEED)
                              and all(fnum(r[f"{c}_darts"]) == 5 for r in a for c in ["assist_on", "assist_off"]))
    bad = 0
    for r in u:
        for c in TRAJ + SPEED:
            h = fnum(r[f"{c}_board_hits"])
            if (h == 0) != math.isnan(fnum(r[f"{c}_mean_dist_cm"])):
                bad += 1
            if fnum(r[f"{c}_points"]) > 3 * h:
                bad += 1
    for r in a:
        for c in ["assist_on", "assist_off"]:
            h = fnum(r[f"{c}_board_hits"])
            if (h == 0) != math.isnan(fnum(r[f"{c}_mean_dist_cm"])):
                bad += 1
            if fnum(r[f"{c}_points"]) > 3 * h:
                bad += 1
    chk["inconsistent_rows"] = bad
    # preference column must agree with the configuration numbers
    pref_bad = 0
    for r in a:
        if r["prefer"] in ("assist_on", "assist_off"):
            if r["prefer_config"] != r[r["prefer"] + "_config"]:
                pref_bad += 1
    chk["study2_prefer_config_mismatch"] = pref_bad
    miss = {}
    for c in TRAJ + SPEED:
        miss[c] = int(sum(math.isnan(fnum(r[f"{c}_mean_dist_cm"])) for r in u))
    chk["study1_missing_mean_dist"] = miss
    chk["study1_missing_mean_dist_ids"] = {c: [r["participant"] for r in u if math.isnan(fnum(r[f"{c}_mean_dist_cm"]))] for c in TRAJ + SPEED}
    chk["study2_missing_mean_dist"] = int(sum(math.isnan(fnum(r[f"{c}_mean_dist_cm"])) for r in a for c in ["assist_on", "assist_off"]))
    S["checks"] = chk

    # ---- Study 2 ----------------------------------------------------------
    on_pts, off_pts = col(a, "assist_on_points"), col(a, "assist_off_points")
    on_d, off_d = col(a, "assist_on_mean_dist_cm"), col(a, "assist_off_mean_dist_cm")
    on_h, off_h = col(a, "assist_on_board_hits"), col(a, "assist_off_board_hits")
    ids2 = [r["participant"] for r in a]
    s2 = {}
    s2["points"] = paired_tests(on_pts, off_pts)
    s2["points"]["perm_p"] = sign_flip_perm(on_pts, off_pts)
    s2["points"]["boot_ci_mean_diff"] = bootstrap_ci_mean_diff(on_pts - off_pts)
    s2["points"]["ratio_of_means"] = float(on_pts.mean() / off_pts.mean())
    s2["points"]["pct_gain_of_means"] = float((on_pts.mean() / off_pts.mean() - 1) * 100)
    s2["points"]["pct_gain_of_medians"] = float((np.median(on_pts) / np.median(off_pts) - 1) * 100)
    s2["points"]["n_better"] = int((on_pts > off_pts).sum())
    s2["points"]["n_worse"] = int((on_pts < off_pts).sum())
    s2["points"]["n_equal"] = int((on_pts == off_pts).sum())
    s2["distance"] = paired_tests(on_d, off_d)
    s2["distance"]["perm_p"] = sign_flip_perm(on_d, off_d)
    s2["distance"]["boot_ci_mean_diff"] = bootstrap_ci_mean_diff(on_d - off_d)
    s2["hits"] = paired_tests(on_h, off_h)
    for k in ("aim", "natural", "help"):
        s2[k] = paired_tests(col(a, f"assist_on_{k}"), col(a, f"assist_off_{k}"))
    assisted = col(a, "assist_on_assisted")
    s2["assisted"] = describe(assisted)
    s2["assisted_total"] = int(assisted.sum())
    s2["assisted_min"] = int(assisted.min())
    # help vs number of corrected darts (exploratory)
    s2["help_on_vs_assisted"] = spearman(assisted, col(a, "assist_on_help"))
    s2["help_diff_vs_assisted"] = spearman(assisted, col(a, "assist_on_help") - col(a, "assist_off_help"))
    # preference
    pref = Counter(r["prefer"] for r in a)
    s2["prefer"] = dict(on=pref["assist_on"], off=pref["assist_off"], none=pref["no preference"],
                        who_off=[r["participant"] for r in a if r["prefer"] == "assist_off"],
                        who_none=[r["participant"] for r in a if r["prefer"] == "no preference"])
    s2["prefer"]["binom_on_vs_off"] = binom(pref["assist_on"], pref["assist_on"] + pref["assist_off"])
    # sensitivity
    subsets = {
        "all": [True] * len(a),
        "without_researcher": [r["researcher"] != "True" for r in a],
        "without_also_in_main": [not r["also_in_main"] for r in a],
        "without_60deg_change": [r["throw_code"] != "60deg_change" for r in a],
        "without_all_flagged": [(r["researcher"] != "True" and not r["also_in_main"] and r["throw_code"] != "60deg_change") for r in a],
    }
    sens = {}
    for name, m in subsets.items():
        m = np.array(m)
        e = dict(n=int(m.sum()), ids=[i for i, k in zip(ids2, m) if k])
        e["points"] = paired_tests(on_pts[m], off_pts[m])
        e["distance"] = paired_tests(on_d[m], off_d[m])
        e["mean_gain_points"] = float((on_pts[m] - off_pts[m]).mean())
        pr = Counter(r["prefer"] for r, k in zip(a, m) if k)
        e["prefer_on"], e["prefer_off"], e["prefer_none"] = pr["assist_on"], pr["assist_off"], pr["no preference"]
        sens[name] = e
    s2["sensitivity"] = sens
    # order effects
    af = np.array([r["assist_first"] == "True" for r in a])
    first = np.where(af, on_pts, off_pts)
    second = np.where(af, off_pts, on_pts)
    s2["order"] = dict(
        n_assist_first=int(af.sum()), n_assist_second=int((~af).sum()),
        first_vs_second=paired_tests(first, second),
        diff_assist_first=describe((on_pts - off_pts)[af]),
        diff_assist_second=describe((on_pts - off_pts)[~af]),
    )
    mw = stats.mannwhitneyu((on_pts - off_pts)[af], (on_pts - off_pts)[~af], alternative="two-sided")
    s2["order"]["diff_by_order_mannwhitney"] = dict(U=float(mw.statistic), p=float(mw.pvalue))
    # experience
    vr, da = col(a, "vr_experience"), col(a, "darts_experience")
    s2["experience"] = {}
    for nm, ex in (("vr", vr), ("darts", da)):
        s2["experience"][nm] = dict(on=spearman(ex, on_pts), off=spearman(ex, off_pts), diff=spearman(ex, on_pts - off_pts))
    s2["experience"]["vr_vs_darts"] = spearman(vr, da)
    s2["experience"]["desc_vr"] = describe(vr)
    s2["experience"]["desc_darts"] = describe(da)
    s2["stray_total"] = int(col(a, "stray_throws").sum())
    s2["forward_total"] = int(col(a, "forward_throws").sum())
    s2["stray_by_participant"] = {r["participant"]: int(fnum(r["stray_throws"])) for r in a if fnum(r["stray_throws"]) > 0}
    S["study2"] = s2

    # ---- Study 1 ----------------------------------------------------------
    ids1 = [r["participant"] for r in u]
    s1 = {}
    s1["n"] = len(u)
    s1["experience_desc"] = dict(vr=describe(col(u, "vr_experience")), darts=describe(col(u, "darts_experience")))
    pts = {c: col(u, f"{c}_points") for c in TRAJ + SPEED}
    dst = {c: col(u, f"{c}_mean_dist_cm") for c in TRAJ + SPEED}
    hit = {c: col(u, f"{c}_board_hits") for c in TRAJ + SPEED}
    s1["points_desc"] = {c: describe(pts[c]) for c in TRAJ + SPEED}
    s1["dist_desc"] = {c: describe(dst[c]) for c in TRAJ + SPEED}
    s1["hits_desc"] = {c: describe(hit[c]) for c in TRAJ + SPEED}
    tr = {}
    tr["points"] = friedman_block([pts[c] for c in TRAJ])
    tr["distance"] = friedman_block([dst[c] for c in TRAJ])
    tr["hits"] = friedman_block([hit[c] for c in TRAJ])
    for k in ("aim", "natural", "help"):
        tr[k] = friedman_block([col(u, f"{c}_{k}") for c in TRAJ])
    s1["trajectory"] = tr
    sp = {}
    sp["points"] = paired_tests(pts["peak_velocity"], pts["average_velocity"])
    sp["distance"] = paired_tests(dst["peak_velocity"], dst["average_velocity"])
    sp["hits"] = paired_tests(hit["peak_velocity"], hit["average_velocity"])
    for k in ("aim", "natural", "help"):
        sp[k] = paired_tests(col(u, f"peak_velocity_{k}"), col(u, f"average_velocity_{k}"))
    s1["speed"] = sp
    # preferences
    most = Counter(r["trajectory_like_most"] for r in u)
    rel = [r for r in u if r["trajectory_like_least_unreliable"] != "True"]
    least = Counter(r["trajectory_like_least"] for r in rel)
    s1["pref_traj"] = dict(
        most={c: most[c] for c in TRAJ}, most_n=len(u),
        most_p_uniform=multinomial_uniform_exact([most[c] for c in TRAJ]),
        least={c: least[c] for c in TRAJ}, least_n=len(rel),
        least_p_uniform=multinomial_uniform_exact([least[c] for c in TRAJ]),
        least_excluded=[r["participant"] for r in u if r["trajectory_like_least_unreliable"] == "True"],
    )
    vp = Counter(r["velocity_prefer"] for r in u)
    s1["pref_speed"] = dict(peak=vp["peak_velocity"], average=vp["average_velocity"], none=vp["no preference"],
                            binom_peak_vs_avg=binom(vp["peak_velocity"], vp["peak_velocity"] + vp["average_velocity"]))
    # what share of players preferred the best-scoring setting? (descriptive)
    # experience (exploratory)
    vr1, da1 = col(u, "vr_experience"), col(u, "darts_experience")
    ex = {}
    series = {c: pts[c] for c in TRAJ + SPEED}
    series["centre_guide minus no_trajectory"] = pts["centre_guide"] - pts["no_trajectory"]
    series["predicted_arc minus no_trajectory"] = pts["predicted_arc"] - pts["no_trajectory"]
    series["peak minus average"] = pts["peak_velocity"] - pts["average_velocity"]
    ex["rows"] = {}
    for nm, arr in series.items():
        ex["rows"][nm] = dict(vr=spearman(vr1, arr), darts=spearman(da1, arr))
    ex["vr_vs_darts"] = spearman(vr1, da1)
    s1["experience"] = ex
    # who preferred what by VR experience
    med = float(np.median(vr1))
    groups = {"vr_le_median": vr1 <= med, "vr_gt_median": vr1 > med}
    groups_ext = {"vr_le_3": vr1 <= 3, "vr_ge_7": vr1 >= 7}
    pg = dict(median=med)
    for gname, m in list(groups.items()) + list(groups_ext.items()):
        rr = [r for r, k in zip(u, m) if k]
        mo = Counter(r["trajectory_like_most"] for r in rr)
        vv = Counter(r["velocity_prefer"] for r in rr)
        pg[gname] = dict(n=len(rr), most={c: mo[c] for c in TRAJ},
                         speed=dict(peak=vv["peak_velocity"], average=vv["average_velocity"], none=vv["no preference"]))
    # Fisher tests: no line vs any guide as 'liked most'; peak vs average
    for gA, gB, key in (("vr_le_median", "vr_gt_median", "median_split"), ("vr_le_3", "vr_ge_7", "extreme_groups")):
        A, B = pg[gA], pg[gB]
        tab = [[A["most"]["no_trajectory"], A["most"]["centre_guide"] + A["most"]["predicted_arc"]],
               [B["most"]["no_trajectory"], B["most"]["centre_guide"] + B["most"]["predicted_arc"]]]
        pg[f"fisher_most_noline_{key}"] = dict(table=tab, p=float(stats.fisher_exact(tab).pvalue))
        tab2 = [[A["speed"]["peak"], A["speed"]["average"]], [B["speed"]["peak"], B["speed"]["average"]]]
        pg[f"fisher_speed_{key}"] = dict(table=tab2, p=float(stats.fisher_exact(tab2).pvalue))
    # VR experience of the players by what they preferred (exploratory, independent groups)
    grp = [vr1[np.array([r["trajectory_like_most"] == c for r in u])] for c in TRAJ]
    pg["vr_by_most_kruskal"] = dict(H=float(stats.kruskal(*grp).statistic), p=float(stats.kruskal(*grp).pvalue),
                                    desc={c: describe(g) for c, g in zip(TRAJ, grp)})
    gp = vr1[np.array([r["velocity_prefer"] == "peak_velocity" for r in u])]
    ga = vr1[np.array([r["velocity_prefer"] == "average_velocity" for r in u])]
    mw = stats.mannwhitneyu(gp, ga, alternative="two-sided")
    pg["vr_by_speed_mannwhitney"] = dict(U=float(mw.statistic), p=float(mw.pvalue),
                                         desc=dict(peak=describe(gp), average=describe(ga)))
    s1["pref_by_vr"] = pg
    # order by presentation position (assumes config number = order shown)
    pos = {}
    for part, names in (("2", TRAJ),):
        cols = []
        for k in ("1", "2", "3"):
            cols.append(np.array([pts[[c for c in names if r[f"{c}_config"] == f"{part}.{k}"][0]][i]
                                  for i, r in enumerate(u)]))
        pos["trajectory_points_by_position"] = friedman_block(cols)
    c1 = np.array([pts[[c for c in SPEED if r[f"{c}_config"] == "3.1"][0]][i] for i, r in enumerate(u)])
    c2 = np.array([pts[[c for c in SPEED if r[f"{c}_config"] == "3.2"][0]][i] for i, r in enumerate(u)])
    pos["speed_points_3_1_vs_3_2"] = paired_tests(c1, c2)
    s1["position"] = pos
    # questionnaire
    qs = ["q1_room_liked", "q2_bar_realistic", "q3_immersion", "q4_throwing_realistic",
          "q5_close_to_real_darts", "q6_configs_different"]
    qd = {}
    for q in qs:
        v = col(u, q)
        qd[q] = dict(desc=describe(v), counts={str(k): int((v == k).sum()) for k in range(1, 6)},
                     vs_neutral=exact_signed_rank(v - 3))
    for q, ph in zip(qs, holm([qd[q]["vs_neutral"]["p"] for q in qs])):
        qd[q]["vs_neutral"]["p_holm"] = ph
    s1["questionnaire"] = qd
    s1["q8"] = dict(Counter(r["q8_played_real_darts"] for r in u))
    s1["q4_q5_vs_darts"] = dict(q4=spearman(da1, col(u, "q4_throwing_realistic")),
                                q5=spearman(da1, col(u, "q5_close_to_real_darts")))
    s1["form_filled"] = int(sum(r["form_filled"] == "True" for r in u))
    # coding table
    coded = {}
    for tid, name, defin, who in THEMES:
        coded[tid] = dict(name=name, definition=defin, participants=who, n=len(who))
    s1["themes"] = coded
    s1["theme_ambiguous"] = AMBIGUOUS
    s1["empty_free_text"] = {k: int(sum(1 for r in u if r[k].strip() in ("", "-")))
                             for k in ("q9_best_config_text", "q10_liked", "q11_disliked", "q12_change_or_add")}
    # q9 vs stated most-liked trajectory (references resolved by the data file)
    S["study1"] = s1
    S["_rows"] = dict(u=u, a=a)
    return S


# ----------------------------------------------------------------------------
# Figures
# ----------------------------------------------------------------------------
def style():
    plt.rcParams.update({
        "font.family": "DejaVu Sans", "font.size": 8.5, "axes.titlesize": 9, "axes.labelsize": 8.5,
        "axes.spines.top": False, "axes.spines.right": False, "axes.linewidth": 0.8,
        "xtick.labelsize": 8, "ytick.labelsize": 8, "legend.fontsize": 8, "legend.frameon": False,
        "figure.dpi": 100, "savefig.dpi": 300, "axes.grid": True, "grid.color": "#E3E3E3",
        "grid.linewidth": 0.6, "axes.axisbelow": True,
    })


def save(fig, name):
    os.makedirs(FIG, exist_ok=True)
    fig.savefig(os.path.join(FIG, name), dpi=300, bbox_inches="tight", facecolor="white")
    plt.close(fig)


def slope(ax, off, on, ylabel, ylim=None, jitter=0.0, title=None, labels=("Assist off", "Assist on"), lower_better=False):
    rng = np.random.default_rng(SEED)
    off = np.asarray(off, float)
    on = np.asarray(on, float)
    for o, n_ in zip(off, on):
        if np.isnan(o) or np.isnan(n_):
            continue
        j = rng.uniform(-jitter, jitter) if jitter else 0
        up, down = (VERMIL, BLUE) if lower_better else (BLUE, VERMIL)
        colr = up if n_ > o else (down if n_ < o else GREY)
        ax.plot([0, 1], [o + j, n_ + j], color=colr, lw=1.1, alpha=0.65, marker="o", ms=3.5)
    ok = ~(np.isnan(off) | np.isnan(on))
    ax.plot([0, 1], [np.median(off[ok]), np.median(on[ok])], color="black", lw=2.2, marker="D", ms=6, zorder=5,
            label="Median")
    ax.set_xlim(-0.3, 1.3)
    ax.set_xticks([0, 1])
    ax.set_xticklabels(labels)
    ax.set_ylabel(ylabel)
    ax.grid(axis="x", visible=False)
    if ylim:
        ax.set_ylim(*ylim)
    if title:
        ax.set_title(title, loc="left", fontweight="bold")


def box_strip(ax, data, labels, colors, ylabel, ylim=None):
    rng = np.random.default_rng(SEED)
    clean = [np.asarray(d, float)[~np.isnan(np.asarray(d, float))] for d in data]
    bp = ax.boxplot(clean, positions=range(len(clean)), widths=0.5, showfliers=False, patch_artist=True,
                    medianprops=dict(color="black", lw=1.8), whiskerprops=dict(lw=0.9), capprops=dict(lw=0.9),
                    boxprops=dict(lw=0.9))
    for patch, c in zip(bp["boxes"], colors):
        patch.set_facecolor(c)
        patch.set_alpha(0.28)
        patch.set_edgecolor(c)
    for i, (d, c) in enumerate(zip(clean, colors)):
        ax.scatter(i + rng.uniform(-0.15, 0.15, len(d)), d, s=16, color=c, edgecolor="white", lw=0.4, zorder=4)
    ax.scatter(range(len(clean)), [d.mean() for d in clean], marker="D", s=26, color="white", edgecolor="black", lw=1, zorder=6)
    ax.set_xticks(range(len(clean)))
    ax.set_xticklabels(labels)
    ax.set_ylabel(ylabel)
    ax.grid(axis="x", visible=False)
    if ylim:
        ax.set_ylim(*ylim)


def make_figures(S):
    style()
    a, u = S["_rows"]["a"], S["_rows"]["u"]
    # Fig 1 points
    fig, ax = plt.subplots(figsize=(3.4, 3.5))
    slope(ax, col(a, "assist_off_points"), col(a, "assist_on_points"), "Points per 5 darts", (0, 15), jitter=0.12)
    from matplotlib.lines import Line2D
    ax.legend(handles=[Line2D([], [], color=BLUE, lw=1.5, label="Better with assist"),
                       Line2D([], [], color=VERMIL, lw=1.5, label="Worse with assist"),
                       Line2D([], [], color="black", lw=2, marker="D", label="Median")], loc="upper left")
    save(fig, "fig1_points_assist.png")
    # Fig 2 distance
    fig, ax = plt.subplots(figsize=(3.4, 3.5))
    slope(ax, col(a, "assist_off_mean_dist_cm"), col(a, "assist_on_mean_dist_cm"),
          "Mean distance of board hits from centre (cm)", (0, 55), lower_better=True)
    ax.legend(handles=[Line2D([], [], color=BLUE, lw=1.5, label="Closer with assist"),
                       Line2D([], [], color=VERMIL, lw=1.5, label="Further with assist"),
                       Line2D([], [], color="black", lw=2, marker="D", label="Median")], loc="upper right")
    save(fig, "fig2_distance_assist.png")
    # Fig 3 ratings
    fig, axs = plt.subplots(1, 3, figsize=(7.2, 3.0))
    for ax, k, t in zip(axs, ("aim", "natural", "help"), ("Aim", "Natural", "Help")):
        slope(ax, col(a, f"assist_off_{k}"), col(a, f"assist_on_{k}"), "Rating (1 to 5)" if k == "aim" else "",
              (0.6, 5.4), jitter=0.1, title=t)
        ax.set_yticks([1, 2, 3, 4, 5])
    save(fig, "fig3_ratings_assist.png")
    # Figures 4 to 8 use the colours of the project presentation:
    # orange = aim line, red = throw speed, green = aim assist.
    make_result_figures(S)


# ----------------------------------------------------------------------------
# Result figures in the style of the project presentation
# ----------------------------------------------------------------------------
C_LINE, C_SPEED, C_ASSIST = "#F29A1F", "#E8452F", "#1E9E57"
NAVY, MUTED, LIGHT = "#1B2340", "#8A8F99", "#D9DCE3"


def boot_mean_ci(v, reps=20000):
    v = np.asarray(v, float)
    v = v[~np.isnan(v)]
    rng = np.random.default_rng(SEED)
    m = v[rng.integers(0, len(v), size=(reps, len(v)))].mean(axis=1)
    return float(v.mean()), float(np.percentile(m, 2.5)), float(np.percentile(m, 97.5))


def p_label(p):
    if p < 0.001:
        return "p < .001"
    return "p = " + (f"{p:.3f}".lstrip("0") if p < 1 else "1")


def clean_axes(ax):
    for side in ("left", "bottom"):
        ax.spines[side].set_color(LIGHT)
    ax.tick_params(colors=MUTED)
    ax.yaxis.label.set_color(MUTED)


def mean_ci_panel(ax, vals, labels, colr, p, paired=False, ylabel=None, ylim=(-0.8, 16)):
    rng = np.random.default_rng(SEED)
    for i, v in enumerate(vals):
        ax.scatter(i + rng.uniform(-0.12, 0.12, len(v)), v, s=14, color=colr, alpha=0.3, lw=0, zorder=2)
    if paired:
        for a_, b_ in zip(vals[0], vals[1]):
            ax.plot([0, 1], [a_, b_], color=colr, alpha=0.18, lw=0.9, zorder=1)
    for i, v in enumerate(vals):
        m, lo, hi = boot_mean_ci(v)
        ax.plot([i, i], [lo, hi], color=colr, lw=2.6, zorder=3, solid_capstyle="round")
        ax.scatter([i], [m], s=70, color=colr, edgecolor="white", lw=1.3, zorder=4)
        ax.text(i + 0.14, m, f"{m:.1f}", va="center", fontsize=9, fontweight="bold", color=NAVY)
    ax.set_xticks(range(len(vals)))
    ax.set_xticklabels(labels)
    ax.set_xlim(-0.5, len(vals) - 0.5)
    ax.set_ylim(*ylim)
    sig = p < 0.05
    ax.text(0.5, 0.97, p_label(p), transform=ax.transAxes, ha="center", va="top", fontsize=9,
            fontweight="bold" if sig else "normal", color=NAVY if sig else MUTED)
    ax.grid(axis="x", visible=False)
    if ylabel:
        ax.set_ylabel(ylabel)
    clean_axes(ax)


def make_result_figures(S):
    a, u = S["_rows"]["a"], S["_rows"]["u"]
    s1, s2 = S["study1"], S["study2"]

    # Fig 4: how did they score? mean with 95 % bootstrap interval, every player
    fig, axs = plt.subplots(1, 3, figsize=(7.4, 3.4), sharey=True, gridspec_kw={"width_ratios": [3, 2, 2], "wspace": 0.08})
    mean_ci_panel(axs[0], [col(u, c + "_points") for c in TRAJ], ["none", "centre\nguide", "predicted\narc"], C_LINE,
                  s1["trajectory"]["points"]["friedman"]["p"], ylabel="Points (5 darts)")
    mean_ci_panel(axs[1], [col(u, c + "_points") for c in SPEED], ["peak", "average"], C_SPEED,
                  s1["speed"]["points"]["wilcoxon"]["p"], paired=True)
    mean_ci_panel(axs[2], [col(a, "assist_off_points"), col(a, "assist_on_points")], ["off", "on"], C_ASSIST,
                  s2["points"]["wilcoxon"]["p"], paired=True)
    for ax, t, c in zip(axs, ("Aim line", "Release speed", "Aim assist"), (C_LINE, C_SPEED, C_ASSIST)):
        ax.set_title(t, loc="left", fontsize=9, fontweight="bold", color=c)
    save(fig, "fig4_points_by_setting.png")

    # Fig 5: which did players prefer? 100 % bars with the exact test
    pt, ps, pa = s1["pref_traj"], s1["pref_speed"], s2["prefer"]
    rows = [("Aim line", C_LINE, [("none", pt["most"]["no_trajectory"]), ("centre", pt["most"]["centre_guide"]),
                                  ("arc", pt["most"]["predicted_arc"])], pt["most_p_uniform"]),
            ("Release speed", C_SPEED, [("peak", ps["peak"]), ("average", ps["average"]), ("no pref.", ps["none"])],
             ps["binom_peak_vs_avg"]["p"]),
            ("Aim assist", C_ASSIST, [("on", pa["on"]), ("off", pa["off"]), ("none", pa["none"])], pa["binom_on_vs_off"]["p"])]
    fig, ax = plt.subplots(figsize=(7.2, 2.2))
    for i, (name, colr, parts, p) in enumerate(rows):
        tot = sum(v for _, v in parts)
        left = 0.0
        shades = [colr, colr + "AA", LIGHT if parts[2][0] in ("no pref.", "none") else colr + "60"]
        for (lab, v), sh in zip(parts, shades):
            if v == 0:
                continue
            w_ = v / tot
            ax.barh(i, w_, left=left, color=sh, height=0.66, edgecolor="white", lw=1.6)
            ax.text(left + w_ / 2, i, f"{lab}  {v}" if w_ > 0.12 else str(v), ha="center", va="center", fontsize=8.5,
                    fontweight="bold", color="white" if sh == colr else NAVY)
            left += w_
        ax.text(1.02, i, p_label(p), ha="left", va="center", fontsize=8.5,
                fontweight="bold" if p < 0.05 else "normal", color=NAVY if p < 0.05 else MUTED)
    clean_axes(ax)
    ax.set_yticks(range(len(rows)))
    ax.set_yticklabels([r[0] for r in rows])
    for t, r in zip(ax.get_yticklabels(), rows):
        t.set_color(r[1])
        t.set_fontweight("bold")
    ax.invert_yaxis()
    ax.set_xlim(0, 1)
    ax.set_xticks([0, 0.25, 0.5, 0.75, 1])
    ax.set_xticklabels(["0", "25 %", "50 %", "75 %", "100 %"])
    ax.grid(False)
    clean_axes(ax)
    ax.spines["left"].set_visible(False)
    save(fig, "fig5_preferences.png")

    # Fig 6: does experience matter? Study 2, points with the assist off and on
    fig, axs = plt.subplots(1, 2, figsize=(7.4, 3.3), sharey=True, gridspec_kw={"wspace": 0.08})
    off, on = col(a, "assist_off_points"), col(a, "assist_on_points")
    for ax, (key, lab, tag) in zip(axs, (("darts_experience", "Darts experience (1 to 10)", "darts"),
                                          ("vr_experience", "VR experience (1 to 10)", "vr"))):
        ex = col(a, key)
        for x, y0, y1 in zip(ex, off, on):
            ax.plot([x, x], [y0, y1], color=C_ASSIST, alpha=0.35, lw=0.9, zorder=1)
        for y, colr, name in ((off, NAVY + "99", "assist off"), (on, C_ASSIST, "assist on")):
            ax.scatter(ex, y, s=22, color=colr, edgecolor="white", lw=0.5, zorder=3, label=name)
            k, c0 = np.polyfit(ex, y, 1)
            xs = np.array([ex.min(), ex.max()])
            ax.plot(xs, k * xs + c0, color=colr, lw=1.8, zorder=2)
        r_on, r_off = S["study2"]["experience"][tag]["on"], S["study2"]["experience"][tag]["off"]
        for j_, (nm, r_) in enumerate((("off", r_off), ("on", r_on))):
            ax.text(0.0, 1.10 - 0.07 * j_, f"assist {nm}: rho = {r_['rho']:.2f}, {p_label(r_['p'])}", transform=ax.transAxes,
                    ha="left", va="bottom", fontsize=7.5, fontweight="bold" if r_["p"] < 0.05 else "normal",
                    color=NAVY if r_["p"] < 0.05 else MUTED)
        ax.set_xlabel(lab)
        ax.set_xlim(1.5, 10.5)
        ax.set_ylim(-0.8, 15.8)
        ax.set_yticks(range(0, 16, 3))
        clean_axes(ax)
    axs[0].set_ylabel("Points (5 darts)")
    axs[0].legend(loc="upper left")
    save(fig, "fig6_experience_assist.png")

    # Fig 8: how did it feel? questionnaire counts, mean and p against the neutral 3 (Holm)
    qd = s1["questionnaire"]
    names = [("q1_room_liked", "Liked the room"), ("q2_bar_realistic", "Bar looked realistic"), ("q3_immersion", "Felt really there"),
             ("q4_throwing_realistic", "Throwing felt realistic"), ("q5_close_to_real_darts", "Close to real darts"),
             ("q6_configs_different", "Configurations felt different")]
    shades = {1: C_SPEED, 2: "#F4A797", 3: LIGHT, 4: "#8A93B8", 5: NAVY}
    fig, ax = plt.subplots(figsize=(7.2, 2.9))
    for i, (q, lab) in enumerate(names):
        cnt = [qd[q]["counts"][str(k)] for k in range(1, 6)]
        left = 0
        for k, c in zip(range(1, 6), cnt):
            if c == 0:
                continue
            ax.barh(i, c, left=left, color=shades[k], height=0.62, edgecolor="white", lw=1.4)
            if c >= 2:
                ax.text(left + c / 2, i, str(c), ha="center", va="center", fontsize=8, fontweight="bold",
                        color="white" if k in (1, 4, 5) else NAVY)
            left += c
        ph = qd[q]["vs_neutral"]["p_holm"]
        ax.text(23.0, i, f"{qd[q]['desc']['mean']:.1f}", ha="left", va="center", fontsize=9, fontweight="bold", color=NAVY)
        ax.text(25.3, i, p_label(ph).replace("p = ", "").replace("p < ", "< "), ha="left", va="center", fontsize=8.5,
                fontweight="bold" if ph < 0.05 else "normal", color=NAVY if ph < 0.05 else MUTED)
    ax.text(23.0, -0.85, "mean", fontsize=8, color=MUTED, ha="left")
    ax.text(25.3, -0.85, "p", fontsize=8, color=MUTED, ha="left", style="italic")
    ax.set_yticks(range(len(names)))
    ax.set_yticklabels([n for _, n in names])
    ax.set_ylim(len(names) - 0.5, -1.1)
    ax.set_xlim(0, 27.5)
    ax.set_xticks([0, 5, 10, 15, 20])
    ax.set_xlabel("Participants (n = 22)")
    ax.grid(False)
    clean_axes(ax)
    ax.spines["left"].set_visible(False)
    ax.spines["bottom"].set_bounds(0, 22)
    from matplotlib.patches import Patch
    ax.legend(handles=[Patch(color=shades[k], label=l) for k, l in zip(range(1, 6), ["1 not at all", "2", "3", "4", "5 very"])],
              ncol=5, loc="upper center", bbox_to_anchor=(0.4, -0.22), handlelength=1.1, columnspacing=1.0)
    save(fig, "fig8_questionnaire.png")

    # Fig 7: who preferred what? VR experience by favourite aim line and preferred speed
    pg = s1["pref_by_vr"]
    vr1 = col(u, "vr_experience")
    fig, axs = plt.subplots(1, 2, figsize=(5.6, 3.2), sharey=True, gridspec_kw={"width_ratios": [3, 2], "wspace": 0.08})
    groups = [vr1[np.array([r["trajectory_like_most"] == c for r in u])] for c in ("no_trajectory", "predicted_arc", "centre_guide")]
    mean_ci_panel(axs[0], groups, [f"none\n({len(groups[0])})", f"arc\n({len(groups[1])})", f"centre\n({len(groups[2])})"],
                  C_LINE, pg["vr_by_most_kruskal"]["p"], ylabel="VR experience (1 to 10)", ylim=(0, 10.8))
    sp_groups = [vr1[np.array([r["velocity_prefer"] == c for r in u])] for c in SPEED]
    mean_ci_panel(axs[1], sp_groups, [f"peak\n({len(sp_groups[0])})", f"average\n({len(sp_groups[1])})"], C_SPEED,
                  pg["vr_by_speed_mannwhitney"]["p"], ylim=(0, 10.8))
    axs[0].set_title("Favourite aim line", loc="left", fontsize=9, fontweight="bold", color=C_LINE)
    axs[1].set_title("Preferred speed", loc="left", fontsize=9, fontweight="bold", color=C_SPEED)
    save(fig, "fig7_preference_by_vr.png")


# ----------------------------------------------------------------------------
# Report
# ----------------------------------------------------------------------------
def fp(p):
    return "n/a" if p is None or (isinstance(p, float) and math.isnan(p)) else f"{p:.4f}".lstrip("0") if p < 1 else "1.0000"


def f1(x):
    return f"{x:.1f}"


def f2(x):
    return f"{x:.2f}"


def fr(x):
    return "n/a" if x is None or math.isnan(x) else f"{x:+.2f}"


def mi(d, nd=1):
    return f"{d['median']:.{nd}f} ({d['q1']:.{nd}f} to {d['q3']:.{nd}f})"


def ms(d, nd=2):
    return f"{d['mean']:.{nd}f} ({d['sd']:.{nd}f})"


def plist(ids):
    return ", ".join(ids) if ids else "none"


def md_table(header, rows):
    out = ["| " + " | ".join(header) + " |", "|" + "|".join("---" for _ in header) + "|"]
    for r in rows:
        out.append("| " + " | ".join(str(c) for c in r) + " |")
    return "\n".join(out)


def build_report(S):
    s1, s2, chk = S["study1"], S["study2"], S["checks"]
    P, D, H = s2["points"], s2["distance"], s2["hits"]
    tr, sp = s1["trajectory"], s1["speed"]
    u, a = S["_rows"]["u"], S["_rows"]["a"]
    L = []
    w = L.append

    def fig(n, name, cap):
        w(f"![Figure {n}](figures/{name})\n")
        w(f"*Figure {n}. {cap}*\n")

    def tab(n, cap, header, rows, note=None):
        w(f"**Table {n}.** {cap}\n")
        w(md_table(header, rows))
        w("")
        if note:
            w(f"*{note}*\n")

    # derived numbers
    flags = dict(res=sum(r["researcher"] == "True" for r in a), also=sum(bool(r["also_in_main"]) for r in a),
                 deg=sum(r["throw_code"] == "60deg_change" for r in a), nolog=sum(r["throw_code"] == "not_logged" for r in a))
    th = s1["themes"]
    t12 = sorted(set(th["T1"]["participants"]) | set(th["T2"]["participants"]), key=lambda x: int(x[1:]))
    t3_amb = sorted(set(th["T3"]["participants"]) | {"P32"}, key=lambda x: int(x[1:]))
    helpd = s2["help"]
    sens = s2["sensitivity"]
    pf = s2["prefer"]
    pv = s1["pref_by_vr"]
    pt, ps = s1["pref_traj"], s1["pref_speed"]
    nat = tr["natural"]

    # ---------------- Abstract ----------------
    w("# Dart throwing in VR with aim assistance: user study analysis\n")
    w("Replication of R. Boz, \"Dart Throwing in Virtual Reality with Aim Assistance,\" IEEE VR Abstracts and Workshops (VRW) 2026, pp. 1441 to 1442. Godot 4.7, Meta Quest 3 / 3S. Authors of the replication: Paula, Olena, Oliver, Peyman.\n")
    w("Every number in this report is computed by `analyse_study.py` from `study_results/user_study.csv` and `study_results/assist_study.csv`. All values are also in `stats.json`.\n")
    w("## Abstract\n")
    w(f"Boz (2026) presents an invisible aim assist for VR darts but reports no user evaluation. We rebuilt the game and ran two studies. "
      f"Study 2 (n = {s2['points']['n']}, pilot size) tested the assist against no assist with the assist pulling near misses halfway to the board centre. "
      f"With the assist, players scored a median of {f1(P['a']['median'])} points per 5 darts, against {f1(P['b']['median'])} without it (means {f2(P['a']['mean'])} and {f2(P['b']['mean'])}). "
      f"The paired difference was significant by an exact Wilcoxon signed-rank test (p = {fp(P['wilcoxon']['p'])}, rank-biserial r = {f2(P['wilcoxon']['r'])}). "
      f"Hits landed {f2(-D['diff']['mean'])} cm closer to the centre on average (p = {fp(D['wilcoxon']['p'])}). "
      f"{pf['on']} of {s2['points']['n']} players preferred the assist, {pf['off']} preferred no assist and {pf['none']} had no preference. "
      f"The result holds when the researcher, the repeat participants or the players with a changed throw build are removed one group at a time. It is weaker (n = {sens['without_all_flagged']['n']}, p = {fp(sens['without_all_flagged']['points']['wilcoxon']['p'])}) when all three groups are removed together. "
      f"The players also rated the help higher with the assist on (p = {fp(helpd['wilcoxon']['p'])}). This does not establish that they noticed the correction, because the question may have been answered from their better scores. "
      f"Study 1 (n = {s1['n']}) compared three aim lines and two throw speed methods with the assist off. "
      f"It found no difference in score for the aim line (Friedman p = {fp(tr['points']['friedman']['p'])}) or the throw speed (p = {fp(sp['points']['wilcoxon']['p'])}). "
      f"The no-line setting felt more natural than the predicted arc (Holm-adjusted p = {fp(nat['pairs'][1]['p_holm'])}). "
      f"The most frequent comments asked for a more consistent throw and a better aim line.\n")

    # ---------------- 1 Introduction ----------------
    w("## 1 Introduction\n")
    w("Throwing in VR is less accurate than throwing in real life. Depth cues are weak, the dart has no weight in the hand and the physics differ. "
      "Boz (2026) addresses this with an invisible aim assist, sometimes called bullet magnetism. At the moment of release the game predicts where the dart will land. "
      "If the landing point is within 0.30 m of the board centre, the dart is re-aimed so that it lands halfway between the predicted point and the centre. The speed is kept. Throws that are further away are not touched. The player never sees the correction.\n")
    w("The paper is a demo paper. It describes the technique but does not measure whether it helps or whether players notice it. "
      "The claim that the assist is subtle is therefore untested. We rebuilt the technique in Godot 4.7 for the Meta Quest 3 / 3S and ran a user study to fill this gap.\n")
    w("The evaluation matters for three reasons. First, a technique that changes the physics of a throw should show that it improves scores. "
      "Second, it should show that players like it. Third, if the assist is meant to be unnoticed, players should not report that the game helped them. "
      "We also added two options of our own, a predicted arc and a peak speed measure, and compared them with the paper's centre guide and average speed.\n")

    # ---------------- 2 Method ----------------
    w("## 2 Method\n")
    w("### 2.1 Participants\n")
    tab(1, "The two studies. Experience was self-rated from 1 (none) to 10 (a lot) before the grip fitting. Values are median (Q1 to Q3).",
        ["", "Study 1 (main)", "Study 2 (aim assist)"],
        [["Participants", f"{s1['n']} (P22 to P44; P23 saved no data)", f"{s2['points']['n']} (P49 to P62; {plist(['P%d' % i for i in range(49, 63) if 'P%d' % i not in chk['study2_ids']])} did not finish and are not included)"],
         ["Date of sessions", "2026-12-13 to 2026-12-15", "2026-12-16"],
         ["Comparisons used here", "Aim line (3 settings), throw speed (2 settings)", "Aim assist on vs off"],
         ["VR experience", mi(s1["experience_desc"]["vr"]), mi(s2["experience"]["desc_vr"])],
         ["Darts experience", mi(s1["experience_desc"]["darts"]), mi(s2["experience"]["desc_darts"])],
         ["Final questionnaire", f"Yes ({s1['form_filled']} of {s1['n']} filled in)", "No"]])
    w(f"Study 1 was designed with three comparisons: aim assist, aim line and throw speed. During Study 1 the assist was misconfigured. "
      f"The assist centre was left at the default, so the assist pulled the dart towards the spot it was pointing at instead of the board centre, and it rarely acted. "
      f"The aim assist part of Study 1 does not test the paper's technique. Its data is excluded and is not in the data file. "
      f"The assist was off in all blocks of the aim line and throw speed comparisons, so those comparisons are not affected. "
      f"Free-text answers that mention \"1.2\" or \"the aim assist\" refer to the excluded part and are not used as evidence about the assist.\n")
    w(f"Study 2 repeated the aim assist comparison with the assist set correctly (towards the board centre, factor 0.5, cutoff 0.30 m). "
      f"Three groups of participants are flagged for sensitivity analyses: {flags['res']} researcher (P49, a team member); "
      f"{flags['also']} people who also took part in Study 1 ({plist([r['participant'] for r in a if r['also_in_main']])}); "
      f"and {flags['deg']} people ({plist([r['participant'] for r in a if r['throw_code']=='60deg_change'])}) who played a build in which the arm-direction correction of the release velocity was limited to 60 degrees. "
      f"For the other {flags['nolog']} the build was not logged, most likely without the limit.\n")
    w("### 2.2 Design and procedure\n")
    w("All comparisons are within-subject. A configuration was only shown by its number (for example \"Config 2.3\"), so participants did not know what changed. "
      "The order inside each comparison was counterbalanced. In Study 1 the order of the comparisons was fixed. "
      "In each configuration the participant threw 3 practice darts, then 5 counted darts, then answered three questions on a scale from 1 to 5: "
      "`aim` (\"How well could you hit where you aimed?\"), `natural` (\"How natural did the throw feel, compared to real darts?\") and `help` (\"Did the game help you aim better?\"). "
      "After each comparison the participant answered a preference question. Accidental drops (release slower than 1 m/s) were not counted. "
      "Before the comparisons, a grip fitting set the dart grip, which was kept for the whole study. "
      "Study 1 ended with an online questionnaire. Study 2 had no questionnaire. "
      "All other settings stayed at the baseline: the green guide to the centre, release when the trigger falls below 85 %, peak speed over the last 0.1 s at the dart tip, and assist off (Study 1) or the assist condition under test (Study 2).\n")
    w("The three aim line settings were `no_trajectory`, `centre_guide` (a line to the board centre, as in the paper) and `predicted_arc` (our predicted flight arc, which can be locked on a spot). "
      "The two throw speed settings were `peak_velocity` (our fastest 40 ms of the dart tip) and `average_velocity` (the paper's average over about the last 0.1 s).\n")
    w("### 2.3 Measures\n")
    w("Points per 5 counted darts (3, 2 or 1 for the rings of 0.2, 0.4 and 0.6 m diameter, 0 outside, so 0 to 15). "
      "Number of board hits among the 5 darts. Mean distance of the board hits from the centre in cm. "
      "The three ratings. The preference answers. In Study 2, the number of darts the assist corrected. In Study 1, the final questionnaire (q1 to q6 and q8; q7 is about the excluded assist and is not used) and four free-text answers (q9 to q12).\n")
    w("### 2.4 Analysis\n")
    w(f"Samples are small, the data are paired and the ratings are ordinal, so we used non-parametric paired tests. "
      f"**Two conditions:** Wilcoxon signed-rank test, two-sided. The p-value is exact: we enumerate all sign patterns of the tied mid-ranks. Zero differences are dropped. "
      f"As cross-checks we also give the normal approximation, a paired t-test, an exact sign test and an exact sign-flip permutation test on the mean. "
      f"**Three conditions:** Friedman test on complete cases (chi-square p-value), then pairwise exact Wilcoxon tests with Holm correction over the three pairs. Kendall's W is the effect size. "
      f"**Effect size:** matched-pairs rank-biserial correlation r = (W+ minus W-) / (W+ plus W-). It runs from -1 to +1. The sign follows the order in the table (first condition minus second). "
      f"We report median with Q1 to Q3 (linear interpolation) and mean with SD. "
      f"**Preferences:** counts, with an exact two-sided binomial test of the two choices (ties excluded) and an exact multinomial test against equal shares for three choices. "
      f"`trajectory_like_least` is not used for the {len(pt['least_excluded'])} participants whose answer is flagged unreliable ({plist(pt['least_excluded'])}). "
      f"**Missing values:** `*_mean_dist_cm` is empty when no dart hit the board. It is not zero, so it is not filled in. "
      f"Distance tests therefore use complete pairs only. A player with no board hit in a configuration has no distance to compare, so that player is left out of the distance tests only. This gives n = {tr['distance']['n']} for the aim line and n = {sp['distance']['n']} for the speed comparison "
      f"(missing: {plist(chk['study1_missing_mean_dist_ids']['centre_guide'])} with the centre guide, {plist(chk['study1_missing_mean_dist_ids']['average_velocity'])} with average speed). "
      f"Points and board hits have no missing values and use all {s1['n']} players. Distance describes only the darts that hit, so it must be read together with them. "
      f"In Study 2 no value is missing. "
      f"**Experience:** Spearman rank correlations with score, per condition and for the on minus off difference. These are exploratory and not corrected for multiple tests. "
      f"**Free text:** one researcher read q9 to q12 and assigned themes by the rules in Table 13. The coding has not been checked by a second researcher. "
      f"**Order effects:** in Study 2 from `assist_first`. In Study 1 the configuration number is the position in which the block was played: the study code (`scripts/study/study_controller.gd`, `make_plan`) numbers each configuration `part.position`, so 2.1 was always the first block of part 2, 2.2 the second and 3.1 the first block of part 3. "
      f"Study 2 is pilot size, so we give effect sizes and do not claim more than the data allow. Random numbers (jitter in figures, bootstrap) use a fixed seed ({SEED}).\n")
    w(f"Data checks run by the script: all rows have 5 counted darts ({chk['all_darts_5']}); rows where empty distance and zero hits disagree, or points exceed 3 times the hits: {chk['inconsistent_rows']}; "
      f"Study 2 `prefer_config` that disagrees with the configuration numbers: {chk['study2_prefer_config_mismatch']}.\n")

    # ---------------- 3 Results ----------------
    w("## 3 Results\n")
    w("### 3.1 Aim assist (Study 2)\n")
    w(f"Table 2 gives the main outcomes. With the assist on, the median score rose from {f1(P['b']['median'])} to {f1(P['a']['median'])} points. "
      f"The difference was positive for {P['n_better']} players, negative for {P['n_worse']} and zero for {P['n_equal']}. Figure 1 shows each player.\n")
    rows = []
    for nm, d, un in (("Points per 5 darts", P, ""), ("Mean distance of hits (cm)", D, ""), ("Board hits (of 5)", H, "")):
        wx = d["wilcoxon"]
        rows.append([nm, f"{d['n']}", ms(d["b"]), mi(d["b"]), ms(d["a"]), mi(d["a"]),
                     f"{d['diff']['mean']:+.2f}", f"{wx['w_plus']:.1f} / {wx['w_minus']:.1f}", fp(wx["p"]), fr(wx["r"])])
    tab(2, "Study 2: assist off vs assist on. Mean (SD) and median (Q1 to Q3). Difference is on minus off. W+ / W- are the rank sums of positive and negative differences. p is the exact two-sided Wilcoxon test. r is the rank-biserial correlation (positive favours the assist for points and hits; negative means closer for distance).",
        ["Outcome", "n", "Off mean (SD)", "Off median (Q1 to Q3)", "On mean (SD)", "On median (Q1 to Q3)", "Mean diff.", "W+ / W-", "p", "r"], rows)
    fig(1, "fig1_points_assist.png", "Study 2: points per 5 darts for each player with the assist off and on. Each line is one player. The black line joins the medians. Lines are shifted slightly so that equal values stay visible.")
    w(f"The mean gain was {f2(P['diff']['mean'])} points (bootstrap 95 % interval {f2(P['boot_ci_mean_diff'][0])} to {f2(P['boot_ci_mean_diff'][1])}). "
      f"The mean score with the assist was {f1(P['pct_gain_of_means'])} % higher than without it (ratio of means {f2(P['ratio_of_means'])}). "
      f"The assist corrected a median of {f1(s2['assisted']['median'])} of the 5 darts per player (range {int(s2['assisted']['min'])} to {int(s2['assisted']['max'])}).\n")
    w(f"Hits landed on average {f2(-D['diff']['mean'])} cm closer to the centre with the assist (bootstrap 95 % interval of the difference on minus off: {f1(D['boot_ci_mean_diff'][0])} to {f1(D['boot_ci_mean_diff'][1])} cm; Figure 2). "
      f"The number of board hits did not change (p = {fp(H['wilcoxon']['p'])}; only {H['wilcoxon']['n_nonzero']} players differed). "
      f"So the gain in points comes from darts landing nearer the centre, not from more darts reaching the board. "
      f"Distance is measured on hits only, so the players with few hits (for example P53 without the assist) contribute a value based on fewer darts.\n")
    fig(2, "fig2_distance_assist.png", "Study 2: mean distance of board hits from the board centre, assist off and on. Lower is better. Each line is one player.")
    w("The p-value depends on the test. Table 3 gives all of them for the same data.\n")
    ptab = [["Exact Wilcoxon signed-rank (primary)", fp(P["wilcoxon"]["p"]), fp(D["wilcoxon"]["p"])],
            ["Wilcoxon, normal approximation", fp(P["wilcoxon_normal_p"]), fp(D["wilcoxon_normal_p"])],
            ["Wilcoxon, normal approximation with continuity correction", fp(P["wilcoxon_normal_cc_p"]), fp(D["wilcoxon_normal_cc_p"])],
            ["Exact sign-flip permutation test on the mean", fp(P["perm_p"]), fp(D["perm_p"])],
            ["Paired t-test", fp(P["ttest"]["p"]), fp(D["ttest"]["p"])],
            ["Exact sign test", fp(P["sign"]["p"]), fp(D["sign"]["p"])]]
    tab(3, "Study 2: p-values of different paired tests for the two main outcomes. The exact Wilcoxon test is the primary test of this report.", ["Test", "Points", "Distance"], ptab)
    w(f"All tests agree on the direction, and all are below .05. The exact Wilcoxon test and the permutation test give the same p for points ({fp(P['wilcoxon']['p'])}). "
      f"For distance the normal approximation is less accurate at this sample size ({fp(D['wilcoxon_normal_cc_p'])} with continuity correction, against the exact {fp(D['wilcoxon']['p'])}).\n")
    w(f"**Ratings.** Table 4 and Figure 3 show the three ratings. All three were higher with the assist on.\n")
    rr = []
    for k, nm in (("aim", "Aim"), ("natural", "Natural"), ("help", "Help")):
        d = s2[k]
        wx = d["wilcoxon"]
        rr.append([nm, d["n"], mi(d["b"]), mi(d["a"]), wx["n_nonzero"], f"{wx['w_plus']:.1f} / {wx['w_minus']:.1f}", fp(wx["p"]), fr(wx["r"])])
    tab(4, "Study 2: ratings (1 to 5) with the assist off and on. Median (Q1 to Q3). n used is the number of non-zero differences. Exact two-sided Wilcoxon test. Positive r favours the assist.",
        ["Rating", "n", "Off", "On", "n used", "W+ / W-", "p", "r"], rr)
    fig(3, "fig3_ratings_assist.png", "Study 2: ratings (1 to 5) with the assist off and on, one panel per question. Each line is one player: blue is higher with the assist, orange is lower and grey is unchanged. The black line joins the medians. Lines are shifted slightly so that equal values stay visible.")
    w(f"With 3 ratings tested, a Bonferroni limit would be {fp(0.05/3)}. The aim rating (p = {fp(s2['aim']['wilcoxon']['p'])}), natural rating (p = {fp(s2['natural']['wilcoxon']['p'])}) and help rating (p = {fp(s2['help']['wilcoxon']['p'])}) {'all pass' if all(s2[k]['wilcoxon']['p'] < 0.05/3 for k in ('aim','natural','help')) else 'do not pass'} it, so treat the ratings as supporting evidence only.\n")
    w(f"**Preference.** {pf['on']} of {s2['points']['n']} players preferred the assist on, {pf['off']} ({plist(pf['who_off'])}) preferred it off and {pf['none']} ({plist(pf['who_none'])}) had no preference (Figure 5). "
      f"Among the {pf['on']+pf['off']} with a preference, an exact binomial test gives p = {fp(pf['binom_on_vs_off']['p'])}. The count is clear but the test is not significant at this sample size.\n")
    w(f"**Sensitivity.** Table 5 repeats the main tests after removing each flagged group. The direction is the same in every subset. "
      f"The exact p-value stays below .05 when the researcher, the repeat participants or the 60-degree build players are removed one group at a time. "
      f"When all three groups are removed, {sens['without_all_flagged']['n']} players remain ({plist(sens['without_all_flagged']['ids'])}). The mean gain is still {f2(sens['without_all_flagged']['mean_gain_points'])} points, but with n = {sens['without_all_flagged']['n']} the smallest possible two-sided exact p-value is .0313, and the observed p-value is {fp(sens['without_all_flagged']['points']['wilcoxon']['p'])}.\n")
    srows = []
    lab = {"all": "All participants", "without_researcher": "Without researcher (P49)", "without_also_in_main": "Without repeat participants",
           "without_60deg_change": "Without 60-degree build (P49 to P51)", "without_all_flagged": "Without all flagged"}
    for k, nm in lab.items():
        e = sens[k]
        srows.append([nm, e["n"], f"{e['mean_gain_points']:+.2f}", fp(e["points"]["wilcoxon"]["p"]), fr(e["points"]["wilcoxon"]["r"]),
                      f"{e['distance']['diff']['mean']:+.2f}", fp(e["distance"]["wilcoxon"]["p"]), f"{e['prefer_on']} / {e['prefer_off']} / {e['prefer_none']}"])
    tab(5, "Study 2: sensitivity analyses. Mean differences are on minus off. p is the exact two-sided Wilcoxon test. Preference is assist on / assist off / no preference.",
        ["Subset", "n", "Points: mean diff.", "Points: p", "Points: r", "Distance: mean diff. (cm)", "Distance: p", "Preference"], srows)
    o = s2["order"]
    fvs = o["first_vs_second"]
    w(f"**Order and learning.** {o['n_assist_first']} players had the assist first and {o['n_assist_second']} had it second. "
      f"Over all 12 players the first block scored a median of {f1(fvs['a']['median'])} and the second block {f1(fvs['b']['median'])} points (exact Wilcoxon p = {fp(fvs['wilcoxon']['p'])}, r = {fr(fvs['wilcoxon']['r'])}), so we see no sign of learning or tiring across the two blocks. "
      f"The gain from the assist was a median of {f1(o['diff_assist_first']['median'])} points for players who had it first and {f1(o['diff_assist_second']['median'])} for players who had it second. "
      f"The two groups did not differ clearly (Mann-Whitney p = {fp(o['diff_by_order_mannwhitney']['p'])}, n = {o['n_assist_first']} and {o['n_assist_second']}).\n")
    w(f"Players also threw some darts the script flags as stray (more than 35 degrees off the board direction): {s2['stray_total']} of {s2['forward_total']} forward throws in the whole session, "
      f"{max(s2['stray_by_participant'].values())} of them by {max(s2['stray_by_participant'], key=s2['stray_by_participant'].get)}. These throws include practice and are not part of the scores.\n")

    # 3.2
    w("### 3.2 Trajectory (Study 1)\n")
    w(f"Study 1 compared the three aim line settings with the assist off. Table 6 shows the outcomes and the Friedman tests, and Table 7 the pairwise tests. Figure 4 (left) shows the scores.\n")
    trows = []
    for k, nm in (("points", "Points per 5 darts"), ("hits", "Board hits (of 5)"), ("distance", "Mean distance of hits (cm)"),
                  ("aim", "Rating: aim"), ("natural", "Rating: natural"), ("help", "Rating: help")):
        b = tr[k]
        f = b["friedman"]
        trows.append([nm, b["n"]] + [f"{mi(d)}; {ms(d)}" for d in b["desc"]] + [f"{f['chi2']:.2f}", fp(f["p"]), f"{f['kendall_w']:.3f}"])
    tab(6, "Study 1: aim line settings. Median (Q1 to Q3); mean (SD). Friedman test on complete cases (2 df).",
        ["Outcome", "n", "No line", "Centre guide", "Predicted arc", "Friedman chi-square", "p", "Kendall W"], trows)
    prow = []
    names = ["No line", "Centre guide", "Predicted arc"]
    for k, nm in (("points", "Points"), ("hits", "Board hits"), ("distance", "Distance"), ("aim", "Aim"), ("natural", "Natural"), ("help", "Help")):
        for pr in tr[k]["pairs"]:
            prow.append([nm, f"{names[pr['i']]} vs {names[pr['j']]}", tr[k]["n"], pr["n_nonzero"], f"{pr['w_plus']:.1f} / {pr['w_minus']:.1f}",
                         fp(pr["p"]), fp(pr["p_holm"]), fr(pr["r"])])
    tab(7, "Study 1: pairwise exact Wilcoxon tests between aim line settings with Holm correction over the three pairs of each outcome. Positive r means the first setting is higher.",
        ["Outcome", "Pair", "n", "n used", "W+ / W-", "p", "p (Holm)", "r"], prow)
    w(f"The score did not differ between the aim lines (Friedman p = {fp(tr['points']['friedman']['p'])}, Kendall W = {tr['points']['friedman']['kendall_w']:.3f}). "
      f"Median scores were {f1(tr['points']['desc'][0]['median'])} (no line), {f1(tr['points']['desc'][1]['median'])} (centre guide) and {f1(tr['points']['desc'][2]['median'])} (predicted arc). "
      f"Board hits and landing distance did not differ either. The spread was large: the centre guide had the widest range of scores (Q1 to Q3 {f1(tr['points']['desc'][1]['q1'])} to {f1(tr['points']['desc'][1]['q3'])}).\n")
    w(f"Only the `natural` rating differed (Friedman p = {fp(nat['friedman']['p'])}, W = {nat['friedman']['kendall_w']:.3f}). "
      f"The no-line setting (median {f1(nat['desc'][0]['median'])}) felt more natural than the predicted arc (median {f1(nat['desc'][2]['median'])}; Holm p = {fp(nat['pairs'][1]['p_holm'])}, r = {fr(nat['pairs'][1]['r'])}). "
      f"The difference to the centre guide (median {f1(nat['desc'][1]['median'])}) did not pass the Holm correction (p = {fp(nat['pairs'][0]['p_holm'])}). "
      f"The aim rating tended in the same direction but was not significant (Friedman p = {fp(tr['aim']['friedman']['p'])}).\n")
    fig(4, "fig4_points_by_setting.png", "Points per 5 darts for every setting: the three aim lines and the two release speeds (Study 1) and the aim assist off and on (Study 2). Large dots are means with 95 % bootstrap intervals; small dots are players, and lines join the same player. p: Friedman test (aim line) and exact Wilcoxon test (release speed, aim assist).")
    # position
    pos = s1["position"]["trajectory_points_by_position"]
    w(f"**Order.** By position played (the configuration number, see Section 2.4), scores were a median of {f1(pos['desc'][0]['median'])}, {f1(pos['desc'][1]['median'])} and {f1(pos['desc'][2]['median'])} for the first, second and third block (Friedman p = {fp(pos['friedman']['p'])}). We see no clear learning effect.\n")

    # 3.3
    w("### 3.3 Throw speed (Study 1)\n")
    srows = []
    for k, nm in (("points", "Points per 5 darts"), ("hits", "Board hits (of 5)"), ("distance", "Mean distance of hits (cm)"),
                  ("aim", "Rating: aim"), ("natural", "Rating: natural"), ("help", "Rating: help")):
        d = sp[k]
        wx = d["wilcoxon"]
        srows.append([nm, d["n"], f"{mi(d['a'])}; {ms(d['a'])}", f"{mi(d['b'])}; {ms(d['b'])}", f"{wx['w_plus']:.1f} / {wx['w_minus']:.1f}", fp(wx["p"]), fr(wx["r"])])
    tab(8, "Study 1: peak speed (ours) vs average speed (the paper). Median (Q1 to Q3); mean (SD). Exact two-sided Wilcoxon test. Positive r means peak speed is higher.",
        ["Outcome", "n", "Peak speed", "Average speed", "W+ / W-", "p", "r"], srows)
    w(f"The score did not differ between the two speed settings (p = {fp(sp['points']['wilcoxon']['p'])}, r = {fr(sp['points']['wilcoxon']['r'])}; Figure 4, middle). "
      f"The aim rating was higher with the average speed (median {f1(sp['aim']['b']['median'])} vs {f1(sp['aim']['a']['median'])}), but with p = {fp(sp['aim']['wilcoxon']['p'])} this is not significant, and it is one of six tests. "
      f"Position in the order did not matter either: block 3.1 vs block 3.2, p = {fp(s1['position']['speed_points_3_1_vs_3_2']['wilcoxon']['p'])}.\n")
    w(f"**Preferences.** For the aim line, {pt['most']['no_trajectory']} of {pt['most_n']} liked no line most, {pt['most']['centre_guide']} the centre guide and {pt['most']['predicted_arc']} the predicted arc (exact multinomial test against equal shares p = {fp(pt['most_p_uniform'])}). "
      f"Among the {pt['least_n']} reliable answers, {pt['least']['no_trajectory']} liked no line least, {pt['least']['centre_guide']} the centre guide and {pt['least']['predicted_arc']} the predicted arc (p = {fp(pt['least_p_uniform'])}). "
      f"For the throw speed, {ps['peak']} chose the peak speed, {ps['average']} the average speed and {ps['none']} had no preference (binomial p = {fp(ps['binom_peak_vs_avg']['p'])}). "
      f"There is no clear favourite in either comparison. Figure 5 shows both studies.\n")
    fig(5, "fig5_preferences.png", "Which setting players preferred. Aim line: liked most (n = 22), exact multinomial test against equal shares. Release speed (n = 22) and aim assist (n = 12): exact binomial test between the two settings, players without a preference excluded.")

    # 3.4
    w("### 3.4 Experience\n")
    w("These analyses are exploratory. We ran many correlations without correction, so single small p-values may be chance.\n")
    ex2 = s2["experience"]
    erow = []
    for nm, key in (("VR experience", "vr"), ("Darts experience", "darts")):
        erow.append([nm] + [f"{ex2[key][t]['rho']:+.2f} ({fp(ex2[key][t]['p'])})" for t in ("off", "on", "diff")])
    tab(9, "Study 2 (n = 12): Spearman correlation rho (p-value) between experience and points. Difference is on minus off.",
        ["", "Score, assist off", "Score, assist on", "Gain with assist"], erow)
    w(f"Without the assist, players with more darts experience scored more (rho = {ex2['darts']['off']['rho']:+.2f}, p = {fp(ex2['darts']['off']['p'])}). "
      f"With the assist the link was weaker (rho = {ex2['darts']['on']['rho']:+.2f}, p = {fp(ex2['darts']['on']['p'])}). "
      f"The gain from the assist was somewhat larger for players with less darts experience (rho = {ex2['darts']['diff']['rho']:+.2f}), but this is not significant (p = {fp(ex2['darts']['diff']['p'])}). "
      f"So the pattern \"beginners caught up\" is present in the direction of the numbers but is not statistically supported. "
      f"For VR experience, the link with score was positive with the assist on (rho = {ex2['vr']['on']['rho']:+.2f}, p = {fp(ex2['vr']['on']['p'])}) and weaker without it (rho = {ex2['vr']['off']['rho']:+.2f}, p = {fp(ex2['vr']['off']['p'])}). "
      f"VR and darts experience were not clearly related to each other (rho = {ex2['vr_vs_darts']['rho']:+.2f}, p = {fp(ex2['vr_vs_darts']['p'])}). Figure 6 shows the data.\n")
    fig(6, "fig6_experience_assist.png", "Study 2: points with the assist off (dark) and on (green) against self-rated darts experience (left) and VR experience (right). Each vertical line joins the two scores of one player; straight lines are least-squares fits for illustration. rho: Spearman correlation (exploratory).")
    exr = s1["experience"]["rows"]
    labs = {"no_trajectory": "Points, no line", "centre_guide": "Points, centre guide", "predicted_arc": "Points, predicted arc",
            "peak_velocity": "Points, peak speed", "average_velocity": "Points, average speed",
            "centre_guide minus no_trajectory": "Centre guide minus no line", "predicted_arc minus no_trajectory": "Predicted arc minus no line",
            "peak minus average": "Peak minus average speed"}
    e1 = [[labs[k], f"{v['vr']['rho']:+.2f} ({fp(v['vr']['p'])})", f"{v['darts']['rho']:+.2f} ({fp(v['darts']['p'])})"] for k, v in exr.items()]
    tab(10, "Study 1 (n = 22): Spearman correlation rho (p-value) between experience and score, per setting and for the differences between settings.",
        ["Score", "VR experience", "Darts experience"], e1)
    big = [(labs[k], t, v[t]) for k, v in exr.items() for t in ("vr", "darts") if v[t]["p"] < 0.05]
    w(f"In Study 1 we found {len(big)} of {2*len(exr)} correlations with p below .05 ({'; '.join(f'{n} with {t} experience, rho = {x['rho']:+.2f}, p = {fp(x['p'])}' for n, t, x in big)}). "
      f"With 16 uncorrected tests, about one in 20 would be expected by chance, so we do not interpret it. "
      f"Experience did not predict the score in any single setting.\n")
    w(f"**Who preferred what.** We split Study 1 at the median VR experience ({f1(pv['median'])}). \"Newcomers\" are players at or below the median and \"regulars\" are above it. Table 11 gives the counts. "
      f"Newcomers chose the peak speed more often (Fisher exact p = {fp(pv['fisher_speed_median_split']['p'])}), and this is the only clear link. "
      f"No line was liked most by {pv['vr_le_median']['most']['no_trajectory']} of {pv['vr_le_median']['n']} newcomers and {pv['vr_gt_median']['most']['no_trajectory']} of {pv['vr_gt_median']['n']} regulars (p = {fp(pv['fisher_most_noline_median_split']['p'])}). "
      f"The claim that regulars liked the guides is only a trend in these counts. With the extreme groups (VR 3 or less vs 7 or more) the pattern is the same and p-values are {fp(pv['fisher_most_noline_extreme_groups']['p'])} (aim line) and {fp(pv['fisher_speed_extreme_groups']['p'])} (speed).\n")
    prow = []
    for g, nm in (("vr_le_median", "VR at or below median"), ("vr_gt_median", "VR above median"), ("vr_le_3", "VR 3 or less"), ("vr_ge_7", "VR 7 or more")):
        e = pv[g]
        prow.append([nm, e["n"], e["most"]["no_trajectory"], e["most"]["centre_guide"], e["most"]["predicted_arc"], e["speed"]["peak"], e["speed"]["average"], e["speed"]["none"]])
    tab(11, "Study 1: preferences by VR experience. Counts of participants.",
        ["Group", "n", "Most liked: no line", "Most liked: centre guide", "Most liked: predicted arc", "Speed: peak", "Speed: average", "Speed: none"], prow)
    kw, mw = pv["vr_by_most_kruskal"], pv["vr_by_speed_mannwhitney"]
    w(f"Figure 7 shows the same question with VR experience as a scale instead of two groups. Players who liked no line most had a mean VR experience of {f1(kw['desc']['no_trajectory']['mean'])}, "
      f"those who liked the predicted arc {f1(kw['desc']['predicted_arc']['mean'])} and those who liked the centre guide {f1(kw['desc']['centre_guide']['mean'])} (Kruskal-Wallis p = {fp(kw['p'])}). "
      f"Players who preferred the peak speed had a mean of {f1(mw['desc']['peak']['mean'])} and those who preferred the average speed {f1(mw['desc']['average']['mean'])} (Mann-Whitney p = {fp(mw['p'])}). "
      f"This agrees with the counts in Table 11 and is exploratory.\n")
    fig(7, "fig7_preference_by_vr.png", "Study 1: self-rated VR experience of the players by the aim line they liked most (left) and the release speed they preferred (right); the number of players is in brackets. Large dots are means with 95 % bootstrap intervals; small dots are players. p: Kruskal-Wallis test (left) and Mann-Whitney test (right), exploratory.")

    # 3.5
    w("### 3.5 Questionnaire (Study 1)\n")
    qd = s1["questionnaire"]
    qn = {"q1_room_liked": "Q1 Liked the room", "q2_bar_realistic": "Q2 Bar looked realistic", "q3_immersion": "Q3 Immersion",
          "q4_throwing_realistic": "Q4 Throwing felt realistic", "q5_close_to_real_darts": "Q5 Close to real darts", "q6_configs_different": "Q6 Configurations felt different"}
    qr = [[qn[q], v["desc"]["n"], mi(v["desc"]), ms(v["desc"]), " / ".join(str(v["counts"][str(k)]) for k in range(1, 6)),
           fp(v["vs_neutral"]["p_holm"])] for q, v in qd.items()]
    tab(12, "Study 1 final questionnaire, ratings from 1 to 5. Median (Q1 to Q3), mean (SD), counts of ratings 1 / 2 / 3 / 4 / 5, and p against the neutral rating 3 (exact Wilcoxon signed-rank test, Holm-corrected over the six questions). Q7 is not used.",
        ["Question", "n", "Median (Q1 to Q3)", "Mean (SD)", "Counts 1 / 2 / 3 / 4 / 5", "p vs 3 (Holm)"], qr)
    fig(8, "fig8_questionnaire.png", "Study 1 questionnaire (n = 22): number of participants per rating, the mean rating, and p from an exact Wilcoxon signed-rank test against the neutral rating 3, Holm-corrected over the six questions.")
    w(f"Table 12 and Figure 8 give the answers. The place was rated high: the room (median {f1(qd['q1_room_liked']['desc']['median'])}), the look of the bar (median {f1(qd['q2_bar_realistic']['desc']['median'])}) and immersion (median {f1(qd['q3_immersion']['desc']['median'])}). "
      f"All three were clearly above the neutral rating (Holm p {'< .001' if qd['q3_immersion']['vs_neutral']['p_holm'] < 0.001 else '<= ' + fp(qd['q3_immersion']['vs_neutral']['p_holm'])}). "
      f"The throwing was rated lower and was not clearly different from neutral (Holm p = {fp(qd['q4_throwing_realistic']['vs_neutral']['p_holm'])} for realism, {fp(qd['q5_close_to_real_darts']['vs_neutral']['p_holm'])} for closeness to real darts). Realism of throwing had a median of {f1(qd['q4_throwing_realistic']['desc']['median'])} and closeness to real darts a median of {f1(qd['q5_close_to_real_darts']['desc']['median'])}. "
      f"Q6 had a median of {f1(qd['q6_configs_different']['desc']['median'])}: the configurations felt only moderately different, which fits the comment that they were hard to tell apart. "
      f"For Q8, {s1['q8'].get('A few times', 0)} participants had played real darts a few times, {s1['q8'].get('Often', 0)} often and {s1['q8'].get('Never', 0)} never. "
      f"Realism and closeness to real darts were not clearly related to darts experience (Q4: rho = {s1['q4_q5_vs_darts']['q4']['rho']:+.2f}, p = {fp(s1['q4_q5_vs_darts']['q4']['p'])}; Q5: rho = {s1['q4_q5_vs_darts']['q5']['rho']:+.2f}, p = {fp(s1['q4_q5_vs_darts']['q5']['p'])}; exploratory).\n")

    # 3.6
    w("### 3.6 Participant comments (Study 1)\n")
    w(f"Free-text answers were coded by reading all four answers of each participant (q9 to q12). A participant counts once per theme. "
      f"Empty answers (blank or \"-\"): q9 {s1['empty_free_text']['q9_best_config_text']}, q10 {s1['empty_free_text']['q10_liked']}, q11 {s1['empty_free_text']['q11_disliked']}, q12 {s1['empty_free_text']['q12_change_or_add']} of {s1['n']}. "
      f"Table 13 gives the themes, the rule for each and who is in it. Comments about the excluded aim assist are not coded. Some comments could not be assigned: {' '.join(f'{k}: {v}' for k, v in s1['theme_ambiguous'].items())}\n")
    crow = [[tid, v["name"], v["definition"], v["n"], plist(v["participants"])] for tid, v in th.items()]
    tab(13, "Coding table for the free-text answers (q9 to q12).", ["Code", "Theme", "Definition", "n", "Participants"], crow)
    w(f"The most frequent request concerns the throw itself. {len(t12)} participants ({plist(t12)}) commented that the throw is inconsistent or hard to control (T1, n = {th['T1']['n']}) or that the physics are not realistic (T2, n = {th['T2']['n']}). "
      f"{th['T3']['n']} participants reported problems with the aim line (T3). One more comment (P32) may also refer to it but is not clear, so it is not coded. "
      f"{th['T4']['n']} participants said the line helped or was liked (T4). Both views exist next to each other. "
      f"{th['T5']['n']} asked for practice, calibration or instructions, {th['T6']['n']} said the settings were hard to tell apart, and {th['T7']['n']} wanted real hands or a pinch to throw. "
      f"Positive comments were about the room, graphics or atmosphere ({th['T8']['n']}), the sounds ({th['T9']['n']}) and general fun ({th['T10']['n']}).\n")

    # ---------------- 4 Discussion ----------------
    w("## 4 Discussion\n")
    w("### 4.1 Relation to the paper\n")
    w(f"Boz (2026) proposed the technique but did not test it. In our pilot, our implementation of the assist raised scores and brought the darts closer to the centre. "
      f"The gain was {f2(P['diff']['mean'])} points per 5 darts on average. "
      f"It came from darts landing nearer the centre, not from more hits on the board. This fits how the technique works. The cutoff of 0.30 m equals the radius of the outer ring, so the assist only changes throws that are predicted to land inside the outer ring, and it moves them towards the centre. "
      f"Most players ({pf['on']} of {s2['points']['n']}) preferred it. This is consistent with the idea of the paper, but it tests our implementation and our configuration, not the original. It does not show that the effect is large for other games, other cutoffs or other players.\n")
    w("Our own additions did not change the score. Neither the predicted arc nor the peak speed scored better than the paper's centre guide or average speed, or than having no line. "
      "The no-line setting felt more natural than the predicted arc. Players asked for a better aim line, so the arc needs work.\n")
    w("### 4.2 Is the assist subtle or unnoticed?\n")
    w(f"The paper claims that the assist goes unnoticed. The `help` rating (\"Did the game help you aim better?\") was meant to test this. "
      f"Players rated the help higher with the assist on: the median was {f1(helpd['a']['median'])} with the assist and {f1(helpd['b']['median'])} without (exact p = {fp(helpd['wilcoxon']['p'])}, r = {fr(helpd['wilcoxon']['r'])}). "
      f"**This result does not establish that players noticed the correction.** The question asks whether the game helped, not whether the player felt the assist act. Players score more with the assist (Section 3.1), and they may have answered from their own results. "
      f"Two further points support this reading. The rating did not track how often the assist acted (Spearman rho = {s2['help_on_vs_assisted']['rho']:+.2f}, p = {fp(s2['help_on_vs_assisted']['p'])}, n = 12). "
      f"The green centre guide was visible in both blocks, so the rating without the assist is not a clean zero. "
      f"The data therefore neither confirm nor refute the claim that the assist is unnoticed. "
      f"A direct test would answer it, for example asking players after each block whether they felt any correction, or asking them to guess which block had the assist.\n")
    w("### 4.3 Limitations\n")
    lims = [
        f"**Sample size.** Study 2 has {s2['points']['n']} players. It is a pilot. Effect sizes are large but their intervals are wide (mean gain interval {f2(P['boot_ci_mean_diff'][0])} to {f2(P['boot_ci_mean_diff'][1])} points).",
        "**Excluded assist part.** The assist comparison of Study 1 used a misconfigured assist and is not in the data. Study 2 replaces it but has fewer players, a different day and no questionnaire. Q7 and the free text about the assist are not used.",
        "**Outcome.** Only 5 counted darts per configuration. Distance is measured on hits only. Experience is self-rated.",
        "**Fixed baseline.** In Study 2 the centre guide was on in both blocks. The assist effect without any line was not tested.",
        "**Multiple tests.** The experience and preference-by-group analyses are exploratory and not corrected. The ratings in Study 1 were tested six times per comparison.",
        "**Order in Study 1.** The order of the three comparisons was fixed, so position in the session is confounded with the comparison.",
    ]
    for x in lims:
        w(f"- {x}")
    w("")

    # ---------------- 5 Conclusion ----------------
    w("## 5 Conclusion\n")
    w(f"In a pilot with {s2['points']['n']} players, our aim assist (our own implementation of the technique, with our own configuration) raised the score from a median of {f1(P['b']['median'])} to {f1(P['a']['median'])} points per 5 darts (exact p = {fp(P['wilcoxon']['p'])}) and brought hits {f2(-D['diff']['mean'])} cm closer to the centre. "
      f"{pf['on']} of {s2['points']['n']} players preferred it. The result survives the planned sensitivity checks one at a time. It needs a larger study to be confirmed with all flagged groups removed. "
      f"Players rated the game as more helpful with the assist, but this may reflect their better scores and does not show that they noticed it. "
      f"In Study 1 the aim line and the throw speed did not change the score. Players asked most often for a more consistent throw and a better aim line. "
      f"These are the next things to fix before a larger study of the assist.\n")

    return "\n".join(L)


def main():
    S = compute()
    make_figures(S)
    md = build_report(S)
    with open(os.path.join(HERE, "ANALYSIS.md"), "w", encoding="utf-8") as f:
        f.write(md)
    def clean(o):
        if isinstance(o, dict):
            return {k: clean(v) for k, v in o.items()}
        if isinstance(o, (list, tuple)):
            return [clean(v) for v in o]
        if isinstance(o, (np.floating, float)):
            return None if math.isnan(o) else float(o)
        if isinstance(o, np.integer):
            return int(o)
        if isinstance(o, np.bool_):
            return bool(o)
        return o
    out = clean({k: v for k, v in S.items() if k != "_rows"})
    with open(os.path.join(HERE, "stats.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, indent=1, allow_nan=False)
    if "--pdf" in sys.argv:
        html = os.path.join(HERE, "ANALYSIS.html")
        css = os.path.join(HERE, "report.css")
        with open(css, "w") as f:
            f.write("body{font-family:Helvetica,Arial,sans-serif;font-size:10.5pt;line-height:1.4;max-width:100%;margin:0 6mm}"
                    "table{border-collapse:collapse;font-size:8pt;margin:6px 0 10px;width:100%}"
                    "th,td{border:1px solid #bbb;padding:2px 4px;text-align:left;vertical-align:top}th{background:#eee}"
                    "img{max-width:100%;display:block;margin:8px auto;page-break-inside:avoid}tr{page-break-inside:avoid}"
                    "h1{font-size:18pt}h2{font-size:14pt;border-bottom:1px solid #ccc}h3{font-size:11.5pt}code{font-size:9pt}")
        subprocess.run(["pandoc", os.path.join(HERE, "ANALYSIS.md"), "-f", "gfm", "-t", "html5", "-s", "--metadata", "title=Dart throwing in VR: user study",
                        "-c", "report.css", "-o", html], check=True, cwd=HERE)
        subprocess.run(["wkhtmltopdf", "--enable-local-file-access", "-q", "-s", "A4", "-T", "14mm", "-B", "14mm", "-L", "10mm", "-R", "10mm",
                        html, os.path.join(HERE, "ANALYSIS.pdf")], check=True, cwd=HERE)
        for p in (html, css):
            os.remove(p)


if __name__ == "__main__":
    main()
