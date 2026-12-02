using System;
using System.Configuration;
using Microsoft.Data.SqlClient;

namespace ContosoUniversity.Data
{
    internal static class DatabaseStartupPolicy
    {
        internal const string LocalCatalog = "ContosoUniversityNoAuthEFCore";
        private static readonly string[] HostMarkers = {
            "WEBSITE_INSTANCE_ID", "WEBSITE_SITE_NAME", "WEBSITE_HOSTNAME",
            "WEBSITE_OWNER_NAME", "WEBSITE_RESOURCE_GROUP", "WEBSITE_HOME_STAMPNAME",
            "IDENTITY_ENDPOINT", "MSI_ENDPOINT"
        };

        internal static bool IsAzureHost
        {
            get
            {
                foreach (var marker in HostMarkers)
                    if (!string.IsNullOrEmpty(Environment.GetEnvironmentVariable(marker))) return true;
                return false;
            }
        }

        internal static bool UsesManagedIdentity =>
            string.Equals(ConfigurationManager.AppSettings["AzureCredentialMode"]?.Trim(),
                "ManagedIdentity", StringComparison.OrdinalIgnoreCase);

        // Check before looking up a connection, constructing options or calling the initializer.
        internal static bool InitializationRequested
        {
            get
            {
                bool enabled;
                var mode = ConfigurationManager.AppSettings["AzureCredentialMode"];
                return !IsAzureHost && !UsesManagedIdentity &&
                    (string.IsNullOrEmpty(mode) || mode == "AzureCli") &&
                    bool.TryParse(ConfigurationManager.AppSettings["DatabaseInitializationEnabled"], out enabled) && enabled;
            }
        }

        internal static bool CanInitialize()
        {
            return InitializationRequested && IsLocalDatabase(
                ConfigurationManager.ConnectionStrings["DefaultConnection"]?.ConnectionString);
        }

        internal static bool IsLocalDatabase(string connectionString)
        {
            if (string.IsNullOrWhiteSpace(connectionString)) return false;
            try
            {
                var connection = new SqlConnectionStringBuilder(connectionString);
                return string.Equals(connection.DataSource, @"(localdb)\MSSQLLocalDB", StringComparison.OrdinalIgnoreCase) &&
                    connection.InitialCatalog == LocalCatalog && connection.IntegratedSecurity &&
                    !connection.ShouldSerialize("User ID") && !connection.ShouldSerialize("Password") &&
                    !connection.ShouldSerialize("Authentication") && !connection.ShouldSerialize("AttachDbFilename") &&
                    !connection.ShouldSerialize("Failover Partner") && !connection.UserInstance;
            }
            catch (ArgumentException) { return false; }
        }
    }
}
