"""Build the verified answer key for the RavenStack AI evaluation.

Runs every question's SQL in evaluation/questions.yml against the dbt marts
in ravenstack/ravenstack.duckdb (read-only) and writes evaluation/answer_key.csv.

Run from the repo root after `dbt build`:
    python evaluation/build_answer_key.py
"""
import csv
from pathlib import Path

import duckdb
import yaml

ROOT = Path(__file__).resolve().parent.parent
DB = ROOT / "ravenstack" / "ravenstack.duckdb"
QUESTIONS = ROOT / "evaluation" / "questions.yml"
OUT = ROOT / "evaluation" / "answer_key.csv"


def main() -> None:
    spec = yaml.safe_load(QUESTIONS.read_text(encoding="utf-8"))
    con = duckdb.connect(str(DB), read_only=True)
    rows, errors = [], 0
    try:
        for q in spec["questions"]:
            try:
                value = con.execute(q["sql"]).fetchone()[0]
            except Exception as exc:  # report and keep going
                value, errors = f"ERROR: {exc}", errors + 1
            if isinstance(value, float):
                value = round(value, 6)
            rows.append({
                "id": q["id"],
                "category": q["category"],
                "difficulty": q["difficulty"],
                "answer_type": q["answer_type"],
                "tolerance": q.get("tolerance", ""),
                "question": q["question"],
                "verified_answer": value,
                "definition": q.get("definition", ""),
                "trap": q.get("trap", ""),
            })
            print(f"{q['id']}  {value}")
    finally:
        con.close()

    with OUT.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    print(f"\n{len(rows)} questions, {errors} errors -> {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
