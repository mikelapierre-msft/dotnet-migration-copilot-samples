# Modernization Plan: Catalyst demo checkpoint

**Project:** ContosoUniversity  
**Language:** `dotnet`  
**Status:** PLAN ONLY — awaiting review; execution is not authorized.  
**Workspace:** `C:\Users\milapier\source\repos\catalyst-demo\work\contoso\ContosoUniversity`  
**Contract:** [catalyst-demo.md](../playbook/catalyst-demo.md)  
**Executable task definitions:** [.metadata/tasks.json](.metadata/tasks.json)

## Technical Framework

- C#, classic ASP.NET MVC 5.2.9, non-SDK-style web project.
- `ContosoUniversity.csproj` targets **.NET Framework 4.8 (`v4.8`)**.
  Existing `packages.config` entries say `net482`; this is not permission to
  retarget the application or normalize unrelated package entries.
- Windows MSBuild with Visual Studio Web build tools and the .NET Framework
  4.8 targeting pack; future restore must support `packages.config`.
- EF **Core 3.1.32**, not EF6; Microsoft.Data.SqlClient 2.1.4 and existing
  SNI dependencies. All existing SQL providers, schema and configuration stay.
- `DefaultConnection` currently uses integrated-security **LocalDB**.
- Hosting target remains **Windows App Service**, without containers.

## Overview

Produce exactly three checkpoint changes after a separate review and explicit
code-execution approval:

- Move teaching-material file operations from local disk to private Blob
  Storage, retaining the existing course experience and metadata.
- Replace MSMQ with Azure Service Bus for both notification sending and
  receiving, retaining the payload and polling UI.
- Add a managed-identity Key Vault demonstration for the deliberately
  non-sensitive **DemoBanner** value.

No new assessment was run. Existing local assessment output was consulted only
as secondary context, not accepted as a verified native assessment receipt or
used to select additional categories. Detailed implementation requirements and
focused acceptance checks are in `tasks.json`, not a second task breakdown here.

## Migration Impact Summary

`CU` means ContosoUniversity; `MI` means system-assigned managed identity.

| App | Original | Target | Auth | Boundary |
|---|---|---|---|---|
| CU | Teaching files | Private Blob | MI | Course UI retained |
| CU | MSMQ send/receive | Service Bus queue | MI | Polling retained |
| CU | No banner secret | Key Vault DemoBanner | MI | Added demo only |

## Constraints and approval boundary

The explicit request and checkpoint portion of the playbook define the scope:

- Exactly three `transform` tasks, in order: Blob, Service Bus, DemoBanner.
  They are chained because they share project/package/configuration files and
  credential plumbing. A dependency is not authorization to execute.
- **This run writes only this plan and its planning metadata.** Do not modify
  source, manifests, runtime configuration, tests or infrastructure in this run.
- Do not provision, create or update Azure resources, configure RBAC, deploy,
  commit, push, create a PR or invoke an executor. Resource and RBAC content below
  is a design prerequisite, **not an action list to run now**.
- Preserve .NET Framework 4.8, MVC 5, the classic project and Windows App Service.
  No SDK-style conversion, modern .NET upgrade, Linux, containers, AKS or ACA.
- Preserve SQL code, schema, data model, provider packages and connection
  configuration. In particular, leave `Global.asax.cs`, `Data/`, the
  `DefaultConnection` entry, SQL-related binding redirects and provider/SNI
  references unchanged. No EF migrations or startup/schema changes.
- Preserve the `Course.TeachingMaterialImagePath` property, its 255-character
  limit and normal course CRUD persistence. No bulk SQL rewrites to migrate
  file references. `Models/Notification.cs` remains the payload contract;
  do not introduce a notification database, outbox or read-tracking schema.
- Only SDK-required package, configuration, identity and focused validation
  changes supporting these three goals may be planned for later code execution.
  Do not remediate unrelated packages, logging, authentication or static assets.
- Resource provisioning, IAM changes, deployment and version-control actions
  remain outside these tasks even after code-execution approval; each requires
  a separate user authorization. The playbook's reviewable-commit guidance is
  not permission to commit in this request.
- No applicable bias-patch file or recursive rulebook folder was found at the
  launch or repository root. Retained patch IDs: **none**.
- No extra security, upgrade, infrastructure, deployment, baseline or standalone
  integration-test task is added. Focused checks belong to the three requested
  changes; no new application-wide testing or remediation program is implied.

## Source-grounding and bounded impact

| Evidence inspected | Planning consequence |
|---|---|
| `Controllers/CoursesController.cs`, Create/Edit/DeleteConfirmed | Replace `MapPath`, directory creation, `SaveAs`, file deletion; retain image rules and CRUD. |
| `Models/Course.cs`; `Views/Courses/{Create,Edit,Details,Index}.cshtml` | Keep metadata and optional uploads; private images must be served through the app, not direct anonymous URLs. |
| `Services/NotificationService.cs` | Replace MSMQ construction, creation/permissions, send and destructive receive. Existing send exceptions are swallowed. |
| `Controllers/BaseController.cs` | Another swallowed-send catch must not hide Service Bus failures; preserve post-commit CRUD semantics. |
| `Controllers/NotificationsController.cs`; `Scripts/notifications.js` | Preserve `/Notifications/GetNotifications`, response shape, maximum ten messages per poll, five-second polling and existing toast behavior. |
| Student, Course, Instructor and Department controller notification call sites | Preserve CREATE/UPDATE/DELETE notification coverage, including async propagation if needed. |
| `Controllers/HomeController.cs`, `Views/Home/Index.cshtml` | Add a visible, Razor-encoded DemoBanner on the existing home page without a new feature area. |
| `Web.config`, `packages.config`, `ContosoUniversity.csproj` | Preserve classic configuration and SQL; add only compatible Azure SDK dependencies and non-secret settings later. |
| `Global.asax.cs`, `Data/SchoolContextFactory.cs`, `Data/DbInitializer.cs` | Both SQL connection paths were inspected and remain unchanged; startup calls `EnsureCreated` and seed logic. Do not start the app during planning. |

Existing report inspected:
`../assessment/reports-20261126204723/repos/contoso-university/report.json`
and its `report.md`. `Local.0003` and `Queue.0003` corroborate the first two
changes. Broader runtime, SQL, Windows-authentication, CDN and other
recommendations are excluded. `Security.0002` is **not** evidence of a SQL
password; no pre-existing DemoBanner or Key Vault use was found in the scoped
source. This plan does not claim a CVE assessment or clean dependency scan.

## Shared configuration and identity design

Read exact keys through `ConfigurationManager.AppSettings`; keep
`ConfigurationManager.ConnectionStrings["DefaultConnection"]` untouched.
This table defines the later application contract, not settings written now.

| Setting | Required interpretation |
|---|---|
| `StorageServiceUri` | HTTPS Blob service URI; not a key, SAS or connection string. |
| `StorageContainerName` | Existing stage-specific private teaching-materials container. |
| `ServiceBusFullyQualifiedNamespace` | Namespace hostname only, without scheme or connection string. |
| `ServiceBusQueueName` | Existing stage-specific notification queue. |
| `KeyVaultUri` | HTTPS Key Vault URI. |
| `DemoBannerSecretName` | Exactly `DemoBanner`; intentionally non-sensitive demonstration. |
| `DemoStage` | Explicit `live` or `golden`; no cross-stage fallback. |

`APPLICATIONINSIGHTS_CONNECTION_STRING` remains untouched. `DemoStage` validates
the chosen stage; it must not guess resource names or create resources. Missing
or malformed settings produce an actionable feature error, not credential or
resource fallback. Endpoint/name values are environment prerequisites, not
unresolved migration-target choices; none are invented or needed to review this
plan.

In Azure, use the app's **system-assigned `ManagedIdentityCredential`**. For
local development explicitly select **`AzureCliCredential`**, using the
operator's isolated `AZURE_CONFIG_DIR` and selected tenant/subscription. Do not
change the active CLI account or isolation settings. Choose the environment
explicitly through a small shared credential seam, not a discovery chain that
can silently select another identity. Do not use storage keys, SAS, Service Bus
connection strings, SQL passwords or client secrets. Do not store credentials
or subscription/resource IDs in planning artifacts.

### Package compatibility gate for later execution

The bounded SDK families are `Azure.Storage.Blobs`, `Azure.Messaging.ServiceBus`,
`Azure.Security.KeyVault.Secrets` and shared `Azure.Identity`/`Azure.Core`.
Select and pin a mutually compatible stable package set with usable .NET
Framework 4.8 / .NET Standard 2.0 assets, using `packages.config` and classic
project references. These names are a design choice, **not a claim that any
specific versions have been restored, built or audited**.

Inspect required MSAL, async-interface, System.Memory and related transitives
against the existing package graph. Only changes directly required by these
SDKs are eligible. Do not upgrade EF Core, SqlClient or SNI or alter SQL-related
binding redirects. If compatibility requires one of those prohibited changes,
stop and report the conflict rather than expanding scope or downgrading to
unsupported credential handling. Preserve actual Windows build and
packages.config-capable dependency-check output after a separately approved
implementation; never infer a clean scan from `dotnet list package`.

### Resource and RBAC prerequisites — documentation only

The app and a separately authorized local operator need equivalent least-
privilege data access for the specific chosen stage:

| Existing target | Data-plane role design | Scope |
|---|---|---|
| Private Blob container | Storage Blob Data Contributor | That container only |
| Notification queue | Azure Service Bus Data Sender and Data Receiver | That queue only |
| Key Vault DemoBanner | Key Vault Secrets User | DemoBanner secret only |

The Key Vault design assumes an existing RBAC-enabled vault; if an operator's
vault policy does not allow secret-scoped assignments, obtain approval for the
least-privilege alternative before live validation. Do not silently broaden
scope or change the vault permission model. The app does not set secret values.
No Owner, Contributor, data-owner, role-management, SQL-role, or secret-write
permissions are required. Validate access to existing targets and report
missing prerequisites; do not create containers, queues, vaults, secrets,
identities or assignments at runtime. Network reachability is an external
prerequisite, not a networking deployment task.

## File-reference and message-delivery boundaries

- Keep the existing logical metadata form
  `~/Uploads/TeachingMaterials/<safe-unique-file-name>` for existing and new
  course files. Resolve only that known prefix to a validated blob key; do not
  turn arbitrary posted paths or URLs into object names. A course-ID-based MVC
  image/download endpoint uses the server-loaded course reference and current
  application access policy, streams from private Blob Storage and preserves
  inline image rendering. No public container, browser credential, SAS or new
  application-authentication migration.
- Use the same deterministic mapping for any pre-existing file inventory;
  later, separately approved copying can preserve references without SQL
  updates. Only `.gitkeep` was present under `Uploads/TeachingMaterials` on
  inspection. The project still references a missing sample JPG: report it,
  do not fabricate bytes, a successful copy or SQL cleanup. Live data was
  not queried. Do not remove legacy assets until any real-file inventory and
  copy are verified under separate authorization.
- Retain the five allowed image extensions and current 5 MiB limit, enforce
  the limit while streaming, reject invalid/path-traversal names and retain the
  old object/reference if replacement upload or database save fails. Document
  compensating cleanup rather than promising cross-service SQL/Blob atomicity.
- Use bounded, request-driven Service Bus **PeekLock** receives, not
  ReceiveAndDelete or an unowned web-process background listener. Successful
  processing means payload validation and successful preparation/serialization
  for the existing polling response before completion. Abandon transient
  processing failures; dead-letter malformed payloads with a safe reason.
  A timeout is an empty poll, not a transport error.
- This preserves the existing queue-consumer UI semantics; it does not promise
  broadcast to every browser or durable delivery after HTTP disconnect.
  Lock-loss/redelivery and possible duplicate toasts must be tested/documented.
  No exactly-once claim or new persistent acknowledgment store.
- An entity save already succeeds before its notification is sent. Show a
  visible non-sensitive warning and log send failures without implying that
  SQL rolled back, prompting duplicate saves or silently hiding the failure.
  No transactional outbox or SQL changes.

## Validation and review gates

**Performed during planning:** read-only source/report inspection, schema
compatibility probe, plan/task consistency and three-task dependency review.
Persisted JSON passed the local compatibility schema and the full installed
schema with only its composition defect corrected **in memory**. Checks passed
for exactly three sequential transforms, `dotnet` routing, supported skill names,
approval boundaries, planning-artifact allowlist and resolvable local links.
All **107 pre-existing workspace files were byte-identical** before and after
artifact creation. Their aggregate content fingerprint, excluding this new plan
folder, was
`fe3bdc1fd320dc068dc031d6d35b3361b58d3be8321a7208bb2400d4a1e4934b`.
Git showed no tracked application changes; the pre-existing untracked playbook
and report artifacts were preserved. These are artifact checks, not application,
build, dependency-audit or Azure tests. No such runtime checks were run.

The installed skill's `tasks-schema.json` has incompatible
`additionalProperties: false` declarations inside both sides of task `allOf`:
base fields are rejected by the transform branch and transform fields by the
base. A minimal in-memory transform probe failed `Test-Json` for that reason.
Required planning metadata [.metadata/tasks.schema.json](.metadata/tasks.schema.json)
flattens the supported transform fields, closes unknown properties and limits
this plan to three transforms. It adds no executor fields or task types and
does not modify the installed schema. Validate the tasks against this local
compatibility projection; **do not claim a literal upstream-schema pass**.
An executor that hardcodes the defective upstream validator remains blocked
until its schema composition is corrected outside this request.

**Later, only after explicit code/test authorization:** each task includes
focused mocked tests for its new integration behavior, Windows MSBuild checks,
and review of only its supporting package/configuration diff. Capture real
outputs. Do not use `dotnet publish`. A restore/build or test run is not part
of this planning phase. A default build must not publish or deploy.

**Later live-service validation requires separate permission**, existing targets,
least-privilege identity access and an appropriate test environment. Cover
private upload/read/replacement/delete, Service Bus send/receive/settlement,
and actual DemoBanner retrieval. Do not execute live writes as a planning
check. Do not provision missing resources to make tests pass. An HTTP 200,
mocked result or successful compilation does not prove a live migration.

## Material blockers and limitations

- LocalDB remains unchanged by explicit instruction. As the playbook states,
  this checkpoint is **not expected to run on Entra-only Azure targets**.
  Windows App Service is preserved as the target, not claimed deployable or
  ready. SQL migration is a later, separately scoped effort.
- Startup calls `DbInitializer.Initialize`, which calls `EnsureCreated` and
  can seed data. No `EnsureDeleted`/database-drop call was found in the inspected
  startup/initializer path. Do not start the app or run startup-backed tests
  against a real database in this request. Any future full-app test needs a
  separately approved isolated database with no valuable data and permission
  for its existing initialization behavior; do not change SQL to unblock it.
- Existing Windows authentication/configuration may constrain future App
  Service end-to-end testing; no authentication migration is included.
- Cloud endpoints, existing resources, permissions, actual file inventory,
  coherent SDK versions and successful build/test evidence have not been
  verified. They gate later implementation/live validation, not plan review.
- The missing sample JPG and installed schema defect above are recorded,
  not silently repaired or treated as successful validation.

## Review handoff

Review the three task requirements, unchanged SQL/runtime/hosting boundaries,
private-file mapping, notification settlement/error policy and DemoBanner-only
access before approving any implementation. All tasks remain unexecuted.
Preview is skipped because no Markdown-preview tool is available in this host.
**Stop here for plan review. No execution, resource action or version-control
action follows creation of these artifacts.**
