using System;
using System.Collections.Specialized;
using System.Configuration;
using System.Threading;
using System.Threading.Tasks;
using Azure;
using Azure.Core;
using Azure.Security.KeyVault.Secrets;

namespace ContosoUniversity.Services
{
    public interface IDemoBannerService
    {
        Task<DemoBannerResult> ReadAsync(CancellationToken cancellationToken);
    }

    public sealed class DemoBannerResult
    {
        public bool Available { get; private set; }
        public string Value { get; private set; }
        public string Status { get; private set; }

        private DemoBannerResult() { }
        public static DemoBannerResult Retrieved(string value)
        {
            return new DemoBannerResult { Available = true, Value = value, Status = "Retrieved from Key Vault" };
        }
        public static DemoBannerResult Unavailable(string status)
        {
            return new DemoBannerResult { Status = status };
        }
    }

    // Added non-sensitive demonstration, not a general secrets/configuration provider.
    // No caching/fallback: an unsuccessful read must never look like successful retrieval.
    public sealed class DemoBannerService : IDemoBannerService
    {
        private readonly NameValueCollection settings;
        private readonly Func<string, string> environment;
        private readonly Func<Uri, TokenCredential, SecretClientOptions, SecretClient> createClient;

        public DemoBannerService() : this(ConfigurationManager.AppSettings, Environment.GetEnvironmentVariable) { }

        public DemoBannerService(NameValueCollection settings, Func<string, string> environment,
            Func<Uri, TokenCredential, SecretClientOptions, SecretClient> createClient = null)
        {
            this.settings = settings ?? throw new ArgumentNullException(nameof(settings));
            this.environment = environment ?? throw new ArgumentNullException(nameof(environment));
            this.createClient = createClient ?? ((uri, credential, options) => new SecretClient(uri, credential, options));
        }

        public async Task<DemoBannerResult> ReadAsync(CancellationToken cancellationToken)
        {
            try
            {
                var configuration = new AzureClientConfiguration(settings, environment);
                Uri uri;
                if (settings["DemoBannerSecretName"] != "DemoBanner" ||
                    !Uri.TryCreate(settings["KeyVaultUri"], UriKind.Absolute, out uri) ||
                    uri.Scheme != Uri.UriSchemeHttps || uri.IsLoopback ||
                    uri.HostNameType != UriHostNameType.Dns || !uri.IsDefaultPort ||
                    !string.IsNullOrEmpty(uri.UserInfo) || !string.IsNullOrEmpty(uri.Query) ||
                    !string.IsNullOrEmpty(uri.Fragment) || uri.AbsolutePath != "/")
                    return DemoBannerResult.Unavailable("Configure KeyVaultUri and DemoBannerSecretName=DemoBanner for the selected stage.");

                var credential = configuration.CreateCredential();
                var options = new SecretClientOptions();
                options.Retry.MaxRetries = 0;
                options.Retry.NetworkTimeout = TimeSpan.FromSeconds(3);
                // Prevent SDK diagnostics from exposing the response body or exception details.
                options.Diagnostics.IsLoggingEnabled = false;
                options.Diagnostics.IsLoggingContentEnabled = false;
                options.Diagnostics.IsDistributedTracingEnabled = false;
                using (var budget = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken))
                {
                    budget.CancelAfter(TimeSpan.FromSeconds(5));
                    budget.Token.ThrowIfCancellationRequested();
                    var client = createClient(uri, credential, options);
                    var response = await client.GetSecretAsync("DemoBanner", cancellationToken: budget.Token).ConfigureAwait(false);
                    budget.Token.ThrowIfCancellationRequested();
                    if (response?.Value == null || response.Value.Name != "DemoBanner" ||
                        string.IsNullOrEmpty(response.Value.Value))
                        return DemoBannerResult.Unavailable("DemoBanner is unavailable.");
                    return DemoBannerResult.Retrieved(response.Value.Value);
                }
            }
            catch (TeachingMaterialException)
            {
                return DemoBannerResult.Unavailable("Configure DemoStage (live or golden) and the explicit Azure credential mode; local CLI requires isolated AZURE_CONFIG_DIR.");
            }
            catch (OperationCanceledException)
            {
                return DemoBannerResult.Unavailable(cancellationToken.IsCancellationRequested
                    ? "DemoBanner request was cancelled." : "DemoBanner retrieval timed out.");
            }
            catch (RequestFailedException ex) when (ex.Status == 403)
            {
                return DemoBannerResult.Unavailable("DemoBanner access is forbidden.");
            }
            catch (RequestFailedException ex) when (ex.Status == 404)
            {
                return DemoBannerResult.Unavailable("DemoBanner was not found.");
            }
            catch (Exception)
            {
                // No exception logging, tokens, response content, vault URI or other secret details.
                return DemoBannerResult.Unavailable("DemoBanner is unavailable. Check the stage configuration and service access.");
            }
        }
    }
}
