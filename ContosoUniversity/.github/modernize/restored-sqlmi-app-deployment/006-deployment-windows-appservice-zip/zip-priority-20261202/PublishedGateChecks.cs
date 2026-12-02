// Offline verification of the actual published assembly; never opens SQL.
using System;
using System.Reflection;
using System.Configuration;
using System.IO;

class PublishedGateChecks
{
    static int Main(string[] args)
    {
        string bin = Path.Combine(args[0], "bin");
        AppDomain.CurrentDomain.AssemblyResolve += (sender, e) => {
            string path = Path.Combine(bin, new AssemblyName(e.Name).Name + ".dll");
            return File.Exists(path) ? Assembly.LoadFrom(path) : null;
        };
        var assembly = Assembly.LoadFrom(Path.Combine(bin, "ContosoUniversity.dll"));
        var policy = assembly.GetType("ContosoUniversity.Data.DatabaseStartupPolicy", true);
        var canInitialize = policy.GetMethod("CanInitialize", BindingFlags.Static | BindingFlags.NonPublic);
        var app = assembly.GetType("ContosoUniversity.MvcApplication", true);
        var initialize = app.GetMethod("InitializeDatabase", BindingFlags.Instance | BindingFlags.NonPublic);
        var instance = Activator.CreateInstance(app);
        string[] markers = { "WEBSITE_INSTANCE_ID", "WEBSITE_SITE_NAME", "WEBSITE_HOSTNAME",
            "WEBSITE_OWNER_NAME", "WEBSITE_RESOURCE_GROUP", "WEBSITE_HOME_STAMPNAME",
            "IDENTITY_ENDPOINT", "MSI_ENDPOINT" };
        foreach (var marker in markers) Environment.SetEnvironmentVariable(marker, null);
        if (ConfigurationManager.AppSettings["DatabaseInitializationEnabled"] != "true")
            throw new Exception("Test must challenge stale true");
        int passed = 0;
        foreach (var marker in markers)
        {
            Environment.SetEnvironmentVariable(marker, "offline-published-gate");
            if ((bool)canInitialize.Invoke(null, null)) throw new Exception("Azure initialization allowed");
            // Mode is deliberately blank: if the actual private guard were bypassed,
            // the actual factory would throw before SQL because Azure requires MI.
            initialize.Invoke(instance, null);
            Environment.SetEnvironmentVariable(marker, null);
            Console.WriteLine("PASS published assembly stale-true guard and private entry/" + marker);
            passed++;
        }
        if (!(bool)canInitialize.Invoke(null, null)) throw new Exception("Local development behavior lost");
        Console.WriteLine("PASS published assembly local LocalDB opt-in (guard only; no initializer executed)");
        Console.WriteLine("SUMMARY checks=" + (passed + 1) + " passed=" + (passed + 1) + " failed=0; SQL opens=0");
        return 0;
    }
}
