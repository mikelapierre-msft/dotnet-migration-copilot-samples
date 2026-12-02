// Evidence-only executable. Compile UNCHANGED snapshot Global.asax.cs,
// DbInitializer.cs and Models/*.cs. No web/EF/SQL/application binaries referenced.
using System;
using System.Collections.Generic;
using System.Collections.Specialized;
using System.Linq;
using System.Reflection;

internal sealed class ForbiddenDatabaseBoundary : Exception { }
internal static class Probe
{
    internal static int Reads, Options, Contexts, Ensures, Adds, Saves, Disposes;
    internal static bool Stop, Existing;
    internal static void Reset(bool stop, bool existing)
    { Reads=Options=Contexts=Ensures=Adds=Saves=Disposes=0; Stop=stop; Existing=existing; }
}
namespace System.Configuration
{
    public sealed class ConnectionStringSettings { public string ConnectionString {get;set;} }
    public sealed class ConnectionStringSettingsCollection
    {
        public ConnectionStringSettings this[string name] {
            get { ++Probe.Reads; return new ConnectionStringSettings {ConnectionString=ConfigurationManager.Target}; }
        }
    }
    public static class ConfigurationManager
    {
        public static NameValueCollection AppSettings=new NameValueCollection();
        public static ConnectionStringSettingsCollection ConnectionStrings=new ConnectionStringSettingsCollection();
        public static string Target;
    }
}
namespace System.Web { public class HttpApplication {} }
namespace System.Web.Mvc
{
    public static class AreaRegistration { public static void RegisterAllAreas() {} }
    public static class GlobalFilters { public static object Filters=new object(); }
}
namespace System.Web.Routing { public static class RouteTable { public static object Routes=new object(); } }
namespace System.Web.Optimization { public static class BundleTable { public static object Bundles=new object(); } }
namespace Microsoft.Extensions.DependencyInjection { public static class EvidenceNamespace {} }
namespace Microsoft.EntityFrameworkCore
{
    public sealed class DbContextOptions<T> {}
    public sealed class DbContextOptionsBuilder<T> { public DbContextOptions<T> Options=new DbContextOptions<T>(); }
    public static class SqlServerDbContextOptionsExtensions {
        public static void UseSqlServer<T>(this DbContextOptionsBuilder<T> builder,string value) {++Probe.Options;}
    }
}
namespace ContosoUniversity
{
    public static class FilterConfig { public static void RegisterGlobalFilters(object x) {} }
    public static class RouteConfig { public static void RegisterRoutes(object x) {} }
    public static class BundleConfig { public static void RegisterBundles(object x) {} }
}
namespace ContosoUniversity.Data
{
    using ContosoUniversity.Models;
    public sealed class OfflineSet<T> : List<T> { public new void Add(T value) {++Probe.Adds; base.Add(value);} }
    public sealed class OfflineDatabase {
        public void EnsureCreated() {++Probe.Ensures; if(Probe.Stop) throw new ForbiddenDatabaseBoundary();}
    }
    public sealed class SchoolContext : IDisposable
    {
        public OfflineDatabase Database=new OfflineDatabase();
        public OfflineSet<Student> Students=new OfflineSet<Student>();
        public OfflineSet<Instructor> Instructors=new OfflineSet<Instructor>();
        public OfflineSet<Department> Departments=new OfflineSet<Department>();
        public OfflineSet<Course> Courses=new OfflineSet<Course>();
        public OfflineSet<OfficeAssignment> OfficeAssignments=new OfflineSet<OfficeAssignment>();
        public OfflineSet<CourseAssignment> CourseAssignments=new OfflineSet<CourseAssignment>();
        public OfflineSet<Enrollment> Enrollments=new OfflineSet<Enrollment>();
        public SchoolContext(Microsoft.EntityFrameworkCore.DbContextOptions<SchoolContext> options) {
            ++Probe.Contexts; if(Probe.Existing) ((List<Student>)Students).Add(new Student());
        }
        public int SaveChanges() {++Probe.Saves; return 0;}
        public void Dispose() {++Probe.Disposes;}
    }
}
internal static class StartupSafety
{
    static int total, passed, failed;
    static readonly string[] Markers={"WEBSITE_INSTANCE_ID","WEBSITE_SITE_NAME","WEBSITE_HOSTNAME","IDENTITY_ENDPOINT","MSI_ENDPOINT"};
    static void Case(string id,string entry,string marker,string gate,string mode,bool permitted,bool existing=false,bool shared=false)
    {
        foreach(var name in Markers) Environment.SetEnvironmentVariable(name,null);
        if(marker!=null) Environment.SetEnvironmentVariable(marker,"offline-appservice-marker");
        var settings=System.Configuration.ConfigurationManager.AppSettings;
        settings.Clear();
        if(gate!=null) settings["DatabaseInitializationEnabled"]=gate;
        if(mode!=null) settings["AzureCredentialMode"]=mode;
        System.Configuration.ConfigurationManager.Target=shared
            ? "Data Source=shared.invalid;Initial Catalog=restored-placeholder;Integrated Security=true"
            : @"Data Source=(localdb)\MSSQLLocalDB;Initial Catalog=ContosoUniversityNoAuthEFCore;Integrated Security=true";
        Probe.Reset(!permitted,existing);
        string stopped="none";
        try {
            if(entry=="startup") {
                typeof(ContosoUniversity.MvcApplication).GetMethod("Application_Start",BindingFlags.NonPublic|BindingFlags.Instance)
                    .Invoke(new ContosoUniversity.MvcApplication(),null);
            } else {
                var context=new ContosoUniversity.Data.SchoolContext(null);
                // Caller-created context is outside direct initializer's guard.
                Probe.Contexts=0;
                ContosoUniversity.Data.DbInitializer.Initialize(context);
            }
        } catch(TargetInvocationException ex) {
            if(!(ex.InnerException is ForbiddenDatabaseBoundary)) throw;
            stopped="fail-fast-stub";
        } catch(ForbiddenDatabaseBoundary) {stopped="fail-fast-stub";}
        bool ok=permitted
            ? Probe.Ensures==1 && Probe.Saves==(existing?0:7) && (existing?Probe.Adds==0:Probe.Adds>0)
            : Probe.Reads==0 && Probe.Options==0 && Probe.Contexts==0 && Probe.Ensures==0 && Probe.Adds==0 && Probe.Saves==0;
        ++total; if(ok) ++passed; else ++failed;
        Console.WriteLine((ok?"PASS":"FAIL")+"|"+id+"|"+entry+"|"+(marker??"none")+"|"+(gate??"missing")+"|"+(mode??"none")
            +"|reads="+Probe.Reads+"|options="+Probe.Options+"|contexts="+Probe.Contexts+"|initializerReached="+(Probe.Ensures>0?1:0)
            +"|ensureCreated="+Probe.Ensures+"|seedAdds="+Probe.Adds+"|saveChanges="+Probe.Saves+"|stop="+stopped);
    }
    static int Main()
    {
        // All environment mutations are confined to this standalone child process.
        int id=0;
        foreach(var gate in new[]{"true","false",null,"not-a-bool"})
            Case("TC-CU-"+(++id).ToString("000"),"startup","WEBSITE_INSTANCE_ID",gate,null,false);
        foreach(var marker in new[]{"WEBSITE_SITE_NAME","WEBSITE_HOSTNAME"})
            Case("TC-CU-"+(++id).ToString("000"),"startup",marker,"true",null,false);
        foreach(var gate in new[]{"true","false",null,"not-a-bool"})
            Case("TC-CU-"+(++id).ToString("000"),"startup",null,gate,"ManagedIdentity",false);
        foreach(var gate in new[]{"false",null,"not-a-bool"})
            Case("TC-CU-"+(++id).ToString("000"),"startup",null,gate,null,false);
        Case("TC-CU-"+(++id).ToString("000"),"startup",null,"true",null,false,shared:true);
        foreach(var gate in new[]{"true","false",null,"not-a-bool"})
            Case("TC-CU-"+(++id).ToString("000"),"direct","WEBSITE_INSTANCE_ID",gate,null,false);
        Case("TC-CU-"+(++id).ToString("000"),"direct",null,"true","ManagedIdentity",false);
        foreach(var gate in new[]{"false",null,"not-a-bool"})
            Case("TC-CU-"+(++id).ToString("000"),"direct",null,gate,null,false);
        Case("TC-CU-"+(++id).ToString("000"),"startup",null,"true",null,true);
        Case("TC-CU-"+(++id).ToString("000"),"startup",null,"true",null,true,existing:true);
        Case("TC-CU-"+(++id).ToString("000"),"direct",null,"true",null,true);
        Console.WriteLine("SUMMARY checks="+total+" passed="+passed+" failed="+failed+" expectedRed=22");
        return failed==0?0:1;
    }
}
