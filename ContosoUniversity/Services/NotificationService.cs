using System;
using System.Collections.Generic;
using System.ComponentModel.DataAnnotations;
using System.Diagnostics;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using Azure.Identity;
using Azure.Messaging.ServiceBus;
using ContosoUniversity.Models;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;

namespace ContosoUniversity.Services
{
    public sealed class NotificationException : Exception
    {
        public NotificationException(string safeMessage) : base(safeMessage) { }
    }

    public class NotificationService
    {
        public const string SendWarning = "Your changes were saved, but notification delivery could not be confirmed. Do not repeat the save. Contact support if notifications remain unavailable.";
        private readonly Func<INotificationTransport> createTransport;

        public NotificationService() : this(ServiceBusNotificationTransport.Create) { }
        public NotificationService(Func<INotificationTransport> createTransport)
        {
            this.createTransport = createTransport ?? throw new ArgumentNullException(nameof(createTransport));
        }

        public Task SendNotificationAsync(string entityType, string entityId, EntityOperation operation,
            string userName = null, CancellationToken cancellationToken = default(CancellationToken))
            => SendNotificationAsync(entityType, entityId, null, operation, userName, cancellationToken);

        public async Task SendNotificationAsync(string entityType, string entityId, string entityDisplayName,
            EntityOperation operation, string userName = null, CancellationToken cancellationToken = default(CancellationToken))
        {
            INotificationTransport transport = null;
            try
            {
                cancellationToken.ThrowIfCancellationRequested();
                var notification = new Notification
                {
                    EntityType = entityType, EntityId = entityId, Operation = operation.ToString(),
                    Message = GenerateMessage(entityType, entityId, entityDisplayName, operation),
                    CreatedAt = DateTime.Now, CreatedBy = userName ?? "System", IsRead = false
                };
                var message = new ServiceBusMessage(JsonConvert.SerializeObject(notification))
                {
                    Subject = $"{entityType} {operation}", ContentType = "application/json"
                };
                transport = createTransport();
                await transport.SendAsync(message, cancellationToken).ConfigureAwait(false);
            }
            catch (OperationCanceledException ex) { Diagnose("send-cancelled", ex); throw; }
            catch (Exception ex)
            {
                Diagnose("send", ex);
                throw new NotificationException(SendWarning + " " + SafeFailure(ex));
            }
            finally { await CloseAsync(transport).ConfigureAwait(false); }
        }

        // The serialized response is prepared ONCE before any valid message is completed.
        // Completion confirms server processing, not browser delivery; competing polls can see duplicates.
        public async Task<string> ReceivePollingResponseAsync(CancellationToken token,
            Func<List<Notification>, string> prepareResponse = null)
        {
            INotificationTransport transport = null;
            var pending = new List<ServiceBusReceivedMessage>();
            try
            {
                token.ThrowIfCancellationRequested();
                transport = createTransport();
                var batch = await transport.ReceiveAsync(token).ConfigureAwait(false);
                pending.AddRange(batch);
                if (batch.Count > 10) throw new InvalidOperationException("Receive bound exceeded.");
                var notifications = new List<Notification>();
                foreach (var message in batch)
                {
                    token.ThrowIfCancellationRequested();
                    Notification notification;
                    if (!TryRead(message, out notification))
                    {
                        await transport.DeadLetterAsync(message, token).ConfigureAwait(false);
                        pending.Remove(message);
                    }
                    else notifications.Add(notification);
                }
                var response = (prepareResponse ?? SerializePollingResponse)(notifications);
                if (response == null) throw new InvalidOperationException("Response was not prepared.");
                token.ThrowIfCancellationRequested();
                foreach (var message in pending.ToArray())
                {
                    await transport.CompleteAsync(message, token).ConfigureAwait(false);
                    pending.Remove(message);
                }
                return response;
            }
            catch (Exception ex)
            {
                // Independent bounded cleanup, even after request cancellation. If a lock was lost
                // or completion outcome is uncertain, abandon may also fail; lock expiry redelivers.
                if (transport != null)
                    using (var cleanup = new CancellationTokenSource(TimeSpan.FromSeconds(2)))
                        foreach (var message in pending)
                            try { await transport.AbandonAsync(message, cleanup.Token).ConfigureAwait(false); }
                            catch (Exception release) { Diagnose("abandon", release); }
                Diagnose("receive", ex);
                if (ex is OperationCanceledException) throw;
                throw new NotificationException(SafeFailure(ex));
            }
            finally { await CloseAsync(transport).ConfigureAwait(false); }
        }

        public static string SerializePollingResponse(List<Notification> notifications)
        {
            // Same serializer and defaults as MVC5 JsonResult: PascalCase fields and /Date(ms)/.
            return new JavaScriptSerializer().Serialize(new
            {
                success = true, notifications, count = notifications.Count
            });
        }

        private static bool TryRead(ServiceBusReceivedMessage message, out Notification notification)
        {
            notification = null;
            try
            {
                // Explicit required fields prevent missing/default values from being acknowledged.
                var json = JObject.Parse(message.Body.ToString(),
                    new JsonLoadSettings { DuplicatePropertyNameHandling = DuplicatePropertyNameHandling.Error });
                string[] fields = { "Id", "EntityType", "EntityId", "Operation", "Message", "CreatedAt", "CreatedBy", "IsRead", "ReadAt" };
                if (fields.Any(f => json.Property(f, StringComparison.Ordinal) == null) ||
                    json["Id"].Type != JTokenType.Integer || json["IsRead"].Type != JTokenType.Boolean ||
                    json["CreatedAt"].Type != JTokenType.Date ||
                    (json["ReadAt"].Type != JTokenType.Null && json["ReadAt"].Type != JTokenType.Date) ||
                    new[] { "EntityType", "EntityId", "Operation", "Message" }.Any(f => json[f].Type != JTokenType.String) ||
                    (json["CreatedBy"].Type != JTokenType.Null && json["CreatedBy"].Type != JTokenType.String))
                    return false;
                notification = json.ToObject<Notification>();
                return Validator.TryValidateObject(notification, new ValidationContext(notification), null, true) &&
                    notification.CreatedAt != default(DateTime) &&
                    new[] { "CREATE", "UPDATE", "DELETE" }.Contains(notification.Operation);
            }
            catch (JsonException) { return false; }
            catch (ArgumentException) { return false; }
        }

        public void MarkAsRead(int notificationId) { /* Existing no-op: no durable read tracking. */ }

        private static async Task CloseAsync(INotificationTransport transport)
        {
            if (transport == null) return;
            try { await transport.CloseAsync().ConfigureAwait(false); }
            catch (Exception ex) { Diagnose("close", ex); }
        }

        public static void Diagnose(string operation, Exception error)
        {
            // No payloads, endpoints, identities, tokens, exception messages or stack traces.
            Trace.TraceWarning("Notification {0} failed ({1}).", operation,
                error is ServiceBusException bus ? bus.Reason.ToString() : error.GetType().Name);
        }

        public static string SafeFailure(Exception error)
        {
            if (error is NotificationException safe) return safe.Message;
            if (error is TeachingMaterialException)
                return "Check DemoStage and the explicit AzureCredentialMode configuration (AzureCli requires isolated AZURE_CONFIG_DIR; App Service requires ManagedIdentity).";
            if (error is AuthenticationFailedException || error is UnauthorizedAccessException)
                return "Notification authentication/authorization failed. Check the selected identity and queue-scoped Data Sender/Data Receiver access.";
            if (error is ServiceBusException bus)
            {
                if (bus.Reason == ServiceBusFailureReason.MessageLockLost)
                    return "Notification lock expired or was lost. Poll again; duplicates are possible.";
                if (bus.Reason == ServiceBusFailureReason.MessagingEntityNotFound)
                    return "Notification queue was not found. Check ServiceBusFullyQualifiedNamespace and ServiceBusQueueName; the queue must already exist.";
                return "Notification transport or settlement failed. Check queue access and connectivity, then poll again; duplicates are possible.";
            }
            return "Notification processing is unavailable. Contact support and poll again; duplicates are possible.";
        }

        private static string GenerateMessage(string entityType, string entityId, string entityDisplayName, EntityOperation operation)
        {
            var displayText = !string.IsNullOrWhiteSpace(entityDisplayName)
                ? $"{entityType} '{entityDisplayName}'" : $"{entityType} (ID: {entityId})";
            switch (operation)
            {
                case EntityOperation.CREATE: return $"New {displayText} has been created";
                case EntityOperation.UPDATE: return $"{displayText} has been updated";
                case EntityOperation.DELETE: return $"{displayText} has been deleted";
                default: return $"{displayText} operation: {operation}";
            }
        }
    }
}
