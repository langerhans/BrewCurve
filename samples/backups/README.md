# Backup test files

Read by the test suites of all three apps, so a backup survives the trip between them.

- `everything.json`: every documented field filled in ([docs/data-formats.md](../../docs/data-formats.md)). Each app
  imports it, exports it again, and nothing may be missing or changed. **A new stored field goes in here too.**
- `messy.json`: nulls, unknown values, wrong types and broken entries, partly as the web app wrote them up to 3.7.
  Each app keeps what can be read and drops the rest.
