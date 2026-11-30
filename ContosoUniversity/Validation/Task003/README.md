# Task003 — direct DemoBanner, offline proof

Approved task `003-transform-key-vault-demobanner` only. No App Service reference
substitution: `DemoBannerService` uses `SecretClient.GetSecretAsync("DemoBanner")`.
The existing home action awaits it and its typed Razor view normally HTML-encodes
the value. No other home action, navigation, SQL or previous integration changed.

## Configuration and access (prerequisites, not executed)

Exact `ConfigurationManager.AppSettings` keys: `KeyVaultUri` (blank in source),
`DemoBannerSecretName=DemoBanner`, `DemoStage=live|golden`, and existing explicit
`AzureCredentialMode`. Reuses unchanged `AzureClientConfiguration`: system-assigned
MI in Azure; explicitly AzureCli locally with absolute isolated `AZURE_CONFIG_DIR`
and the operator's selected tenant/subscription. No discovery chain or CLI state
change. No real endpoint/resource/identity values are stored here.

Existing RBAC-enabled vault; **Key Vault Secrets User scoped to DemoBanner only**
for the app identity and separately approved local operator. If policy disallows
secret-scoped assignment, obtain separate approval before broader access. This
task neither changes vault permissions nor creates/updates resources/secrets.
It never enumerates, writes, deletes or retrieves other secrets.

One attempt,3-second network deadline,5-second total cancellation budget linked
to MVC cancellation. Missing/malformed config,403,404,timeout,cancellation,
transport/auth failures or unexpected/empty responses produce safe unavailable
states, not cached/fake success. SDK logging/content/tracing disabled for this
read; no exception internals, vault endpoint, credentials or other-secret data
are rendered/logged. Only deliberately non-sensitive DemoBanner may be displayed.

## Package evidence

Only `Azure.Security.KeyVault.Secrets` **4.6.0** added; actual cached nupkg/nuspec
and netstandard2.0 DLL inspected. Its four dependencies are Core>=1.37.0,
Memory>=4.5.4,Json>=4.7.2,Tasks.Extensions>=4.5.4. All existing pins satisfy them,
including Memory4.5.4. No package upgrade or redirect change in task003.
This is a verified compatible stable choice, **not** a latest-version/support or
security-clean claim. Public NuGet TLS request failed; installation was offline
from the existing cache after the manifest change.

## Reproduce locally (never startup/live tests)

From the app workspace, Windows Web Build Tools/net48 targeting pack installed:

```powershell
& 'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\MSBuild\Current\Bin\MSBuild.exe' ContosoUniversity.sln /t:Rebuild /p:Configuration=Release /p:BuildProjectReferences=false /v:minimal /nologo
& .\Validation\Task003\Run-Checks.ps1
& .\Validation\Task003\Run-Regressions.ps1
& .\Validation\Task003\Capture.ps1 -Label candidate
& .\Validation\Task003\Verify-Union.ps1
& .\Validation\Task003\Persist-Result.ps1
```

Pre-task003 source/hash/identity/graph snapshot was taken before edits.
`Capture.ps1 -Label baseline` refuses to overwrite it. Raw graphs/logs/archive:
`../../.github/modernize/code-migration/20261130134513/` (local existing ignore
policy retained). Prior task evidence/helpers are reused read-only; no old
results are overwritten. `result.json` persists compact results/source hashes.
Candidate capture exits1 for inherited missing package obligations; union
verification is the differential pass gate, not suppression of those gaps.

## Actual final results

- **512/512** banner assertions. Actual SDK HTTP pipeline uses only an in-memory
  handler and a credential that throws if called (calls0); actual service and
  HomeController compiled unchanged, only inherited SQL/base boundary stubbed.
  Exactly-DemoBanner GET, both stages/explicit identities/isolation, invalid
  settings,403/404/401/429/5xx,transport,unexpected secret/empty data,pre/inflight
  cancellation, network and independent total budgets checked. Actual home Razor
  parses/compiles/renders real returned models, including hostile banner text and
  every distinct safe unavailable state. Encoding, navigation, label and no
  exception/token/other-secret leakage verified. Deadlines observed3005/5005ms.
- **311/311** notification assertions freshly rerun, including send AND receive,
  serialization-before-complete,abandon,dead-letter,settlement/lock loss,
  cancellation and lifecycle. **178/178** Blob assertions freshly rerun.
- **73/73** isolated compatibility and **11/11** shared-consumer assertions
  (596 signatures), using original helpers against final dependencies.
- **544/544** union/preservation assertions. Full changed SDK **UNION28 pins,
  62 satisfied net48-applicable ranges,27 private assemblies,148 resolved
  assembly edges**, plus Framework ValueTuple. Roots derived against original
  graph, including every SDK-fix change,Blob,Identity,ServiceBus and KeyVault.
  KeyVault **incremental dependency closure14 pins/33 ranges**; only1 newly added
  package and4 new direct ranges. Exact lib assets/output bytes and actual
  assembly-identity redirect policy verified, not package-version redirects.
- Final exact Windows Release rebuild: **0 errors/0 warnings**, no
  MSB3277/MSB3247. Required build tool also succeeded.

Whole app: original45/50/56 -> pre-task00364/69/108 -> final65/70/112
(pins/enumerated nodes/ranges). Original14 ->9 ->9 unresolved assembly edges:
six SqlClient IdentityModel/JWT plus three EF->HashCode, zero introduced.
Final59 loads,376 resolved edges,0 load/binding-policy failures;57/57 HintPaths.
Five missing declared pins/four unknown metadata subgraphs remain **outside**
the union. This is not a full-app coherent-closure claim.

All existing pins/references/redirects and SQL connection/configuration,
Global.asax.cs/Data/,models,Blob/ServiceBus/shared sources preserved. net48,
MVC5.2.9,classic project and Windows target retained. Entire original home
markup is unchanged after removing only the added banner block/model directive.

Required consistency review found no unintended behavior changes. Six actual
completeness searches found no legacy KeyVault APIs/dependencies or active
substitution/config-builder/write/enumeration/discovery paths. Search matches
in Task003 test prohibition strings and Task001 invalid-mode cases are tests,
not active migration omissions; historical evidence is retained.

## Limitations

Required CVE tool failed (`TypeError: fetch failed`); inherited SqlClient
GHSA-98g6-xh36-x2p7 remains unchanged. No security-clean assertion. Required
standard test wrapper failed before execution (`dotnet test ... --framework
net48 ... --no-build`); these focused source-compiled executables are the actual
passing offline tests. Harness compile warnings CS1701/CS1702 are retained in
raw logs (shared assembly version assumptions); actual app build has none and
runtime binding policy is independently checked.

No application startup,SQL connection,data write,real token/credential
acquisition,secret lookup,Azure call,resource/RBAC change,provisioning,deployment,
push,PR or remote-reference action. No helpers remain running. No live banner,
Blob round trip,queue round trip or full-app CRUD proof; unchanged LocalDB and
startup EnsureCreated/seed mean this is **not Azure/golden readiness**.

## Commit-metadata exception (task status: partial)

Implementation and final offline validation above are complete and persistent.
However, the required summary helper unexpectedly created local commit
`6b00d34b49da8baa4e34852e5aad0dac886ec068` with message
`Commit all changes before code migration completed: 2026-11-30 14:01:21`
and **without the mandatory trailers**. The consistency helper had previously
staged15 new task003 evidence files; the implicit commit contains those and14
own app/test files,29 total. Read-only object verification confirmed the exact
task-only allowlist,all14 app/test contents and prior task/90f102b ancestry;
only tracked progress subsequently changed. No unrelated/prior edits swept.
See `commit-receipt.json` for actual paths/hashes/message.

No amend/reset/history rewrite was attempted. The final explicit workflow
evidence commit uses the exact authorized trailers but cannot retroactively
repair the helper-created commit. Thus **not every new commit satisfies the
trailer requirement**; result.json truthfully reports partial-commit-metadata,
not an implementation/build/test failure. No further summary-helper invocation,
push or cloud/GitHub phase follows.
