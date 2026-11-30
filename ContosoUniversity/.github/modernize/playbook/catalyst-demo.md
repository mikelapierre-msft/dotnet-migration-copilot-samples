# Catalyst demo modernization contract

This playbook applies to Contoso University, not the surrounding demo kit.

## Scope and approvals

Keep ASP.NET MVC 5 on .NET Framework 4.8 and deploy to Windows App Service.
Do not upgrade to modern .NET, containerize, introduce AKS, or provision cloud
resources during a code task. Wave 2 is a separate, optional effort.
Review the generated plan and task list before execution. Use one reviewable
commit per task, with builds and focused tests. Do not execute unrelated tasks.
Never fabricate assessments, CVE results, successful builds or deployment evidence.

The legacy source uses EF Core 3.1 (not EF6). Inspect both Global.asax.cs and
Data/SchoolContextFactory.cs: both create database connections. Update both.
Audit dependencies using a tool that supports packages.config; do not claim a
clean scan from an unsupported dotnet list package invocation.
Remove destructive database initialization if encountered. Never drop a database
or rebuild its schema as part of application startup.

## Application settings contract

Read these exact App Service settings with ConfigurationManager, or explicitly
update the infrastructure and deployment contract together:

| Setting | Meaning |
|---|---|
| DefaultConnection (connection string) | Azure SQL connection with managed identity, TLS and no password |
| StorageServiceUri | Blob service endpoint |
| StorageContainerName | Pre-created, stage-specific private teaching-materials container |
| ServiceBusFullyQualifiedNamespace | Namespace hostname, not a connection string |
| ServiceBusQueueName | Pre-created, stage-specific notification queue |
| KeyVaultUri | Vault URI |
| DemoBannerSecretName | DemoBanner; deliberately non-sensitive demonstration value |
| DemoStage | live or golden |
| APPLICATIONINSIGHTS_CONNECTION_STRING | Telemetry routing, not database credentials |

Use the app's system-assigned ManagedIdentityCredential in Azure. For local
development use an explicitly selected CLI-backed credential respecting the
isolated Azure configuration. Never fall back to storage keys, SAS tokens,
Service Bus connection strings, SQL passwords or client secrets.

## Checkpoint tasks (before the presentation)

1. Replace local teaching-material uploads/downloads with Azure Blob Storage.
   Preserve the existing course UI, metadata and download behavior. Use unique,
   path-safe blob names, stream files, validate size, and never expose an anonymous
   container. Do not create the container at startup; RBAC is container-scoped.
2. Replace MSMQ with Azure.Messaging.ServiceBus. Preserve sending AND receiving
   notifications; retain the notification payload and UI behavior. Complete
   messages only after successful processing. Do not silently hide send failures.
   Do not create queues at runtime; they are pre-provisioned and queue-scoped.
3. Demonstrate Key Vault access using the non-sensitive DemoBanner value and
   managed identity. This is an added demonstration: the pinned upstream sample
   does not contain a SQL password. Do not invent a pre-existing secrets finding.

Leave SQL migration out of the checkpoint. A checkpoint that still uses
LocalDB/on-prem SQL is not expected to run on the Entra-only Azure targets.

## Final SQL task (live or golden)

Migrate SQL Server connectivity to Azure SQL with system-assigned managed identity.
Inspect and upgrade the SqlClient/EF provider dependencies as needed within
.NET Framework 4.8 compatibility. Do not simply insert an Authentication keyword
into an old provider that cannot parse it. Preserve student/course CRUD and seeded
data, and ensure the startup initializer and factory use the same authentication.
Do not grant db_owner. The operator temporarily grants db_ddladmin for initial
schema creation and removes it afterward; runtime uses reader/writer permissions.

## Evidence required before a branch becomes a fallback

Build the classic project with Windows MSBuild Web build tools, not dotnet publish.
Run relevant tests and supported dependency/CVE checks. Preserve their real output.
After deployment, verify students CRUD, private file upload/download, Service Bus
send/receive, and Key Vault banner retrieval. An HTTP 200 alone is insufficient.
Do not label demo/golden "ready" until all these checks pass.
