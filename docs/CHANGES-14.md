# v7.1 — income & expenses by year

- Each year has its own page: pick the year, then optionally a month.
- The manager sets for every year: shown to residents or not, totals shown or not, details shown or not
  (`apartments/{id}.ledgerYears.{year}`). A year never set follows "share the book with residents".
- Close a year: totals are frozen (`closedIncome`, `closedExpense`, who and when) and its entries
  cannot be added, edited, deleted or get files; it can be reopened. Logged in the activity feed.
- Residents see only the years shown to them; with details hidden they see the totals only.
- Simpler page: the income/expense bars were removed (the tiles show the same numbers), summary and CSV
  moved into one share menu, months listed only inside the chosen year, the cash box tile is for the manager.
- Tests: `test/ledger_year_test.dart`.
- Not tried on a phone (CI only). Firestore rules do not enforce the closed year yet (stage 2).
