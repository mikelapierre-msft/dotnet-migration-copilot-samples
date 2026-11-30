using System;
using Microsoft.EntityFrameworkCore;
using System.Linq;
using System.Net;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Mvc;
using System.Web;
using ContosoUniversity.Models;
using ContosoUniversity.Services;

namespace ContosoUniversity.Controllers
{
    public class CoursesController : BaseController
    {
        private readonly TeachingMaterialWorkflow materials;
        public CoursesController() : this(new TeachingMaterialWorkflow(BlobTeachingMaterialStore.FromAppSettings)) { }
        public CoursesController(TeachingMaterialWorkflow materials)
        {
            this.materials = materials ?? throw new ArgumentNullException(nameof(materials));
        }

        // GET: Courses
        public ActionResult Index()
        {
            var courses = db.Courses.Include(c => c.Department);
            return View(courses.ToList());
        }

        // GET: Courses/Details/5
        public ActionResult Details(int? id)
        {
            if (id == null) return new HttpStatusCodeResult(HttpStatusCode.BadRequest);
            Course course = db.Courses.Include(c => c.Department).SingleOrDefault(c => c.CourseID == id);
            if (course == null) return HttpNotFound();
            return View(course);
        }

        // Same controller/application access policy as Details. No public URL, posted path or SAS.
        [HttpGet]
        public async Task<ActionResult> TeachingMaterial(int? id, bool download = false)
        {
            if (id == null) return new HttpStatusCodeResult(HttpStatusCode.BadRequest);
            var course = db.Courses.Find(id);
            if (course == null || string.IsNullOrEmpty(course.TeachingMaterialImagePath)) return HttpNotFound();
            string key;
            try { key = TeachingMaterialReference.BlobKey(course.TeachingMaterialImagePath); }
            catch (TeachingMaterialException) { return HttpNotFound(); }
            try
            {
                using (var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(30)))
                {
                    var stream = await materials.Store.OpenReadAsync(course.TeachingMaterialImagePath, timeout.Token);
                    if (stream == null) return HttpNotFound();
                    Response.Cache.SetCacheability(HttpCacheability.NoCache);
                    Response.Cache.SetNoStore();
                    Response.Headers["X-Content-Type-Options"] = "nosniff";
                    var type = TeachingMaterialReference.ContentType(course.TeachingMaterialImagePath);
                    return download ? File(stream, type, key) : File(stream, type);
                }
            }
            catch (TeachingMaterialException ex)
            {
                return new HttpStatusCodeResult(HttpStatusCode.ServiceUnavailable, ex.Message);
            }
            catch (Exception)
            {
                return new HttpStatusCodeResult(HttpStatusCode.ServiceUnavailable,
                    "Teaching material is unavailable. Check storage configuration and access.");
            }
        }

        public ActionResult Create()
        {
            ViewBag.DepartmentID = new SelectList(db.Departments, "DepartmentID", "Name");
            return View(new Course());
        }

        [HttpPost]
        [ValidateAntiForgeryToken]
        public async Task<ActionResult> Create([Bind(Include = "CourseID,Title,Credits,DepartmentID")] Course course, HttpPostedFileBase teachingMaterialImage)
        {
            // Metadata is never accepted from a hidden/form field, including on an invalid form.
            course.TeachingMaterialImagePath = null;
            ModelState.Remove("TeachingMaterialImagePath");
            if (ModelState.IsValid)
            {
                TeachingMaterialChange change;
                using (var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(30)))
                    change = await materials.SaveAsync(course, null, teachingMaterialImage, () =>
                    {
                        db.Courses.Add(course);
                        db.SaveChanges();
                    }, timeout.Token);
                if (change.Saved)
                {
                    if (change.Warning != null) TempData["TeachingMaterialWarning"] = change.Warning;
                    await SendEntityNotificationAsync("Course", course.CourseID.ToString(), course.Title, EntityOperation.CREATE);
                    return RedirectToAction("Index");
                }
                AddMaterialErrors(change);
            }
            ViewBag.DepartmentID = new SelectList(db.Departments, "DepartmentID", "Name", course.DepartmentID);
            return View(course);
        }

        public ActionResult Edit(int? id)
        {
            if (id == null) return new HttpStatusCodeResult(HttpStatusCode.BadRequest);
            Course course = db.Courses.Find(id);
            if (course == null) return HttpNotFound();
            ViewBag.DepartmentID = new SelectList(db.Departments, "DepartmentID", "Name", course.DepartmentID);
            return View(course);
        }

        [HttpPost]
        [ValidateAntiForgeryToken]
        public async Task<ActionResult> Edit([Bind(Include = "CourseID,Title,Credits,DepartmentID")] Course course, HttpPostedFileBase teachingMaterialImage)
        {
            // Detached authoritative snapshot avoids attaching a second entity with the same key.
            var existing = db.Courses.AsNoTracking().SingleOrDefault(c => c.CourseID == course.CourseID);
            if (existing == null) return HttpNotFound();
            course.TeachingMaterialImagePath = existing.TeachingMaterialImagePath;
            ModelState.Remove("TeachingMaterialImagePath");
            if (ModelState.IsValid)
            {
                TeachingMaterialChange change;
                using (var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(30)))
                    change = await materials.SaveAsync(course, existing.TeachingMaterialImagePath, teachingMaterialImage, () =>
                    {
                        db.Entry(course).State = EntityState.Modified;
                        db.SaveChanges();
                    }, timeout.Token);
                if (change.Saved)
                {
                    if (change.Warning != null) TempData["TeachingMaterialWarning"] = change.Warning;
                    await SendEntityNotificationAsync("Course", course.CourseID.ToString(), course.Title, EntityOperation.UPDATE);
                    return RedirectToAction("Index");
                }
                AddMaterialErrors(change);
            }
            ViewBag.DepartmentID = new SelectList(db.Departments, "DepartmentID", "Name", course.DepartmentID);
            return View(course);
        }

        public ActionResult Delete(int? id)
        {
            if (id == null) return new HttpStatusCodeResult(HttpStatusCode.BadRequest);
            Course course = db.Courses.Include(c => c.Department).SingleOrDefault(c => c.CourseID == id);
            if (course == null) return HttpNotFound();
            return View(course);
        }

        [HttpPost, ActionName("Delete")]
        [ValidateAntiForgeryToken]
        public async Task<ActionResult> DeleteConfirmed(int id)
        {
            Course course = db.Courses.Find(id);
            if (course == null) return HttpNotFound();
            var courseTitle = course.Title;
            var change = await materials.DeleteAsync(course.TeachingMaterialImagePath, () =>
            {
                db.Courses.Remove(course);
                db.SaveChanges();
            });
            if (!change.Saved)
            {
                AddMaterialErrors(change);
                return View("Delete", course);
            }
            if (change.Warning != null) TempData["TeachingMaterialWarning"] = change.Warning;
            await SendEntityNotificationAsync("Course", id.ToString(), courseTitle, EntityOperation.DELETE);
            return RedirectToAction("Index");
        }

        private void AddMaterialErrors(TeachingMaterialChange change)
        {
            ModelState.AddModelError("", change.Error);
            if (change.Warning != null) ModelState.AddModelError("", change.Warning);
        }
    }
}
