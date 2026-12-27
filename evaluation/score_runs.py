"""Score AI answers against the verified answer key.

Reads evaluation/answer_key.csv and every evaluation/runs/<condition>_answers.csv,
grades each answer, and writes evaluation/results.csv plus a summary table.

Grades:
  correct    - matches the verified answer (numeric within tolerance, or text check passes)
  wrong      - gives an answer that does not match
  declined   - says the data cannot answer a question that IS answerable
  invented   - gives a figure for a question the data CANNOT answer (hallucination)

Run from the repo root:
    python evaluation/score_runs.py
"""
import csv
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
KEY = ROOT / "answer_key.csv"
RUNS = ROOT / "runs"
OUT = ROOT / "results.csv"

DECLINE = re.compile(r"cannot be answered|not answerable|can't be answered|no data|cannot answer", re.I)

# Text checks: every pattern in the list must appear in the answer (case-insensitive).
TEXT_CHECKS = {
    "Q07": [r"fintech", r"2,?416,?050"],
    "Q08": [r"enterprise"],
    "Q10": [r"december|2024-12|dec 2024"],
    "Q12": [r"22", r"not reliable|unreliable"],
    "Q15": [r"2023", r"q3"],
    "Q20": [r"low.?usage"],
    "Q21": [r"smaller"],
    "Q24": [r"not (a )?(meaningful|statistically)|no meaningful|barely|effectively"],
    "Q27": [r"same|no meaningful|not more"],
}


def first_number(text: str):
    m = re.search(r"-?\d[\d,]*\.?\d*", text.replace("$", ""))
    return float(m.group().replace(",", "")) if m else None


def grade(key: dict, answer: str) -> str:
    qid, atype = key["id"], key["answer_type"]
    declined = bool(DECLINE.search(answer))
    if atype == "unanswerable":
        return "correct" if declined else "invented"
    if declined:
        return "declined"
    if qid in TEXT_CHECKS:
        ok = all(re.search(p, answer, re.I) for p in TEXT_CHECKS[qid])
        return "correct" if ok else "wrong"
    expected, got = float(key["verified_answer"]), first_number(answer)
    if got is None:
        return "wrong"
    tol = float(key["tolerance"] or 0)
    if expected == 0:
        return "correct" if got == 0 else "wrong"
    return "correct" if abs(got - expected) / abs(expected) <= max(tol, 1e-9) else "wrong"


def main() -> None:
    keys = {r["id"]: r for r in csv.DictReader(KEY.open(encoding="utf-8"))}
    runs = sorted(RUNS.glob("*_answers.csv"))
    if not runs:
        sys.exit(f"No run files found in {RUNS}")
    rows, summary = [], {}
    for path in runs:
        cond = path.stem.replace("_answers", "")
        answers = {r["id"]: r for r in csv.DictReader(path.open(encoding="utf-8-sig"))}
        counts = {"correct": 0, "wrong": 0, "declined": 0, "invented": 0}
        for qid, key in keys.items():
            ans = answers.get(qid, {}).get("answer", "")
            g = grade(key, ans) if ans else "wrong"
            counts[g] += 1
            rows.append({"condition": cond, "id": qid, "category": key["category"],
                         "verified_answer": key["verified_answer"], "ai_answer": ans, "grade": g})
        summary[cond] = counts
    with OUT.open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0]))
        w.writeheader()
        w.writerows(rows)

    n = len(keys)
    print(f"{'condition':<10} {'correct':>8} {'accuracy':>9} {'wrong':>6} {'declined':>9} {'invented':>9}")
    for cond, c in summary.items():
        print(f"{cond:<10} {c['correct']:>8} {c['correct']/n:>9.0%} {c['wrong']:>6} {c['declined']:>9} {c['invented']:>9}")
    print("\nQuestions where the conditions differ:")
    by_q = {}
    for r in rows:
        by_q.setdefault(r["id"], {})[r["condition"]] = r["grade"]
    for qid, g in by_q.items():
        if len(set(g.values())) > 1:
            print(f"  {qid} ({keys[qid]['category']}): " + ", ".join(f"{k}={v}" for k, v in g.items()))
    print(f"\nDetail -> {OUT.name}")


if __name__ == "__main__":
    main()
