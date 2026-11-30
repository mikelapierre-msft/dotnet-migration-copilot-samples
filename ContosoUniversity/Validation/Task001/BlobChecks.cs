// Standalone offline feature checks; see Run-BlobChecks.ps1. Not web application source.
using System;
using System.Collections.Generic;
using System.Collections.Specialized;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;
using System.Web;
using System.Web.Mvc;
using System.Web.Routing;
using System.Xml.Linq;
using Azure;
using Azure.Core;
using Azure.Core.Pipeline;
using Azure.Identity;
using Azure.Storage.Blobs;
using ContosoUniversity.Services;
using ContosoUniversity.Models;
using ContosoUniversity.Controllers;

internal static class BlobChecks
{
    static int checks, failures;
    static readonly string Old = TeachingMaterialReference.Prefix+"course_1045_2b7f6522-b007-4c5d-9304-57b3ef4a182c.jpg";
    static void Check(string name, bool pass)
    {
        ++checks; if(!pass) ++failures;
        Console.WriteLine((pass?"PASS ":"FAIL ")+name);
    }
    static void Reject(string name, Action action)
    {
        try {action();Check(name,false);} catch(TeachingMaterialException) {Check(name,true);}
    }
    static async Task<int> Main(string[] args)
    {
        try {
            References();
            await Workflows();
            Configuration();
            await SdkTransport();
            await Controller();
            Views(args[0]);
        } catch(Exception ex) {++failures;Console.WriteLine("UNEXPECTED "+ex);}
        Console.WriteLine("SUMMARY checks="+checks+" passed="+(checks-failures)+" failed="+failures);
        return failures==0?0:1;
    }
    static void References()
    {
        Check("Legacy exact deterministic mapping",TeachingMaterialReference.BlobKey(Old)=="course_1045_2b7f6522-b007-4c5d-9304-57b3ef4a182c.jpg");
        var names=new HashSet<string>();
        foreach(var ext in new[]{"jpg","jpeg","png","gif","bmp"}) {
            var reference=TeachingMaterialReference.NewReference(7,"lecture notes (1)."+ext.ToUpperInvariant(),10);
            Check("Accepted extension "+ext,reference.EndsWith("."+ext) && TeachingMaterialReference.BlobKey(reference).StartsWith("course_") && reference.Length<=255);
            Check("Forced image type "+ext,TeachingMaterialReference.ContentType(reference).StartsWith("image/"));
        }
        for(int i=0;i<1000;i++) names.Add(TeachingMaterialReference.NewReference(7,"image.jpg",1));
        Check("1000 unique names",names.Count==1000);
        foreach(var path in new[]{null,"","https://example.test/a.jpg","~/Uploads/Other/a.jpg",
            TeachingMaterialReference.Prefix+"../a.jpg",TeachingMaterialReference.Prefix+"a%2fb.jpg",
            TeachingMaterialReference.Prefix+"a\\b.jpg",TeachingMaterialReference.Prefix+"a.jpg?x=y",
            TeachingMaterialReference.Prefix+"a.jpg#x",TeachingMaterialReference.Prefix+"x.svg",
            TeachingMaterialReference.Prefix+"a:b.jpg",TeachingMaterialReference.Prefix+"a..jpg",
            TeachingMaterialReference.Prefix+"x.jpg\r\nHeader: bad",TeachingMaterialReference.Prefix+new string('a',240)+".png"})
            Reject("Unsafe persisted reference "+(path==null?"null":Array.IndexOf(new[]{""},path).ToString()) ,()=>TeachingMaterialReference.BlobKey(path));
        foreach(var path in new[]{"../image.jpg","C:\\fakepath\\a.jpg","https://x/a.jpg","a%2f.jpg","a.jpg.exe","a.svg","a..jpg","a\0.jpg","a\r.jpg"})
            Reject("Unsafe upload name rejected",()=>TeachingMaterialReference.NewReference(7,path,10));
        foreach(var length in new[]{-1,0,TeachingMaterialReference.MaximumBytes+1})
            Reject("Declared length rejected "+length,()=>TeachingMaterialReference.NewReference(7,"a.jpg",length));
        Check("Exact declared limit accepted",TeachingMaterialReference.NewReference(7,"a.jpg",TeachingMaterialReference.MaximumBytes)!=null);
        var input=new MemoryStream(new byte[8]);
        using(var bounded=new TeachingMaterialReadStream(input,8)) {
            Check("Bounded nonseekable stream",!bounded.CanSeek&&!bounded.CanWrite);
            var buffer=new byte[32];
            Check("Zero length read stays zero",bounded.Read(buffer,0,0)==0);
            Check("Synchronous bounded read",bounded.Read(buffer,0,32)==8&&bounded.Read(buffer,0,1)==0);
        }
        Check("Upload wrapper leaves request stream open",input.CanRead);
        var owned = new TrackedStream();
        using(var bounded=new TeachingMaterialReadStream(owned,32,leaveOpen:false)) { }
        Check("Download wrapper disposes owned response stream",owned.Disposed);
        using(var bounded=new TeachingMaterialReadStream(new MemoryStream(new byte[9]),8))
            Reject("Synchronous streamed overrun rejected",()=>bounded.Read(new byte[32],0,32));
    }
    static HttpPostedFileBase Upload(int actual=32, int? declared=null,string name="lecture.png")
    { return new Posted(new MemoryStream(new byte[actual]),declared??actual,name); }
    static Course Course(string path=null) {return new Course{CourseID=7,Title="Chemistry",DepartmentID=1,TeachingMaterialImagePath=path};}
    static TeachingMaterialWorkflow Workflow(FakeStore store) {return new TeachingMaterialWorkflow(()=>store);}
    static async Task Workflows()
    {
        var store=new FakeStore(); var flow=Workflow(store); var course=Course("posted-hostile");
        int saves=0;
        var result=await flow.SaveAsync(course,null,null,()=>++saves,CancellationToken.None);
        Check("Optional upload saves with no storage/config access",result.Saved&&saves==1&&store.Events.Count==0&&course.TeachingMaterialImagePath==null);
        course=Course("forged");store=new FakeStore();flow=Workflow(store);saves=0;
        result=await flow.SaveAsync(course,Old,null,()=>++saves,CancellationToken.None);
        Check("No replacement retains authoritative path",result.Saved&&course.TeachingMaterialImagePath==Old&&store.Events.Count==0);
        result=await flow.SaveAsync(Course(),null,Upload(),()=>{Check("Upload precedes database save",store.Uploaded.Count==1);},CancellationToken.None);
        Check("Successful create retains new object",result.Saved&&result.Warning==null&&store.Deleted.Count==0);

        foreach(var ext in new[]{"jpg","jpeg","png","gif","bmp"}) {
            store=new FakeStore();course=Course();flow=Workflow(store);
            result=await flow.SaveAsync(course,null,Upload(name:"image."+ext),()=>{},CancellationToken.None);
            Check("Streamed workflow accepts "+ext,result.Saved&&store.ByteCount==32);
        }
        store=new FakeStore();course=Course();flow=Workflow(store);
        result=await flow.SaveAsync(course,null,Upload(TeachingMaterialReference.MaximumBytes),()=>{},CancellationToken.None);
        Check("Exact 5 MiB streamed upload accepted",result.Saved&&store.ByteCount==TeachingMaterialReference.MaximumBytes);
        foreach(var tuple in new[]{new[]{1,TeachingMaterialReference.MaximumBytes+1},new[]{TeachingMaterialReference.MaximumBytes+1,1},
            new[]{33,32},new[]{0,32},new[]{1,2}}) {
            store=new FakeStore();course=Course("forged");flow=Workflow(store);saves=0;
            result=await flow.SaveAsync(course,Old,Upload(tuple[0],tuple[1]),()=>++saves,CancellationToken.None);
            Check("Invalid length prevents save "+tuple[0]+"/"+tuple[1],!result.Saved&&saves==0&&course.TeachingMaterialImagePath==Old);
            Check("Invalid length never deletes old",!store.Deleted.Contains(Old));
            Check("Read limit plus at most one probe byte",store.ByteCount<=TeachingMaterialReference.MaximumBytes+1);
        }
        store=new FakeStore();flow=Workflow(store);course=Course("posted-other-key");saves=0;
        result=await flow.SaveAsync(course,Old,Upload(),()=> {
            ++saves; store.Events.Add("save");
            Check("Old object retained until replacement save",store.Deleted.Count==0&&course.TeachingMaterialImagePath!=Old);
        },CancellationToken.None);
        Check("Successful replacement save then old cleanup",result.Saved&&saves==1&&store.Events.SequenceEqual(new[]{"upload","save","delete"})&&store.Deleted.Single()==Old);
        store=new FakeStore();flow=Workflow(store);course=Course();
        result=await flow.SaveAsync(course,Old,Upload(),()=>{throw new InvalidOperationException("private SQL details");},CancellationToken.None);
        Check("Failed save restores authoritative reference",!result.Saved&&course.TeachingMaterialImagePath==Old);
        Check("Failed save compensates new object only",store.Deleted.Count==1&&store.Deleted[0]==store.Uploaded[0]&&!store.Deleted.Contains(Old));
        Check("Save error does not leak exception",!result.Error.Contains("private SQL"));
        store=new FakeStore{UploadFailure=new IOException("credentials must not leak")};flow=Workflow(store);course=Course();saves=0;
        result=await flow.SaveAsync(course,Old,Upload(),()=>++saves,CancellationToken.None);
        Check("Failed upload retains old and no save",!result.Saved&&saves==0&&course.TeachingMaterialImagePath==Old);
        Check("Ambiguous upload compensates generated key only",store.Deleted.Single()==store.Uploaded.Single());
        Check("Upload exception hidden",!result.Error.Contains("credentials"));
        foreach(int status in new[]{409,412}) {
            store=new FakeStore{UploadFailure=new RequestFailedException(status,"collision")};flow=Workflow(store);
            result=await flow.SaveAsync(Course(),Old,Upload(),()=>{},CancellationToken.None);
            Check("Collision "+status+" does not delete another object",!result.Saved&&store.Deleted.Count==0);
        }
        var trace=new StringWriter();
        using(var listener=new TextWriterTraceListener(trace)) {
            Trace.Listeners.Add(listener);
            store=new FakeStore{DeleteFailure=true};flow=Workflow(store);course=Course();
            result=await flow.SaveAsync(course,Old,Upload(),()=>{},CancellationToken.None);
            Check("Replacement cleanup failure preserves saved new reference",result.Saved&&course.TeachingMaterialImagePath!=Old&&result.Warning.Contains(Old));
            Trace.Flush();
            Check("Cleanup logs exact safe recovery reference",trace.ToString().Contains(Old)&&!trace.ToString().Contains("secret-detail"));
            result=await flow.SaveAsync(course,Old,Upload(),()=>{throw new Exception();},CancellationToken.None);
            Check("Failed-save cleanup error visible with new reference",!result.Saved&&result.Warning.Contains(store.Uploaded.Last())&&course.TeachingMaterialImagePath==Old);
            Trace.Listeners.Remove(listener);
        }
        store=new FakeStore();flow=Workflow(store);saves=0;
        result=await flow.DeleteAsync(Old,()=>{++saves;store.Events.Add("save");});
        Check("Course deletion saves before object cleanup",result.Saved&&saves==1&&store.Events.SequenceEqual(new[]{"save","delete"})&&store.Deleted.Single()==Old);
        store=new FakeStore();flow=Workflow(store);
        result=await flow.DeleteAsync(Old,()=>{throw new Exception();});
        Check("Failed course deletion never deletes object",!result.Saved&&store.Deleted.Count==0);
        store.DeleteFailure=true;
        result=await flow.DeleteAsync(Old,()=>{});
        Check("Deletion cleanup failure visible with recovery key",result.Saved&&result.Warning.Contains(Old));
        saves=0;
        result=await flow.DeleteAsync("https://hostile/image.jpg",()=>++saves);
        Check("Unsafe saved reference blocks deletion before save",!result.Saved&&saves==0);
        result=await flow.DeleteAsync(null,()=>++saves);
        Check("Course without image deletes without Blob",result.Saved&&saves==1);
        store=new FakeStore();flow=Workflow(store);
        using(var cts=new CancellationTokenSource()) {
            cts.Cancel();
            result=await flow.SaveAsync(Course(),Old,Upload(),()=>{},cts.Token);
        }
        Check("Cancelled upload retains old, independent cleanup token",!result.Saved&&store.Deleted.Count==1&&!store.CleanupWasCancelled);
        flow=new TeachingMaterialWorkflow(()=>{throw new TeachingMaterialException("Configure StorageServiceUri.");});
        course=Course();
        result=await flow.SaveAsync(course,Old,Upload(),()=>{},CancellationToken.None);
        Check("Configuration failure before upload has actionable safe error",!result.Saved&&result.Warning==null&&result.Error.Contains("StorageServiceUri")&&course.TeachingMaterialImagePath==Old);
    }
    static NameValueCollection Settings()
    {return new NameValueCollection{{"DemoStage","live"},{"AzureCredentialMode","ManagedIdentity"},{"StorageServiceUri","https://offline.blob.core.windows.net/"},{"StorageContainerName","teaching-live"}};}
    static void Configuration()
    {
        foreach(var stage in new[]{"live","golden"}) {
            var s=Settings();s["DemoStage"]=stage;
            var config=new AzureClientConfiguration(s,k=>null);
            Check("Explicit stage and system identity "+stage,config.CreateCredential() is ManagedIdentityCredential&&config.StorageContainerName=="teaching-live"&&config.StorageServiceUri.Scheme=="https");
        }
        foreach(var stage in new[]{null,"","LIVE","development"}) {
            var s=Settings();s["DemoStage"]=stage;
            Reject("Bad stage fails closed",()=>new AzureClientConfiguration(s,k=>null));
        }
        foreach(var uri in new[]{null,"","http://x.blob.core.windows.net/","https://x.test/c","https://x.test/?sig=secret","https://u:p@x.test/","https://x.test/#x","UseDevelopmentStorage=true","https://localhost/","https://x.test:444/","https://127.0.0.1/"}) {
            var s=Settings();s["StorageServiceUri"]=uri;
            Reject("Endpoint rejects key/SAS/path/invalid URI",()=>{var value=new AzureClientConfiguration(s,k=>null).StorageServiceUri;});
        }
        foreach(var name in new[]{null,"","ab","UPPER","a--b","a/b","$root","a-",new string('a',64)}) {
            var s=Settings();s["StorageContainerName"]=name;
            Reject("Invalid container rejected",()=>{var value=new AzureClientConfiguration(s,k=>null).StorageContainerName;});
        }
        foreach(var mode in new[]{null,"","DefaultAzureCredential","ClientSecret","azurecli"}) {
            var s=Settings();s["AzureCredentialMode"]=mode;
            Reject("No credential discovery/fallback",()=>new AzureClientConfiguration(s,k=>null).CreateCredential());
        }
        var cli=Settings();cli["AzureCredentialMode"]="AzureCli";
        Reject("CLI requires isolated AZURE_CONFIG_DIR",()=>new AzureClientConfiguration(cli,k=>null).CreateCredential());
        Reject("CLI rejects relative AZURE_CONFIG_DIR",()=>new AzureClientConfiguration(cli,k=>"relative").CreateCredential());
        Reject("App Service refuses CLI identity",()=>new AzureClientConfiguration(cli,k=>k=="WEBSITE_INSTANCE_ID"?"site":@"C:\isolated").CreateCredential());
        Check("Explicit isolated CLI construction only",new AzureClientConfiguration(cli,k=>k=="AZURE_CONFIG_DIR"?@"C:\isolated":null).CreateCredential() is AzureCliCredential);
    }
    static async Task SdkTransport()
    {
        var handler=new MemoryBlobHandler();var credential=new OfflineCredential();
        using(var client=new HttpClient(handler)) {
            var options=new BlobClientOptions{Transport=new HttpClientTransport(client)};
            options.Retry.MaxRetries=0;
            var service=new BlobServiceClient(new Uri("https://offline.blob.core.windows.net"),credential,options);
            var store=new BlobTeachingMaterialStore(service.GetBlobContainerClient("teaching-live"));
            var reference=TeachingMaterialReference.NewReference(7,"image.png",32);
            await store.UploadAsync(reference,new MemoryStream(new byte[32]),CancellationToken.None);
            Check("Real SDK upload passes conditional no-overwrite",handler.IfNoneMatch=="*");
            Check("Real SDK upload fixed MIME",handler.UploadType=="image/png");
            Check("Real SDK uses deterministic private key path",handler.LastPath=="/teaching-live/"+TeachingMaterialReference.BlobKey(reference));
            using(var read=await store.OpenReadAsync(reference,CancellationToken.None)) {
                var bytes=new MemoryStream();await read.CopyToAsync(bytes);
                Check("Real SDK mocked download bytes",bytes.Length==32);
            }
            await store.DeleteAsync(reference,CancellationToken.None);
            Check("Real SDK delete exact blob",handler.Objects.Count==0);
            await store.DeleteAsync(reference,CancellationToken.None);
            Check("Real SDK missing delete idempotent",handler.Objects.Count==0);
            Check("Real SDK missing read maps 404",await store.OpenReadAsync(reference,CancellationToken.None)==null);
            handler.NextStatus=403;
            try {await store.OpenReadAsync(reference,CancellationToken.None);Check("SDK forbidden propagates",false);}
            catch(RequestFailedException ex) {Check("SDK forbidden propagates",ex.Status==403);}
            handler.NextStatus=503;
            try {await store.UploadAsync(reference,new MemoryStream(new byte[1]),CancellationToken.None);Check("SDK transport failure propagates",false);}
            catch(RequestFailedException ex) {Check("SDK transport failure propagates",ex.Status==503);}
            var before=handler.Requests;
            try {await store.OpenReadAsync("https://hostile/a.jpg",CancellationToken.None);Check("SDK reference rejected before request",false);}
            catch(TeachingMaterialException) {Check("SDK reference rejected before request",handler.Requests==before);}
            var large=TeachingMaterialReference.NewReference(7,"large.png",TeachingMaterialReference.MaximumBytes);
            using(var bounded=new TeachingMaterialReadStream(new MemoryStream(new byte[TeachingMaterialReference.MaximumBytes]),TeachingMaterialReference.MaximumBytes))
                await store.UploadAsync(large,bounded,CancellationToken.None);
            Check("Real SDK nonseekable 5 MiB block upload",handler.Objects["/teaching-live/"+TeachingMaterialReference.BlobKey(large)].Length==TeachingMaterialReference.MaximumBytes&&handler.BlocksStaged==5);
            Check("Real SDK block commit conditional and typed",handler.IfNoneMatch=="*"&&handler.UploadType=="image/png");
            var overflow=TeachingMaterialReference.NewReference(7,"oversize.png",1);
            try {
                using(var bounded=new TeachingMaterialReadStream(new MemoryStream(new byte[TeachingMaterialReference.MaximumBytes+1]),TeachingMaterialReference.MaximumBytes))
                    await store.UploadAsync(overflow,bounded,CancellationToken.None);
                Check("Real SDK overrun rejected before block commit",false);
            } catch(TeachingMaterialException) {
                Check("Real SDK overrun rejected before block commit",!handler.Objects.ContainsKey("/teaching-live/"+TeachingMaterialReference.BlobKey(overflow)));
            }
            handler.Objects["/teaching-live/"+TeachingMaterialReference.BlobKey(large)]=new byte[TeachingMaterialReference.MaximumBytes+1];
            try {await store.OpenReadAsync(large,CancellationToken.None);Check("SDK oversize stored object rejected",false);}
            catch(TeachingMaterialException) {Check("SDK oversize stored object rejected",true);}
            using(var cancelled=new CancellationTokenSource()) {
                cancelled.Cancel();before=handler.Requests;
                try {await store.UploadAsync(reference,new MemoryStream(new byte[32]),cancelled.Token);Check("SDK cancellation honored",false);}
                catch(OperationCanceledException) {Check("SDK cancellation honored",handler.Requests==before);}
            }
            Check("No container create/access change/list operations",handler.RequestKinds.All(k=>k=="PUT blob"||k=="GET blob"||k=="DELETE blob"));
            Check("Only offline fake token used",credential.Calls>0);
        }
    }
    static CoursesController Controller(FakeStore store, Course course=null)
    {
        var c=new CoursesController(Workflow(store));
        c.ControllerContext=new ControllerContext(new OfflineHttp(),new RouteData(),c);
        c.OfflineDb.Departments.Add(new Department{DepartmentID=1,Name="Science"});
        if(course!=null)c.OfflineDb.Courses.Rows.Add(course);
        return c;
    }
    static async Task Controller()
    {
        var store=new FakeStore();var c=Controller(store,Course(Old));
        Check("Controller missing ID 400",((HttpStatusCodeResult)await c.TeachingMaterial(null)).StatusCode==400);
        Check("Controller missing course 404",await c.TeachingMaterial(999) is HttpNotFoundResult);
        var result=(FileStreamResult)await c.TeachingMaterial(7);
        Check("Private course-ID read uses authoritative stored path",store.Reads.Single()==Old&&result.ContentType=="image/jpeg"&&result.FileDownloadName=="");
        Check("Private response no-store/nosniff",c.Response.Headers["X-Content-Type-Options"]=="nosniff"&&((OfflineCache)c.Response.Cache).NoStore);
        result.FileStream.Dispose();
        Check("Read stream disposal supported",store.LastRead.Disposed);
        result=(FileStreamResult)await c.TeachingMaterial(7,true);
        Check("Private attachment uses safe legacy filename",result.FileDownloadName==TeachingMaterialReference.BlobKey(Old));
        result.FileStream.Dispose();
        store.Missing=true;
        Check("Missing private object gives 404",await c.TeachingMaterial(7) is HttpNotFoundResult);
        store.Missing=false;store.ReadFailure=true;
        var error=(HttpStatusCodeResult)await c.TeachingMaterial(7);
        Check("Private transport error safe 503",error.StatusCode==503&&!error.StatusDescription.Contains("secret-detail"));
        c=Controller(new FakeStore(),Course("https://hostile/a.jpg"));
        Check("Private read refuses unsafe saved path",await c.TeachingMaterial(7) is HttpNotFoundResult);
        c=Controller(new FakeStore(),Course(null));
        Check("Private read absent reference 404",await c.TeachingMaterial(7) is HttpNotFoundResult);
        var method=typeof(CoursesController).GetMethod("TeachingMaterial");
        Check("Read route only takes course ID and download flag",method.GetParameters().Select(p=>p.Name).SequenceEqual(new[]{"id","download"}));
        Check("No anonymous override on private action",!method.IsDefined(typeof(AllowAnonymousAttribute),true)&&method.IsDefined(typeof(HttpGetAttribute),true));
        foreach(var name in new[]{"Create","Edit"}) {
            var post=typeof(CoursesController).GetMethods().Single(m=>m.Name==name&&m.GetParameters().Length==2);
            var bind=(BindAttribute)post.GetParameters()[0].GetCustomAttributes(typeof(BindAttribute),true).Single();
            Check(name+" does not bind posted path",!bind.Include.Contains("TeachingMaterialImagePath"));
            Check(name+" retains antiforgery",post.IsDefined(typeof(ValidateAntiForgeryTokenAttribute),true));
        }
        store=new FakeStore();c=Controller(store);var posted=Course("https://posted");
        Check("Create ignores forged path and optional upload",await c.Create(posted,null) is RedirectToRouteResult&&posted.TeachingMaterialImagePath==null&&c.OfflineDb.Saves==1&&c.Notifications==1);
        store=new FakeStore();c=Controller(store,Course(Old));posted=Course("https://posted");
        Check("Edit without upload keeps authoritative reference",await c.Edit(posted,null) is RedirectToRouteResult&&posted.TeachingMaterialImagePath==Old&&store.Events.Count==0);
        store=new FakeStore();c=Controller(store,Course(Old));posted=Course("https://posted");
        c.OfflineDb.OnSave=()=>Check("Controller old object survives until course save",store.Deleted.Count==0);
        Check("Controller replacement succeeds",await c.Edit(posted,Upload()) is RedirectToRouteResult&&store.Deleted.Single()==Old&&c.Notifications==1);
        store=new FakeStore();c=Controller(store,Course(Old));posted=Course("forged");c.OfflineDb.FailSave=true;
        Check("Controller save failure returns form/old reference",await c.Edit(posted,Upload()) is ViewResult&&posted.TeachingMaterialImagePath==Old&&c.Notifications==0);
        Check("Controller save failure only cleans new key",store.Deleted.Single()==store.Uploaded.Single());
        store=new FakeStore{DeleteFailure=true};c=Controller(store,Course(Old));posted=Course();
        Check("Controller successful replacement exposes cleanup warning",await c.Edit(posted,Upload()) is RedirectToRouteResult&&((string)c.TempData["TeachingMaterialWarning"]).Contains(Old));
        store=new FakeStore{DeleteFailure=true};c=Controller(store,Course(Old));
        Check("Controller deletion exposes failed cleanup after commit",await c.DeleteConfirmed(7) is RedirectToRouteResult&&c.OfflineDb.Saves==1&&((string)c.TempData["TeachingMaterialWarning"]).Contains(Old));
        store=new FakeStore();c=Controller(store,Course(Old));c.OfflineDb.FailSave=true;
        Check("Controller failed deletion preserves object and form errors",await c.DeleteConfirmed(7) is ViewResult&&store.Deleted.Count==0&&!c.ModelState.IsValid);
        c=Controller(new FakeStore());
        Check("Controller missing delete course 404",await c.DeleteConfirmed(999) is HttpNotFoundResult);
        Check("Controller missing edit course 404",await c.Edit(Course(),Upload()) is HttpNotFoundResult);
        c=Controller(new FakeStore(),Course(Old));posted=Course("forged");c.ModelState.AddModelError("Title","bad");
        Check("Invalid form restores authoritative path without storage/save",await c.Edit(posted,Upload()) is ViewResult&&posted.TeachingMaterialImagePath==Old&&c.OfflineDb.Saves==0);
    }
    static void Views(string root)
    {
        foreach(var view in new[]{"Index","Details","Edit"}) {
            var text=File.ReadAllText(Path.Combine(root,"Views","Courses",view+".cshtml"));
            Check(view+" uses course-ID route, not posted/storage URL",text.Contains("@Url.Action(\"TeachingMaterial\"")&&!text.Contains("Url.Content(")&&!text.Contains("HiddenFor(model => model.TeachingMaterialImagePath)"));
            Check(view+" has private download link",text.Contains("download = true"));
        }
        Check("List shows encoded cleanup warning",File.ReadAllText(Path.Combine(root,"Views","Courses","Index.cshtml")).Contains("@TempData[\"TeachingMaterialWarning\"]"));
        Check("Delete shows errors",File.ReadAllText(Path.Combine(root,"Views","Courses","Delete.cshtml")).Contains("ValidationSummary"));
    }
    sealed class Posted : HttpPostedFileBase
    {
        readonly Stream input;readonly int length;readonly string name;
        public Posted(Stream input,int length,string name){this.input=input;this.length=length;this.name=name;}
        public override int ContentLength {get{return length;}}
        public override string FileName {get{return name;}}
        public override Stream InputStream {get{return input;}}
    }
    sealed class TrackedStream : MemoryStream
    {
        public bool Disposed;
        public TrackedStream():base(new byte[32]){}
        protected override void Dispose(bool disposing){Disposed=true;base.Dispose(disposing);}
    }
    sealed class FakeStore : ITeachingMaterialStore
    {
        public readonly List<string> Events=new List<string>(), Uploaded=new List<string>(), Deleted=new List<string>(), Reads=new List<string>();
        public long ByteCount;public Exception UploadFailure;public bool DeleteFailure, Missing, ReadFailure, CleanupWasCancelled;
        public TrackedStream LastRead;
        public async Task UploadAsync(string reference,Stream input,CancellationToken token) {
            Events.Add("upload");Uploaded.Add(reference);token.ThrowIfCancellationRequested();
            if(UploadFailure!=null)throw UploadFailure;
            var buffer=new byte[8192];int count;
            while((count=await input.ReadAsync(buffer,0,buffer.Length,token))!=0)ByteCount+=count;
        }
        public Task<Stream> OpenReadAsync(string reference,CancellationToken token) {
            Reads.Add(reference);if(ReadFailure)throw new IOException("secret-detail");
            LastRead=new TrackedStream();return Task.FromResult<Stream>(Missing?null:LastRead);
        }
        public Task DeleteAsync(string reference,CancellationToken token) {
            CleanupWasCancelled=token.IsCancellationRequested;Events.Add("delete");Deleted.Add(reference);
            if(DeleteFailure)throw new IOException("secret-detail");return Task.CompletedTask;
        }
    }
    sealed class OfflineHttp : HttpContextBase
    {
        readonly HttpResponseBase response=new OfflineResponse();
        public override HttpResponseBase Response {get{return response;}}
    }
    sealed class OfflineResponse : HttpResponseBase
    {
        readonly NameValueCollection headers=new NameValueCollection();
        readonly HttpCachePolicyBase cache=new OfflineCache();
        public override NameValueCollection Headers {get{return headers;}}
        public override HttpCachePolicyBase Cache {get{return cache;}}
    }
    sealed class OfflineCache : HttpCachePolicyBase
    {
        public bool NoStore;
        public override void SetCacheability(HttpCacheability cacheability){}
        public override void SetNoStore(){NoStore=true;}
    }
    sealed class OfflineCredential : TokenCredential
    {
        public int Calls;
        public override AccessToken GetToken(TokenRequestContext context,CancellationToken token){++Calls;return new AccessToken("offline-not-a-real-token",DateTimeOffset.UtcNow.AddHours(1));}
        public override ValueTask<AccessToken> GetTokenAsync(TokenRequestContext context,CancellationToken token){return new ValueTask<AccessToken>(GetToken(context,token));}
    }
    sealed class MemoryBlobHandler : HttpMessageHandler
    {
        public readonly Dictionary<string,byte[]> Objects=new Dictionary<string,byte[]>();
        readonly Dictionary<string,byte[]> blocks=new Dictionary<string,byte[]>();
        public readonly List<string> RequestKinds=new List<string>();
        public int Requests,NextStatus,BlocksStaged;public string IfNoneMatch,UploadType,LastPath;
        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request,CancellationToken token) {
            ++Requests;token.ThrowIfCancellationRequested();LastPath=request.RequestUri.AbsolutePath;
            RequestKinds.Add(request.Method+" "+(request.RequestUri.Query.Contains("restype=container")?"container":"blob"));
            int status=200;byte[] content=new byte[0];
            if(NextStatus!=0){status=NextStatus;NextStatus=0;}
            else if(request.Method==HttpMethod.Put) {
                IfNoneMatch=request.Headers.IfNoneMatch.ToString();
                IEnumerable<string> values;
                UploadType=request.Headers.TryGetValues("x-ms-blob-content-type",out values)?values.First():request.Content.Headers.ContentType?.MediaType;
                var query=HttpUtility.ParseQueryString(request.RequestUri.Query);
                var bytes=await request.Content.ReadAsByteArrayAsync();
                if(query["comp"]=="block") {
                    blocks[LastPath+"|"+query["blockid"]]=bytes;++BlocksStaged;
                } else if(query["comp"]=="blocklist") {
                    using(var body=new MemoryStream(bytes))
                    using(var combined=new MemoryStream()) {
                        foreach(var block in XDocument.Load(body).Root.Elements())
                            combined.Write(blocks[LastPath+"|"+block.Value],0,blocks[LastPath+"|"+block.Value].Length);
                        Objects[LastPath]=combined.ToArray();
                    }
                } else Objects[LastPath]=bytes;
                status=201;
            }
            else if(request.Method==HttpMethod.Get){if(!Objects.TryGetValue(LastPath,out content)){status=404;content=new byte[0];}}
            else if(request.Method==HttpMethod.Delete){status=Objects.Remove(LastPath)?202:404;}
            var response=new HttpResponseMessage((HttpStatusCode)status){Content=new ByteArrayContent(content??new byte[0])};
            response.Headers.TryAddWithoutValidation("ETag","\"offline-etag\"");
            response.Headers.TryAddWithoutValidation("x-ms-request-id","offline");
            response.Headers.TryAddWithoutValidation("x-ms-blob-type","BlockBlob");
            response.Headers.TryAddWithoutValidation("x-ms-server-encrypted","true");
            response.Content.Headers.LastModified=DateTimeOffset.UtcNow;
            response.Content.Headers.ContentLength=(content??new byte[0]).LongLength;
            if(status>=400)response.Headers.TryAddWithoutValidation("x-ms-error-code",status==404?"BlobNotFound":"OfflineFailure");
            return response;
        }
    }
}
