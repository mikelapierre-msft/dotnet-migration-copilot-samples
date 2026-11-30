using System;
using System.Diagnostics;
using System.Threading;
using System.Threading.Tasks;
using System.Web;
using ContosoUniversity.Models;
using Azure;

namespace ContosoUniversity.Services
{
    public sealed class TeachingMaterialChange
    {
        public bool Saved { get; set; }
        public string Error { get; set; }
        public string Warning { get; set; }
    }

    // Coordinates the existing course save with Blob; not a distributed transaction.
    public sealed class TeachingMaterialWorkflow
    {
        private readonly Lazy<ITeachingMaterialStore> store;
        public TeachingMaterialWorkflow(Func<ITeachingMaterialStore> factory)
        {
            store = new Lazy<ITeachingMaterialStore>(factory);
        }
        public ITeachingMaterialStore Store { get { return store.Value; } }

        public async Task<TeachingMaterialChange> SaveAsync(Course course, string authoritativeOldReference,
            HttpPostedFileBase upload, Action save, CancellationToken cancellationToken)
        {
            course.TeachingMaterialImagePath = authoritativeOldReference;
            string newReference = null;
            bool uploadAttempted = false;
            try
            {
                if (upload != null && (!string.IsNullOrEmpty(upload.FileName) || upload.ContentLength != 0))
                {
                    if (!string.IsNullOrEmpty(authoritativeOldReference))
                        TeachingMaterialReference.BlobKey(authoritativeOldReference);
                    newReference = TeachingMaterialReference.NewReference(course.CourseID, upload.FileName, upload.ContentLength);
                    // Resolve configuration before recording an attempted write.
                    var target = Store;
                    using (var bounded = new TeachingMaterialReadStream(upload.InputStream, TeachingMaterialReference.MaximumBytes))
                    {
                        uploadAttempted = true;
                        await target.UploadAsync(newReference, bounded, cancellationToken).ConfigureAwait(false);
                        if (bounded.BytesRead == 0 || bounded.BytesRead != upload.ContentLength)
                            throw new TeachingMaterialException("The streamed image length does not match the submitted file. Choose the file again.");
                    }
                    course.TeachingMaterialImagePath = newReference;
                }
            }
            catch (Exception ex)
            {
                // 409/412 means a pre-existing object won a name collision: never delete that object.
                var collision = ex as RequestFailedException;
                var warning = uploadAttempted && !(collision != null && (collision.Status == 409 || collision.Status == 412))
                    ? await CleanupAsync(newReference).ConfigureAwait(false) : null;
                course.TeachingMaterialImagePath = authoritativeOldReference;
                return new TeachingMaterialChange
                {
                    Error = ex is TeachingMaterialException ? ex.Message : "Teaching-material upload failed. Check storage configuration/access and try again; the course was not saved.",
                    Warning = warning
                };
            }

            try
            {
                // Caller performs the existing synchronous EF save; never blocks on an async SDK call.
                save();
            }
            catch (Exception)
            {
                course.TeachingMaterialImagePath = authoritativeOldReference;
                return new TeachingMaterialChange
                {
                    Error = "The course could not be saved. Its previous teaching material was retained.",
                    Warning = newReference == null ? null : await CleanupAsync(newReference).ConfigureAwait(false)
                };
            }
            return new TeachingMaterialChange
            {
                Saved = true,
                Warning = newReference == null || string.IsNullOrEmpty(authoritativeOldReference) ? null :
                    await CleanupAsync(authoritativeOldReference).ConfigureAwait(false)
            };
        }

        public async Task<TeachingMaterialChange> DeleteAsync(string authoritativeReference, Action save)
        {
            // Refuse unsafe references BEFORE deleting the course, so recovery isn't silently lost.
            try
            {
                if (!string.IsNullOrEmpty(authoritativeReference)) TeachingMaterialReference.BlobKey(authoritativeReference);
            }
            catch (TeachingMaterialException ex) { return new TeachingMaterialChange { Error = ex.Message }; }
            try { save(); }
            catch (Exception) { return new TeachingMaterialChange { Error = "The course could not be deleted. Its teaching material was retained." }; }
            return new TeachingMaterialChange
            {
                Saved = true,
                Warning = string.IsNullOrEmpty(authoritativeReference) ? null : await CleanupAsync(authoritativeReference).ConfigureAwait(false)
            };
        }

        private async Task<string> CleanupAsync(string reference)
        {
            try
            {
                TeachingMaterialReference.BlobKey(reference);
                // Independent of a failed/cancelled request: bounded best-effort compensation.
                using (var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(15)))
                    await Store.DeleteAsync(reference, timeout.Token).ConfigureAwait(false);
                return null;
            }
            catch (Exception)
            {
                var message = "Teaching-material cleanup is pending for " + reference +
                    ". Contact an operator with this reference; do not repeat the course save/delete.";
                // A broken trace sink must not hide the visible recovery warning.
                try { Trace.TraceError(message); } catch (Exception) { }
                return message;
            }
        }
    }
}
