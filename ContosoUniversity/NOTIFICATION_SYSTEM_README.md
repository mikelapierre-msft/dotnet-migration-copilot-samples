# Notification system

Notifications use **Azure.Messaging.ServiceBus 7.17.2** on .NET Framework4.8 /
MVC5, with a pre-existing, non-session notification queue. No queue administration
or background listener runs in the web process.

## Configuration and identity

Set exact `ConfigurationManager.AppSettings` keys per environment:

- `ServiceBusFullyQualifiedNamespace`: hostname only, not URI/connection string.
- `ServiceBusQueueName`: existing stage-specific queue.
- `DemoStage`: explicitly `live` or `golden`; no stage/resource-name fallback.
- `AzureCredentialMode`: `ManagedIdentity` for system-assigned identity in Azure;
  explicitly `AzureCli` locally, with an absolute isolated `AZURE_CONFIG_DIR` and
  the operator's selected tenant/subscription. The shared
  `AzureClientConfiguration` seam never changes CLI state or tries other identities.

The identity and any separately approved local operator need **Azure Service Bus
Data Sender** and **Data Receiver**, scoped to that queue only. This code does not
assign roles or create resources. Never supply keys, SAS, client secrets or Service
Bus connection strings. Missing/invalid settings fail this feature safely.

## Preserved behavior

All Student/Course/Instructor/Department CREATE/UPDATE/DELETE actions notify after
the existing SQL save. Both helper overloads remain (async): with and without a
display name. Message text and default `System` user remain unchanged. The payload
is still `Models/Notification`: Id, EntityType, EntityId, Operation, Message,
CreatedAt, CreatedBy, IsRead, ReadAt. The former queue label is now the subject.
Send JSON retains Newtonsoft ISO local dates; the polling response retains MVC5
JavaScriptSerializer `/Date(milliseconds)/` dates and PascalCase fields.

`/Notifications/GetNotifications` preserves `{success,notifications,count}` and
at most10 notifications per request. Polling remains every5 seconds, up to5 visible
toasts with the existing60-second dismiss and unchanged dashboard navigation.
Existing access policy is unchanged; this migration adds no admin-role checks.
`MarkAsRead` remains a no-op, not a durable acknowledgment/read store.

## Receiving, failure and lifecycle

A request receives one batch in **PeekLock**, no prefetch, at most10 messages,
one-second empty-queue wait and an8-second linked request/disconnect budget.
An empty receive is successful with zero notifications. Configuration, auth,
transport, cancellation and settlement failures are not disguised as empty success;
the endpoint returns `success:false` with a safe actionable message.

Payload fields/types, required values, lengths, dates and operation are validated.
Malformed messages are dead-lettered with reason `InvalidNotification` and a fixed
safe description (never payload/exception contents). All valid notifications are
serialized into the polling response before any completion. Transient processing
or serialization failure abandons unsettled messages with an independent2-second
cleanup budget. Lock loss or uncertain settlement fails the poll; successful
completions are not retried, other locks are best-effort abandoned or expire.

Browsers/processes **compete**, not broadcast. Redelivery and duplicate toasts
are possible. A prepared response is not a browser receipt; completion followed by
HTTP disconnect can lose delivery to that browser. There is no exactly-once claim,
SQL outbox or new schema. Existing queue dead-letter/max-delivery policy remains
an operator prerequisite; inspect malformed/dead-lettered messages only through
separately authorized operational procedures.

Each operation owns a client and lazily reused sender/receiver links, then closes
receiver/sender/client asynchronously in `finally`. There is no sync-over-async,
unowned processor or application-shutdown hook. Construction/disposal without
operations acquires no token. Cleanup failures are diagnosed without reporting a
confirmed send as failed. Diagnostics contain only fixed operation/error categories.

SQL is already committed before notification send. Both service and base helper
diagnose failure; BaseController shows a Razor-encoded warning via TempData:
**changes were saved, notification delivery could not be confirmed, do not repeat
the save**. No SQL rollback or silent swallowing is implied.

## Validation and operational limits

See `Validation/Task002/README.md` and the task002 execution summary. Offline checks
never start this app: unchanged startup can EnsureCreated/seed SQL. Live queue,
browser delivery, identity access and Azure readiness require separate permission,
pre-existing resources and a safe SQL-capable environment. LocalDB is unchanged;
this is not proof of readiness for Entra-only Azure targets.
