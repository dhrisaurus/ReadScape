"""Static parity check verifying JS catalogue seed matches Supabase SQL migrations."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def main():
    seed_text = (ROOT / "js/catalogueSeed.js").read_text()

    js_ids = re.findall(r"^\s*id:\s*'([^']+)'", seed_text, flags=re.MULTILINE)
    js_descs = re.findall(r"^\s*description:\s*'([^']+)'", seed_text, flags=re.MULTILINE)
    js_covers = re.findall(r"^\s*cover_url:\s*'([^']+)'", seed_text, flags=re.MULTILINE)

    assert len(js_ids) >= 254, f"Expected >= 254 JS ids, got {len(js_ids)}"
    assert len(set(js_ids)) == len(js_ids), "Duplicate book IDs found in catalogueSeed.js"
    assert len(js_descs) == len(js_ids), "Every book must have a description blurb"
    assert len(js_covers) == len(js_ids), "Every book must have a cover_url"
    assert "lh3.googleusercontent.com" not in seed_text, "Temporary AIDA URLs found in catalogueSeed.js"

    sql_text = ""
    for fname in [
        "002_seed_catalogue.sql",
        "004_seed_expanded_catalogue.sql",
        "005_seed_series_and_subgenres.sql",
        "006_seed_more_books_and_blurbs.sql",
        "007_seed_250_books.sql",
    ]:
        sql_text += (ROOT / "supabase/migrations" / fname).read_text() + "\n"

    sql_ids = set(re.findall(r"^\s*\('([a-z0-9-]+)',\s*'", sql_text, flags=re.MULTILINE))
    missing_in_sql = [bid for bid in js_ids if bid not in sql_ids]
    assert not missing_in_sql, f"Books missing in SQL migrations: {missing_in_sql}"
    assert "lh3.googleusercontent.com" not in sql_text, "Temporary AIDA URLs found in SQL migrations"

    print(
        f"Parity check OK: {len(js_ids)} JS books, 0 duplicates, "
        f"all IDs matched across SQL migrations 002/004/005/006/007."
    )


if __name__ == "__main__":
    main()
