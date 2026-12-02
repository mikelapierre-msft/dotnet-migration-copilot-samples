# Focused execution plan: restored SQL MI application deployment

**Project:** ContosoUniversity  
**Language:** `dotnet`  
**Status:** PLANNED ONLY; no task has executed.  
**Scope:** Approved connection/authentication, safe startup, ZIP deployment and
limited integration smoke tests. The database is restored and ready according
to the user; this has not been independently verified.  
**Contract:** [catalyst-demo.md](../playbook/catalyst-demo.md)  
**Executable tasks:** [.metadata/tasks.json](.metadata/tasks.json)  
**Nonsecret execution scope:** [infra/infra-config.md](infra/infra-config.md)

## Technical Framework

- Classic C#/ASP.NET MVC 5.2.9 on **.NET Framework 4.8**, Windows App Service.
- Windows MSBuild/Web build tools, classic project and `packages.config`.
  No `dotnet publish`, runtime retargeting, containers or new hosting platform.
- EF **Core 3.1.32**, Microsoft.Data.SqlClient **2.1.4**; retain the exact
  provider, SNI, package versions and existing assembly bindings.
- Both `Global.asax.cs` and `Data/SchoolContextFactory.cs` currently read
  `ConfigurationManager.ConnectionStrings["DefaultConnection"]`.
- Source `DefaultConnection` remains integrated-security LocalDB with catalog
  `ContosoUniversityNoAuthEFCore`. This is a local default, **not proof of the
  restored database's name**.

## Overview

Use the already provisioned, deterministically named Windows app and private
SQL MI. Establish a frozen baseline before changes; verify the exact target and
private route; introduce an Azure-always-off initialization policy and compatible
managed-identity SQL authentication; bootstrap only the existing app identity;
then package, ZIP-deploy and perform bounded live checks.

This is a new plan. The original three-feature checkpoint plan, its task
statuses, existing validation receipts and migration history remain unchanged.
No assessment or unrelated migration is included.

## Migration Impact Summary

| App | Current path | Approved target | Auth | Boundary |
|---|---|---|---|---|
| CU | Local SQL wiring | Restored private MI | System MI | No data changes |
| CU | Startup initialization | Off in Azure | Explicit gate | Local retained |
| CU | Local build | Existing Windows app | Existing access | ZIP only |
| CU | Offline feature checks | Limited live smoke | System MI | Own fixtures |

## Constraints and approval interpretation

- The latest approval overrides the old checkpoint's SQL/configuration freeze
  **only** for necessary connection/authentication, existing-identity database
  principal/permissions, startup safety and bounded existing-app settings.
- The final-SQL playbook's initial schema creation, temporary `db_ddladmin`,
  package upgrades and CRUD verification are **not applicable** to this restored
  database scope. No restore, schema migration, `EnsureCreated`, seed, DDL grant,
  application-data insert/update/delete or SQL-backed UI POST is authorized.
  Principal/permission metadata changes for the existing app identity are the
  sole necessary database-write exception.
- No `db_owner`, `db_ddladmin`, sysadmin, server-wide privileges, custom role
  provisioning, directory/Graph grants, unrelated principals or other databases.
  Do not add a master login when a contained database user suffices.
- Do not provision/reapply infrastructure, create resources/slots, rename targets,
  swap slots, change DNS/NSGs/routes, enable public SQL, register providers or
  broaden existing Blob/queue/secret access to unblock a test.
- Azure commands require the explicitly authorized, existing **isolated**
  `AZURE_CONFIG_DIR`. Never use the default/shared account, log in, change global
  account context, inspect token caches, obtain publishing passwords, print
  connection strings/tokens or request credentials.
- Use only the configured Microsoft proxy `azure-default` for any genuinely
  necessary future restore; prefer existing packages/artifacts. No public-feed
  fallback or package-source edits. Corporate download-provenance approval is
  not established by a successful source-index response.
- Local reviewable implementation commits are allowed; no push, PR, amend,
  reset, history repair or blanket rollback of completed work. Each new commit
  must include:

  ```
  Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>
  Copilot-Session: b0636eeb-0703-40ef-94cb-131d91d513b0
  ```

- No active bias-patch file or recursive rulebook folder was found at the
  workspace or repository root. Retained patch IDs: **none**.
- The safety-review task is limited to this changed startup/auth/deployment
  path. It is not authorization for a new application-wide CVE remediation.

## Execution ordering and hard stops

The task DAG is strictly:

`001 setupBaseline -> 002 target/network -> 003 startup/auth ->
004 identity/config -> 005 scoped safety review -> 006 deployment ->
007 integrationTest`.

The integration task also directly depends on the baseline and every transform
task. This request explicitly requires the baseline **before code changes**;
do not apply the generic baseline/transform parallelism default. There is no
infrastructure-provisioning task. Detailed task requirements and acceptance
outputs are in `tasks.json`, not duplicated as a second task breakdown here.

Missing execution access/ambiguous targets block the corresponding task; they
are not permission to guess a database, slot, identity, network or account.
Compilation alone can never satisfy deployment or live-test acceptance.

## Target discovery and required execution inputs

Planning found `AZURE_CONFIG_DIR` unset at Process/User/Machine scope. The
playbook, actual infrastructure files and existing IaC receipt provide no
authorized directory path. Consequently **no authenticated Azure discovery,
SQL connection, application request or cloud verification was performed**.

Execution must first receive/restore the **previously authorized isolated
directory path**, already signed in for the supplied scope. Pin that subscription
on each command and verify the current account's nonsecret cloud/tenant/subscription
metadata without account switching. The subscription, RG and deployment names
already supplied by the user are recorded once in the nonsecret execution-scope
artifact; do not ask for them or individual generated resource names again.

From the exact root deployment's allowlisted outputs obtain `appId`,
`resolvedAppName`, `appUrl`, `sqlManagedInstance` target fields, feature settings,
container/queue IDs and DemoBanner scope. Use the already known nested deployment
only if root outputs are missing/stale, cross-checking actual resources. Compare
the app identity, Windows runtime, state, default hostname, stage and integration
with those outputs. The template creates a root app, not a slot: confirm its
actual resource path; do not silently substitute a slot or manufacture one.
`live` and names inferred from the previous suffix are hints, not observations.

Resolve the exact restored user database from approved restore evidence and/or
the intended effective configuration, using only scoped, nonsecret database
name/state metadata as necessary. Do not copy the LocalDB name by assumption,
select the first database, or probe every catalog with SQL. If multiple user
databases exist without an authoritative match, execution needs one combined
nonsecret clarification of the intended database (and any other unresolved
target context). Parameter `RestoredDatabaseName` is unresolved until then.

Required execution capabilities, not secrets to place in artifacts:

- The existing isolated CLI directory and access to the already supplied scope.
- An existing authorized Entra SQL administrator/session and already available
  private-network execution location for the minimal contained-user bootstrap.
  No new VM, tunnel, administrator, Graph privilege or SQL password fallback.
- Confirmed `RestoredDatabaseName` only if scoped discovery cannot resolve it.
- For a live notification receive test, demonstrable exclusive use of the
  existing selected queue, or another already approved isolated existing queue
  and access. Otherwise that check is **blocked**, not an input needed to review
  this plan. No new queue is implied.

## Private connectivity before SQL

Inspect the existing app's actual regional VNet integration and delegated app
subnet, selected MI's subnet/FQDN/private endpoint mode, DNS, NSG and route
metadata. The inspected Bicep uses a **VNet-local MI endpoint**, not a separately
created Private Link endpoint: default Azure DNS, public data endpoint disabled,
Proxy mode and private TCP 1433 from the separate delegated app subnet.
Verify the deployed state rather than presuming it matches.

From an existing App Service execution context, prove the exact MI hostname
resolves into the selected MI's private network and bounded TCP 1433 succeeds
before any SQL query. A workstation DNS result or control-plane success is not
sufficient. SCM/Kudu may be used only after confirming equivalent site identity
and relevant network path, without starting the unsafe main application.
Validate the administrator runner's private route separately before its SQL
session. If these facilities are unavailable or connectivity differs, record
the exact blocked prerequisite and stop; do not reprovision or expose SQL.

## Safe startup and compatible authentication

The inspected `Application_Start` unconditionally calls `InitializeDatabase`.
`Data/DbInitializer.cs` calls `EnsureCreated` **before** its student check and
contains seven `SaveChanges` calls. An existing student row is not a safety gate.

The planned policy is **no initializer call at all in Azure**, before connection
resolution/context construction; protect direct initializer entry as well.
Azure host markers and explicit managed-identity mode must never permit
initialization, even if a stale setting says `true`. Add the explicit
`DatabaseInitializationEnabled` setting: `false` in the Azure environment and
published artifact; retain an explicit local-development `true` default for the
existing LocalDB case. Missing/malformed policy is fail-closed. No shared or
restored SQL target may be treated as an initialization database.

Freeze red tests against the current source, using stubs rather than a real
database: Azure enabled/disabled/missing/malformed gate cases must produce zero
initializer/creation/seed/save calls after the fix; test direct-entry defense
and intended local LocalDB initialization too. Expected pre-fix failures must
be preserved, not rebaselined away.

For the cloud SQL path, reuse the existing explicit system-assigned
`ManagedIdentityCredential` seam and supply a bounded, current SQL-audience token
through **SqlClient 2.1.4's existing `SqlConnection.AccessToken` API**. Share the
connection construction/authentication policy between the factory and any
permitted initialization path. Retain the local integrated connection behavior.
Own/dispose connections with their context and account for token expiry and
pool lifetime. Do not log tokens or resolved connection strings.

This avoids new packages and an implicit credential discovery chain. Installed
net46 XML confirms both `AccessToken` and `ActiveDirectoryMSI` exist; Microsoft
Learn identifies built-in MSI authentication as available since 2.1. Do not
blindly add modern connection-string modes, install the current Azure extension
package, or use `AccessTokenCallback` (introduced in 5.2). For the selected
explicit-token path, omit competing Authentication, integrated-security, user
and password fields in Azure. Enforce an explicit intended catalog, encrypted
transport, certificate validation and no LocalDB/master/fallback in Azure.
The installed API evidence is **not** proof of live token/authentication success.

The App Service `DefaultConnection` **connection-string entry** must actually
reach `ConfigurationManager.ConnectionStrings` in classic ASP.NET; an unrelated
app-setting of that name is insufficient. Verify effective nonsecret components
in memory without dumping the collection.

## Activation, principal scope and rollback protection

**Keep the main app stopped before any target-affecting settings/SQL grants**;
configuration writes can recycle a worker. A false setting alone cannot protect
the old deployed binary because the old initializer ignores it. The main app
stays stopped until the tested gate-bearing artifact and safe settings are both
verified. Do not warm up, browse or start it to test configuration earlier.

Using the existing Entra administrator on its proven private route, assert the
intended database and app identity object ID. Reuse an existing correctly mapped
contained user or create only that user if absent. Reject same-name/wrong-SID
collisions; do not replace/drop users. Grant only the missing object permissions
needed for existing controller behavior, with an explicit verb/object matrix.
Inspect effective privileges; do not use database-wide reader/writer membership
as an automatic shortcut or silently modify unrelated existing memberships.
Only catalog/security metadata inspection and read-only identity/data probes
are permitted beyond that bootstrap.

Candidate tables from actual EF mapping/controllers: `Person`, `Course`,
`Department`, `OfficeAssignment`, `CourseAssignment`, `Enrollment`. Resolve their
actual schemas in the restored database. `Enrollment` is read by inspected page
paths; do not grant writes merely because it is a DbSet. Notifications now use
Service Bus; no `Notification` table grant is justified by that DbSet alone.
Verify dependent/cascade operations through metadata/offline SQL generation,
not CRUD against the restored data. No grants beyond the reviewed matrix.

Merge only the changed app-owned connection/startup/feature settings; preserve
unrelated settings, slot flags, telemetry and publishing configuration. Capture
only protected, minimal rollback material for those changed keys and the previous
artifact; do not dump settings or download publishing credentials.

Rollback is limited to the failed deployment's artifact/direct settings. Never
restore an unsafe initializer-bearing binary against this database. Retain the
Azure-off gate; if a safe previous artifact cannot be proven, leave the app
stopped and report rather than starting an unsafe rollback. No database rollback,
data restore, blanket settings replacement or historical-commit repair. Do not
automatically revoke a reused principal or unrelated grants.

## Packaging, live smoke and preservation acceptance

Publish/package with Windows MSBuild Web targets and the existing local dependency
cache. Inspect the filesystem-publish layout before ZIP creation: `Web.config`
at the root, `bin` and required SqlClient/SNI assets, views/content/scripts;
exclude source history, local packages, validation evidence and uploaded user
files. Record actual build output, package SHA-256, file/version inventory,
gate policy and exact target. Use authenticated ZIP deployment without publishing
password retrieval, Git push, remote build, resource creation or slot swap.

After confirming final safe settings and the correct artifact, start only that
existing app. Record its actual final URL, deployment status and bounded HTTP
results. Keep live checks distinct from local regression results:

- **SQL pages:** raw HTTP GETs for Students/Courses/Departments/Instructors and
  read-only details selected from real existing IDs. Assert expected page/data
  structure, not merely HTTP 200 or an error/login page. No POST, seed, schema
  change or SQL data CRUD. Compare approved pre/post metadata and row-count
  fingerprints without exporting personal data; disclose concurrent-writer
  limitations rather than claiming checksums prove all data unchanged.
- **Hidden side effect:** `_Layout.cshtml` loads `Scripts/notifications.js`,
  which auto-polls a destructive receive/complete path. Use non-JavaScript HTTP
  checks, or block `/Notifications/GetNotifications` before browser navigation.
  Do not let ordinary page smoke consume unrelated notifications.
- **Blob:** in a verified same-app-identity execution context, exercise production
  Blob store upload/read/delete for a unique disposable path-safe run fixture,
  byte equality and private access, with exact owned-fixture cleanup. Never
  overwrite real course files or edit course SQL metadata. Existing-course
  download can be checked read-only when a valid existing reference/object exists.
  SQL-writing upload/replace UI flows are excluded, not falsely reported passed.
- **Notifications:** production receive accepts up to ten unfiltered messages,
  completes valid messages and dead-letters malformed ones. A correlation ID,
  empty peek or abandoning an unrelated message does **not** isolate this path.
  Send/receive/settle only unique owned valid fixtures after exclusive existing
  queue use and absence of competing producers/consumers are established. Use
  production service/transport from the verified app context, without generating
  a SQL CRUD event. Otherwise record live send/receive as blocked **before
  sending**, and leave the queue untouched. Offline mocks are separate evidence.
- **DemoBanner:** GET the home page and assert the real direct-SDK retrieved
  status plus expected encoded banner presence. Keep any value comparison only
  in memory using approved DemoBanner-only access/expectation; no other-secret
  fetch, response-body logging, banner-text artifact or unredacted screenshot.
  A safe unavailable banner is a failed/blocked live check, not successful access.

Produce actual per-check totals for passed/failed/blocked/excluded, timestamps,
target URL, deployment ID/hash, identity/network result and fixture cleanup.
No prefilled success counts, fabricated test passes, broad test framework or
new diagnostic HTTP endpoint. If an existing-resource/access constraint blocks
a safe test, identify that exact check and do not claim full cloud readiness.

## Read-only evidence and known limitations

Inspected the mandatory workspace playbook; original checkpoint `plan.md` and
task metadata; all five requested `infra` files; `Global.asax.cs`,
`Data/DbInitializer.cs`, `SchoolContext`, `SchoolContextFactory`, `Web.config`,
project/package declarations; Blob, notification, credential and DemoBanner
sources and relevant MVC/page/polling paths; existing Validation harnesses and
receipts; and `.github/modernize/code-migration/20261130134513/summary.md`.
Also inspected the inherited `NuGet.Config` and cached provider API XML.

Historical evidence, **not new runs**: Windows rebuild 0 errors/0 warnings;
178 Blob, 311 notification, 512 banner, 73 compatibility, 11 shared-consumer
and 544 union assertions reported passing. Their SQL boundaries were stubbed;
no live App Service/SQL verification was established. The IaC receipt documents
the corrected DNS NSG rule and offline checks, not a successful cloud deployment.
Do not redo that diagnosis or replay provisioning.

The inherited dependency audit was unavailable; SqlClient advisory
`GHSA-98g6-xh36-x2p7`, nine SQL/EF assembly-resolution gaps, five missing pins
and four unexpanded metadata subgraphs were reported. No clean-scan claim or
automatic remediation is authorized. Because the SQL path is now exercised,
test the actual deployed path and review any intersecting risk/load failure.
A real changed-path blocker must be surfaced, not waived or repaired through
an unapproved provider/package upgrade. Historical commit-trailer exceptions
remain untouched.

### Planning artifact validation

The installed task schema closes both sides of task `allOf`, rejecting valid
base and type-specific fields. The original plan already documents this defect.
Required local metadata [.metadata/tasks.schema.json](.metadata/tasks.schema.json)
uses the same selected task-field composition with closure at the composed
task level. It is a compatibility schema, **not an upstream schema edit or
claim of literal upstream validation success**. A hardcoded defective upstream
validator must be corrected outside this plan before it can accept these tasks.

Validation actually performed during planning: both persisted JSON files parsed;
tasks passed the local compatibility schema and the installed schema with only
its composition defect corrected **in memory**. The literal installed schema
failed as expected and was not edited. Twenty-six local artifact/dependency/scope/
link/preservation checks passed. All seven tasks remain `pending`, and all
**165 pre-existing tracked files** were byte-identical before/after plan creation
(aggregate SHA-256
`99b6de825ed452f341f726082a407a7aa5d1e601468fec2e1830b0d737d3f9e9`).
Git reported only this new plan folder; these are planning checks, not
application, SQL or cloud test results.

The deployment schema requires `deploymentTool` to be `bicep` or `terraform`;
`bicep` records the existing infrastructure contract only. The actual operation
is authenticated **ZIP deployment**, never an IaC deployment or provisioning.

Public provider references consulted:
[authentication modes and historical availability](https://learn.microsoft.com/sql/connect/ado-net/sql/azure-active-directory-authentication?view=sql-server-ver17)
and [contained-user configuration](https://learn.microsoft.com/azure/azure-sql/database/authentication-aad-configure?view=azuresql#create-microsoft-entra-principals-in-sql).
The current driver's installation examples are not instructions to upgrade this
pinned application; the installed 2.1.4 API documentation was checked separately.

Planning writes only this new plan, its task/schema metadata and nonsecret
execution-scope artifact. No application/infra/provider code, original status,
cloud/SQL resource, package or deployed setting was changed. No build/restore,
startup, live query, role grant, deployment, commit, push or executor was run.
Markdown preview is unavailable in this host and was skipped.
