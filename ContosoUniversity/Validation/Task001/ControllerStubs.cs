// Test-only substitutes for the inherited SQL/MSMQ boundary. Never included in csproj.
// The actual CoursesController, Blob services, models and Azure SDK are compiled unchanged.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Linq;
using System.Linq.Expressions;
using System.Web.Mvc;
using ContosoUniversity.Models;
namespace Microsoft.EntityFrameworkCore
{
    public enum EntityState { Modified }
    public static class OfflineQueryable
    {
        public static IQueryable<T> Include<T,TValue>(this IQueryable<T> query, Expression<Func<T,TValue>> path) { return query; }
        public static IQueryable<T> AsNoTracking<T>(this IQueryable<T> query) { return query; }
    }
}
namespace ContosoUniversity.Controllers
{
    public sealed class CourseSet : IQueryable<Course>
    {
        public readonly List<Course> Rows = new List<Course>();
        private IQueryable<Course> Query {get {return Rows.AsQueryable();}}
        public Course Find(params object[] id) {return Rows.SingleOrDefault(c=>c.CourseID==Convert.ToInt32(id[0]));}
        public void Add(Course course) {Rows.Add(course);}
        public void Remove(Course course) {Rows.Remove(course);}
        public Type ElementType {get {return Query.ElementType;}}
        public Expression Expression {get {return Query.Expression;}}
        public IQueryProvider Provider {get {return Query.Provider;}}
        public IEnumerator<Course> GetEnumerator() {return Rows.GetEnumerator();}
        IEnumerator IEnumerable.GetEnumerator() {return GetEnumerator();}
    }
    public sealed class OfflineEntry {public Microsoft.EntityFrameworkCore.EntityState State {get;set;}}
    public sealed class OfflineContext
    {
        public readonly CourseSet Courses = new CourseSet();
        public readonly List<Department> Departments = new List<Department>();
        public bool FailSave;
        public int Saves;
        public Action OnSave;
        public OfflineEntry Entry(Course c) {return new OfflineEntry();}
        public void SaveChanges() {++Saves;if(OnSave!=null) OnSave();if(FailSave) throw new InvalidOperationException("SQL details must not leak");}
    }
    public abstract class BaseController : Controller
    {
        protected readonly OfflineContext db = new OfflineContext();
        public OfflineContext OfflineDb {get {return db;}}
        public int Notifications;
        protected void SendEntityNotification(string type,string id,string title,EntityOperation operation) {++Notifications;}
    }
}
