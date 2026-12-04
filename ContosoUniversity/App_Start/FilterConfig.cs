using System.Security.Claims;
using System.Web.Helpers;
using System.Web.Mvc;
using ContosoUniversity.Data;
using ContosoUniversity.Services;

namespace ContosoUniversity
{
    public class FilterConfig
    {
        public static void RegisterGlobalFilters(GlobalFilterCollection filters)
        {
            filters.Add(new HandleErrorAttribute());
            filters.Add(new AppAuthorizeAttribute());
            if (DatabaseStartupPolicy.IsAzureHost)
                AntiForgeryConfig.UniqueClaimTypeIdentifier = ClaimTypes.NameIdentifier;
        }
    }
}
