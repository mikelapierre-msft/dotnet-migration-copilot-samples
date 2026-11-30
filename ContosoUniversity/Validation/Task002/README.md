# Task002 offline validation

Implements approved task `002-transform-msmq-to-service-bus` only. No app startup,
real SQL, tokens, queue operations, provisioning, deployment or remote actions.
The framework remains4.8, MVC5.2.9, classic Windows App Service. Live/security
readiness is not asserted.

Run from the application workspace, after the Windows Release rebuild:

```powershell
& .\Validation\Task002\Run-Checks.ps1
& .\Validation\Task002\Run-Regressions.ps1
& .\Validation\Task002\Capture.ps1 -Label candidate
& .\Validation\Task002\Verify-Differential.ps1
```

`Capture.ps1 -Label baseline` was run BEFORE edits, and refuses to overwrite that
baseline. The local baseline source archive/JSON is retained in the evidence
directory, not reconstructed from current source. Capture's raw exit1 reports
the nine inherited missing package/metadata obligations; the differential gate
requires no new gaps and full closure of every changed-package dependency.
Do not recapture a baseline to conceal a failure.

## Fresh results

- **311/311** notification assertions. Production service, transport,
  BaseController and NotificationsController source compiled unchanged against
  the real SDK; SQL factory only is stubbed. Both overloads, all24 send+process
  variants, text/subject/user/defaults/ISO and MVC date JSON,10/empty limits,
  serialization-before-complete, malformed/dead-letter, transient abandon,
  lock/settlement/partial outcomes, redelivery, cancellation/independent cleanup,
  all link/client disposal, explicit config/identity, actual route and safe visible
  post-save warnings/diagnostics. Real SDK construction/disposal uses a credential
  that throws if called; no token requested. No processor is started.
- **178/178** existing Blob assertions, freshly rerun with actual production
  CoursesController. Only its old test stub is adapted to the awaited helper in
  a temporary directory. Original task001 files/evidence remain unchanged.
- **72/72** isolated compatibility assertions and **11/11** shared-consumer
  assertions (596 signatures), using existing helpers.
- **280/280** differential assertions. Full changed closure:16 pinned packages,
  37 satisfied framework-applicable ranges,15 private assemblies/74 resolved
  assembly edges, plus Framework-provided ValueTuple. net48 asset selection,
  exact package/output bytes, actual assembly-identity redirects checked.
- Whole app:342->366 resolved edges,9->9 inherited unresolved, zero introduced;
  58 successful assembly loads,0 load failures/binding-policy issues;56/56
  HintPaths present. Whole pin graph61/66/100 ->64/69/108 (pins/nodes/edges).
- Exact Windows MSBuild Rebuild: **0 errors/0 warnings**, no MSB3277/MSB3247.

Raw Roslyn harness warnings are retained and not suppressed: notification
CS1701 (ServiceBus Core1.37 ->1.40) and CS1702 (Memory.Data Json4.0 ->4.0.1.2);
Blob one Core CS1701; isolated two inherited DI CS1702. The real app redirect
policy is loaded for execution and full private identity binding is checked.
These are not application-build warnings.

Required build tool succeeded. Required CVE fetch failed (`TypeError: fetch
failed`); inherited SqlClient GHSA-98g6-xh36-x2p7 remains, no clean scan. Required
standard test wrapper failed before execution (`dotnet test ... --framework net48
--verbosity normal --no-build`); no standard-runner success claimed. These focused
source-compiled executables are the actual offline tests, not cloud proof.

Required consistency diff reviewed; all four CRUD sources normalize exactly to
baseline after only async/helper signature changes. SQL operations, packages,
provider/SNI references, redirects, connection strings, Global.asax.cs and Data/
unchanged. Notification model, polling script, shared credential seam and Blob
services unchanged. Seven actual completeness searches found no active old
messaging APIs/config/dependencies/fallbacks. Matches in immutable task001
evidence/stubs are documented, not swept or rewritten.

Unchanged exceptions: six SqlClient IdentityModel/JWT6.8 assembly references,
three EF->HashCode1.0 references; five missing declared pins and four unknown
nuspec subgraphs, all outside this16-package changed closure. See `result.json`.

Full logs/graphs/plan/progress/summary:
`../../.github/modernize/code-migration/20261130132116/`.
No new test project/framework or SQL-unblocking change was added.
