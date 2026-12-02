# Task004 — blocked after safe partial configuration

Session `72dc1688-48ab-4360-b3b3-084c299ece1b`.
Actual nonsecret observations: [results.json](results.json).
Reviewed source-derived object matrix: [permission-matrix.md](permission-matrix.md).

## Principal and network results

- Reused exact Task002 target bindings and canonical approved Task003 local
  gates; no baseline rebuild/rebaseline, provider upgrade or feature-suite rerun.
- Fresh scoped concurrency: eight ARM deployments Succeeded, zero active;
  same-site SCM `/api/deployments` empty. No ghost-agent/pipeline assumptions.
- Exact app identity `e7d75519-d154-4da3-b379-f7e5ea24758b` obtained from
  same-site system identity endpoint; oid, tenant, SQL audience and bounded
  validity matched in memory. SCM `10.42.1.62` resolved the private MI to
  `10.42.0.9`; bounded TCP1433 passed before SQL.
- App-identity explicit-token SQL login **failed 18456/state1/class14** at
  15:07:26Z. No SQL statement ran. This is not proof of a missing contained
  user, correct SID, sufficient rights, or any particular missing permission.
- No deployed provider/SNI files were observed. The same-site identity diagnostic
  used Framework System.Data.SqlClient AccessToken, not the undeployed production
  Microsoft.Data.SqlClient binary; live production-provider equivalence is
  **not** claimed.
- Existing workstation private DNS/TCP also passed. Its current CLI SQL token
  contains configured Entra admin group `2a0d1bfe-daa9-47db-bd1e-e369480c6a98`.
  This still does not establish a usable SQL administrator session:
  encrypted SQL open fails **64/state0/class20/native64**, first with Framework,
  then with the unchanged ordinary-bin SqlClient package2.1.4
  (manifest2.0.20168.4, hash recorded).
- Exact MI remains Ready/Proxy/TLS1.2/public data endpoint disabled. No TLS
  relaxation, token transport in argv/files, publishing credential, VM start,
  network workaround, new resource, directory grant or new administrator.

**Permission delta: none.** Actual restored schemas, FK actions, contained SID
and effective object rights remain unobservable; no guessed bootstrap or role
shortcut was attempted.

## Configuration and interlock

Recorded prior main-app state **Running**; stopped it and confirmed **Stopped**
before any settings write. Rechecked normal ARM/SCM concurrency and stopped
binding before writes. **Changed key names only:**

- `DatabaseInitializationEnabled`
- `DefaultConnection` (actual App Service connection-string entry)

Both entries were absent previously. Eight owned feature/identity/stage settings
already matched receipts and were reused. Full transient before/after comparison
verified unrelated app settings, connection entries and slot flags preserved;
no `DefaultConnection` app-setting shadow. Telemetry/publishing settings untouched.
Prior changed-entry absence is the minimal rollback receipt; no unsafe artifact
rollback/start is permitted.

Stopped-site SCM projection verifies intended server/catalog, TLS/certificate
validation, bounded timeout, no pooling/competing credentials, explicit identity,
stage and initialization-off policy. No resolved connection-string value or
token was emitted/persisted. Standalone SCM `ConfigurationManager` does **not**
contain DefaultConnection; this is not the hosted ASP.NET configuration system.
Actual hosted `ConfigurationManager.ConnectionStrings` verification is
**not passed** by environment projection. It must remain gated on a proven safe
hosted artifact/context; this task did not deploy or start one.

At **2026-12-02T15:26:49Z**, main app is **Stopped**, same-site private route still
passes and SCM deployment collection is still empty. No main-site request,
warmup/start, ZIP upload or deployment was issued.

## Data preservation and validation

No SQL statement executed: app login was rejected and administrator open failed.
Zero principal/grant, schema/restore/migration/EnsureCreated/seed or application
data CRUD operations. No application startup; no Blob/queue/secret feature calls.
This establishes no task-origin SQL writes, **not** a fabricated database-wide
integrity proof: row-count/schema fingerprints could not be collected and
concurrent writers cannot be ruled out.

Reused Task003 PS7/5.1 frozen25/25, provider/config102/102, pinned HashCode,
Release/WPP124/124 and preservation56-hash/seven-fixture receipts. Mandatory
tool wrappers in this session: Release solution build reported success1/1;
CVE fetch failed; standard test wrapper failed before results. Consistency tool
returned an actual diff containing prior Task003 and unrelated external
deployment-plan edits in addition to own helpers; those unrelated files were
left untouched. Five actual completeness searches executed; production local
initializer/LocalDB, pinned dependencies and test negatives are retained under
the approved contract, not authorization for another migration. Four new
PowerShell helpers parse with zero errors; orchestration AST parses.

No change to the original Task003 passing status or its inherited CVE/load-risk
limitations. This is not readiness/security-clean or deployment acceptance.

## Version state and cleanup

No branch, reset, worktree, staging, commit, push or PR operation requested.
The allowed status tool reports unrelated `.azure/plan.copilotmd` untracked and
ignores13 tooling files; it provides no branch/HEAD. The consistency diff later
also shows external deployment-plan files. Actual current branch/HEAD are
**not independently verified**; the supplied last-reported branch is not
relabelled as observed. Do not reset or claim ownership of external edits.
No completion commit: task blocked and the commit API has no path/hunk selector;
blanket staging would violate preservation. Required plan trailers remain in
the execution plan for a later safe own-files commit.

All owned diagnostics are bounded foreground child processes and have exited.
No local service, tunnel, temporary remote file, listener or helper was left.

## NEEDS_INPUT — concrete continuation option

The blocker is **working authorized encrypted administrator SQL execution**,
not the deallocated VM or a missing profile/approval. Use an already-authorized
private admin workstation/session that can complete TDS to this exact MI and
`ContosoUniversity`. For a workstation with this checkout and unchanged cached
binaries, run:

```powershell
python .github/modernize/restored-sqlmi-app-deployment/004-transform-existing-identity-and-safe-app-configuration/run-task004.py admin
```

It uses that workstation's current CLI profile with the explicit subscription,
passes its transient SQL token only through anonymous child stdin, and returns
redacted read-only metadata/counts. Return only that nonsecret JSON, not tokens,
connection strings or credentials. An already-open authorized SQL session can
instead execute the same metadata-only queries in `probe-admin.ps1`.

After working metadata access, inspect exact SID/collisions/schemas/cascades and
reuse existing rights; only genuinely missing matrix permissions may be granted.
Repeat the app-identity read probe afterward. Keep the main app stopped until
the separately tested gate-bearing artifact/settings prerequisites are satisfied.
