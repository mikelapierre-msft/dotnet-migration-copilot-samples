# Task 001 offline validation

Run from the application workspace:

```powershell
& .\Validation\Task001\Run-BlobChecks.ps1
```

Requires existing Windows VS2022 BuildTools/Roslyn and the built app's package
DLLs in `bin`; no install, app startup, database, network or real credential is
used by this executable. It compiles actual production Course controller,
teaching-material services and models **unchanged**. Only inherited
BaseController/SQL/MSMQ boundaries are replaced by `ControllerStubs.cs`;
provider behavior is NOT tested. The real Azure SDK runs through an in-memory
HttpClient handler and synthetic offline TokenCredential; no CLI/token endpoint.
This intentionally small harness is not added to the web project or solution.

Latest run: **178/178** assertions passed, covering extension/path rules,
1000 unique keys, declared/actual size mismatches and exact/over-5-MiB streams,
optional uploads, authoritative references, upload/save/cleanup failures,
replacement/deletion ordering, visible warnings/recovery keys, 409/412
collision safety, cancellation, configuration/identity errors, private course-ID
inline/download reads, 404/503 behavior, stream disposal, no-store/nosniff and
view routes. The real SDK mock covers 1-MiB blocks, five-block 5-MiB commit,
conditional upload/MIME, failed overrun commit, private download, stored oversize,
delete/missing object/403/503 and no container-administration calls.

The feature harness has **one CS1701** warning for SDK Core1.39 -> selected1.40;
actual application binding policy is loaded for execution. The separate
compatibility harness has **two inherited DI CS1702** warnings. They are not
application build warnings and are not suppressed.

`result.json` is this execution's receipt. Historical task metadata/results
are intentionally not overwritten. Full fresh local scripts/logs/graphs/review:
`../../.github/modernize/code-migration/20261130121507/`. Final Windows Rebuild:
0 warnings/errors, no MSB3277/MSB3247. Final differential: **340/340** assertions;
changed package closure **24 pins / 50 valid ranges / 118 resolved private
assembly edges**, zero new whole-app unresolved edges. Isolated SDK checks
**69/69**, shared-consumer checks **11/11**. Read `result.json` for inherited
nine SQL/EF gaps, five missing pins and four unexpanded metadata subgraphs.

The required CVE fetch and standard `dotnet test` wrapper failed; no clean
security scan or standard-runner test pass is claimed. Existing SqlClient
advisory remains outside scope. No SQL operation, live Blob access, resource
privacy/RBAC proof, copy, provisioning, deployment or golden-readiness claim.
Real-file inventory/copy, rollback and manual cleanup recovery procedures:
`../../TEACHING_MATERIAL_UPLOAD.md`.
