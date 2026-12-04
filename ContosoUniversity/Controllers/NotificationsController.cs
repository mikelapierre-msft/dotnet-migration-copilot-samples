using System;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Mvc;
using ContosoUniversity.Services;
using ContosoUniversity.Models;

namespace ContosoUniversity.Controllers
{
    [AppAuthorize(Roles = AppUserIdentity.AdminRole)]
    public class NotificationsController : BaseController
    {
        // GET: api/notifications - Get pending notifications for admin
        [HttpGet]
        public async Task<ActionResult> GetNotifications()
        {
            try
            {
                using (var budget = CancellationTokenSource.CreateLinkedTokenSource(Response.ClientDisconnectedToken))
                {
                    budget.CancelAfter(TimeSpan.FromSeconds(8));
                    var json = await notificationService.ReceivePollingResponseAsync(budget.Token);
                    return Content(json, "application/json");
                }
            }
            catch (Exception ex)
            {
                NotificationService.Diagnose("poll", ex);
                var message = ex is OperationCanceledException
                    ? "Notification request was cancelled or timed out. Poll again; duplicates are possible."
                    : NotificationService.SafeFailure(ex);
                return Json(new { success = false, message }, JsonRequestBehavior.AllowGet);
            }
        }

        // POST: api/notifications/mark-read
        [HttpPost]
        public JsonResult MarkAsRead(int id)
        {
            try
            {
                notificationService.MarkAsRead(id);
                return Json(new { success = true });
            }
            catch (Exception ex)
            {
                NotificationService.Diagnose("mark-read", ex);
                return Json(new { success = false, message = "Error updating notification" });
            }
        }

        // GET: Notifications/Index - Admin notification dashboard
        public ActionResult Index()
        {
            return View();
        }
    }
}
