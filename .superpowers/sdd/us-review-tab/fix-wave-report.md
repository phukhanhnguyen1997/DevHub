# Fix wave report

Commands: `./run-tests.sh` -> `ALL TESTS PASSED`; `./build.sh` -> `Built .../DevHub.app`.

1. Health loop (USReviewStore): `reload()` now calls `refreshHealth(fingerprint:)`; `USReviewLogic.healthFingerprint` (runs id/status/start/finish, draft id/status/edited, last tick) + `healthStep` decide refresh/skip/deferred. Unchanged data after `us health`'s own -wal/-shm churn is skipped, so the loop ends. A change during an in-flight refresh sets `healthDirty` and triggers one follow-up reload. The dir watcher only schedules a reload when db/-wal appeared unwatched (ignores clipboard.sqlite etc.). The Health sheet's explicit `refreshHealth()` still always refreshes. Tests: fingerprint stable/changes, healthStep skip/refresh/deferred. Not done: live harness on a DB copy (the CLI path is not injectable into the store).
2. Badge: `openDraftCount` counts only open drafts of active (non-stopped) US. Test added.
3. Per-PR Stop shown only when the run status is `running` (USReviewView).
4. `USReviewCLI.run` has a timeout (default 60 s): terminates the process, returns code 124, stderr "us timed out after Ns and was stopped". Test with a `sleep` script and 0.5 s timeout.
5. `groupUS` keeps dismissed stopped US in STOPPED (banner already hidden by dismissedAt). Test updated.
