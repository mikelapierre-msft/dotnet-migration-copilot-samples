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

---

## Current Task003 local follow-up — approved amendment, 2026-12-02

**This appended result supersedes the earlier local-blocked status above; those
receipts remain historical and unchanged.** Explicit user approval provenance:
**`2026-12-02T09:27:49-05:00`**, supplied in the current request; it supersedes the
previous missing-form cancellation. Execution session:
`5ae0f488-ca23-40f5-9bfa-f7dd4f8ba730`. No new approval/profile/commit/worktree loop.

### Sole contract amendment and retained safety

`Validation/SqlStartup/Run-Checks.ps1` still reads the original baseline
`StartupSafetyStubs.cs` without editing it. In the disposable candidate only,
the blocked helper now has `expectedReads=0`, checks equality against that value,
and passes `expectedReads:1` only for the target-dependent TC-CU-014 invocation.
Each amendment seam must occur exactly once or the runner fails.
Every other assertion and fixture remains unchanged. This is **not** a claim
that the original unamended zero-read assertion passed.

The actual current logs show **22 denied cases**: **21 early denials read zero**;
TC-CU-014 reads **exactly one** configuration value and has **zero options,
contexts, initializer calls, EnsureCreated, seed additions or SaveChanges**.
All denied cases retain those zero database counters. The three intended local
cases still initialize only in-memory stubs. The combined command runs provider
checks and exits nonzero if either suite fails; no tolerated frozen failure or
second relaxed green executable remains. Production startup/auth code is unchanged.

The prior pinned HashCode fix is retained exactly: package **1.1.1**, net461,
assembly **1.0.0.0**, `Private=True`. The existing real Framework helper-config
and provider/model/GetDbConnection checks in `SqlAuthChecks.cs` are retained,
not rewritten. No package/provider/SNI/binding/framework/configuration upgrade,
new dependency, restore or install was requested.

### Actual current results (do not sum repeated diagnostic reruns)

Fresh evidence directory: [`approval-20261202T092749`](approval-20261202T092749).
Definitive host results are `current-ps7` and `current-ps51`;
`current-results.json` aggregates their actual logs and validates every denied
row's read/action counters independently.

| Check | PS7 7.6.10 | Windows PS5.1 5.1.26100.9711 |
|---|---:|---:|
| Frozen matrix with ONLY approved TC-CU-014 amendment | 25/25 | 25/25 |
| Existing actual provider/config/EF/token/ownership checks | 102/102 | 102/102 |
| Combined command exit | 0 | 0 |
| Startup/provider compile diagnostics | 0 errors / 0 warnings | 0 errors / 0 warnings |
| Preservation | 56 unchanged hashes; 7/7 exact fixtures | 56 unchanged hashes; 7/7 exact fixtures |
| Existing SqlStartup PowerShell parser | 3 files / 0 errors | 3 files / 0 errors |

Both compilers' diagnostic logs are empty. PSScriptAnalyzer is unavailable on
both hosts; no install or analyzer success is claimed. Feature suites were not
rerun or counted as current tests: their prior receipts and critical feature
source hashes remain preserved. `Verify-Preservation.ps1` now accepts
`-OutputPath`, keeping new preservation receipts separate from historical ones.

Commands from the workspace (run separately for `pwsh.exe` and `powershell.exe`):

```powershell
& <host> -NoProfile -File .\Validation\SqlStartup\Run-Checks.ps1 -OutputPath "$out\current-<host>"
& <host> -NoProfile -File .\Validation\SqlStartup\Verify-Preservation.ps1 -OutputPath "$out\current-<host>"
# Parser::ParseFile applied to all three Validation/SqlStartup/*.ps1 on each host.
$msbuild='C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\MSBuild\Current\Bin\MSBuild.exe'
& $msbuild .\ContosoUniversity.sln /t:Rebuild /p:Configuration=Release /p:DeployOnBuild=false /nologo /v:minimal "/flp:logfile=$out\release-rebuild-current.log;verbosity=normal"
& $msbuild .\ContosoUniversity.csproj '/t:Build;_CopyWebApplication' /p:Configuration=Release /p:DeployOnBuild=false /p:WebProjectOutputDirInsideProject=false /p:UseWPP_CopyWebApplication=true /p:PipelineDependsOnBuild=false "/p:WebProjectOutputDir=$stage\" /nologo /v:quiet /getItem:FilesForPackagingFromProject "/flp:logfile=$out\wpp-current.log;verbosity=normal"
```

Here `$out` is the full new evidence-directory path; `$stage` was a unique owned
TEMP directory. `appmod-dotnet-build-project` Release solution build succeeded
first; the actual cached Windows MSBuild current rebuild and WPP copy each report
**0 warnings / 0 errors**, exit **0**. No dotnet publish or deployment profile.

### Minimal inherited publish-content repairs and actual findings

- Fresh `wpp-before-content.log` preserves a reproduced exit1 at missing
  `Content/bootstrap.css`. The old failed WPP/startup/provider receipts were
  not replaced.
- Restored only `Content/bootstrap.css`, `bootstrap.min.css`, and their two maps,
  byte-for-byte from cached **bootstrap.5.3.3/content/Content**, the existing
  packages.config pin. Provenance/lengths/SHA256 are in `restored-assets.json`.
  No empty replacement, error suppression, download, script/UI redesign or
  Bootstrap package/version change.
- Removed four nonexistent stale Content includes: `favicon.ico`,
  `ROLE_SETUP_GUIDE.md`, the absent sample uploaded photo
  `Uploads/TeachingMaterials/course_1045_2b7f6522-b007-4c5d-9304-57b3ef4a182c.jpg`,
  and absent `Web.Debug.config`. No existing file was deleted.
- The repaired 121-file stage then exposed three **existing** notification UI
  files omitted from the original project: `Content/notifications.css`,
  `Scripts/notifications.js`, `Views/Notifications/Index.cshtml`. Added only
  their Content includes; actual staged bytes match the unchanged originals.
- A diagnostic collection-vs-copy comparison initially counted
  `Web.Release.config` before WPP's normal transform-file removal; that was a
  verification-scope mismatch, not a missing published runtime file. The final
  actual copy manifest is the authority, not the earlier collection-only set.
- Current `publish-content-current.json` (observed **2026-12-02T14:47:07Z**):
  **179 collected items; 124 nonexcluded destinations / 124 staged files;
  zero missing destinations or declared Content entries**. All **27** existing
  Razor views and both direct layout notification assets are byte-identical.
  Staged Web.config has initialization **false**; source local opt-in remains
  **true**.
- Exactly **one** nonexcluded `bin/Microsoft.Bcl.HashCode.dll` destination.
  Pinned cache, normal bin and stage all have manifest **1.0.0.0** and SHA256
  `76B1260CE747A317E9B514433B89A81B038411FCABDDC6F9C7DBABB0742D8B81`.
  Existing helper tests prove ordinary-bin resolution and real offline EF use.
  Every owned stage/helper directory was removed.

Inherited `Scripts/bootstrap.js` identifies itself as 3.4.1 whereas packages.config
pins Bootstrap 5.3.3. It was not upgraded or redesigned; no browser/live UI test
or visual compatibility claim is made by this local content-copy check.

### Bounded verification limitations

- Dependency-management KB fetched and applied for legacy explicit references;
  no new trust score was returned by this fetch. No feed/restore was needed.
- CVE tool for retained HashCode/SqlClient failed **`TypeError: fetch failed`**.
  No clean scan or inherited vulnerability remediation is claimed.
- Consistency tool against session-provided revision
  `86ccc1713b5de056f244e4f09c7825a9570892a5` returned **empty GIT DIFF**.
  This is not independent HEAD/diff validation. Manual review of the changes
  made here plus preservation found no new critical/major startup/auth issue;
  inherited UI-version compatibility is unverified.
- Required standard test-tool invocation failed in its
  `dotnet test ... --no-build` wrapper before supplying test results. No direct
  dotnet test command, retries, restore or test success was inferred from it.
  The existing standalone Framework checks above are the actual focused tests.
- Completeness tool was invoked and five actual search-file searches executed
  for dependencies/framework pins, installed imports, guarded initialization,
  config gates and credential/auth mechanisms. Matches: csproj/packages.config;
  Global.asax; Data/{SchoolSqlConnection,SchoolContextFactory,SchoolContext,
  DbInitializer,DatabaseStartupPolicy}; Services/AzureClientConfiguration;
  Web.config/Release; SqlStartup runner/preservation/provider tests. Installed
  imports, guarded local initializer calls, pinned dependencies and negative
  test strings are retained by the approved scope; no additional in-scope
  migration or unguarded production path was found.

### Modified paths, version state and terminal scope

This follow-up changed `ContosoUniversity.csproj` (content metadata only, retaining
the prior HashCode reference), `Validation/SqlStartup/{Run-Checks,Verify-Preservation}.ps1`,
the four restored Content/bootstrap CSS/map files, this appended Task003 summary,
Task003-only current entries in `.metadata/{tasks,summary}.json`, new scoped raw
evidence under `approval-20261202T092749`, and required session tracking under
`.github/modernize/code-migration/20261202093338`. The pre-existing modified
`SqlAuthChecks.cs` was read/retained, not edited here. Other task stages unchanged.

Supplied branch label: `modernize/dotnet-20261202140701`. No create/switch/reset/
stash/worktree/push/PR/commit operation was requested or performed. The allowed
uncommitted-state tool does **not** report actual branch/HEAD, and the consistency
tool supplied no diff: those facts are **not freshly verified** by this receipt.
An earlier observed version state was **uncommitted**, including the retained
pre-existing repairs. That inventory reported the four new CSS/map
files and three SqlStartup files staged, and csproj both staged and modified;
tooling paths were filtered from its main list. No staging operation was requested
here and no index reset/unstage was attempted. A blanket commit would include
pre-existing repairs; the available commit tool has no own-hunk/path selector.
No commit operation was requested by this assistant, so no own commit SHA or
trailers are claimed.

**Later terminal version-state observation:** the same tool subsequently reported
**no non-tooling uncommitted changes**, with **4 tooling files ignored**. It
returned neither branch/HEAD nor a diff. This differs from the staged/mixed
inventory above; no commit/staging/reset/branch call was issued between those
observations. The transition cannot be attributed or reconciled from the tool
responses, and neither an entirely clean repository nor a particular current
commit is claimed. See `approval-20261202T092749/version-state-observations.json`.

**Terminal: approved local amendment and focused build/test/content gates PASS.**
Generic CVE lookup, independent HEAD/diff visibility and analyzer remain
unavailable as described; the standard test wrapper failed. This is not a new
approval blocker for TC-CU-014 and not release/deployment readiness. No live Azure,
SQL connection, schema/data action, app startup/request, cloud state/config change,
ZIP creation/deploy, push or PR. Later tasks remain unexecuted; no cloud state,
SQL permissions, private admin runner or deployment result was re-observed.
