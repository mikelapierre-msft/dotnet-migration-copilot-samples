// Offline only: actual installed SqlClient/EF, fake token, no database open.
using System;
using System.Collections.Specialized;
using System.Configuration;
using System.Data.Common;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Threading;
using System.Threading.Tasks;
using System.Xml;
using Azure.Core;
using ContosoUniversity.Data;
using ContosoUniversity.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Diagnostics;

internal sealed class TrackingConnection : DbConnection
{
    internal bool WasDisposed;
    internal int Opens;
    public override string ConnectionString { get; set; }
    public override string Database => "offline";
    public override string DataSource => "offline";
    public override string ServerVersion => "offline";
    public override System.Data.ConnectionState State => System.Data.ConnectionState.Closed;
    public override void Open() { Opens++; throw new Exception("FORBIDDEN SQL OPEN"); }
    public override void Close() { }
    public override void ChangeDatabase(string value) { throw new Exception("FORBIDDEN SQL"); }
    protected override DbTransaction BeginDbTransaction(System.Data.IsolationLevel level) { throw new Exception("FORBIDDEN SQL"); }
    protected override DbCommand CreateDbCommand() { throw new Exception("FORBIDDEN SQL"); }
    protected override void Dispose(bool disposing) { if (disposing) WasDisposed = true; base.Dispose(disposing); }
}

internal sealed class FakeCredential : TokenCredential
{
    internal int Calls;
    internal int Minutes = 10;
    internal bool Empty, Fail, CorrectScope = true, Bounded = true;
    public override AccessToken GetToken(TokenRequestContext request, CancellationToken cancellation)
    {
        Calls++;
        CorrectScope &= request.Scopes.Length == 1 && request.Scopes[0] == SqlManagedIdentityInterceptor.SqlScope;
        Bounded &= cancellation.CanBeCanceled;
        cancellation.ThrowIfCancellationRequested();
        if (Fail) throw new InvalidOperationException("offline credential failure");
        return new AccessToken(Empty ? "" : "synthetic-offline-token-" + Calls, DateTimeOffset.UtcNow.AddMinutes(Minutes));
    }
    public override ValueTask<AccessToken> GetTokenAsync(TokenRequestContext request, CancellationToken cancellation) =>
        new ValueTask<AccessToken>(GetToken(request, cancellation));
}

internal static class SqlAuthChecks
{
    static int checks, failures;
    static readonly string[] Markers = { "WEBSITE_INSTANCE_ID", "WEBSITE_SITE_NAME", "WEBSITE_HOSTNAME",
        "WEBSITE_OWNER_NAME", "WEBSITE_RESOURCE_GROUP", "WEBSITE_HOME_STAMPNAME", "IDENTITY_ENDPOINT", "MSI_ENDPOINT" };
    static readonly string Local = @"Data Source=(localdb)\MSSQLLocalDB;Initial Catalog=ContosoUniversityNoAuthEFCore;Integrated Security=true";
    static readonly string Cloud = "Data Source=tcp:" + SchoolSqlConnection.Server +
        ",1433;Initial Catalog=" + SchoolSqlConnection.Catalog + ";Encrypt=true;TrustServerCertificate=false";
    static void Check(bool value, string name)
    {
        checks++; if (!value) failures++;
        Console.WriteLine((value ? "PASS " : "FAIL ") + name);
    }
    static void Reject(Action action, string name)
    {
        try { action(); Check(false, name); }
        catch (InvalidOperationException) { Check(true, name); }
    }
    static void Set(string gate, string mode)
    {
        var settings = ConfigurationManager.AppSettings;
        settings.Set("DatabaseInitializationEnabled", gate);
        settings.Set("AzureCredentialMode", mode);
    }
    static void Policy()
    {
        // Only this disposable child process is changed; never the Azure CLI profile.
        foreach (var marker in Markers) Environment.SetEnvironmentVariable(marker, null);
        typeof(NameObjectCollectionBase).GetProperty("IsReadOnly", BindingFlags.NonPublic | BindingFlags.Instance)
            .SetValue(ConfigurationManager.AppSettings, false);
        foreach (var marker in Markers)
        {
            Environment.SetEnvironmentVariable(marker, "offline");
            foreach (var gate in new[] { "true", "false", null, "bad" })
            {
                Set(gate, null);
                Check(!DatabaseStartupPolicy.InitializationRequested && !DatabaseStartupPolicy.CanInitialize(), marker + "/" + (gate ?? "missing"));
            }
            Environment.SetEnvironmentVariable(marker, null);
        }
        foreach (var mode in new[] { "ManagedIdentity", "managedidentity", " ManagedIdentity ", "invalid" })
        {
            Set("true", mode);
            Check(!DatabaseStartupPolicy.InitializationRequested, "mode denies initialization/" + mode);
        }
        foreach (var gate in new[] { "false", null, "bad", "" })
        {
            Set(gate, null);
            Check(!DatabaseStartupPolicy.InitializationRequested && !DatabaseStartupPolicy.CanInitialize(), "local denies/" + (gate ?? "missing"));
        }
        Set("true", null);
        Check(DatabaseStartupPolicy.InitializationRequested && DatabaseStartupPolicy.CanInitialize(), "local explicit opt in via actual Framework config");
        Check(DatabaseStartupPolicy.IsLocalDatabase(Local), "intended LocalDB");
        foreach (var value in new[] { null, "", "invalid", Cloud, Local.Replace("MSSQLLocalDB", "other"),
            Local.Replace(DatabaseStartupPolicy.LocalCatalog, "master"), Local + ";AttachDbFilename=C:\\shared.mdf",
            Local + ";User ID=ignored", Local + ";Password=ignored", Local.Replace("Integrated Security=true", "Integrated Security=false") })
            Check(!DatabaseStartupPolicy.IsLocalDatabase(value), "reject nonlocal/unsafe initializer target");
    }
    static void ParserAndToken()
    {
        using (var connection = SchoolSqlConnection.Create(Local, false))
        {
            Check(new SqlConnectionStringBuilder(connection.ConnectionString).IntegratedSecurity, "local integrated preserved");
            Check(connection.AccessToken == null || connection.AccessToken == "", "no local token");
        }
        foreach (var value in new[] { null, "", "invalid", Local, Cloud.Replace(SchoolSqlConnection.Server, "wrong.invalid"),
            Cloud.Replace(SchoolSqlConnection.Catalog, "master"), Cloud.Replace(SchoolSqlConnection.Catalog, "wrong"),
            Cloud.Replace("Initial Catalog=" + SchoolSqlConnection.Catalog + ";", ""),
            Cloud.Replace("Encrypt=true", "Encrypt=false"), Cloud.Replace("TrustServerCertificate=false", "TrustServerCertificate=true"),
            Cloud + ";User ID=", Cloud + ";Password=", Cloud + ";Integrated Security=false",
            Cloud + ";Authentication=Active Directory Managed Identity", Cloud + ";Failover Partner=other.invalid",
            Cloud + ";AttachDbFilename=C:\\data.mdf", Cloud + ";Connect Timeout=0", Cloud + ";Connect Timeout=60" })
            Reject(() => { using (SchoolSqlConnection.Create(value, true)) { } }, "reject unsafe Azure SQL config");
        using (var connection = SchoolSqlConnection.Create(Cloud + ";Pooling=true", true))
        {
            Set("false", "AzureCli");
            Reject(() => new SqlManagedIdentityInterceptor().ConnectionOpening(connection, null, default(InterceptionResult)),
                "late config change cannot switch SQL to CLI credential");
            Check(!new SqlConnectionStringBuilder(connection.ConnectionString).Pooling, "token pools disabled even with stale pooling=true");
            Check(connection.State == System.Data.ConnectionState.Closed, "no SQL opened");
            var credential = new FakeCredential();
            var interceptor = new SqlManagedIdentityInterceptor(() => credential);
            interceptor.ConnectionOpening(connection, null, default(InterceptionResult));
            Check(connection.AccessToken == "synthetic-offline-token-1", "actual 2.1 AccessToken assigned before open");
            interceptor.ConnectionOpening(connection, null, default(InterceptionResult));
            Check(connection.AccessToken == "synthetic-offline-token-2", "each reopen refreshes token");
            interceptor.ConnectionOpeningAsync(connection, null, default(InterceptionResult)).GetAwaiter().GetResult();
            Check(connection.AccessToken == "synthetic-offline-token-3", "async opening refreshes token");
            Check(credential.CorrectScope && credential.Bounded, "SQL audience and cancellable 10s acquisition");
            credential.Minutes = 1;
            Reject(() => interceptor.ConnectionOpening(connection, null, default(InterceptionResult)), "nearly expired token rejected");
            credential.Minutes = -1;
            Reject(() => interceptor.ConnectionOpening(connection, null, default(InterceptionResult)), "expired token rejected");
            credential.Minutes = 10; credential.Empty = true;
            Reject(() => interceptor.ConnectionOpening(connection, null, default(InterceptionResult)), "empty token rejected");
            credential.Empty = false; credential.Fail = true;
            Reject(() => interceptor.ConnectionOpening(connection, null, default(InterceptionResult)), "credential failure has no fallback");
            credential.Fail = false;
            using (var cancellation = new CancellationTokenSource())
            {
                cancellation.Cancel();
                try
                {
                    interceptor.ConnectionOpeningAsync(connection, null, default(InterceptionResult), cancellation.Token).GetAwaiter().GetResult();
                    Check(false, "caller cancellation");
                }
                catch (OperationCanceledException) { Check(true, "caller cancellation"); }
            }
            Check(connection.State == System.Data.ConnectionState.Closed, "token tests send no SQL bytes");
        }
        var config = new AzureClientConfiguration(new NameValueCollection {
            ["DemoStage"] = "live", ["AzureCredentialMode"] = "ManagedIdentity" }, _ => null);
        Check(config.CreateCredential().GetType().FullName == "Azure.Identity.ManagedIdentityCredential", "existing explicit MI credential seam");
    }
    static void FactoryAndOwnership()
    {
        Environment.SetEnvironmentVariable("WEBSITE_SITE_NAME", "offline");
        foreach (var mode in new[] { null, "", "AzureCli", "managedidentity", "bad" })
        {
            Set("false", mode);
            Reject(() => SchoolContextFactory.Create(), "Azure factory rejects non-explicit MI/no fallback");
        }
        Set("false", "ManagedIdentity");
        Reject(() => SchoolContextFactory.Create(), "Azure factory rejects configured LocalDB");
        Environment.SetEnvironmentVariable("WEBSITE_SITE_NAME", null);
        Set("true", null);
        DbConnection owned;
        using (var context = SchoolContextFactory.Create())
        {
            owned = (DbConnection)typeof(SchoolContext).GetField("ownedConnection", BindingFlags.NonPublic | BindingFlags.Instance).GetValue(context);
            Check(owned.State == System.Data.ConnectionState.Closed, "actual factory constructs but never opens local SQL");
        }
        Check(owned.ConnectionString == "", "actual factory connection disposed with context");
        var tracked = new TrackingConnection();
        using (var context = new SchoolContext(new DbContextOptionsBuilder<SchoolContext>().Options, tracked)) { }
        Check(tracked.WasDisposed, "actual context synchronous connection ownership");
        tracked = new TrackingConnection();
        new SchoolContext(new DbContextOptionsBuilder<SchoolContext>().Options, tracked).DisposeAsync().GetAwaiter().GetResult();
        Check(tracked.WasDisposed, "actual context asynchronous connection ownership");
        using (var wrongTarget = new TrackingConnection { ConnectionString = Cloud })
        using (var context = new SchoolContext(new DbContextOptionsBuilder<SchoolContext>().UseSqlServer(wrongTarget).Options, wrongTarget))
        {
            DbInitializer.Initialize(context);
            Check(wrongTarget.Opens == 0, "direct initializer rejects actual nonlocal context despite local config");
            Check(context.Database.ProviderName == "Microsoft.EntityFrameworkCore.SqlServer" &&
                context.Model.FindEntityType(typeof(ContosoUniversity.Models.Course)) != null &&
                ReferenceEquals(context.Database.GetDbConnection(), wrongTarget) && wrongTarget.Opens == 0,
                "actual offline EF SQL provider/model/GetDbConnection, no SQL open");
        }
    }
    static int Main(string[] args)
    {
        try
        {
            // Read the real application's sections through the Framework helper's
            // startup configuration, before any reflection-based policy mutations.
            var configPath = AppDomain.CurrentDomain.SetupInformation.ConfigurationFile;
            var web = new XmlDocument(); web.Load(Path.Combine(args[0], "Web.config"));
            Check(Environment.Version.Major == 4 &&
                string.Equals(configPath, Assembly.GetExecutingAssembly().Location + ".config", StringComparison.OrdinalIgnoreCase),
                "real Windows .NET Framework helper resolves its exe.config (not PowerShell host config)");
            Check(ConfigurationManager.AppSettings["DatabaseInitializationEnabled"] ==
                    web.SelectSingleNode("/configuration/appSettings/add[@key='DatabaseInitializationEnabled']").Attributes["value"].Value &&
                ConfigurationManager.ConnectionStrings["DefaultConnection"].ConnectionString ==
                    web.SelectSingleNode("/configuration/connectionStrings/add[@name='DefaultConnection']").Attributes["connectionString"].Value &&
                DatabaseStartupPolicy.CanInitialize(),
                "actual Web.config sections read by helper; local opt-in unchanged");
            var hashCode = Assembly.Load("Microsoft.Bcl.HashCode, Version=1.0.0.0, Culture=neutral, PublicKeyToken=cc7b13ffcd2ddd51");
            Check(hashCode.GetName().Version == new Version(1, 0, 0, 0) &&
                Path.GetDirectoryName(hashCode.Location) == Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location) &&
                File.ReadAllBytes(hashCode.Location).SequenceEqual(File.ReadAllBytes(Path.Combine(args[0], "bin", "Microsoft.Bcl.HashCode.dll"))),
                "HashCode 1.0.0.0 resolves from normal bin content, no package/probing injection");
            Check(typeof(SqlConnection).Assembly.GetName().Name == "Microsoft.Data.SqlClient" &&
                typeof(SqlConnection).Assembly.GetName().Version.Major == 2, "installed SqlClient 2.x assembly");
            Policy(); ParserAndToken(); FactoryAndOwnership();
        }
        catch (Exception ex)
        {
            Check(false, "LOAD/EXECUTION BLOCKER " + ex.GetType().FullName + ": " + ex.Message);
        }
        Console.WriteLine("SUMMARY checks=" + checks + " passed=" + (checks - failures) + " failed=" + failures);
        return failures == 0 ? 0 : 1;
    }
}
