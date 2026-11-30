using System;
using System.Collections.Specialized;
using System.Configuration;
using System.IO;
using System.Text.RegularExpressions;
using Azure.Core;
using Azure.Identity;

namespace ContosoUniversity.Services
{
    // Shared by the checkpoint clients. Construction never obtains a token.
    public sealed class AzureClientConfiguration
    {
        private readonly NameValueCollection settings;
        private readonly Func<string, string> environment;

        public AzureClientConfiguration(NameValueCollection settings, Func<string, string> environment)
        {
            this.settings = settings ?? throw new ArgumentNullException(nameof(settings));
            this.environment = environment ?? throw new ArgumentNullException(nameof(environment));
            if (settings["DemoStage"] != "live" && settings["DemoStage"] != "golden")
                throw new TeachingMaterialException("Configure DemoStage as live or golden; no stage fallback is permitted.");
        }

        public static AzureClientConfiguration FromAppSettings()
        {
            return new AzureClientConfiguration(ConfigurationManager.AppSettings, Environment.GetEnvironmentVariable);
        }

        public TokenCredential CreateCredential()
        {
            switch (settings["AzureCredentialMode"])
            {
                case "ManagedIdentity":
                    // No client ID: explicitly system-assigned, not environment credential discovery.
                    return new ManagedIdentityCredential();
                case "AzureCli":
                    if (!string.IsNullOrEmpty(environment("WEBSITE_INSTANCE_ID")))
                        throw new TeachingMaterialException("Azure App Service requires AzureCredentialMode=ManagedIdentity.");
                    var directory = environment("AZURE_CONFIG_DIR");
                    if (string.IsNullOrWhiteSpace(directory) || !Path.IsPathRooted(directory))
                        throw new TeachingMaterialException("For AzureCli, set an absolute isolated AZURE_CONFIG_DIR and select the intended CLI tenant/subscription.");
                    // Inherits operator's isolated CLI environment and selected account; never logs in or changes it.
                    return new AzureCliCredential();
                default:
                    throw new TeachingMaterialException("Set AzureCredentialMode explicitly to ManagedIdentity (Azure) or AzureCli (local).");
            }
        }

        public Uri StorageServiceUri
        {
            get
            {
                Uri uri;
                if (!Uri.TryCreate(settings["StorageServiceUri"], UriKind.Absolute, out uri) ||
                    uri.Scheme != Uri.UriSchemeHttps || uri.IsLoopback ||
                    uri.HostNameType != UriHostNameType.Dns || !string.IsNullOrEmpty(uri.UserInfo) ||
                    !string.IsNullOrEmpty(uri.Query) || !string.IsNullOrEmpty(uri.Fragment) ||
                    uri.AbsolutePath != "/" || !uri.IsDefaultPort)
                    throw new TeachingMaterialException("Configure StorageServiceUri as the HTTPS Blob service endpoint, without credentials, SAS, path or query.");
                return uri;
            }
        }

        public string StorageContainerName
        {
            get
            {
                var name = settings["StorageContainerName"];
                if (name == null || !Regex.IsMatch(name, @"\A[a-z0-9](?:[a-z0-9-]{1,61})[a-z0-9]\z") || name.Contains("--"))
                    throw new TeachingMaterialException("Configure StorageContainerName as the existing stage-specific private container (3-63 lowercase letters, digits or single hyphens).");
                return name;
            }
        }
    }
}
