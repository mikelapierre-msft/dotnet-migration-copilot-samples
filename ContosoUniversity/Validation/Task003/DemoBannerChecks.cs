// Offline: actual SDK pipeline, service, HomeController and compiled Razor.
// Only inherited database/base boundary is substituted. No application startup.
using System;
using System.CodeDom.Compiler;
using System.Collections.Generic;
using System.Collections.Specialized;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Web;
using System.Web.Mvc;
using System.Web.Mvc.Razor;
using System.Web.Razor;
using System.Web.Routing;
using System.Web.WebPages;
using Azure.Core;
using Azure.Core.Pipeline;
using Azure.Identity;
using Azure.Security.KeyVault.Secrets;
using ContosoUniversity.Controllers;
using ContosoUniversity.Services;

namespace ContosoUniversity.Data
{
    public sealed class Student { public DateTime EnrollmentDate {get;set;} }
    public sealed class OfflineSchool
    {
        public IQueryable<Student> Students = new List<Student>().AsQueryable();
    }
}
namespace ContosoUniversity.Controllers
{
    public abstract class BaseController : Controller
    {
        protected readonly ContosoUniversity.Data.OfflineSchool db = new ContosoUniversity.Data.OfflineSchool();
    }
}
sealed class NeverToken : TokenCredential
{
    public int Calls;
    public override AccessToken GetToken(TokenRequestContext c,CancellationToken t)
    { ++Calls; throw new Exception("credential acquisition prohibited"); }
    public override ValueTask<AccessToken> GetTokenAsync(TokenRequestContext c,CancellationToken t)
    { ++Calls; throw new Exception("credential acquisition prohibited"); }
}
sealed class DeadlineClient : SecretClient
{
    public string Name, Version;
    public CancellationToken Token;
    public override async Task<Azure.Response<KeyVaultSecret>> GetSecretAsync(string name,
        string version=null,CancellationToken cancellationToken=default(CancellationToken))
    {
        Name=name; Version=version; Token=cancellationToken;
        // Simulates credential/SDK work lasting longer than a network attempt.
        // No real credential, transport, token or network operation exists here.
        await Task.Delay(Timeout.Infinite,cancellationToken);
        throw new Exception("unreachable");
    }
}
sealed class Wire : HttpMessageHandler
{
    public int Calls;
    public HttpStatusCode Status=HttpStatusCode.OK;
    public string Name="DemoBanner", Value="<script>alert(\"banner\")</script>&'\"";
    public bool Hang, Fail;
    public CancellationToken Token;
    public string Method, Path, Query;
    public bool NoAuthorization;
    protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage r,CancellationToken t)
    {
        ++Calls; Token=t; Method=r.Method.Method; Path=r.RequestUri.AbsolutePath; Query=r.RequestUri.Query;
        NoAuthorization=r.Headers.Authorization==null;
        if(Hang) await Task.Delay(Timeout.Infinite,t);
        if(Fail) throw new HttpRequestException("private-error-marker token-marker OtherSecret");
        var json=Status==HttpStatusCode.OK
            ? "{\"value\":"+Newtonsoft.Json.JsonConvert.SerializeObject(Value)+",\"id\":\"https://offline.vault.azure.net/secrets/"+Name+"/version\",\"attributes\":{\"enabled\":true}}"
            : "{\"error\":{\"code\":\"Forbidden\",\"message\":\"private-error-marker token-marker OtherSecret\"}}";
        return new HttpResponseMessage(Status){Content=new StringContent(json,Encoding.UTF8,"application/json")};
    }
}
sealed class Request : HttpRequestBase
{
    public override bool IsLocal => true;
    public override string ApplicationPath => "/";
    public override string AppRelativeCurrentExecutionFilePath => "~/";
    public override string PathInfo => "";
    public override string Path => "/";
    public override string RawUrl => "/";
    public override NameValueCollection ServerVariables => new NameValueCollection();
}
sealed class Response : HttpResponseBase
{
    public override string ApplyAppPathModifier(string path) => path;
}
sealed class Context : HttpContextBase
{
    readonly Request request=new Request();
    readonly Response response=new Response();
    readonly System.Collections.IDictionary items=new System.Collections.Hashtable();
    public override HttpRequestBase Request => request;
    public override HttpResponseBase Response => response;
    public override System.Collections.IDictionary Items => items;
    public override object GetService(Type type) => null;
}
sealed class EmptyView : IView { public void Render(ViewContext c,TextWriter w) {} }
static class DemoBannerChecks
{
    static int checks;
    static void Check(bool ok,string name)
    { if(!ok) throw new Exception("FAIL "+name); ++checks; }
    static readonly List<HttpClient> clients=new List<HttpClient>();
    static readonly List<DemoBannerResult> actualModels=new List<DemoBannerResult>();
    static NameValueCollection Settings(string stage="live",string mode="ManagedIdentity")
        => new NameValueCollection {{"DemoStage",stage},{"AzureCredentialMode",mode},
            {"KeyVaultUri","https://offline.vault.azure.net/"},{"DemoBannerSecretName","DemoBanner"}};
    static Func<string,string> Env(string isolated=@"C:\offline-isolated",string website=null)
        => key => key=="AZURE_CONFIG_DIR" ? isolated : key=="WEBSITE_INSTANCE_ID" ? website : null;
    static DemoBannerService Service(NameValueCollection settings,Wire wire,NeverToken never,
        Func<string,string> env=null,Action<TokenCredential> credentialCheck=null)
        => new DemoBannerService(settings,env??Env(),(uri,credential,options)=>{
            Check(uri.AbsoluteUri=="https://offline.vault.azure.net/","factory exact configured vault");
            credentialCheck?.Invoke(credential);
            Check(options.Retry.MaxRetries==0 && options.Retry.NetworkTimeout<=TimeSpan.FromSeconds(3),"bounded retry/network options");
            Check(!options.Diagnostics.IsLoggingEnabled && !options.Diagnostics.IsLoggingContentEnabled &&
                !options.Diagnostics.IsDistributedTracingEnabled,"SDK diagnostics disabled");
            var http=new HttpClient(wire); clients.Add(http);
            options.Transport=new HttpClientTransport(http);
            return new SecretClient(uri,never,options);
        });
    static void SafeUnavailable(DemoBannerResult r,string name)
    {
        actualModels.Add(r);
        Check(!r.Available && r.Value==null && !string.IsNullOrEmpty(r.Status),name+" unavailable not fake success");
        foreach(var marker in new[]{"private-error-marker","token-marker","OtherSecret","offline.vault","<script>"})
            Check(!r.Status.Contains(marker),name+" no leakage "+marker);
    }
    static async Task Run(string root)
    {
        var output=new StringWriter();
        var listener=new TextWriterTraceListener(output); Trace.Listeners.Add(listener);
        foreach(var stage in new[]{"live","golden"})
        foreach(var mode in new[]{"ManagedIdentity","AzureCli"})
        {
            var wire=new Wire(); var never=new NeverToken();
            var service=Service(Settings(stage,mode),wire,never,credentialCheck:c=>
                Check(mode=="ManagedIdentity" ? c.GetType()==typeof(ManagedIdentityCredential) : c.GetType()==typeof(AzureCliCredential),"explicit shared credential type"));
            using(var controller=new HomeController(service)) {
                var result=(ViewResult)await controller.Index(CancellationToken.None);
                var model=(DemoBannerResult)result.Model;
                actualModels.Add(model);
                Check(model.Available && model.Value==wire.Value,"actual controller receives SDK value");
                Check(result.ViewName=="","original default home view selection");
                Check(wire.Calls==1 && wire.Method=="GET" && wire.Path.TrimEnd('/')=="/secrets/DemoBanner","exactly one DemoBanner GET; no enumeration/write");
                Check(wire.Query.Contains("api-version=") && !wire.Query.Contains("token"),"SDK API version, no URL credentials");
                Check(wire.Token.CanBeCanceled && wire.NoAuthorization && never.Calls==0,"offline handler: bounded token, no credential acquisition");
            }
        }
        // Every malformed setting must stop before client construction or any request.
        var cases=new List<NameValueCollection>();
        foreach(var key in new[]{"DemoStage","AzureCredentialMode","KeyVaultUri","DemoBannerSecretName"}) {
            var s=Settings();s.Remove(key);cases.Add(s);
            s=Settings();s[key]="";cases.Add(s);
        }
        foreach(var stage in new[]{"LIVE","Golden","other"," live "}) {var s=Settings();s["DemoStage"]=stage;cases.Add(s);}
        foreach(var name in new[]{"OtherSecret","demobanner","DemoBanner/version","../DemoBanner"," DemoBanner "}) {var s=Settings();s["DemoBannerSecretName"]=name;cases.Add(s);}
        foreach(var uri in new[]{"http://offline.vault.azure.net","not-a-uri","https://localhost/",
            "https://127.0.0.1/","https://user:password@offline.vault.azure.net/",
            "https://offline.vault.azure.net/secrets/DemoBanner","https://offline.vault.azure.net/?sig=hidden",
            "https://offline.vault.azure.net/#fragment","https://offline.vault.azure.net:8443/"}) {
            var s=Settings();s["KeyVaultUri"]=uri;cases.Add(s);
        }
        foreach(var mode in new[]{"DefaultAzureCredential","ClientSecret","azurecli"}) {var s=Settings();s["AzureCredentialMode"]=mode;cases.Add(s);}
        foreach(var s in cases) {
            var wire=new Wire();var never=new NeverToken();
            SafeUnavailable(await Service(s,wire,never).ReadAsync(CancellationToken.None),"bad configuration");
            Check(wire.Calls==0 && never.Calls==0,"config failure before client/token");
        }
        foreach(var env in new[]{Env(null),Env("relative"),Env(@"C:\isolated","app-service-instance")}) {
            var wire=new Wire();var never=new NeverToken();
            SafeUnavailable(await Service(Settings(mode:"AzureCli"),wire,never,env).ReadAsync(CancellationToken.None),"CLI isolation/hosting");
            Check(wire.Calls==0 && never.Calls==0,"CLI invalid no credential/request");
        }
        // Shared MI must not turn into CLI even if CLI config/environment is present.
        var miWire=new Wire();var miNever=new NeverToken();
        Check((await Service(Settings(),miWire,miNever,Env(null,"azure-instance"),
            c=>Check(c is ManagedIdentityCredential,"Azure system-assigned MI not CLI")).ReadAsync(CancellationToken.None)).Available,"MI ignores CLI isolation");
        foreach(var status in new[]{HttpStatusCode.Forbidden,HttpStatusCode.NotFound,HttpStatusCode.Unauthorized,
            (HttpStatusCode)429,HttpStatusCode.InternalServerError,HttpStatusCode.ServiceUnavailable}) {
            var wire=new Wire{Status=status};var never=new NeverToken();
            var r=await Service(Settings(),wire,never).ReadAsync(CancellationToken.None);
            SafeUnavailable(r,"SDK HTTP "+(int)status);
            Check(wire.Calls==1 && never.Calls==0,"HTTP failure no retries/token/other-secret request");
            if(status==HttpStatusCode.Forbidden) Check(r.Status.Contains("forbidden"),"403 safe distinct state");
            if(status==HttpStatusCode.NotFound) Check(r.Status.Contains("not found"),"404 safe distinct state");
        }
        var failWire=new Wire{Fail=true};var failNever=new NeverToken();
        SafeUnavailable(await Service(Settings(),failWire,failNever).ReadAsync(CancellationToken.None),"transport");
        Check(failWire.Calls==1 && failNever.Calls==0,"transport no fallback or retry");
        foreach(var wire in new[]{new Wire{Name="OtherSecret"},new Wire{Value=""},new Wire{Value=null}}) {
            var never=new NeverToken();
            SafeUnavailable(await Service(Settings(),wire,never).ReadAsync(CancellationToken.None),"unexpected/empty response");
            Check(wire.Calls==1 && never.Calls==0,"unexpected response never re-queries");
        }
        using(var cancel=new CancellationTokenSource()) {
            cancel.Cancel();var wire=new Wire();var never=new NeverToken();
            var r=await Service(Settings(),wire,never).ReadAsync(cancel.Token);
            SafeUnavailable(r,"pre-cancellation");
            Check(r.Status.Contains("cancelled") && wire.Calls==0 && never.Calls==0,"pre-cancel no SDK/token");
        }
        using(var cancel=new CancellationTokenSource(100)) {
            var wire=new Wire{Hang=true};var never=new NeverToken();var clock=Stopwatch.StartNew();
            var r=await Service(Settings(),wire,never).ReadAsync(cancel.Token);
            SafeUnavailable(r,"inflight cancellation");
            Check(r.Status.Contains("cancelled") && wire.Token.IsCancellationRequested && clock.Elapsed<TimeSpan.FromSeconds(2),"caller cancellation reaches SDK transport promptly");
            Check(wire.Calls==1 && never.Calls==0,"cancel no retries or identity access");
        }
        {
            var wire=new Wire{Hang=true};var never=new NeverToken();var clock=Stopwatch.StartNew();
            var r=await Service(Settings(),wire,never).ReadAsync(CancellationToken.None);
            SafeUnavailable(r,"bounded timeout");
            Check((r.Status.Contains("timed out") || r.Status.Contains("unavailable")) &&
                wire.Token.IsCancellationRequested && clock.Elapsed<TimeSpan.FromSeconds(7),"real SDK deadline under seven seconds");
            Check(wire.Calls==1 && never.Calls==0,"timeout no retries/fallback/token");
            Console.WriteLine("SDK network deadline elapsedMs="+clock.ElapsedMilliseconds);
        }
        {
            var client=new DeadlineClient();
            var service=new DemoBannerService(Settings(),Env(),(u,c,o)=>client);
            var clock=Stopwatch.StartNew();
            var r=await service.ReadAsync(CancellationToken.None);
            SafeUnavailable(r,"total five-second budget");
            Check(r.Status.Contains("timed out") && client.Token.IsCancellationRequested &&
                clock.Elapsed>=TimeSpan.FromSeconds(4) && clock.Elapsed<TimeSpan.FromSeconds(8),"total budget cancels SDK work independently of network timeout");
            Check(client.Name=="DemoBanner" && client.Version==null,"total deadline still requests only latest DemoBanner");
            Console.WriteLine("Total retrieval budget elapsedMs="+clock.ElapsedMilliseconds);
        }
        // Default controller exercises actual ConfigurationManager path with absent
        // test configuration; no dependency-injected fake success.
        using(var c=new HomeController()) {
            SafeUnavailable((DemoBannerResult)((ViewResult)await c.Index(CancellationToken.None)).Model,"default ConfigurationManager wiring");
            Check(c.Contact() is ViewResult && c.Error() is ViewResult && c.Unauthorized() is ViewResult,"other home actions retained");
            Check(c.About() is ViewResult,"About query operates against test-only inherited boundary");
        }
        Razor(root);
        var source=File.ReadAllText(Path.Combine(root,"Services","DemoBannerService.cs"));
        Check(source.Contains("ConfigurationManager.AppSettings") && source.Contains("new AzureClientConfiguration(settings, environment)"),"actual configuration/shared seam wiring");
        Check(!source.Contains("GetPropertiesOfSecrets") && !source.Contains("SetSecret") && !source.Contains("AddAzureKeyVault") &&
            !source.Contains("DefaultAzureCredential") && !source.Contains("Trace.") && !source.Contains("Console."),"bounded direct SDK source only, no secret logging/config builder/fallback");
        Trace.Flush();Trace.Listeners.Remove(listener);listener.Dispose();
        foreach(var marker in new[]{"private-error-marker","token-marker","OtherSecret","<script>"})
            Check(!output.ToString().Contains(marker),"trace no secret/exception marker");
        foreach(var client in clients) client.Dispose();
    }
    static void Razor(string root)
    {
        var file=Path.Combine(root,"Views","Home","Index.cshtml");
        var text=File.ReadAllText(file);
        Check(!text.Contains("Html.Raw") && text.Contains("@Model.Value"),"normal encoded Razor output, no Html.Raw");
        var host=new MvcWebPageRazorHost("~/Views/Home/Index.cshtml",file);
        var engine=new RazorTemplateEngine(host);
        System.Web.Razor.GeneratorResults generated;
        using(var reader=new StringReader(text)) generated=engine.GenerateCode(reader,"HomeView","OfflineViews",file);
        Check(generated.Success,"actual home Razor parses");
        var parameters=new CompilerParameters {GenerateInMemory=true};
        foreach(var dll in Directory.GetFiles(AppDomain.CurrentDomain.BaseDirectory,"*.dll")) {
            try {System.Reflection.AssemblyName.GetAssemblyName(dll);}
            catch(BadImageFormatException) {continue;}
            if(!dll.EndsWith("ContosoUniversity.dll",StringComparison.OrdinalIgnoreCase)) parameters.ReferencedAssemblies.Add(dll);
        }
        parameters.ReferencedAssemblies.Add(System.Reflection.Assembly.GetExecutingAssembly().Location);
        foreach(var name in new[]{"System.dll","System.Core.dll","System.Web.dll","Microsoft.CSharp.dll"}) parameters.ReferencedAssemblies.Add(name);
        CompilerResults compiled;
        using(var provider=new Microsoft.CSharp.CSharpCodeProvider()) compiled=provider.CompileAssemblyFromDom(parameters,generated.GeneratedCode);
        if(compiled.Errors.HasErrors) throw new Exception(string.Join("\n",compiled.Errors.Cast<CompilerError>()));
        Check(true,"actual home Razor compiles");
        // Render actual controller/SDK success and every distinct safe failure
        // returned above, not a local/fake-success banner substitute.
        foreach(var model in actualModels.GroupBy(x=>x.Status).Select(x=>x.First()).Concat(new DemoBannerResult[]{null})) {
            var view=(WebViewPage<DemoBannerResult>)Activator.CreateInstance(compiled.CompiledAssembly.GetType("OfflineViews.HomeView"));
            var context=new Context();var routes=new RouteCollection();
            routes.MapRoute("Default","{controller}/{action}/{id}",new {controller="Home",action="Index",id=UrlParameter.Optional});
            var request=new RequestContext(context,new RouteData());
            var controller=new HomeController();
            var cc=new ControllerContext(request,controller);
            var writer=new StringWriter();
            view.ViewContext=new ViewContext(cc,new EmptyView(),new ViewDataDictionary(model),new TempDataDictionary(),writer);
            view.ViewData=new ViewDataDictionary<DemoBannerResult>(model);
            view.InitHelpers();
            view.Url=new UrlHelper(request,routes);
            view.ExecutePageHierarchy(new WebPageContext(context,view,model),writer);
            var html=writer.ToString();
            Check(html.Contains("Key Vault DemoBanner (non-sensitive demonstration):"),"visible labeled banner");
            foreach(var name in new[]{"Students","Courses","Instructors"})
                Check(html.Contains("href=\"/"+name+"\"") || html.Contains("href=\"/"+name+"/Index\""),"preserved "+name+" navigation");
            foreach(var marker in new[]{"private-error-marker","token-marker","OtherSecret","offline.vault"})
                Check(!html.Contains(marker),"actual Razor HTML no private error/credential/other-secret leak");
            if(model!=null && model.Available) {
                Check(html.Contains(HttpUtility.HtmlEncode(model.Value)) && !html.Contains("<script>"),"actual Razor encodes hostile SDK value");
                Check(html.Contains("Retrieved from Key Vault") && !html.Contains("Unavailable"),"success labeled only on retrieval");
            } else {
                Check(html.Contains("Unavailable") && !html.Contains("Retrieved from Key Vault"),"unavailable never claims successful retrieval");
            }
            controller.Dispose();
        }
    }
    static int Main(string[] args)
    {
        try {Run(args[0]).GetAwaiter().GetResult();Console.WriteLine("SUMMARY DemoBanner checks="+checks+" passed="+checks+" failed=0");return 0;}
        catch(Exception e) {Console.WriteLine(e);Console.WriteLine("SUMMARY DemoBanner checks="+checks+" failed=1");return 1;}
    }
}
