using System.Net;
using System.Web.Mvc;

namespace ContosoUniversity.Services
{
    public sealed class AppAuthorizeAttribute : AuthorizeAttribute
    {
        protected override void HandleUnauthorizedRequest(AuthorizationContext filterContext)
        {
            if (filterContext.HttpContext.User?.Identity?.IsAuthenticated == true)
                filterContext.Result = new HttpStatusCodeResult(HttpStatusCode.Forbidden);
            else
                base.HandleUnauthorizedRequest(filterContext);
        }
    }
}
