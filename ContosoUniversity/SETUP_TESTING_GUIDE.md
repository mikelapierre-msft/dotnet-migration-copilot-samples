# Notification setup and testing

Use the [notification contract](NOTIFICATION_SYSTEM_README.md) for Service Bus
settings, explicit credentials and queue-scoped roles. Targets must already exist;
application code does not provision them.

## Offline validation (no app startup, SQL, tokens or live queue)

Build the classic project with Windows MSBuild/Web tools and the4.8 targeting pack:

```powershell
& 'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\MSBuild\Current\Bin\MSBuild.exe' ContosoUniversity.sln /t:Rebuild /p:Configuration=Release /p:BuildProjectReferences=false /v:minimal /nologo
& .\Validation\Task002\Run-Checks.ps1
& .\Validation\Task002\Verify-Differential.ps1
& .\Validation\Task002\Run-Regressions.ps1
```

See `Validation/Task002/README.md` for baseline capture and evidence destinations.
These mocks do not establish live-service/security readiness. Dependency metadata
and assembly differentials explicitly retain inherited SQL/EF gaps.

## Separately authorized live verification only (not performed by this task)

Do not press F5 or start IIS as an offline check: existing SQL startup calls
EnsureCreated and may seed. Require explicit permission, safe isolated SQL/data,
pre-existing stage-specific queue, least-privilege identity and network access.
Never create resources or broaden roles to make a check pass.

When that permission/environment exists, verify all12 entity/operation sends,
display-name/no-display-name text, user/defaults and subject/payload; poll and
inspect actual PeekLock settlement/dead-letter/abandon behavior; verify empty
polls, auth/config/transport errors, lock expiry/redelivery, concurrent browsers,
disconnect/duplicate behavior, and post-save send-failure warnings without saving
twice. An HTTP200 alone is insufficient. Keep polling at5 seconds, max10 per
request,5 visible toasts and60-second dismissal. `MarkAsRead` is not persistent.

## Troubleshooting without credential leakage

- Check `ServiceBusFullyQualifiedNamespace` (hostname), `ServiceBusQueueName`,
  `DemoStage` and explicit `AzureCredentialMode`.
- App Service uses system-assigned MI. Local CLI requires isolated absolute
  `AZURE_CONFIG_DIR` and the operator-selected account; no fallback or account change.
- Check queue-scoped Data Sender/Data Receiver and reachability through approved
  operator processes, not resource/RBAC changes in application code.
- `success:false` is actionable; empty `success:true` is not an auth failure.
- Lock/settlement uncertainty permits duplicate toasts; do not imply exactly once.
- A send warning means SQL was saved; **do not repeat the save**.
- Trace diagnostics exclude payloads, endpoints, credentials and exception internals.
