"""Generate the 5 deliverable charts for docs/memo.md, README.md, and notebooks/analysis.ipynb.

All charts pull live data directly from home_credit.duckdb (read-only), label
axes clearly, display sample sizes and 95% normal-approx confidence intervals
(± 1.96 * SE), and follow project phrasing rules (associations, approved-only
scope, age strictly descriptive / appendix-only).

Usage: python build_charts.py
Outputs: docs/charts/01_lift_vs_reach.png ... 05_volume_confound_gap.png
"""

from pathlib import Path

import duckdb
import matplotlib.pyplot as plt
import numpy as np

ROOT = Path(__file__).resolve().parent
DB_PATH = ROOT / "home_credit.duckdb"
OUT_DIR = ROOT / "docs" / "charts"
OUT_DIR.mkdir(parents=True, exist_ok=True)

plt.rcParams.update({
    "font.family": "DejaVu Sans",
    "font.size": 10,
    "axes.titlesize": 12,
    "axes.titleweight": "bold",
    "axes.spines.top": False,
    "axes.spines.right": False,
    "axes.grid": True,
    "grid.alpha": 0.25,
    "grid.linestyle": "--",
    "figure.facecolor": "white",
})

BASELINE_RATE = 24_825 / 307_511  # 0.0807288...
TOTAL_DEFAULTS = 24_825


def ci95_pp(defaults: np.ndarray, n: np.ndarray) -> np.ndarray:
    p = defaults / n
    return 196.0 * np.sqrt(p * (1.0 - p) / n)


def ci95_lift(defaults: np.ndarray, n: np.ndarray) -> np.ndarray:
    return (ci95_pp(defaults, n) / 100.0) / BASELINE_RATE


def main() -> None:
    con = duckdb.connect(str(DB_PATH), read_only=True)

    # ------------------------------------------------------------------
    # Chart 1: Lift vs. Reach (% of all 24,825 defaults) with 95% CIs
    # ------------------------------------------------------------------
    q_c1 = """
    SELECT 'All-NULL inst pay\n(n=1,075)' AS label, COUNT(*) AS n, SUM(TARGET) AS d, 'Narrow flag' AS grp
      FROM installments_agg WHERE has_null_payment_flag = TRUE
    UNION ALL
    SELECT 'Bureau curr. overdue\n(n=3,397)', COUNT(*), SUM(TARGET), 'Narrow flag'
      FROM applicant_base WHERE bureau_status = 'file_currently_overdue'
    UNION ALL
    SELECT 'Short-paid inst\n(n=2,488)', COUNT(*), SUM(TARGET), 'Narrow flag'
      FROM applicant_base WHERE has_short_paid_flag = TRUE
    UNION ALL
    SELECT 'Any 3 red flags\n(n=6,453)', COUNT(*), SUM(TARGET), 'Combined / watch'
      FROM applicant_base WHERE red_flag_status = 'any_red_flag'
    UNION ALL
    SELECT 'Both broad signals:\nRefusal 25-99% + Late >25%\n[explor.] (n=7,212)', COUNT(*), SUM(a.TARGET), 'Combined / watch'
      FROM applicant_base a JOIN installments_agg i USING (SK_ID_CURR)
      WHERE a.prev_refused_cnt < a.prev_app_cnt AND 1.0*a.prev_refused_cnt/a.prev_app_cnt > 0.25
        AND i.share_late_incl_sp > 0.25
    UNION ALL
    SELECT 'DPD>5 share late >25%\n[exploratory] (n=9,870)', COUNT(*), SUM(TARGET), 'Delinquency'
      FROM (SELECT SK_ID_CURR, 1.0*COUNT(*) FILTER (WHERE dpd>5)/COUNT(*) AS sl5
              FROM installments_collapsed WHERE NOT has_any_null_row AND NOT is_zero_amt_inst GROUP BY 1) g
      JOIN applicant_base a USING (SK_ID_CURR) WHERE g.sl5 > 0.25
    UNION ALL
    SELECT 'r12 60+ DPD\n(n=2,997)', COUNT(*), SUM(TARGET), 'Delinquency'
      FROM installments_agg WHERE r12_cnt_dpd60_incl_sp >= 1
    UNION ALL
    SELECT '2+ 60+ DPD events\n(n=1,793)', COUNT(*), SUM(TARGET), 'Delinquency'
      FROM installments_agg WHERE cnt_dpd60_incl_sp >= 2
    UNION ALL
    SELECT 'Share late >25%\n(n=30,933)', COUNT(*), SUM(TARGET), 'Delinquency'
      FROM installments_agg WHERE share_late_incl_sp > 0.25
    UNION ALL
    SELECT 'Refusal 25-99%\n[exploratory] (n=52,462)', COUNT(*), SUM(TARGET), 'Broad signal'
      FROM applicant_base WHERE prev_refused_cnt < prev_app_cnt AND 1.0*prev_refused_cnt/prev_app_cnt > 0.25
    UNION ALL
    SELECT 'Any prior refusal\n(n=100,294)', COUNT(*), SUM(TARGET), 'Broad signal'
      FROM applicant_base WHERE prev_app_status = 'has_prev_any_refusal'
    UNION ALL
    SELECT 'Bureau ever overdue\n(max-overdue amt > 0;\n65% NULLs excluded; n=70,440)', COUNT(*), SUM(TARGET), 'Broad signal'
      FROM applicant_base WHERE bureau_max_overdue_pos_cnt > 0
    UNION ALL
    SELECT 'No bureau file\n(n=44,020)', COUNT(*), SUM(TARGET), 'Missing data'
      FROM applicant_base WHERE bureau_status = 'no_bureau_file'
    UNION ALL
    SELECT 'Tier 1 pilot (union)\n(n=13,316; 6.5 files/def)', COUNT(*), SUM(a.TARGET), 'Proposed queue'
      FROM applicant_base a JOIN installments_agg i USING (SK_ID_CURR)
      WHERE (a.prev_app_cnt IS NOT NULL AND a.prev_refused_cnt < a.prev_app_cnt
             AND 1.0*a.prev_refused_cnt/a.prev_app_cnt > 0.25 AND i.share_late_incl_sp > 0.25)
         OR a.red_flag_status = 'any_red_flag'
    UNION ALL
    SELECT 'Combined queue (T1+T2)\n(n=80,219; 8.3 files/def)', COUNT(*), SUM(a.TARGET), 'Proposed queue'
      FROM applicant_base a JOIN installments_agg i USING (SK_ID_CURR)
      WHERE (a.prev_app_cnt IS NOT NULL AND a.prev_refused_cnt < a.prev_app_cnt
             AND 1.0*a.prev_refused_cnt/a.prev_app_cnt > 0.25)
         OR i.share_late_incl_sp > 0.25
         OR a.red_flag_status = 'any_red_flag'
    """
    c1 = con.execute(q_c1).fetchdf()
    c1["reach"] = 100.0 * c1["d"] / TOTAL_DEFAULTS
    c1["lift"] = (c1["d"] / c1["n"]) / BASELINE_RATE
    c1["lift_ci"] = ci95_lift(c1["d"].to_numpy(), c1["n"].to_numpy())

    palette = {
        "Proposed queue": "#D35400",
        "Narrow flag": "#C0392B",
        "Combined / watch": "#8E44AD",
        "Delinquency": "#2980B9",
        "Broad signal": "#16A085",
        "Missing data": "#7F8C8D",
    }
    fig, ax = plt.subplots(figsize=(11.5, 6.8))
    for grp, sub in c1.groupby("grp"):
        is_queue = grp == "Proposed queue"
        ax.errorbar(
            sub["reach"], sub["lift"], yerr=sub["lift_ci"],
            fmt="D" if is_queue else "o",
            markersize=9.5 if is_queue else 8,
            markeredgecolor="#2C3E50" if is_queue else "none",
            markeredgewidth=0.9 if is_queue else 0.0,
            capsize=4, elinewidth=1.8 if is_queue else 1.5,
            color=palette[grp], label=grp, zorder=6 if is_queue else 4,
        )

    # Distinct, non-crossing offset labels — purple dots and orange queue diamonds separated
    targets = {
        "All-NULL inst pay": (3.8, 2.48, "left"),
        "Bureau curr. overdue": (7.2, 2.30, "left"),
        "Short-paid inst": (7.2, 2.13, "left"),
        "Any 3 red flags": (5.8, 2.04, "left"),          # upper-left purple dot (4.10%, 1.96x)
        "Both broad signals:": (7.0, 1.84, "left"),      # lower-right purple dot (4.54%, 1.94x)
        "DPD>5 share late >25%": (7.5, 1.56, "left"),
        "2+ 60+ DPD events": (0.2, 1.44, "left"),
        "r12 60+ DPD": (2.8, 1.28, "left"),
        "Tier 1 pilot (union)": (13.3, 2.08, "left"),    # orange diamond (8.30%, 1.92x)
        "Share late >25%": (15.5, 1.72, "center"),
        "No bureau file": (18.2, 1.38, "center"),
        "Refusal 25-99%": (26.0, 1.70, "center"),
        "Bureau ever overdue": (27.5, 1.07, "center"),
        "Combined queue (T1+T2)": (38.0, 1.78, "center"), # orange diamond (38.89%, 1.49x)
        "Any prior refusal": (41.4, 1.45, "center"),
    }
    for _, r in c1.iterrows():
        key = r["label"].split("\n")[0]
        tx, ty, ha = targets[key]
        is_purple = r["grp"] == "Combined / watch"
        is_queue = r["grp"] == "Proposed queue"
        ax.annotate(
            r["label"],
            xy=(r["reach"], r["lift"]),
            xytext=(tx, ty),
            ha=ha, va="center",
            fontsize=7.6,
            fontweight="bold" if (is_purple or is_queue) else "normal",
            color="#7E2F00" if is_queue else ("#4A235A" if is_purple else "#1F2933"),
            arrowprops=dict(
                arrowstyle="-",
                color="#D35400" if is_queue else ("#8E44AD" if is_purple else "#95A5A6"),
                lw=1.1 if is_queue else (0.9 if is_purple else 0.7),
                shrinkA=2,
                shrinkB=6 if is_queue else 5,
            ),
            bbox=dict(
                boxstyle="round,pad=0.22",
                facecolor="#FEF5E7" if is_queue else "white",
                edgecolor="#E67E22" if is_queue else ("#D7BDE2" if is_purple else "none"),
                alpha=0.95,
            ),
            zorder=7 if is_queue else 5,
        )
    ax.axhline(1.0, color="#555555", linestyle=":", linewidth=1.2, label="Portfolio baseline (8.07%, 1.0x)")
    ax.set_xlabel("Reach: % of all 24,825 defaults captured (NON-ADDITIVE — signals overlap)")
    ax.set_ylabel("Lift vs. overall default rate (with 95% CI)")
    ax.set_title("Chart 1 — Precision (Lift) vs. Reach Across Candidate Signals & Proposed Review Queue\n(Already-approved applicants, n = 307,511; associations, not causes)")
    ax.set_xlim(-1.0, 46.8)
    ax.set_ylim(0.92, 2.66)
    ax.legend(loc="upper right", frameon=True, fontsize=8.5)
    fig.text(
        0.01, 0.01,
        "Note: Signals overlap (reach is NOT additive). Diamonds = proposed queue (Tier 1 first: 6.5 files/def vs 12.4 random; T1+T2 expansion: 8.3 files/def).",
        fontsize=7.6, color="#444444",
    )
    fig.tight_layout(rect=[0, 0.03, 1, 1])
    fig.savefig(OUT_DIR / "01_lift_vs_reach.png", dpi=180)
    plt.close(fig)

    # ------------------------------------------------------------------
    # Chart 2: Refusal-share bands with 95% CIs (EXPLORATORY cut-points)
    # ------------------------------------------------------------------
    q_c2 = """
    SELECT
        CASE
            WHEN prev_app_cnt IS NULL THEN 'No prev app'
            WHEN prev_refused_cnt = 0 THEN '0% refused'
            WHEN 1.0 * prev_refused_cnt / prev_app_cnt <= 0.25 THEN '>0–25%'
            WHEN 1.0 * prev_refused_cnt / prev_app_cnt <= 0.50 THEN '>25–50%'
            WHEN 1.0 * prev_refused_cnt / prev_app_cnt <  1.00 THEN '>50–<100%'
            ELSE '100% refused*'
        END AS band,
        CASE
            WHEN prev_app_cnt IS NULL THEN 1
            WHEN prev_refused_cnt = 0 THEN 2
            WHEN 1.0 * prev_refused_cnt / prev_app_cnt <= 0.25 THEN 3
            WHEN 1.0 * prev_refused_cnt / prev_app_cnt <= 0.50 THEN 4
            WHEN 1.0 * prev_refused_cnt / prev_app_cnt <  1.00 THEN 5
            ELSE 6
        END AS ord,
        COUNT(*) AS n,
        SUM(TARGET) AS d
    FROM applicant_base
    GROUP BY 1, 2
    ORDER BY 2
    """
    c2 = con.execute(q_c2).fetchdf()
    c2["rate"] = 100.0 * c2["d"] / c2["n"]
    c2["ci"] = ci95_pp(c2["d"].to_numpy(), c2["n"].to_numpy())
    c2["pct_def"] = 100.0 * c2["d"] / TOTAL_DEFAULTS

    fig, ax = plt.subplots(figsize=(10.2, 5.5))
    colors = ["#7F8C8D", "#95A5A6", "#5DADE2", "#E67E22", "#C0392B", "#BFC9CA"]
    x = np.arange(len(c2))
    ax.bar(x, c2["rate"], yerr=c2["ci"], capsize=5, color=colors, edgecolor="#333333", linewidth=0.6)
    ax.axhline(100.0 * BASELINE_RATE, color="#333333", linestyle=":", linewidth=1.2, label="Overall baseline (8.07%)")
    for i, r in c2.iterrows():
        y_top = max(r["rate"] + r["ci"], 100.0 * BASELINE_RATE) + 0.35
        ax.text(
            i, y_top,
            f"{r['rate']:.2f}%\nn={int(r['n']):,}\n({r['pct_def']:.1f}% of all defaults)",
            ha="center", va="bottom", fontsize=7.6,
        )
    ax.set_xticks(x)
    ax.set_xticklabels(c2["band"])
    ax.set_ylabel("Default rate % (with 95% CI)")
    ax.set_ylim(0, 21.0)
    ax.set_title("Chart 2 — Default Rate by Prior Refusal Share [EXPLORATORY 25% / 50% Cut-Points]\nDenominator: all prior apps (incl. Canceled & Unused offer); n = 307,511 approved", fontsize=11)
    ax.legend(loc="upper left", frameon=True, fontsize=9)
    fig.text(
        0.01, 0.01,
        "*100% refused (n=435, 48 defaults, ±2.94 pp) is flagged few_defaults=True (small & unreliable); 48% have no installment history.",
        fontsize=8, color="#555555",
    )
    fig.tight_layout(rect=[0, 0.03, 1, 1])
    fig.savefig(OUT_DIR / "02_refusal_share_bands.png", dpi=180)
    plt.close(fig)

    # ------------------------------------------------------------------
    # Chart 3: Q4.5 Delinquency-definition comparison (color bug fixed!)
    # ------------------------------------------------------------------
    q_c3 = """
    SELECT 'Ever any late (DPD > 0)' AS m, COUNT(*) AS n, SUM(TARGET) AS d FROM installments_agg WHERE max_dpd_incl_sp > 0
    UNION ALL SELECT 'Ever 30+ (DPD >= 31)', COUNT(*), SUM(TARGET) FROM installments_agg WHERE max_dpd_incl_sp >= 31
    UNION ALL SELECT 'Ever 60+ (cnt >= 1)', COUNT(*), SUM(TARGET) FROM installments_agg WHERE cnt_dpd60_incl_sp >= 1
    UNION ALL SELECT 'Last 12: any late', COUNT(*), SUM(TARGET) FROM installments_agg WHERE r12_max_dpd_incl_sp > 0
    UNION ALL SELECT 'Share late >25% (full)', COUNT(*), SUM(TARGET) FROM installments_agg WHERE share_late_incl_sp > 0.25
    UNION ALL SELECT 'Last 12: share late >25%', COUNT(*), SUM(TARGET) FROM installments_agg WHERE r12_share_late_incl_sp > 0.25
    UNION ALL SELECT 'Last 12: 60+ DPD', COUNT(*), SUM(TARGET) FROM installments_agg WHERE r12_cnt_dpd60_incl_sp >= 1
    UNION ALL SELECT 'Repeat 60+ (cnt >= 2)', COUNT(*), SUM(TARGET) FROM installments_agg WHERE cnt_dpd60_incl_sp >= 2
    """
    c3 = con.execute(q_c3).fetchdf()
    c3["rate"] = 100.0 * c3["d"] / c3["n"]
    c3["ci"] = ci95_pp(c3["d"].to_numpy(), c3["n"].to_numpy())
    c3["reach"] = 100.0 * c3["d"] / TOTAL_DEFAULTS
    c3 = c3.sort_values("rate", ascending=True).reset_index(drop=True)

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(12.2, 5.7), sharey=True)
    y = np.arange(len(c3))
    # Case-insensitive check so BOTH full-history and last-12 share-late bars are blue
    bar_col = ["#2E86C1" if "share late" in s.lower() else "#5D6D7E" for s in c3["m"]]
    ax1.barh(y, c3["rate"], xerr=c3["ci"], capsize=4, color=bar_col, edgecolor="#333333", linewidth=0.5)
    ax1.axvline(100.0 * BASELINE_RATE, color="#C0392B", linestyle=":", linewidth=1.2, label="Baseline (8.07%)")
    for i, r in c3.iterrows():
        ax1.text(r["rate"] + r["ci"] + 0.2, i, f"{r['rate']:.2f}% ± {r['ci']:.2f}", va="center", fontsize=8.2)
    ax1.set_yticks(y)
    ax1.set_yticklabels(c3["m"], fontsize=9)
    ax1.set_xlabel("Default rate % (with 95% CI)")
    ax1.set_xlim(0, 20.0)
    ax1.set_title("Default Rate (with 95% CI)")
    ax1.legend(loc="lower right", fontsize=8.5)

    ax2.barh(y, c3["reach"], color=bar_col, edgecolor="#333333", linewidth=0.5, alpha=0.88)
    for i, r in c3.iterrows():
        ax2.text(r["reach"] + 0.8, i, f"{r['reach']:.1f}%  (n={int(r['n']):,})", va="center", fontsize=8.2)
    ax2.set_xlabel("% of all 24,825 defaults captured (Reach)")
    ax2.set_xlim(0, 79)
    ax2.set_title("Share of All Defaults Captured (Reach)")

    fig.suptitle(
        "Chart 3 — Q4.5 Delinquency Definition Comparison: Rate vs. Reach\n"
        "(Blue = both chronic share-late measures, which dominate ever-60+ & ever-30+ on rate AND reach)",
        fontsize=11.6, fontweight="bold",
    )
    fig.text(
        0.01, 0.01,
        "Note: Repeat 60+ (14.45% ± 1.63) and Last-12 60+ (13.71% ± 1.23) have 95% CIs overlapping share-late >25% (13.09% ± 0.38, 12.30% ± 0.37) — do not claim strictly higher precision.",
        fontsize=7.9, color="#444444",
    )
    fig.tight_layout(rect=[0, 0.03, 1, 0.91])
    fig.savefig(OUT_DIR / "03_q45_definition_comparison.png", dpi=180)
    plt.close(fig)

    # ------------------------------------------------------------------
    # Chart 4: Age-band ranking flip (APPENDIX / README ONLY — NOT in memo)
    # ------------------------------------------------------------------
    q_c4 = """
    SELECT
        age_band,
        COUNT(*) AS n,
        SUM(TARGET) AS d_def,
        COUNT(*) FILTER (WHERE cnt_dpd60_incl_sp >= 1) AS d_60,
        COUNT(*) FILTER (WHERE share_late_incl_sp > 0.25) AS d_sl25
    FROM installments_agg
    WHERE n_elig_incl_sp > 0
    GROUP BY 1
    ORDER BY 1
    """
    c4 = con.execute(q_c4).fetchdf()
    for col, dcol in [("def_rate", "d_def"), ("pct_60", "d_60"), ("pct_sl25", "d_sl25")]:
        c4[col] = 100.0 * c4[dcol] / c4["n"]
        c4[col + "_ci"] = ci95_pp(c4[dcol].to_numpy(), c4["n"].to_numpy())

    fig, axes = plt.subplots(1, 3, figsize=(12.6, 5.1))
    x = np.arange(len(c4))
    specs = [
        ("def_rate", "Default Rate (%)", "#C0392B", "Highest: 20–29 (11.72%)\nLowest: 60+ (4.90%)"),
        ("pct_60", "Ever 60+ DPD (%)", "#8E44AD", "FLIP: Lowest 20–29 (1.96%)\nHighest: 40–49 (3.42%), 60+ (3.39%)"),
        ("pct_sl25", "Share Late >25% (%)", "#2980B9", "Mostly aligned (top differs):\nHighest: 30–39 (11.78%) / Lowest: 60+ (9.70%)"),
    ]
    for ax, (col, title, color, note) in zip(axes, specs):
        ax.bar(x, c4[col], yerr=c4[col + "_ci"], capsize=4, color=color, alpha=0.88, edgecolor="#333333", linewidth=0.5)
        for i, r in c4.iterrows():
            ax.text(i, r[col] + r[col + "_ci"] + 0.15, f"{r[col]:.2f}%", ha="center", va="bottom", fontsize=8)
        ax.set_xticks(x)
        ax.set_xticklabels([f"{b}\n(n={int(n)//1000}k)" for b, n in zip(c4["age_band"], c4["n"])], fontsize=8)
        ax.set_title(title)
        ax.set_ylim(0, max(c4[col] + c4[col + "_ci"]) * 1.28)
        ax.text(
            0.5, 0.96, note, transform=ax.transAxes, ha="center", va="top", fontsize=7.4, color="#222222",
            bbox=dict(boxstyle="round,pad=0.25", facecolor="#F4F6F6", edgecolor="#BDC3C7"),
        )

    fig.suptitle(
        "Chart 4 [Appendix / README Robustness Note — Not in Memo Body]\n"
        "Age-Band Ranking Changes by Measure (Descriptive only — NOT proposed as an underwriting rule; n = 291,632)",
        fontsize=11.2, fontweight="bold",
    )
    fig.text(
        0.01, 0.01,
        "Tested within history-length bands: older borrowers have longer histories (median 28 vs 18 inst), yet 20–29 STILL has lowest ever-60+ in every band (e.g., 37+: 3.79% vs 4.91–5.29%). History length explains only part of the flip.",
        fontsize=7.6, color="#444444",
    )
    fig.tight_layout(rect=[0, 0.03, 1, 0.89])
    fig.savefig(OUT_DIR / "04_age_ranking_flip.png", dpi=180)
    plt.close(fig)

    # ------------------------------------------------------------------
    # Chart 5: Volume-confound gap with IDENTICAL bands (1-12, 13-36, 37+)
    # ------------------------------------------------------------------
    q_c5a = """
    SELECT
        CASE WHEN n_elig_incl_sp<=12 THEN '1–12'
             WHEN n_elig_incl_sp<=36 THEN '13–36'
             ELSE '37+' END AS band,
        CASE WHEN n_elig_incl_sp<=12 THEN 1
             WHEN n_elig_incl_sp<=36 THEN 2 ELSE 3 END AS ord,
        (cnt_dpd60_incl_sp >= 1) AS flag,
        COUNT(*) AS n, SUM(TARGET) AS d
    FROM installments_agg WHERE n_elig_incl_sp > 0
    GROUP BY 1, 2, 3 ORDER BY 2, 3
    """
    q_c5b = """
    SELECT
        CASE WHEN n_elig_incl_sp<=12 THEN '1–12'
             WHEN n_elig_incl_sp<=36 THEN '13–36'
             ELSE '37+' END AS band,
        CASE WHEN n_elig_incl_sp<=12 THEN 1
             WHEN n_elig_incl_sp<=36 THEN 2 ELSE 3 END AS ord,
        (share_late_incl_sp > 0.25) AS flag,
        COUNT(*) AS n, SUM(TARGET) AS d
    FROM installments_agg WHERE n_elig_incl_sp > 0
    GROUP BY 1, 2, 3 ORDER BY 2, 3
    """
    c5a = con.execute(q_c5a).fetchdf()
    c5b = con.execute(q_c5b).fetchdf()
    con.close()

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(12.2, 5.4), sharey=True)
    for ax, df, title, lbl_true, lbl_false in [
        (ax1, c5a, "Ever 60+ DPD (Q4.9, unified bands)", "Ever 60+ DPD", "No 60+ DPD"),
        (ax2, c5b, "Share Late >25% (Q4.11, unified bands)", "Share late >25%", "Share late ≤25%"),
    ]:
        bands = df[["ord", "band"]].drop_duplicates().sort_values("ord")["band"].tolist()
        x = np.arange(len(bands))
        w = 0.36
        for offset, flag_val, color, lbl in [(-w / 2, False, "#85929E", lbl_false), (w / 2, True, "#C0392B", lbl_true)]:
            sub = df[df["flag"] == flag_val].sort_values("ord")
            rate = 100.0 * sub["d"].to_numpy() / sub["n"].to_numpy()
            ci = ci95_pp(sub["d"].to_numpy(), sub["n"].to_numpy())
            ax.bar(x + offset, rate, width=w, yerr=ci, capsize=4, color=color, edgecolor="#333333", linewidth=0.5, label=lbl)
            for xi, rv, cv in zip(x + offset, rate, ci):
                ax.text(
                    xi, rv + cv + 0.25, f"{rv:.1f}%",
                    ha="center", va="bottom", fontsize=8.0,
                    bbox=dict(boxstyle="round,pad=0.14", facecolor="white", edgecolor="none", alpha=0.88),
                    zorder=5,
                )
        ax.axhline(100.0 * BASELINE_RATE, color="#333333", linestyle=":", linewidth=1.1, label="Baseline (8.07%)")
        ax.set_xticks(x)
        ax.set_xticklabels(bands)
        ax.set_xlabel("Eligible collapsed installment count (identical edges)")
        ax.set_title(title)
        ax.set_ylim(0, 19.5)
        ax.legend(loc="upper right", fontsize=8.3)
    ax1.set_ylabel("Default rate % (with 95% CI)")
    fig.suptitle(
        "Chart 5 — Both Delinquency Gaps Persist Inside Every History-Length Band (and Shrink With Length)\n"
        "(Unified 1–12 / 13–36 / 37+ edges; eligible population n = 291,632; every cell has ≥ 110 defaults)",
        fontsize=11.4, fontweight="bold",
    )
    fig.text(
        0.01, 0.01,
        "Sub-band check: share_late >25% also holds in 1–6 (15.4% vs 8.1%, n=2,051) and 7–12 (15.8% vs 8.7%, n=5,955); pre-registered as P9 before running Q4.11.",
        fontsize=7.9, color="#444444",
    )
    fig.tight_layout(rect=[0, 0.03, 1, 0.90])
    fig.savefig(OUT_DIR / "05_volume_confound_gap.png", dpi=180)
    plt.close(fig)

    print("Saved 5 polished charts to", OUT_DIR)


if __name__ == "__main__":
    main()
