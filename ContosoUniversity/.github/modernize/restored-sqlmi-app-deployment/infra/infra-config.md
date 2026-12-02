# Nonsecret execution scope — restored SQL MI application deployment

This is planning context, **not provisioned/verified output**. It lives inside
the new plan folder; the application's actual `infra/` files are unchanged.
No credential, token, connection string or secret value belongs here.

## Already supplied by the user

- Subscription: `cbc6ae87-6c2e-47ce-8809-5c90c22f0ff2`.
- Existing resource group: `rg-catalyst-demo-mod`.
- Root resource-group deployment: `contoso-infra`.
- Previous nested SQL MI deployment hint: `sqlmi-live-c4rhbhclrcezu`.
  This is not a verified current app/MI resource identifier.
- User status: base infrastructure deployed; database restored and ready.
- Windows App Service, .NET Framework 4.8, existing system-assigned app identity.
- Existing project workspace:
  `C:\Users\milapier\source\repos\catalyst-demo\work\contoso\ContosoUniversity`.
- Repository root:
  `C:\Users\milapier\source\repos\catalyst-demo\work\contoso`.

## Unresolved execution inputs

- `AzureConfigDirectory`: the same previously authorized absolute, existing,
  pre-authenticated isolated directory. Process/User/Machine `AZURE_CONFIG_DIR`
  were unset during planning. No default-account discovery was attempted.
- `RestoredDatabaseName`: derive from intended effective configuration/approved
  restore evidence and scoped database metadata; obtain a nonsecret answer only
  if these do not identify exactly one intended database. The source LocalDB
  catalog name is not an authoritative restored-database selection.
- Existing Entra SQL-admin session and private-network runner access for the
  principal bootstrap. Do not request passwords/tokens or grant new admin access.

## Derive automatically inside this exact scope

Use read-only outputs of the existing root deployment, without a new deployment
or ARM template reapplication. Read only:

- `appId`, `resolvedAppName`, `appUrl`.
- `sqlManagedInstance.id`, `.fqdn`, `.port`, `.vnetId`, `.miSubnetId`,
  `.appSubnetId`, `.nsgId`, `.routeTableId`.
- `containerId`, `queueId`, `bannerScope`.
- The eight nonsecret owned feature/identity/stage keys from `appSettings`:
  `StorageServiceUri`, `StorageContainerName`,
  `ServiceBusFullyQualifiedNamespace`, `ServiceBusQueueName`, `KeyVaultUri`,
  `DemoBannerSecretName`, `DemoStage`, `AzureCredentialMode`.

Cross-check these with the selected actual app/MI resource and nonsecret effective
settings. If root outputs lack MI fields, inspect the already named nested
deployment's `connectionTarget`/`appSubnetId` outputs and cross-check ownership.
Do not invent deterministic suffixes, change naming inputs or scan other RGs.
The Bicep creates a root site, not a slot. Confirm the actual app resource path;
do not guess a slot. `live` remains provisional until authoritative confirmation.

Derive the existing app's principal object ID/tenant, actual hostname, Windows
stack, VNet integration and selected MI's private FQDN/port and database metadata.
Persist future verified nonsecret bindings here or in the new run's evidence
only after discovery; never mark these unresolved fields as observed values.

## Conditional smoke prerequisite

Live queue receive requires proven exclusive use of the already selected queue,
or an already approved, existing isolated queue and access. No such isolation
was established during planning. Empty peek/correlation filtering is inadequate
for the current unfiltered application receive path. If unavailable, block that
specific check before send/receive rather than create a queue or settle messages.

## Access boundaries

No Azure command was run in planning. During execution, inherit only the
explicitly confirmed isolated directory; pin the supplied subscription on
every scoped operation. No login, account switch, default/shared context,
publish-profile/password lookup, broad settings dump, secret enumeration,
Graph/directory role assignment, new resources or infrastructure reapply.
