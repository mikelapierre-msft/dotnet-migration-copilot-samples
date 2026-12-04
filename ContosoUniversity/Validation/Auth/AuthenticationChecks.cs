using System;
using System.Collections;
using System.Collections.Generic;
using System.Linq;
using System.Security.Claims;
using System.Security.Principal;
using System.Web;
using System.Web.Helpers;
using System.Web.Mvc;
using System.Web.Routing;
using ContosoUniversity;
using ContosoUniversity.Controllers;
using ContosoUniversity.Services;

sealed class UserContext : HttpContextBase
{
    private readonly IPrincipal user;
    private readonly IDictionary items = new Hashtable();
    public UserContext(IPrincipal user) { this.user = user; }
    public override IPrincipal User { get { return user; } set { throw new NotSupportedException(); } }
    public override IDictionary Items { get { return items; } }
}

sealed class AuthorizationProbe : AuthorizeAttribute
{
    public bool Allows(IPrincipal user) { return AuthorizeCore(new UserContext(user)); }
}

public sealed class NoDataController : Controller
{
    public ActionResult Index() { return new EmptyResult(); }
}

static class AuthenticationChecks
{
    private static int checks;
    private static void Check(bool condition, string name)
    {
        if (!condition) throw new Exception("FAIL: " + name);
        checks++;
        Console.WriteLine("PASS: " + name);
    }

    private static ClaimsPrincipal Principal(string role = null, string username = "reader@example.invalid",
        string subject = "subject-one")
    {
        var claims = new List<Claim> {
            new Claim(ClaimTypes.Name, "Friendly name"),
            new Claim(ClaimTypes.NameIdentifier, subject),
            new Claim("preferred_username", username)
        };
        if (role != null) claims.Add(new Claim(ClaimTypes.Role, role));
        return new ClaimsPrincipal(new ClaimsIdentity(claims, "aad"));
    }

    public static int Main()
    {
        var names = new[] { "WEBSITE_INSTANCE_ID", "WEBSITE_SITE_NAME", "WEBSITE_HOSTNAME",
            "WEBSITE_OWNER_NAME", "WEBSITE_RESOURCE_GROUP", "WEBSITE_HOME_STAMPNAME",
            "IDENTITY_ENDPOINT", "MSI_ENDPOINT" };
        var previous = names.ToDictionary(x => x, Environment.GetEnvironmentVariable);
        try
        {
            foreach (var name in names) Environment.SetEnvironmentVariable(name, null);
            var anonymous = new GenericPrincipal(new GenericIdentity(""), new string[0]);
            var user = Principal();
            var admin = Principal("Admin");
            var filters = new GlobalFilterCollection();
            FilterConfig.RegisterGlobalFilters(filters);
            var general = filters.Select(x => x.Instance).OfType<AuthorizeAttribute>().Single();
            var access = new AuthorizationProbe { Roles = general.Roles, Users = general.Users };
            Check(!access.Allows(anonymous), "anonymous MVC access denied");
            Check(access.Allows(user), "tenant user retains ordinary application access");
            var notificationGate = typeof(NotificationsController).GetCustomAttributes(typeof(AuthorizeAttribute), true)
                .Cast<AuthorizeAttribute>().Single();
            var notificationAccess = new AuthorizationProbe { Roles = notificationGate.Roles };
            Check(!notificationAccess.Allows(anonymous), "anonymous notification consumption denied");
            Check(!notificationAccess.Allows(user), "ordinary user notification consumption denied");
            Check(notificationAccess.Allows(admin), "Admin notification consumption allowed");
            Check(!notificationAccess.Allows(Principal("OtherRole")), "unrelated role does not grant Admin access");
            foreach (var denied in new[] { anonymous, (IPrincipal)user })
            {
                var descriptor = new ReflectedActionDescriptor(typeof(NoDataController).GetMethod("Index"), "Index",
                    new ReflectedControllerDescriptor(typeof(NoDataController)));
                var context = new AuthorizationContext(
                    new ControllerContext(new UserContext(denied), new RouteData(), new NoDataController()), descriptor);
                new AppAuthorizeAttribute { Roles = "Admin" }.OnAuthorization(context);
                Check(((HttpStatusCodeResult)context.Result).StatusCode == (denied.Identity.IsAuthenticated ? 403 : 401),
                    denied.Identity.IsAuthenticated ? "role denial returns 403 without sign-in loop" : "anonymous denial retains 401 sign-in challenge");
            }
            Check(AppUserIdentity.DisplayName(user) == "reader@example.invalid", "authenticated notification attribution");
            var longName = Principal(username: new string('a', 150));
            ((ClaimsIdentity)longName.Identity).AddClaim(new Claim("oid", "01234567-89ab-cdef-0123-456789abcdef"));
            Check(AppUserIdentity.DisplayName(longName) == "01234567-89ab-cdef-0123-456789abcdef",
                "long identity names cannot invalidate notification payloads");
            Check(AppUserIdentity.DisplayName(anonymous) == "System", "non-user background attribution preserved");
            Environment.SetEnvironmentVariable("WEBSITE_SITE_NAME", "offline-auth-fixture");
            FilterConfig.RegisterGlobalFilters(new GlobalFilterCollection());
            var first = user.FindFirst(AntiForgeryConfig.UniqueClaimTypeIdentifier);
            var second = Principal(subject: "subject-two").FindFirst(AntiForgeryConfig.UniqueClaimTypeIdentifier);
            Check(first != null && second != null && first.Value != second.Value,
                "Azure anti-forgery identity distinguishes users with identical display names");
            Console.WriteLine("PASS authentication checks=" + checks);
            return 0;
        }
        catch (Exception error) { Console.WriteLine(error); return 1; }
        finally
        {
            foreach (var pair in previous) Environment.SetEnvironmentVariable(pair.Key, pair.Value);
        }
    }
}
