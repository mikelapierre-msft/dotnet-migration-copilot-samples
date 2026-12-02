# Task 001 baseline captured; no implementation executed

Source commit: `15470df612a4aa2f8f49d325ea9ba0882653b887`  
Prepared branch (unchanged): `modernize/dotnet-20261202020729`  
Snapshot verified at `2026-12-02T02:10:14.4220773Z`, before source analysis/test edits.

## Snapshot and freeze evidence

- Temporary source: `C:\Users\milapier\AppData\Local\Temp\cu-001-baseline-20261201T210936825\frozen-source`
- 1,795 files, 355,440,668 bytes; every original hash matched its copied file
  and the post-copy original. Frozen source files were made read-only.
- Complete manifest SHA-256:
  `020ddc72fd5a740ab864d550cb51673c2b85dbd23dc2b5b9e251824c485b6f90`.
  `snapshot-manifest.json.gz` expands to the exact original manifest bytes.
  `snapshot-info.json` records provenance; `critical-fingerprints.json` includes
  package pins, source/provider hashes and the binding-policy fingerprint.
- All 1,795 snapshot files were rehashed after test execution. No old receipt,
  source, package, configuration or test file in that snapshot changed.
- Frozen live specification: `Validation/test-cases/test-cases.md`; seven
  frozen artifacts are enumerated by `frozen-bundle-manifest.json`.
- This is a local temporary snapshot, not an archival backup or new Git commit.
  Preserve the temporary folder until the original-source comparison is no
  longer needed. No commit/push/PR/branch change or staging was performed.

## Actual new execution results

| Suite | Passed | Failed | Meaning |
|---|---:|---:|---|
| Startup/direct initializer | 3 | 22 | Expected-red safety cases, not implementation regressions fixed here |
| Blob | 178 | 0 | Existing offline source-compiled regression |
| Notifications | 311 | 0 | Existing offline production service/transport with fakes |
| DemoBanner | 512 | 0 | Existing offline SDK pipeline/controller/Razor checks |
| Shared consumer metadata | 11 | 0 | Existing metadata-only checks |
| Isolated compatibility | 73 | 0 | Bounded assertions; unresolved edges reported separately |
| **Underlying assertions** | **1,088** | **22** | **1,110 executed checks** |

Specification counts intentionally use a different unit: **42 cases**, including
25 startup cases, five existing-suite aggregate cases and 12 future real cases.
Of those, **30 executed: 8 passed, 22 expected-red; 12 blocked/not run**. Thus
`allCasesPassed=false`; successful baseline capture does not mean safety is green.
The installed summary schema has no blocked-count field; the 12 blocked cases
are recorded in taskSummary, the frozen spec and `results.json`, not invented
schema properties.

The final startup harness compiles unchanged snapshot `Global.asax.cs`,
`Data/DbInitializer.cs` and model sources with explicit framework-only references
and in-memory host/config/EF substitutes. It does not load the application,
SQL provider or actual ASP.NET host. Compilation: **0 errors, 0 warnings**.
The safety executable actually returns **1** for its 22 expected failures.
Every denied case reaches the throwing `EnsureCreated` stub; startup cases also
resolve a connection and construct options/context before that point. All
denied cases stop before student inspection, seed adds or saves.

Local opt-in cases retain initialization and seven in-memory SaveChanges calls;
the existing-student case has zero saves but still calls EnsureCreated.
The stub's 42 adds are not a real seed row count: it has no database identity
fix-up. No real SQL, schema creation or data seeding occurred.

An initial compiler attempt had the same results with ten CS0436 warnings from
implicit host/config references. Its logs remain in the temporary
`startup-results/attempt1-*` files. Explicit `/noconfig` references removed that
test-harness ambiguity; no production source changed.

Existing offline harnesses retain six inherited CS1701/CS1702 compiler warnings.
The compatibility executable also reports **385 assembly edges, 376 resolved,
9 unresolved**, and returns 1 for those inherited gaps. Its existing wrapper
explicitly checks the 73 passing bounded assertions and returns 0; this is not
a clean full-application load result. Raw logs and exact runner hashes are
under `offline/`; `Run-Offline.ps1` redirects only source root/output locations
and uniquely names temporary artifacts. Historical receipt-persistence helpers,
Capture/Persist-Results and infrastructure scripts were never executed.

## Scope, fixtures and frozen decisions

One application module is in scope. `Validation` is its established offline test
source root. Entry points are inventoried in the frozen spec: runtime startup,
direct initialization, read-only MVC lists/details, production Blob store,
notification send/receive, homepage DemoBanner and scoped preservation probes.
Existing standalone-console/mock conventions are retained; no broad framework.

Fixtures: startup matrix; expected MVC page structures/source hashes; fixture
ownership policy; one generated valid one-pixel PNG; synthetic notification
template. They contain no personal database data, real banner, token or resolved
connection string. The plan explicitly overrides generic baseline defaults by
requiring actual original-source expected-red tests and excluding SQL-writing
CRUD, schema/seeding and broad live fault injection.

Baseline SQL/Blob/queue/banner boundaries are offline stubs/fakes. Future real
SQL checks are read-only; Blob uses one unique owned fixture with exact-key
finally cleanup; queue roundtrip is blocked before send unless exclusive
existing-queue isolation/no competitors is proven; only DemoBanner may be read,
with value/body redaction. These decisions cannot become convenient mock
substitutions for future live acceptance.

`_Layout.cshtml` includes `notifications.js`, which polls destructively
immediately and every five seconds. Future page checks use raw HTTP without
JavaScript/subresources, or block the polling endpoint before any navigation.
SQL-writing upload/replace UI is excluded, not passed.

## Precise residual blockers and next-task prerequisites

- **No blocker to completing task 001.** The current initializer's 22 observed
  safety failures block safe live startup until separately approved task 003.
- The 12 future real cases were not attempted: task 001 forbids live startup,
  SQL and Azure operations. Exact intended restored catalog/target, existing
  isolated Azure configuration path, site-private route, identity/permissions
  and same-site runner were not verified here. Task 002 must establish its
  scoped prerequisites; do not infer a catalog from LocalDB.
- Queue isolation is unproven here; do not send or receive to establish it.
  Lack of exclusive existing-queue proof must remain a per-check blocker.
- Nine freshly reproduced SQL/EF assembly gaps remain. The unavailable inherited
  CVE audit, SqlClient `GHSA-98g6-xh36-x2p7`, five missing pins and four unexpanded
  metadata subgraphs are retained historical risks, not newly scanned findings.
  The old 544 union assertions were not rerun or credited as new passes.
- Runtime remains net48/MVC 5.2.9, EF Core 3.1.32, SqlClient 2.1.4 and SNI.runtime
  2.1.1. No remediation/upgrade or deployment-readiness claim is made.

Only task 001 metadata, this new scoped evidence folder and the frozen
`Validation/test-cases` artifacts are permitted live changes. Tasks 002–007,
the original completed migration statuses, prior Validation receipts, focused
plan text, application/configuration/providers and infrastructure remain intact.
Execution stops after this task.
