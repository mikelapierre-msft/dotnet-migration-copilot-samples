using System;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Mvc;
using ContosoUniversity.Services;
using ContosoUniversity.Models;
using ContosoUniversity.Data;

namespace ContosoUniversity.Controllers
{
    public abstract class BaseController : Controller
    {
        protected SchoolContext db;
        protected NotificationService notificationService = new NotificationService();

        public BaseController()
        {
            db = SchoolContextFactory.Create();
        }

        protected Task SendEntityNotificationAsync(string entityType, string entityId, EntityOperation operation)
        {
            return SendEntityNotificationAsync(entityType, entityId, null, operation);
        }

        protected async Task SendEntityNotificationAsync(string entityType, string entityId, string entityDisplayName, EntityOperation operation)
        {
            try
            {
                var userName = "System"; // No authentication, use System as default user
                using (var budget = new CancellationTokenSource(TimeSpan.FromSeconds(8)))
                    await notificationService.SendNotificationAsync(entityType, entityId, entityDisplayName, operation, userName, budget.Token);
            }
            catch (Exception ex)
            {
                // Save already committed. Do not turn this into a CRUD error or imply rollback.
                NotificationService.Diagnose("post-save-send", ex);
                TempData["NotificationWarning"] = NotificationService.SendWarning;
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                db?.Dispose();
            }
            base.Dispose(disposing);
        }
    }
}
