using System;
using System.Collections.Generic;
using System.Configuration;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using Azure.Messaging.ServiceBus;

namespace ContosoUniversity.Services
{
    // Narrow SDK boundary; each request operation owns and asynchronously closes its links/client.
    public interface INotificationTransport
    {
        Task SendAsync(ServiceBusMessage message, CancellationToken token);
        Task<IReadOnlyList<ServiceBusReceivedMessage>> ReceiveAsync(CancellationToken token);
        Task CompleteAsync(ServiceBusReceivedMessage message, CancellationToken token);
        Task AbandonAsync(ServiceBusReceivedMessage message, CancellationToken token);
        Task DeadLetterAsync(ServiceBusReceivedMessage message, CancellationToken token);
        Task CloseAsync();
    }

    public sealed class ServiceBusNotificationTransport : INotificationTransport
    {
        private readonly ServiceBusClient client;
        private readonly string queue;
        private ServiceBusSender sender;
        private ServiceBusReceiver receiver;

        public static INotificationTransport Create()
        {
            var configuration = AzureClientConfiguration.FromAppSettings();
            var host = ValidateNamespace(ConfigurationManager.AppSettings["ServiceBusFullyQualifiedNamespace"]);
            var name = ValidateQueue(ConfigurationManager.AppSettings["ServiceBusQueueName"]);
            // Construction obtains no token and opens no network link. No administration client.
            return new ServiceBusNotificationTransport(new ServiceBusClient(host, configuration.CreateCredential(),
                new ServiceBusClientOptions
                {
                    RetryOptions = new ServiceBusRetryOptions
                    {
                        MaxRetries = 1, TryTimeout = TimeSpan.FromSeconds(3),
                        Delay = TimeSpan.FromMilliseconds(200), MaxDelay = TimeSpan.FromSeconds(1)
                    }
                }), name);
        }

        public ServiceBusNotificationTransport(ServiceBusClient client, string queue)
        {
            this.client = client ?? throw new ArgumentNullException(nameof(client));
            this.queue = ValidateQueue(queue);
        }

        public static string ValidateNamespace(string host)
        {
            if (string.IsNullOrWhiteSpace(host) || host.Length > 253 ||
                Uri.CheckHostName(host) != UriHostNameType.Dns || !host.Contains(".") ||
                !Regex.IsMatch(host, @"\A[a-zA-Z0-9](?:[a-zA-Z0-9.-]*[a-zA-Z0-9])\z") ||
                host.Contains("..") || host.Contains(".-") || host.Contains("-."))
                throw new NotificationException("Configure ServiceBusFullyQualifiedNamespace as the namespace hostname only (no scheme, path, credentials or connection string).");
            return host;
        }

        public static string ValidateQueue(string name)
        {
            if (string.IsNullOrWhiteSpace(name) || name.Length > 260 ||
                !Regex.IsMatch(name, @"\A[a-zA-Z0-9](?:[a-zA-Z0-9._/-]*[a-zA-Z0-9])?\z") ||
                name.Contains("..") || name.Contains("//"))
                throw new NotificationException("Configure ServiceBusQueueName as the existing stage-specific queue name, without credentials or traversal.");
            return name;
        }

        public Task SendAsync(ServiceBusMessage message, CancellationToken token)
        {
            token.ThrowIfCancellationRequested();
            if (sender == null) sender = client.CreateSender(queue);
            return sender.SendMessageAsync(message, token);
        }

        public Task<IReadOnlyList<ServiceBusReceivedMessage>> ReceiveAsync(CancellationToken token)
        {
            token.ThrowIfCancellationRequested();
            if (receiver == null)
                receiver = client.CreateReceiver(queue, new ServiceBusReceiverOptions
                {
                    ReceiveMode = ServiceBusReceiveMode.PeekLock, PrefetchCount = 0
                });
            return receiver.ReceiveMessagesAsync(10, TimeSpan.FromSeconds(1), token);
        }

        public Task CompleteAsync(ServiceBusReceivedMessage message, CancellationToken token)
            => receiver.CompleteMessageAsync(message, token);
        public Task AbandonAsync(ServiceBusReceivedMessage message, CancellationToken token)
            => receiver.AbandonMessageAsync(message, cancellationToken: token);
        public Task DeadLetterAsync(ServiceBusReceivedMessage message, CancellationToken token)
            => receiver.DeadLetterMessageAsync(message, "InvalidNotification", "Notification payload failed validation.", token);

        public async Task CloseAsync()
        {
            // Attempt every close even when one link fails. Never mask a confirmed send/settlement.
            try { if (receiver != null) await receiver.DisposeAsync().ConfigureAwait(false); }
            catch (Exception ex) { NotificationService.Diagnose("receiver-close", ex); }
            try { if (sender != null) await sender.DisposeAsync().ConfigureAwait(false); }
            catch (Exception ex) { NotificationService.Diagnose("sender-close", ex); }
            try { await client.DisposeAsync().ConfigureAwait(false); }
            catch (Exception ex) { NotificationService.Diagnose("client-close", ex); }
        }
    }
}
