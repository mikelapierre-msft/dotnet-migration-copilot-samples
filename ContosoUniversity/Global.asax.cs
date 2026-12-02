using System;
using System.Web;
using System.Web.Mvc;
using System.Web.Optimization;
using System.Web.Routing;
using ContosoUniversity.Data;

namespace ContosoUniversity
{
    public class MvcApplication : HttpApplication
    {
        protected void Application_Start()
        {
            AreaRegistration.RegisterAllAreas();
            FilterConfig.RegisterGlobalFilters(GlobalFilters.Filters);
            RouteConfig.RegisterRoutes(RouteTable.Routes);
            BundleConfig.RegisterBundles(BundleTable.Bundles);
            
            // Azure/MI and missing/malformed policy return before connection resolution.
            if (DatabaseStartupPolicy.CanInitialize())
                InitializeDatabase();
        }

        private void InitializeDatabase()
        {
            if (!DatabaseStartupPolicy.CanInitialize()) return;
            using (var context = SchoolContextFactory.Create())
            {
                DbInitializer.Initialize(context);
            }
        }
    }
}
