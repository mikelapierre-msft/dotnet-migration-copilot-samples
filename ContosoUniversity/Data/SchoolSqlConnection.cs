using System;
using System.Collections.Generic;
using System.Data.Common;
using System.Threading;
using System.Threading.Tasks;
using System.Text.RegularExpressions;
using System.Configuration;
using Azure.Core;
using ContosoUniversity.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore.Diagnostics;

namespace ContosoUniversity.Data
{
    internal static class SchoolSqlConnection
    {
        // Authoritative task002 receipt, not the LocalDB catalog or a discovered first database.
        internal const string Server = "sqlmi-live-c4rhbhclrcezu.7b66cc21e3ab.database.windows.net";
        internal const string Catalog = "ContosoUniversity";
        private static readonly HashSet<string> AzureKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
            "Data Source", "Initial Catalog", "Encrypt", "Trust Server Certificate",
            "Connect Timeout", "Multiple Active Result Sets", "Application Name", "Pooling"
        };
        private static readonly HashSet<string> InputKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
            "Data Source", "Server", "Address", "Addr", "Network Address", "Initial Catalog", "Database",
            "Encrypt", "TrustServerCertificate", "Trust Server Certificate", "Connect Timeout",
            "Connection Timeout", "Timeout", "MultipleActiveResultSets", "Multiple Active Result Sets",
            "Application Name", "App", "Pooling"
        };

        internal static SqlConnection Create(string value, bool managedIdentity)
        {
            if (string.IsNullOrWhiteSpace(value)) throw InvalidConfiguration();
            SqlConnectionStringBuilder builder;
            try { builder = new SqlConnectionStringBuilder(value); }
            catch (ArgumentException) { throw InvalidConfiguration(); } // Never echo a resolved connection string.
            if (managedIdentity)
            {
                // Both builders omit unquoted empty assignments. Reject even an
                // empty competing credential keyword in the input. Conservative
                // rejection inside a quoted application name is also fail-closed.
                if (Regex.IsMatch(value,
                    @"(?:\A|;)\s*(?:User(?:\s+ID)?|UID|Password|PWD|Integrated\s*Security|Trusted_Connection|Authentication)\s*=",
                    RegexOptions.IgnoreCase | RegexOptions.CultureInvariant))
                    throw InvalidConfiguration();
                // SqlClient drops empty user/password values during normalization.
                // Reject their presence (including aliases) BEFORE that normalization
                // can conceal a competing auth setting.
                var input = new DbConnectionStringBuilder { ConnectionString = value };
                foreach (string key in input.Keys)
                    if (!InputKeys.Contains(key)) throw InvalidConfiguration();
                foreach (string key in builder.Keys)
                    if (builder.ShouldSerialize(key) && !AzureKeys.Contains(key)) throw InvalidConfiguration();
                var server = builder.DataSource;
                if (server.StartsWith("tcp:", StringComparison.OrdinalIgnoreCase)) server = server.Substring(4);
                if (server.EndsWith(",1433", StringComparison.Ordinal)) server = server.Substring(0, server.Length - 5);
                if (!string.Equals(server, Server, StringComparison.OrdinalIgnoreCase) ||
                    builder.InitialCatalog != Catalog || !builder.Encrypt || builder.TrustServerCertificate ||
                    builder.ConnectTimeout <= 0 || builder.ConnectTimeout > 30)
                    throw InvalidConfiguration();
                // AccessToken is part of the 2.1 pool key. No token-keyed pools outlive a context;
                // each physical open gets a current token through the interceptor below.
                builder.Pooling = false;
            }
            return new SqlConnection(builder.ConnectionString);
        }

        private static InvalidOperationException InvalidConfiguration() =>
            new InvalidOperationException("SQL configuration is missing or violates the intended target/authentication policy.");
    }

    internal sealed class SqlManagedIdentityInterceptor : DbConnectionInterceptor
    {
        internal const string SqlScope = "https://database.windows.net/.default";
        private readonly Func<TokenCredential> credentialFactory;
        private TokenCredential credential;

        internal SqlManagedIdentityInterceptor()
            : this(CreateSystemCredential) { }

        private static TokenCredential CreateSystemCredential()
        {
            // Recheck at first open, not only context construction. A changed
            // configuration must never turn this SQL path into CLI discovery.
            if (ConfigurationManager.AppSettings["AzureCredentialMode"] != "ManagedIdentity")
                throw new InvalidOperationException("SQL token acquisition requires explicit system-managed identity.");
            return AzureClientConfiguration.FromAppSettings().CreateCredential();
        }

        internal SqlManagedIdentityInterceptor(Func<TokenCredential> credentialFactory)
        {
            this.credentialFactory = credentialFactory ?? throw new ArgumentNullException(nameof(credentialFactory));
        }

        private TokenCredential Credential => credential ?? (credential = credentialFactory());

        private static void SetToken(DbConnection connection, AccessToken token)
        {
            if (string.IsNullOrWhiteSpace(token.Token) || token.ExpiresOn <= DateTimeOffset.UtcNow.AddMinutes(2))
                throw new InvalidOperationException("SQL managed-identity token is missing or expires too soon.");
            ((SqlConnection)connection).AccessToken = token.Token;
        }

        public override InterceptionResult ConnectionOpening(DbConnection connection,
            ConnectionEventData eventData, InterceptionResult result)
        {
            using (var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(10)))
            {
                SetToken(connection, Credential.GetToken(new TokenRequestContext(new[] { SqlScope }), timeout.Token));
            }
            return result;
        }

        public override async Task<InterceptionResult> ConnectionOpeningAsync(DbConnection connection,
            ConnectionEventData eventData, InterceptionResult result, CancellationToken cancellationToken = default)
        {
            using (var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken))
            {
                timeout.CancelAfter(TimeSpan.FromSeconds(10));
                SetToken(connection, await Credential.GetTokenAsync(
                    new TokenRequestContext(new[] { SqlScope }), timeout.Token).ConfigureAwait(false));
            }
            return result;
        }
    }
}
