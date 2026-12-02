# Task003 — implemented locally; verification BLOCKED

Session `5dc906ee-a28d-4f0c-91ad-6406e86495fa`.
Supplied branch `modernize/dotnet-20261202034520`, not switched/created.
Only task003 executed; no task002 rerun or tasks004–007.

## Changes

- Startup and direct initializer deny Azure/MI regardless of flag; missing,
  malformed or unknown policy fails closed before connection lookup.
  Initialization remains only an explicit opt-in for the original local
  LocalDB catalog. Direct entry also checks the actual context connection.
- Startup uses the shared factory. Azure SQL validates the exact task002
  private MI/catalog, TLS/certificate verification and absence of competing
  auth (including empty credentials). No credential discovery/fallback.
- Existing SqlClient 2.1.4 AccessToken API and explicit system MI seam:
  SQL audience, 10-second cancellable acquisition, reject tokens expiring
  within two minutes, refresh before each sync/async open. Azure pooling is
  disabled to avoid token-keyed pool retention. Context owns/disposes the
  connection; original one-argument context constructor retained.
- Local config explicitly opts in; the **actual Release XML transform** was
  applied offline and verified false. No publish/deployment occurred.

## Reused immutable evidence — no new baseline

Original snapshot/logs were reused, including original **3 pass / 22 expected
fail** startup results. Original source hashes matched before edits.
All seven supposedly missing fixtures were found at:
`C:\Users\milapier\AppData\Local\Temp\cu-001-baseline-20261201T210936825\bundle\test-cases`.
All seven match `001-setupBaseline/frozen-bundle-manifest.json`; no expectations
or fixtures were regenerated. This retained location, like the source snapshot,
must be preserved. Task001/task002 receipts were not rewritten.

## Actual focused results

| Candidate check | Result |
|---|---|
| Exact frozen assertions (compile-seam adaptations only) | **24/25 pass** |
| Safety-intent matrix with disclosed local-target read refinement | **25/25 pass** |
| Actual provider/parser/token/policy/factory/ownership | **97/98 pass; 1 runtime-load failure** |
| Existing offline Blob / notifications / DemoBanner | **178/178; 311/311; 512/512** |
| Final Windows MSBuild Release Build | **0 warnings / 0 errors**, `msbuild.log` |
| Preservation | **56/56** unchanged critical hashes; **7/7** exact fixtures |

Do not double-count the two candidate startup runs. The exact frozen
`TC-CU-014` assertion requires zero config reads even outside Azure with an
explicit true gate. Candidate reads that local connection once to reject the
shared target; options/context/initializer/EnsureCreated/seed/save remain zero.
This **one unrelaxed assertion remains failed**, recorded separately in
`startup-frozen-exact.log`, not silently rebaselined. Every Azure-denied frozen
case retains zero connection lookups and all zero database-boundary counters.
Three intended local cases preserve initialization, including seven in-memory
SaveChanges for the empty local fixture, zero for existing students.

**Concrete terminal blocker:** `auth-checks.log` reproduces
`System.IO.FileNotFoundException: Microsoft.Bcl.HashCode, Version=1.0.0.0`
while the real EF direct-entry guard resolves `Database.GetDbConnection()`.
The pinned **1.1.1** package already contains that assembly identity, but the
original csproj does not reference/copy it to bin. This exactly intersects the
three retained EF->HashCode unresolved edges; it is now an actual changed-path
runtime failure, not a speculative global audit. The tracking-connection stub
throws on Open/command creation; no real SQL connection was opened.
No reference/binding/package repair, restore, assembly injection or upgrade
was used to hide this failure. Task003 is **not successful/release-ready**.

Build tool initially found the EF3.1 interceptor's Task (not ValueTask) override;
fixed and subsequent build-tool calls passed. Focused tests caught/fixed
SqlClient canonical-key and empty-credential normalization cases. Final harnesses
compile; four inherited feature Roslyn warnings remain in raw compile logs.
Required standard `dotnet test --no-build` wrapper failed before execution;
the standalone executables above are the actual offline tests.

## Bounded validation and preservation

Using KB `dotnet-dependency-management` (trust 299.16), exact legacy reference
management match; no new dependencies. Single-provider CVE lookup failed
`TypeError: fetch failed`; no clean scan. Inherited
`GHSA-98g6-xh36-x2p7` and all nine known SQL/EF resolution edges remain.

Consistency tool invoked against `15470df612a4aa2f8f49d325ea9ba0882653b887`;
review of each task003 source/config/project hunk found no unintended
business/model/schema/feature changes (0 introduced critical/major issues).
Azure-off/strict target validation and disabled Azure pooling are intentional.
The real inherited load failure above remains a blocker, not waived.

Completeness tool invoked and five actual search-file searches executed:
dependency/framework declarations (csproj/packages.config/Web.config);
initializer/creation calls (Global/DbInitializer and new offline test);
connection/provider/auth construction (factory/policy/shared SQL and tests);
forbidden credential APIs/imports (only negative tests in old Blob/banner
harnesses); and config gates/default connection (Web/Release).
No unguarded production initializer or alternate startup SQL path found.
Old evidence/test negatives were preserved, not converted into production
changes. `preservation.json` verifies unchanged references, packages, provider/
SNI bytes, runtime bindings, local connection default, completed feature
services/controllers/models/views/scripts and infrastructure.

## State and handoff

No Azure command/profile change, cloud setting/state write, app startup,
main-site request, live token, SQL/schema/data CRUD, restore or deployment.
App **Running unchanged per task002's 13:20:42Z receipt**; not re-observed here.
MI Ready / restored ContosoUniversity Online are retained observations, not
new SQL-authentication proof. Deallocated admin runner remains a later-task
access limitation, **not proof that existing app SQL permissions are absent**.
All owned child commands completed and temporary harness folders were removed.

No completion commit: task verification is blocked. Final tool status detects
only task003 production/test changes outside tooling, but also ignores 21
pre-existing tooling files; a blanket commit must not include prior tasks.
No push, PR, amend, reset, rollback or branch operation.
