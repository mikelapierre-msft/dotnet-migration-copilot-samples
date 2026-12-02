# Task 002 — fresh read-only preflight; BLOCKED

Latest observation cutoff: **2026-12-02T13:20:42.4562258Z** (actual tool UTC).
Actual HEAD: `modernize/dotnet-20261202034520`,
`15470df612a4aa2f8f49d325ea9ba0882653b887`; no version-control operations.
Current CLI profile used unchanged, target subscription explicitly pinned.
User overrides supersede obsolete isolated-directory/worktree/tracker gates.

Fresh receipt:
[20261202T132042Z-readonly-preflight.json](20261202T132042Z-readonly-preflight.json).
This receipt supersedes earlier observations below, not the approved scope.

- Exact root `contoso-infra` outputs and live resources still bind Windows
  dedicated **Basic B1** root app `app-live-c4rhbhclrcezu`,
  URL `https://app-live-c4rhbhclrcezu.azurewebsites.net`, stage **live**,
  system identity **e7d75519-d154-4da3-b379-f7e5ea24758b**, tenant
  `3151c0d6-687a-4590-a989-ca0889354841`. App observed **Running**;
  no main-site HTTP/start/warmup or state change. SCM framework **4.8.09221**.
- Exact MI `sqlmi-live-c4rhbhclrcezu` is Ready; database
  **ContosoUniversity** is Online. Exact MI database collection plus
  `restoreDetails/Default` **Completed / 100% / one file** independently bind
  the restored catalog, not the source LocalDB default.
- Private VNet-local MI endpoint:
  `sqlmi-live-c4rhbhclrcezu.7b66cc21e3ab.database.windows.net:1433`,
  Proxy, public data endpoint disabled. Actual delegated app/MI subnets,
  default Azure DNS, NSGs and MI VnetLocal route re-read.
- At **13:16:51.2557839Z**, existing same-root-site SCM context asserted
  site/RG/hostname/no slot and integration IP **10.42.1.62**, resolved the MI
  to **10.42.0.9**, and connected TCP1433 in **28 ms**. DNS/TCP bounds 5s;
  exit 0, empty error, zero SQL bytes. ARM identity binding and same-site
  identity endpoint presence are not a SQL authentication test.
- Actual RG ARM deployment collection: **8 Succeeded, 0 active**; no stale
  tracker/ghost-agent gate. This is not a claim about external pipelines or
  SCM ZIP-deployment concurrency, which was not inspected before hard stop.
- Eight safe effective feature settings match root outputs, slot flags false.
  `DefaultConnection` connection-string name **absent** (presence only);
  `DatabaseInitializationEnabled` app-setting absent. No sensitive value dump.

## Terminal blockers from this attempt

1. **Existing administrator runner is deallocated.** Following the selected
   VNet/NIC to `vm-jump-sqlmi` at `10.42.2.68`, fresh instance view returns
   **PowerState/deallocated**, not the earlier receipt's running state.
   Actual effective-network reads return:
   `NicMustBeAttachedToRunningVmToGetEffectiveRoutes` and
   `NicMustBeAttachedToRunningVmToGetEffectiveSecurityGroups` —
   a NIC must be attached to a running VM. Existing Bastion remains
   Succeeded/Standard/tunneling-enabled, but that does not make a guest/admin
   session available. Separate runner-origin DNS/TCP and authorized Entra
   SQL-admin session remain unverified. No VM start, guest command, tunnel,
   substitute runner, SQL or subsequent Azure probe was attempted after this
   blocker. Required: an already available authorized private admin session;
   this read-only task cannot activate/provision one.
2. **Seven frozen baseline specification/fixture files are missing.**
   Actual `Validation` contains only `IaC`, `Task001`, `Task002`, `Task003`;
   all seven `Validation/test-cases/...` paths enumerated in
   `001-setupBaseline/frozen-bundle-manifest.json` are absent. A bounded repo
   search found no `test-cases.md`. Task001 success metadata is not proof of
   those artifacts' present availability. Recover the exact frozen bundle
   and verify its recorded hashes before task003; do not recreate expected
   results, rerun suites, or rebaseline here.

## Reusable actual code and receipts

Original snapshot **1,795/1,795 hashes match**, manifest SHA256
`020ddc72fd5a740ab864d550cb51673c2b85dbd23dc2b5b9e251824c485b6f90`.
Current original files **1,794/1,795 match**, with only existing focused
`tasks.json` changed before recording this attempt; none missing.
All **62 critical source/config/provider/old-receipt hashes match**.
Existing feature code, net48/MVC5, SqlClient 2.1.4 and EF Core 3.1.32 are
preserved. Retained startup log actually reports 3 passed / 22 expected-red;
offline receipts and nine inherited assembly gaps remain, not new test runs.
Startup is still unconditionally unsafe; no task003 change exists.

Only task002 evidence/metadata updated; status remains pending/BLOCKED.
No cloud mutation, SQL/login/data access, secret/token/publishing-credential
dump, build/restore/test-suite rerun, commit or subsequent task execution.
Owned commands completed; no helper left running.

---

# Historical current-profile preflight — earlier attempt, not current state

Observation cutoff: **2026-12-02T03:19:37.6896550Z**.
Caller-supplied branch: `modernize/dotnet-20261202031129`; not queried or changed.
Only task 002 executed. Task 001 and tasks 003–007 were not executed or edited.

The latest user override **supersedes** the old isolated-directory prerequisite.
Normal current Azure CLI profile was used; no `AZURE_CONFIG_DIR` was set,
created, requested or inspected. Every scoped command pinned subscription
`cbc6ae87-6c2e-47ce-8809-5c90c22f0ff2`. Initial minimal `az account show` was
immediately followed by a **live ARM subscription GET**, which succeeded:
subscription Enabled, tenant `3151c0d6-687a-4590-a989-ca0889354841`.
No login/logout/account switch, persistent-default change or permission denial.

New nonsecret receipt:
[20261202T031937Z-current-profile-evidence.json](20261202T031937Z-current-profile-evidence.json).
Earlier observations are retained below as historical, not active prerequisites.

## Authoritative targets and observed state

Exact root deployment `rg-catalyst-demo-mod/contoso-infra` is Succeeded,
deployment timestamp `2026-12-01T02:35:31.893814+00:00`. Its allowlisted outputs
were cross-checked against the exact live resources; nested fallback was not needed.

| Binding | Current observation |
|---|---|
| Root app, not slot | `Microsoft.Web/sites/app-live-c4rhbhclrcezu` |
| URL | `https://app-live-c4rhbhclrcezu.azurewebsites.net` |
| App state | **Running**, both initially and at cutoff; not changed or requested through main HTTP |
| System-assigned app identity | `e7d75519-d154-4da3-b379-f7e5ea24758b` |
| Identity tenant | `3151c0d6-687a-4590-a989-ca0889354841` |
| Windows stack | kind `app`, reserved `false`, ARM `netFrameworkVersion=v4.0`, 32-bit worker |
| SCM-installed Framework | release `533509`, version `4.8.09221`; deployed artifact target not inspected |
| Stage / credential mode | `live` / `ManagedIdentity` |
| SQL MI | `sqlmi-live-c4rhbhclrcezu`, Ready / provisioning Succeeded |
| MI FQDN / private port | `sqlmi-live-c4rhbhclrcezu.7b66cc21e3ab.database.windows.net:1433` |
| Restored database | **`ContosoUniversity`**, Online, created `2026-12-02T01:30:04.21Z` |

Database selection is supported by the exact MI database collection (only
`ContosoUniversity` returned) **and** the database's exact ARM
`restoreDetails/Default` resource: **Completed, 100%, one file**,
last-restored-file time `2026-12-02T01:30:08.9410068Z`.
This is not a first-catalog/LocalDB-name assumption. No SQL or data validation
was performed. No catalog-name clarification is currently required.

All eight allowlisted effective feature settings match root outputs, including
the generated Blob container, Service Bus queue, Key Vault URI and DemoBanner
name; all eight slot flags are false. Resource IDs/settings are in the receipt.
**No `DefaultConnection` connection-string entry** and no
`DatabaseInitializationEnabled` app-setting entry were returned. No collection
or connection value was printed or persisted. Effective deployed file config
and SQL authentication remain untested, not inferred from ARM.

## Private route — app-context DNS/TCP passed

- Actual regional integration selects
  `vnet-live-c4rhbhclrcezu/snet-app-live-c4rhbhclrcezu`, `10.42.1.0/26`,
  delegated to `Microsoft.Web/serverFarms`, linked to `asp-live-c4rhbhclrcezu`.
  App subnet has no UDR and no custom NSG rules; default VNet outbound allowance
  applies. VNet has no custom DNS servers; no allowlisted app DNS override.
  Route-all is false; private-subnet connectivity was demonstrated, not presumed.
- MI subnet `snet-mi-live-c4rhbhclrcezu`, `10.42.0.0/26`, is delegated to
  `Microsoft.Sql/managedInstances`. The deployed endpoint is **VNet-local**:
  Proxy mode, public data endpoint **disabled**, no Private Link connections.
- Actual `nsg-mi-live-c4rhbhclrcezu` permits app-subnet TCP1433 at priority 1000
  and existing `allow-ssms` VirtualNetwork TCP1433 at 1001, before deny 4096.
  Platform DNS TCP/UDP53 rules and actual MI VnetLocal route were observed.
- ARM binds the exact SCM hostname to the root site as its Repository host.
  Non-starting SCM environment assertions matched site/RG/hostname and private
  integration IP **`10.42.1.62`**, inside the selected app subnet.
  These assertions were repeated before the probe. No main application URL,
  SQL identity token, startup, warmup or deployed application code was invoked.
- At **2026-12-02T03:18:58.2025294Z**, that existing SCM execution context
  resolved the exact MI FQDN to **`10.42.0.9`**, inside the selected MI subnet.
  A connect-and-close **TCP1433 succeeded in 35 ms**. DNS and per-address TCP
  bounds were 5 seconds; public/out-of-subnet targets were prohibited.
  Diagnostic exit 0, empty error stream; no TDS/login/query bytes sent.

The site identity is an ARM-observed binding, **not** a successful SQL
managed-identity authentication claim. No workstation probe is used as proof.

## Existing administrator runner — located; remaining blocker

Following actual selected-VNet subnet references, rather than scanning the RG,
located **`vm-jump-sqlmi`** through NIC
`nic-vm-jump-sqlmi-westus3-01`:

- Windows Server 2022, provisioning Succeeded, **running**, VM agent Ready.
- Private IP **`10.42.2.68`**, no NIC public IP, in
  `snet-jumpbox` (`10.42.2.64/27`) of the same selected VNet.
- Effective NIC route **Active / Default / `10.42.0.0/16 -> VnetLocal`**.
  Effective subnet NSG `nsg-snet-jumpbox-westus3-01` permits VNet outbound;
  the MI's observed existing `allow-ssms` rule permits its TCP1433 path.
- Existing **`bas-jump-sqlmi-westus3-01`**, Standard, Succeeded, tunneling
  enabled, is bound to the selected VNet's `AzureBastionSubnet`.
  No tunnel, guest command or guest login was opened.
- MI administrator metadata identifies an existing Entra **Group**
  `2a0d1bfe-daa9-47db-bd1e-e369480c6a98`, same tenant, Entra-only enabled.
  This does not establish current caller/group membership or a usable guest
  administrator session.

**Exact remaining prerequisite:** an established existing authorized
administrator guest/session on **this discovered runner**, with separately
observed runner-origin DNS/TCP1433. Neither guest-origin probes nor a usable
Entra SQL-admin session were established by the permitted read-only metadata.
No guest invocation/access method is established in the inspected approved
artifacts, and no VM guest execution/login/tunnel was attempted in this
no-mutation preflight. This is **unverified availability**, not a fabricated
permission denial, absent-VM claim or networking-failure claim.
The existing VM/Bastion/network names need not be supplied or rediscovered.

## Result and boundaries

Task 002 remains **pending / BLOCKED**, not success: target/database binding
and equivalent app-context DNS/TCP are now observed; the separate authorized
administrator-runner gate is not fully proven. Tasks 003–007 remain unexecuted.
The former isolated-directory blocker is **resolved/superseded**.

The Running app and absent connection/gate entries are observations for the
later approved startup/configuration interlock, not changes made here. No
application/deployment-ready or restored-data integrity claim.
No cloud configuration/state/network/resource changes, SQL login/query,
main-site request/start, publishing credential/explicit token fetch, secret
read, infrastructure replay, restore/build/assessment or version-control
operation occurred. No local commit was made for this incomplete task;
application, baseline, unrelated edits and old receipts remain untouched.

---

## Historical attempt — superseded; retained receipt, not current requirements

The entire section below describes the **earlier** attempt. Its isolated-profile
request and unobserved-target conclusions no longer describe the current run.

# Task 002 — NEEDS_INPUT; pending

Observation cutoff: `2026-12-02T02:38:23Z`.
Prepared branch supplied by caller: `modernize/dotnet-20261202020729`;
not queried or changed. Only task 002 was attempted.

## Actual local observations

- Read the exact focused `plan.md`, task 002 in `.metadata/tasks.json`,
  `infra/infra-config.md` and mandatory workspace playbook.
  Task 001 is recorded as successful; its evidence was not rerun or changed.
- `AZURE_CONFIG_DIR` is unset at **Process, User and Machine** scope.
  No authorized actual directory path was found in bounded relevant persisted
  sources. The infrastructure wrapper accepts that environment variable or an
  explicit parameter; its examples contain placeholders, not an authorized path.
  `infra/main.parameters.json` contains an empty parameters object.
- Bounded discovery covered root/workspace top-level configuration candidates,
  root/workspace README and setup guidance, the five actual `infra/` files,
  the focused plan/scope/playbook, the checkpoint plan, the referenced prior
  migration summary and `Validation/IaC/result.json`. The IaC receipt explicitly
  reports offline verification and no identified isolated context. Mock/harness
  directories and synthetic generated names are not authorization or live targets.
  No user-profile, temporary-directory, CLI cache or shell-history search occurred.
- A corrected in-memory `DbConnectionStringBuilder.set_ConnectionString` parse
  confirms source `Web.config` uses LocalDB with catalog
  `ContosoUniversityNoAuthEFCore`. No connection value was emitted.
  An earlier PowerShell dictionary-property assignment did not parse the value;
  its negative LocalDB result was discarded. This source default is **not**
  authoritative restored-database identity.

## Live verification not performed

The supplied subscription `cbc6ae87-6c2e-47ce-8809-5c90c22f0ff2`, resource group
`rg-catalyst-demo-mod`, root deployment `contoso-infra` and fallback nested
deployment `sqlmi-live-c4rhbhclrcezu` remain supplied scope, not new observations.
No authenticated discovery was attempted without the isolated context.

Exact site/root-or-slot path, hostname, Windows/net48 stack, state, principal/
tenant, stage, feature bindings, MI ID/FQDN and intended restored catalog are
**unobserved**. Deployed integration/delegations, DNS/NSGs/routes, endpoint mode,
public-endpoint status, app-context private DNS/TCP1433 and separate administrator
runner/private route are **unverified**. Local template intent is not deployed
evidence; user-reported deployment/restore is not independent verification.

No Azure command, login/account switch, token/cache/credential inspection,
settings/connection-string dump, secret retrieval, SQL login/query, DNS/TCP probe,
main-site/SCM request, app startup, infrastructure script execution, resource/
network mutation, build/restore or version-control operation occurred.
**App state: unobserved**, not presumed stopped.

## Combined nonsecret prerequisite request

1. Supply the absolute path of the **same previously authorized, existing,
   pre-authenticated isolated `AZURE_CONFIG_DIR`** for the supplied scope.
   Do not send its contents, tokens or credentials; do not log in or switch the
   default/shared context. This is the immediate hard blocker.
2. Identify the **existing non-starting App Service diagnostic execution
   facility/access method** and the **existing authorized Entra SQL-admin
   private-network runner/session** (nonsecret location/resource reference and
   access/invocation method). App-site identity/network equivalence and each
   runner's route must be verified without starting the old main app; no SQL
   login/query belongs to this task. No new runner, tunnel or admin grant.
3. If an approved restore receipt/intended-target record exists outside the
   bounded sources above, provide its local location or nonsecret catalog-to-MI
   binding. Otherwise first resume scoped discovery with item 1; ask for the
   exact intended catalog **only if** allowed config/restore evidence and scoped
   database name/state metadata still cannot resolve it authoritatively.
   Do not request generated app/MI/network names or repeat already supplied scope.

Task 002 remains `pending` with this blocker; acceptance is not met.
Tasks **003–007 remain blocked and were not executed**. Queue-isolation and
later smoke-test prerequisites were not expanded into this task.
Only task 002's summary/status metadata and this minimal evidence are updated;
the focused plan, other tasks, task-001 baseline and application/config/infra
are unchanged. No success/deployment-ready or preservation-of-live-data claim.
