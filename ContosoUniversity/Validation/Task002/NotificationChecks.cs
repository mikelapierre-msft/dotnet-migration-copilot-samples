// Offline only. Production services/BaseController/NotificationsController are compiled as-is.
// No application assembly/startup or SQL provider is referenced.
using System;
using System.Collections.Generic;
using System.Collections.Specialized;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Web;
using System.Web.Mvc;
using System.Web.Script.Serialization;
using Azure.Core;
using Azure.Identity;
using Azure.Messaging.ServiceBus;
using ContosoUniversity.Controllers;
using ContosoUniversity.Models;
using ContosoUniversity.Services;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;

namespace ContosoUniversity.Data
{
    public sealed class SchoolContext : IDisposable { public void Dispose() { } }
    public static class SchoolContextFactory
    {
        public static SchoolContext Create() { return new SchoolContext(); }
    }
}

class FakeTransport : INotificationTransport
{
    public readonly List<string> Events = new List<string>();
    public IReadOnlyList<ServiceBusReceivedMessage> Batch = new List<ServiceBusReceivedMessage>();
    public readonly List<ServiceBusMessage> Sent = new List<ServiceBusMessage>();
    public Exception SendError, ReceiveError, CompleteError, DeadLetterError, AbandonError, CloseError;
    public Action OnReceive, OnComplete;
    public CancellationToken ReceiveToken, SendToken;
    public Task SendAsync(ServiceBusMessage m, CancellationToken t)
    { Events.Add("send"); SendToken=t; if(SendError!=null) throw SendError; Sent.Add(m); return Task.CompletedTask; }
    public Task<IReadOnlyList<ServiceBusReceivedMessage>> ReceiveAsync(CancellationToken t)
    { Events.Add("receive"); ReceiveToken=t; OnReceive?.Invoke(); if(ReceiveError!=null) throw ReceiveError; return Task.FromResult(Batch); }
    public Task CompleteAsync(ServiceBusReceivedMessage m, CancellationToken t)
    { Events.Add("complete"); t.ThrowIfCancellationRequested(); OnComplete?.Invoke(); if(CompleteError!=null) throw CompleteError; return Task.CompletedTask; }
    public Task AbandonAsync(ServiceBusReceivedMessage m, CancellationToken t)
    { Events.Add("abandon"); t.ThrowIfCancellationRequested(); if(AbandonError!=null) throw AbandonError; return Task.CompletedTask; }
    public Task DeadLetterAsync(ServiceBusReceivedMessage m, CancellationToken t)
    { Events.Add("deadletter"); if(DeadLetterError!=null) throw DeadLetterError; return Task.CompletedTask; }
    public Task CloseAsync() { Events.Add("close"); if(CloseError!=null) throw CloseError; return Task.CompletedTask; }
}
class FakeSender : ServiceBusSender
{
    public int Sends, Closes;
    public bool FailClose;
    public override Task SendMessageAsync(ServiceBusMessage message, CancellationToken cancellationToken=default(CancellationToken))
    { ++Sends; return Task.CompletedTask; }
    public override ValueTask DisposeAsync() { ++Closes; if(FailClose) throw new Exception("hidden"); return default(ValueTask); }
}
class FakeReceiver : ServiceBusReceiver
{
    public int Receives, Closes, Max, Completes, Abandons;
    public bool FailClose;
    public TimeSpan? Wait;
    public CancellationToken Token;
    public CancellationToken CompleteToken, AbandonToken;
    public string Reason, Description;
    public override Task<IReadOnlyList<ServiceBusReceivedMessage>> ReceiveMessagesAsync(int maxMessages,
        TimeSpan? maxWaitTime=null, CancellationToken cancellationToken=default(CancellationToken))
    { ++Receives; Max=maxMessages; Wait=maxWaitTime; Token=cancellationToken; return Task.FromResult<IReadOnlyList<ServiceBusReceivedMessage>>(new List<ServiceBusReceivedMessage>()); }
    public override Task DeadLetterMessageAsync(ServiceBusReceivedMessage message, string deadLetterReason,
        string deadLetterErrorDescription=null, CancellationToken cancellationToken=default(CancellationToken))
    { Reason=deadLetterReason; Description=deadLetterErrorDescription; return Task.CompletedTask; }
    public override Task CompleteMessageAsync(ServiceBusReceivedMessage message,CancellationToken cancellationToken=default(CancellationToken))
    { ++Completes; CompleteToken=cancellationToken; return Task.CompletedTask; }
    public override Task AbandonMessageAsync(ServiceBusReceivedMessage message,IDictionary<string,object> propertiesToModify=null,CancellationToken cancellationToken=default(CancellationToken))
    { ++Abandons; AbandonToken=cancellationToken; return Task.CompletedTask; }
    public override ValueTask DisposeAsync() { ++Closes; if(FailClose) throw new Exception("hidden"); return default(ValueTask); }
}
class FakeClient : ServiceBusClient
{
    public int Closes;
    public readonly FakeSender Sender=new FakeSender();
    public readonly FakeReceiver Receiver=new FakeReceiver();
    public ServiceBusReceiverOptions Options;
    public string SendQueue, ReceiveQueue;
    public override ServiceBusSender CreateSender(string queueName, ServiceBusSenderOptions options=null)
    { SendQueue=queueName; return Sender; }
    public override ServiceBusReceiver CreateReceiver(string queueName, ServiceBusReceiverOptions options=null)
    { ReceiveQueue=queueName; Options=options; return Receiver; }
    public override ValueTask DisposeAsync() { ++Closes; return default(ValueTask); }
}
class NeverCredential : TokenCredential
{
    public int Calls;
    public override AccessToken GetToken(TokenRequestContext c,CancellationToken t) { ++Calls; throw new Exception("Token forbidden"); }
    public override ValueTask<AccessToken> GetTokenAsync(TokenRequestContext c,CancellationToken t) { ++Calls; throw new Exception("Token forbidden"); }
}
class Response : HttpResponseBase
{
    public CancellationToken Token;
    public override CancellationToken ClientDisconnectedToken => Token;
}
class Context : HttpContextBase
{
    public readonly Response Output=new Response();
    public override HttpResponseBase Response => Output;
    public override System.Security.Principal.IPrincipal User { get; set; }
}
class HelperController : BaseController
{
    public void Use(NotificationService service) { notificationService=service; }
    public Task Notify(bool display) => display
        ? SendEntityNotificationAsync("Student","7","Ada",EntityOperation.CREATE)
        : SendEntityNotificationAsync("Instructor","8",EntityOperation.DELETE);
}
class PollController : NotificationsController
{
    public void Use(NotificationService service) { notificationService=service; }
}
static class NotificationChecks
{
    static int checks;
    static void Check(bool ok,string name)
    { if(!ok) throw new Exception("FAIL "+name); ++checks; }
    static async Task<T> Fails<T>(Func<Task> run,string name) where T:Exception
    { try { await run(); } catch(T ex) { Check(true,name); return ex; } throw new Exception("Missing failure "+name); }
    static Notification Payload() => new Notification {
        Id=19,EntityType="Student",EntityId="7",Operation="UPDATE",Message="Student 'Ada' has been updated",
        CreatedAt=new DateTime(2026,11,30,9,10,11,DateTimeKind.Local),CreatedBy="Alice",IsRead=true,
        ReadAt=new DateTime(2026,11,30,9,11,0,DateTimeKind.Local) };
    static ServiceBusReceivedMessage Received(string body=null)
        => ServiceBusModelFactory.ServiceBusReceivedMessage(body:new BinaryData(body ?? JsonConvert.SerializeObject(Payload())),deliveryCount:2);
    static NotificationService Service(FakeTransport f) => new NotificationService(()=>f);
    static async Task Run(string root)
    {
        // Both overloads, all entities and operations, former label, payload names/text/user/time.
        foreach(var entity in new[]{"Student","Course","Instructor","Department"})
        foreach(EntityOperation operation in Enum.GetValues(typeof(EntityOperation)))
        foreach(bool display in new[]{false,true})
        {
            var f=new FakeTransport(); var service=Service(f); var before=DateTime.Now;
            if(display) await service.SendNotificationAsync(entity,"7","Ada",operation,"Alice");
            else await service.SendNotificationAsync(entity,"7",operation);
            var m=f.Sent.Single(); var p=JObject.Parse(m.Body.ToString());
            Check(p.Properties().Select(x=>x.Name).SequenceEqual(new[]{"Id","EntityType","EntityId","Operation","Message","CreatedAt","CreatedBy","IsRead","ReadAt"}),"payload names/casing");
            Check((string)p["EntityType"]==entity && (string)p["EntityId"]=="7" && (string)p["Operation"]==operation.ToString(),"entity/operation");
            string text=display ? entity+" 'Ada'" : entity+" (ID: 7)";
            string expected=operation==EntityOperation.CREATE ? "New "+text+" has been created" :
                text+(operation==EntityOperation.UPDATE ? " has been updated":" has been deleted");
            Check((string)p["Message"]==expected,"legacy text");
            Check((string)p["CreatedBy"]==(display?"Alice":"System") && !(bool)p["IsRead"] && p["ReadAt"].Type==JTokenType.Null && (int)p["Id"]==0,"defaults/user");
            var time=p["CreatedAt"].ToObject<DateTime>();
            Check(time>=before && time<=DateTime.Now && time.Kind==DateTimeKind.Local,"local ISO date");
            Check(m.Subject==entity+" "+operation && m.ContentType=="application/json","label/subject");
            Check(f.Events.SequenceEqual(new[]{"send","close"}),"send lifetime");
            var incoming=new FakeTransport {Batch=new[]{Received(m.Body.ToString())}};
            var wire=await Service(incoming).ReceivePollingResponseAsync(CancellationToken.None);
            var received=(JObject)JObject.Parse(wire)["notifications"][0];
            Check((string)received["EntityType"]==entity && (string)received["Operation"]==operation.ToString() &&
                (string)received["CreatedBy"]==(display?"Alice":"System") && (string)received["Message"]==expected &&
                incoming.Events.SequenceEqual(new[]{"receive","complete","close"}),"send-to-processing all variants");
        }
        var emptyUser=new FakeTransport();
        await Service(emptyUser).SendNotificationAsync("Course","1","  ",EntityOperation.UPDATE,"");
        Check((string)JObject.Parse(emptyUser.Sent[0].Body.ToString())["CreatedBy"]=="","empty user not rewritten");
        Check((string)JObject.Parse(emptyUser.Sent[0].Body.ToString())["Message"]=="Course (ID: 1) has been updated","whitespace display fallback");

        var log=new StringWriter(); var listener=new TextWriterTraceListener(log); Trace.Listeners.Add(listener);
        foreach(bool display in new[]{false,true})
        {
            var f=new FakeTransport { SendError=new UnauthorizedAccessException("secret-marker") };
            using(var c=new HelperController()) {
                c.Use(Service(f)); await c.Notify(display);
                Check((string)c.TempData["NotificationWarning"]==NotificationService.SendWarning,"visible failure warning both helpers; call-site/save ordering checked by differential");
                Check(f.Events.Last()=="close","failed send closes");
            }
        }
        Trace.Flush(); var diagnostics=log.ToString(); Trace.Listeners.Remove(listener); listener.Dispose();
        Check(diagnostics.Contains("Notification send failed") && diagnostics.Contains("post-save-send"),"service AND base diagnostics");
        Check(!diagnostics.Contains("secret-marker"),"diagnostics no exception internals");
        var init=new HelperController(); // Uses fake SQL factory, production lazy service construction.
        Check(init.TempData.Count==0,"service initialization independent of absent cloud configuration"); init.Dispose();
        var configHelper=new HelperController(); await configHelper.Notify(false);
        Check((string)configHelper.TempData["NotificationWarning"]==NotificationService.SendWarning,"bad config post-save warning"); configHelper.Dispose();

        var batch=new FakeTransport { Batch=Enumerable.Range(0,10).Select(_=>Received()).ToList() };
        var serialized=await Service(batch).ReceivePollingResponseAsync(CancellationToken.None,list=>{
            batch.Events.Add("serialized");
            Check(list.Count==10 && list[0].Id==19 && list[0].CreatedBy=="Alice" && list[0].IsRead && list[0].ReadAt!=null,"retained received fields");
            return NotificationService.SerializePollingResponse(list);
        });
        var response=new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(serialized);
        Check((bool)response["success"] && (int)response["count"]==10,"max batch response");
        Check(serialized.Contains("\"CreatedAt\":\"\\/Date(") && serialized.Contains("\"ReadAt\":\"\\/Date("),"MVC date representation preserved");
        Check(batch.Events.Take(2).SequenceEqual(new[]{"receive","serialized"}) && batch.Events.Count(x=>x=="complete")==10 && batch.Events.Last()=="close","serialize before all completes");
        // Equivalent to the legacy MVC5 JsonResult wire format, not a Newtonsoft ISO response.
        var expectedWire=new JavaScriptSerializer().Serialize(new {success=true,notifications=Enumerable.Range(0,10).Select(_=>Payload()).ToList(),count=10});
        Check(serialized==expectedWire,"byte-compatible polling JSON/date/user/casing");
        var empty=new FakeTransport();
        Check(await Service(empty).ReceivePollingResponseAsync(CancellationToken.None)=="{\"success\":true,\"notifications\":[],\"count\":0}","empty successful poll");
        Check(!empty.Events.Contains("complete") && empty.Events.Last()=="close","empty lifetime");
        var tooMany=new FakeTransport { Batch=Enumerable.Range(0,11).Select(_=>Received()).ToList() };
        await Fails<NotificationException>(()=>Service(tooMany).ReceivePollingResponseAsync(CancellationToken.None),"defensive max");
        Check(tooMany.Events.Count(x=>x=="abandon")==11 && !tooMany.Events.Contains("complete"),"over-bound not acknowledged");

        var invalids=new List<string>{"broken","null","[]","{}","{\"Id\":0,\"Id\":1}"};
        foreach(var field in new[]{"Id","EntityType","EntityId","Operation","Message","CreatedAt","CreatedBy","IsRead","ReadAt"}) {
            var p=JObject.FromObject(Payload()); p.Remove(field); invalids.Add(p.ToString());
        }
        foreach(var mutate in new Action<JObject>[]{
            p=>p["Operation"]="EXECUTE",p=>p["EntityType"]=new string('x',101),p=>p["EntityId"]="",
            p=>p["Message"]=new string('x',257),p=>p["CreatedBy"]=new string('x',101),
            p=>p["Id"]="19",p=>p["CreatedAt"]="not-date",p=>p["ReadAt"]=false,p=>p["IsRead"]="false"
        }) { var p=JObject.FromObject(Payload()); mutate(p); invalids.Add(p.ToString()); }
        foreach(var body in invalids) {
            var f=new FakeTransport {Batch=new[]{Received(body),Received()}};
            var wire=await Service(f).ReceivePollingResponseAsync(CancellationToken.None);
            Check(JObject.Parse(wire)["count"].ToObject<int>()==1 && f.Events.Count(x=>x=="deadletter")==1 && f.Events.Count(x=>x=="complete")==1,"malformed deadletter, valid continue");
        }
        var prepareFail=new FakeTransport {Batch=new[]{Received(),Received()}};
        await Fails<NotificationException>(()=>Service(prepareFail).ReceivePollingResponseAsync(CancellationToken.None,_=>throw new InvalidOperationException("secret-marker")),"serialization fails");
        Check(!prepareFail.Events.Contains("complete") && prepareFail.Events.Count(x=>x=="abandon")==2 && prepareFail.Events.Last()=="close","serialization failure abandoned");
        var redelivery=new FakeTransport {Batch=prepareFail.Batch};
        var redelivered=await Service(redelivery).ReceivePollingResponseAsync(CancellationToken.None);
        Check(JObject.Parse(redelivered)["count"].ToObject<int>()==2 && redelivery.Events.Count(x=>x=="complete")==2,
            "same redelivered payload remains processable (no exactly-once filter)");
        foreach(var error in new Exception[]{
            new ServiceBusException("secret-marker",ServiceBusFailureReason.MessageLockLost),
            new ServiceBusException("secret-marker",ServiceBusFailureReason.ServiceCommunicationProblem),
            new UnauthorizedAccessException("secret-marker") })
        {
            var f=new FakeTransport { Batch=new[]{Received()},CompleteError=error,AbandonError=error };
            var ex=await Fails<NotificationException>(()=>Service(f).ReceivePollingResponseAsync(CancellationToken.None),"settlement/lock failure");
            Check(f.Events.SequenceEqual(new[]{"receive","complete","abandon","close"}) && !ex.Message.Contains("secret-marker"),"settlement outcome safe and not empty success");
        }
        var partial=new FakeTransport { Batch=new[]{Received(),Received(),Received()} };
        int completed=0; partial.OnComplete=()=>{if(++completed==2)throw new ServiceBusException("hidden",ServiceBusFailureReason.MessageLockLost);};
        await Fails<NotificationException>(()=>Service(partial).ReceivePollingResponseAsync(CancellationToken.None),"partial completion");
        Check(partial.Events.Count(x=>x=="complete")==2 && partial.Events.Count(x=>x=="abandon")==2,"only unsettled messages abandoned after partial complete");
        var dl=new FakeTransport {Batch=new[]{Received("{}")},DeadLetterError=new Exception("hidden")};
        await Fails<NotificationException>(()=>Service(dl).ReceivePollingResponseAsync(CancellationToken.None),"deadletter failure");
        Check(dl.Events.Contains("abandon") && !dl.Events.Contains("complete"),"failed deadletter not acknowledged");
        foreach(var error in new Exception[] {new UnauthorizedAccessException("hidden"),
            new AuthenticationFailedException("hidden"),new ServiceBusException("hidden",ServiceBusFailureReason.ServiceTimeout),
            new ServiceBusException("hidden",ServiceBusFailureReason.MessagingEntityNotFound),
            new NotificationException("Configure ServiceBusQueueName as the existing queue.")})
        {
            var f=new FakeTransport {ReceiveError=error};
            var ex=await Fails<NotificationException>(()=>Service(f).ReceivePollingResponseAsync(CancellationToken.None),"actionable receive error");
            Check(!ex.Message.Contains("hidden") && f.Events.SequenceEqual(new[]{"receive","close"}),"error not empty success/no leak");
        }
        using(var cts=new CancellationTokenSource()) {
            cts.Cancel(); int creations=0; var service=new NotificationService(()=>{++creations;return new FakeTransport();});
            await Fails<OperationCanceledException>(()=>service.ReceivePollingResponseAsync(cts.Token),"cancel before receive");
            await Fails<OperationCanceledException>(()=>service.SendNotificationAsync("Student","1",EntityOperation.CREATE,cancellationToken:cts.Token),"cancel before send");
            Check(creations==0,"pre-cancel no resources");
        }
        using(var cts=new CancellationTokenSource()) {
            var f=new FakeTransport {Batch=new[]{Received()}}; f.OnReceive=()=>cts.Cancel();
            await Fails<OperationCanceledException>(()=>Service(f).ReceivePollingResponseAsync(cts.Token),"cancel during receive");
            Check(f.ReceiveToken==cts.Token && f.Events.SequenceEqual(new[]{"receive","abandon","close"}),"cancel cleanup uses independent token");
        }
        using(var cts=new CancellationTokenSource()) {
            var f=new FakeTransport {Batch=new[]{Received()}};
            await Fails<OperationCanceledException>(()=>Service(f).ReceivePollingResponseAsync(cts.Token,list=>{
                cts.Cancel(); return NotificationService.SerializePollingResponse(list); }),"cancel after serialization");
            Check(!f.Events.Contains("complete") && f.Events.Contains("abandon"),"cancel before settlement");
        }
        using(var cts=new CancellationTokenSource()) {
            var f=new FakeTransport {Batch=new[]{Received(),Received(),Received()}};
            f.OnComplete=()=>cts.Cancel();
            await Fails<OperationCanceledException>(()=>Service(f).ReceivePollingResponseAsync(cts.Token),"cancel between completions");
            Check(f.Events.Count(x=>x=="abandon")==2 && f.Events.Last()=="close","cancelled partial settlement releases only unsettled locks");
        }
        using(var cts=new CancellationTokenSource()) {
            var f=new FakeTransport(); await Service(f).SendNotificationAsync("Student","1",EntityOperation.CREATE,cancellationToken:cts.Token);
            Check(f.SendToken==cts.Token,"send cancellation forwarded");
        }
        var closeFail=new FakeTransport {CloseError=new Exception("secret-marker")};
        await Service(closeFail).SendNotificationAsync("Student","1",EntityOperation.CREATE);
        Check(closeFail.Sent.Count==1,"close error does not report confirmed send failure");
        Check((await Service(closeFail).ReceivePollingResponseAsync(CancellationToken.None)).Contains("\"success\":true"),"close error doesn't hide prepared settled response");

        var sdk=new FakeClient(); var transport=new ServiceBusNotificationTransport(sdk,"golden-notifications");
        using(var cts=new CancellationTokenSource()) {
            await transport.ReceiveAsync(cts.Token); await transport.ReceiveAsync(cts.Token);
            Check(sdk.Options.ReceiveMode==ServiceBusReceiveMode.PeekLock && sdk.Options.PrefetchCount==0,"actual SDK wiring PeekLock no prefetch");
            Check(sdk.Receiver.Max==10 && sdk.Receiver.Wait==TimeSpan.FromSeconds(1) && sdk.Receiver.Token==cts.Token,"SDK bounded max/wait/cancellation");
            await transport.DeadLetterAsync(Received("{}"),cts.Token);
            Check(sdk.Receiver.Reason=="InvalidNotification" && sdk.Receiver.Description=="Notification payload failed validation.","safe deadletter reason");
            await transport.CompleteAsync(Received(),cts.Token); await transport.AbandonAsync(Received(),cts.Token);
            Check(sdk.Receiver.Completes==1 && sdk.Receiver.Abandons==1 &&
                sdk.Receiver.CompleteToken==cts.Token && sdk.Receiver.AbandonToken==cts.Token,"actual SDK settlement/cancellation wiring");
            await transport.SendAsync(new ServiceBusMessage("test"),cts.Token); await transport.SendAsync(new ServiceBusMessage("test"),cts.Token);
        }
        await transport.CloseAsync();
        Check(sdk.SendQueue=="golden-notifications" && sdk.ReceiveQueue==sdk.SendQueue && sdk.Receiver.Receives==2 && sdk.Sender.Sends==2,"preexisting queue and link reuse");
        Check(sdk.Closes==1 && sdk.Sender.Closes==1 && sdk.Receiver.Closes==1,"sender/receiver/client disposed");
        var failingCloseClient=new FakeClient(); failingCloseClient.Sender.FailClose=true; failingCloseClient.Receiver.FailClose=true;
        var failingCloseTransport=new ServiceBusNotificationTransport(failingCloseClient,"golden-notifications");
        await failingCloseTransport.ReceiveAsync(CancellationToken.None);
        await failingCloseTransport.SendAsync(new ServiceBusMessage("test"),CancellationToken.None);
        await failingCloseTransport.CloseAsync();
        Check(failingCloseClient.Sender.Closes==1 && failingCloseClient.Receiver.Closes==1 && failingCloseClient.Closes==1,
            "failed link disposal does not skip other links/client");
        using(var cts=new CancellationTokenSource()) {
            cts.Cancel(); var preClient=new FakeClient(); var preTransport=new ServiceBusNotificationTransport(preClient,"golden-notifications");
            await Fails<OperationCanceledException>(()=>preTransport.SendAsync(new ServiceBusMessage("test"),cts.Token),"adapter pre-cancel send");
            await Fails<OperationCanceledException>(()=>preTransport.ReceiveAsync(cts.Token),"adapter pre-cancel receive");
            Check(preClient.SendQueue==null && preClient.ReceiveQueue==null,"adapter pre-cancel no links");
            await preTransport.CloseAsync();
        }
        var never=new NeverCredential();
        var realClient=new ServiceBusClient("offline.servicebus.windows.net",never);
        var constructionOnly=new ServiceBusNotificationTransport(realClient,"golden-notifications");
        await constructionOnly.CloseAsync(); Check(never.Calls==0,"real SDK construction/disposal no token/network operation");

        foreach(var host in new[]{"","sb://host.servicebus.windows.net","Endpoint=sb://host;Key=secret","user@host.test","localhost","a..test","a.test/path","a.test:443"})
            {try {ServiceBusNotificationTransport.ValidateNamespace(host);throw new Exception("Accepted invalid host");} catch(NotificationException ex) {Check(!ex.Message.Contains("secret"),"reject namespace safely");}}
        foreach(var name in new[]{"","../queue","a//b","a?sig=secret","a;key=secret","a\\b"})
            {try {ServiceBusNotificationTransport.ValidateQueue(name);throw new Exception("Accepted invalid queue");} catch(NotificationException ex) {Check(!ex.Message.Contains("secret"),"reject queue safely");}}
        Check(ServiceBusNotificationTransport.ValidateNamespace("golden.servicebus.windows.net")=="golden.servicebus.windows.net" &&
            ServiceBusNotificationTransport.ValidateQueue("golden-notifications")=="golden-notifications","valid config");
        foreach(var mode in new[]{"ManagedIdentity","AzureCli"}) {
            var settings=new NameValueCollection{{"DemoStage","golden"},{"AzureCredentialMode",mode}};
            var cfg=new AzureClientConfiguration(settings,n=>n=="AZURE_CONFIG_DIR"?Path.GetTempPath():null);
            Check(mode=="ManagedIdentity" ? cfg.CreateCredential() is ManagedIdentityCredential : cfg.CreateCredential() is AzureCliCredential,"shared explicit credential");
        }
        foreach(var stage in new[]{"","GOLDEN","staging"}) {
            try {new AzureClientConfiguration(new NameValueCollection{{"DemoStage",stage}},_=>null);throw new Exception("invalid stage");}
            catch(TeachingMaterialException) {Check(true,"invalid stage no fallback");}
        }
        foreach(var mode in new[]{"","Default","ClientSecret"}) {
            try {new AzureClientConfiguration(new NameValueCollection{{"DemoStage","live"},{"AzureCredentialMode",mode}},_=>null).CreateCredential();throw new Exception("invalid credential mode");}
            catch(TeachingMaterialException) {Check(true,"invalid mode no fallback");}
        }
        try { new AzureClientConfiguration(new NameValueCollection{{"DemoStage","golden"},{"AzureCredentialMode","AzureCli"}},_=>null).CreateCredential(); throw new Exception("isolation missing"); }
        catch(TeachingMaterialException) {Check(true,"CLI isolation required");}
        try { new AzureClientConfiguration(new NameValueCollection{{"DemoStage","live"},{"AzureCredentialMode","AzureCli"}},n=>n=="WEBSITE_INSTANCE_ID"?"app":Path.GetTempPath()).CreateCredential(); throw new Exception("CLI on App Service"); }
        catch(TeachingMaterialException) {Check(true,"App Service MI required");}

        var poll=new PollController(); var context=new Context();
        poll.ControllerContext=new ControllerContext(context,new System.Web.Routing.RouteData(),poll);
        var pollFake=new FakeTransport {Batch=new[]{Received()}}; poll.Use(Service(pollFake));
        var result=await poll.GetNotifications() as ContentResult;
        Check(result!=null && result.ContentType=="application/json" && JObject.Parse(result.Content)["count"].ToObject<int>()==1,"actual route prepared response");
        poll.Use(Service(new FakeTransport {ReceiveError=new UnauthorizedAccessException("hidden")}));
        var errorResult=await poll.GetNotifications() as JsonResult;
        Check(errorResult!=null && !(bool)errorResult.Data.GetType().GetProperty("success").GetValue(errorResult.Data) &&
            !new JavaScriptSerializer().Serialize(errorResult.Data).Contains("hidden"),"actual route safe error");
        using(var cts=new CancellationTokenSource()) {
            cts.Cancel();context.Output.Token=cts.Token;poll.Use(Service(new FakeTransport()));
            var cancelled=await poll.GetNotifications() as JsonResult;
            Check(cancelled!=null && !(bool)cancelled.Data.GetType().GetProperty("success").GetValue(cancelled.Data),"controller disconnect cancellation");
        }
        Check((bool)((JsonResult)poll.MarkAsRead(1)).Data.GetType().GetProperty("success").GetValue(((JsonResult)poll.MarkAsRead(1)).Data),"read remains no-op");
        poll.Dispose();
        var layout=File.ReadAllText(Path.Combine(root,"Views/Shared/_Layout.cshtml"));
        Check(layout.Contains("@TempData[\"NotificationWarning\"]") && !layout.Contains("Html.Raw"),"visible Razor-encoded warning");
        var script=File.ReadAllText(Path.Combine(root,"Scripts/notifications.js"));
        Check(script.Contains("checkInterval: 5000") && script.Contains("fetch('/Notifications/GetNotifications'") && script.Contains("60000"),"polling/toast unchanged");
    }
    public static int Main(string[] args)
    {
        try {Run(args[0]).GetAwaiter().GetResult();Console.WriteLine("PASS notification checks="+checks);return 0;}
        catch(Exception ex) {Console.WriteLine(ex);Console.WriteLine("checks before failure="+checks);return 1;}
    }
}
