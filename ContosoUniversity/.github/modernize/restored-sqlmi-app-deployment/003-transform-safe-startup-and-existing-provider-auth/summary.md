# Task003 — HashCode repaired locally; exact frozen gate still BLOCKED

## Current authorized local repair — 2026-12-02

Session `b0636eeb-0703-40ef-94cb-131d91d513b0`; supplied branch
`modernize/dotnet-20261202140701`. No branch change/stash/reset/worktree,
staging or commit. Version-control tools reported no initial working changes;
existing startup/auth implementation was preserved. No new plan or baseline.
The prior receipt below is **historical**, not the current validation result.

### Root causes and persistent repair

1. **Actual EF packaging defect, repaired.** All three EF 3.1.32 assemblies
   request `Microsoft.Bcl.HashCode, Version=1.0.0.0`; core's cached nuspec
   requires package **1.1.1**. That already-pinned cached package contains
   manifest **1.0.0.0**. Original project omitted the reference and normal bin
   lacked the DLL. Added only the net461 HintPath and `Private=True` reference
   at `ContosoUniversity.csproj:141-144`. No package/version/redirect edits,
   injection or restore. Provider/EF/SqlClient/SNI/shared Azure pins unchanged.
   The actual failing call is `Data/DbInitializer.cs:13-14`.

2. **Frozen assertion contradiction, NOT repaired by bypassing configuration.**
   `001-setupBaseline/StartupSafetyStubs.cs:131,137` give TC-CU-014 and the
   permitted local startup identical host/gate/mode inputs. Only the target
   at lines 92-94 differs. The settings indexer counts **every connection-string
   lookup** (line 23), not a connection open; denied assertions require zero
   reads (line 113). `Data/DatabaseStartupPolicy.cs:43-46` must read that string
   to distinguish shared from LocalDB. Actual TC-CU-014: one read, zero options,
   contexts, EnsureCreated, seed adds or saves. The exact frozen matrix also
   records null host/mode and true gate for this row; no fixture discrepancy
   authorizes changing those inputs. A host/config relocation, hardcoded answer,
   or denying intended local initialization would only manufacture green.
   The original assertion and all seven fixture hashes remain intact.

   `Validation/SqlStartup/Run-Checks.ps1` no longer recompiles a relaxed green
   matrix and now exits **1** after recording provider results if the exact
   assertion fails. Historical `startup-green.log` is NOT a current passing gate.

3. **Real helper/config context verified.** A Framework executable reads its
   own `SqlAuthChecks.exe.config`, not PowerShell's config or Web.config
   automatically. Runner lines 18-22 supply the real Web.config appSettings,
   connectionStrings and runtime sections before process start; the helper no
   longer rewrites its config after starting. `SqlAuthChecks.cs:208-225`
   verifies that actual read path and normal-bin HashCode resolution/bytes;
   lines 194-201 execute the real EF provider, model and GetDbConnection with a
   throwing offline connection. No production config setting was changed.

### Current commands/results

Run from the workspace. Both `powershell.exe` **5.1.26100.9711** and
`pwsh.exe` **7.6.10**:

```powershell
& <host> -NoProfile -File .\Validation\SqlStartup\Run-Checks.ps1
& <host> -NoProfile -File .\Validation\SqlStartup\Verify-Preservation.ps1
```

- Exact reproduction before repair: **24/25 frozen**, **97/98 provider**.
- Current each host: **24/25 exact frozen**, **102/102 provider/config**;
  focused command exit **1**, not a pass. Provider includes the original
  direct-entry path plus three config/assembly checks and real EF model check.
- Both compilations: **0 errors / 0 warnings**.
- Preservation each host: **56 unchanged critical hashes; 7/7 exact fixtures**,
  unchanged package pins/other references/runtime bindings/local default/
  features; actual Release transform initialization **false**, local **true**.
  The preservation comparator permits exactly the reviewed pinned reference.
- `appmod-dotnet-build-project` on the Release solution: succeeded.
- Current Windows build (full executable prefix below): **0 warnings / 0 errors**,
  exit **0**, raw `msbuild.log` replaced by this run:

```powershell
$msbuild='C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\MSBuild\Current\Bin\MSBuild.exe'
$out='.github\modernize\restored-sqlmi-app-deployment\003-transform-safe-startup-and-existing-provider-auth'
& $msbuild .\ContosoUniversity.sln /t:Rebuild /p:Configuration=Release /p:DeployOnBuild=false /nologo /v:minimal "/flp:logfile=$out\msbuild.log;verbosity=normal"
& $msbuild .\ContosoUniversity.csproj '/t:Build;PipelineCollectFilesPhase' /p:Configuration=Release /p:DeployOnBuild=false /nologo /v:quiet /getItem:FilesForPackagingFromProject
```

- Actual WPP manifest has exactly one nonexcluded
  `bin\Microsoft.Bcl.HashCode.dll` destination sourced from the pinned package.
  Normal bin and WPP source SHA256:
  `76B1260CE747A317E9B514433B89A81B038411FCABDDC6F9C7DBABB0742D8B81`.
  Actual runtime resolves it from ordinary bin-derived helper content.
- Full **offline file-copy staging is not a pass**. Command:
  `& $msbuild .\ContosoUniversity.csproj '/t:Build;_CopyWebApplication' /p:Configuration=Release /p:DeployOnBuild=false /p:WebProjectOutputDirInsideProject=false /p:UseWPP_CopyWebApplication=true /p:PipelineDependsOnBuild=false "/p:WebProjectOutputDir=$stage\" /nologo /v:minimal`.
  WPP applies the actual Release transform, then fails at
  `Microsoft.Web.Publishing.targets(2589,5)`:
  `Copying file Content\bootstrap.css ... failed. Could not find file 'Content\bootstrap.css'.`
  No unrelated content fix. Earlier probes skipped the in-project copy target
  or hit incompatible WPP invocation properties; the command above is the
  corrected invocation and actual remaining error. Every owned stage removed.
- Existing PowerShell parser, both hosts: `Parser::ParseFile` on all
  `Get-ChildItem .\Validation\SqlStartup -Filter *.ps1 -File`:
  **3 files / 0 errors each host**. PSScriptAnalyzer is not installed;
  no analyzer success claimed, no install performed. Unchanged feature suites
  were not rerun or counted as current results in this scoped repair.

**Feed:** inspected inherited `catalyst-demo\NuGet.Config`: `<clear/>`, only
`azure-default=https://packagefeedproxy.microsoft.io/nuget/v3/index.json`.
No network feed used, install or restore needed; existing cache sufficed.
No credentials read/logged or global config edits.

**Terminal: NEEDS_INPUT (parent contract decision, not a cloud prerequisite).**
HashCode fix is persistent. Task003 **LOCAL compatibility gate is NOT cleared**:
exact frozen TC-CU-014 still contradicts preserving local initialization while
requiring zero target reads. Need an explicit decision about that incompatible
assertion/contract; this request forbids relaxing it, so it remains failed.
Full artifact collection also exposes the unrelated inherited missing CSS.
No app startup, SQL connection/data/schema writes, Azure/cloud command or
setting/state change, ZIP creation/deploy, push or PR. Cloud app unchanged;
deployment and SQL permissions were not verified. All helpers completed and
owned temporary directories were removed. Other task statuses untouched.

---

## Historical Task003 implementation receipt (before this local repair)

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
