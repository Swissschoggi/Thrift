# Supabase

This directory contains the database migrations and Edge Functions for ThriftTap.

## Migrations

The version-controlled history runs continuously from `0001` through `0025`:

| Range | Concern |
| --- | --- |
| 0001–0004 | Shops, reports, shop details and issue reports |
| 0005–0006 | Accounts, profiles, and security tuning |
| 0007–0011 | Shop photos, path validation, size limits, photo social |
| 0012–0014 | Boards, Pinterest, wishlist/prices |
| 0015–0016 | Public photo reads and read consolidation |
| 0017–0018 | Personal lists and wishlist reference links |
| 0019–0021 | Edit suggestions, schedules, issue-report review |
| 0022–0024 | Friends, follow requests, leaderboards, admin stats |
| 0025 | Temporary pop-ups and events (auto-expire from reads) |

> Note: the original project brief described the migrations as only `0004`,
> `0006`, `0015`, and `0016`. That description is out of date. The repository
> now contains `0001`–`0025` with no gaps, and no migrations were renumbered.

### Live-schema reconciliation status

The migration files are present and ordered, but they have **not** been diffed
against the live Supabase project from this environment (no project
credentials or network access were available). To confirm there is no drift,
run against a linked/staging project:

```sh
supabase link --project-ref <project-ref>
supabase migration list                 # local vs remote migration versions
supabase db diff -f reconcile_check     # generate SQL for any live-only changes
```

`supabase db diff` should produce no changes when the checked-in migrations
match the live schema. If it does produce changes, add a **new** migration
using the next free number (`0025+`); do not edit or renumber existing files.

**Outstanding:** record the result of the commands above (and the project ref /
date checked) in this section once they have been run against a real project.

## Edge Functions

Functions live under `functions/`: `delete-account`, `google-maps-list`,
`pinterest-callback`, `pinterest-disconnect`, `pinterest-export`,
`pinterest-start`.

Integration tests for these functions are not set up yet. The account-deletion
and Pinterest OAuth flows are the highest-risk paths and should be tested
against a local/staging instance first.
