using System;
using System.IO;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace ContosoUniversity.Services
{
    public sealed class TeachingMaterialException : Exception
    {
        public TeachingMaterialException(string message) : base(message) { }
    }

    public static class TeachingMaterialReference
    {
        public const string Prefix = "~/Uploads/TeachingMaterials/";
        public const int MaximumBytes = 5 * 1024 * 1024;
        private static readonly Regex FileName = new Regex(@"\A[A-Za-z0-9][A-Za-z0-9_-]{0,199}\.(?:jpg|jpeg|png|gif|bmp)\z", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

        public static string BlobKey(string reference)
        {
            if (reference == null || reference.Length > 255 || !reference.StartsWith(Prefix, StringComparison.Ordinal))
                throw new TeachingMaterialException("The saved teaching-material reference is invalid. Contact an operator; no file was accessed.");
            var key = reference.Substring(Prefix.Length);
            if (!FileName.IsMatch(key))
                throw new TeachingMaterialException("The saved teaching-material reference is invalid. Contact an operator; no file was accessed.");
            return key; // Same deterministic mapping for legacy inventory/copy; no filesystem or URL decoding.
        }

        public static string NewReference(int courseId, string originalName, int declaredLength)
        {
            if (declaredLength <= 0 || declaredLength > MaximumBytes)
                throw new TeachingMaterialException("Choose a non-empty image no larger than 5 MiB.");
            if (string.IsNullOrWhiteSpace(originalName) || originalName.Length > 255 ||
                originalName.IndexOfAny(new[] { '/', '\\', ':', '%', '?', '#', '<', '>', '|', '"', '\0' }) >= 0 ||
                originalName.Contains("..") || Array.Exists(originalName.ToCharArray(), char.IsControl) ||
                !Regex.IsMatch(Path.GetExtension(originalName), @"\A\.(jpg|jpeg|png|gif|bmp)\z", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant))
                throw new TeachingMaterialException("Use a path-free image filename (jpg, jpeg, png, gif or bmp), without traversal or URL characters.");
            // Only a numeric course ID and a fresh GUID, never the posted filename/path.
            return Prefix + "course_" + courseId.ToString(System.Globalization.CultureInfo.InvariantCulture) +
                "_" + Guid.NewGuid().ToString("N") + Path.GetExtension(originalName).ToLowerInvariant();
        }

        public static string ContentType(string reference)
        {
            switch (Path.GetExtension(BlobKey(reference)).ToLowerInvariant())
            {
                case ".jpg": case ".jpeg": return "image/jpeg";
                case ".png": return "image/png";
                case ".gif": return "image/gif";
                default: return "image/bmp";
            }
        }
    }

    // Non-seekable even if the request stream is seekable; no Length trust or full-file buffering.
    // Reads at most the limit plus one probe byte, including asynchronous SDK reads.
    public sealed class TeachingMaterialReadStream : Stream
    {
        private readonly Stream source;
        private readonly long maximum;
        private readonly bool leaveOpen;
        private long read;
        public TeachingMaterialReadStream(Stream source, long maximum, bool leaveOpen = true)
        {
            this.source = source ?? throw new ArgumentNullException(nameof(source));
            this.maximum = maximum;
            this.leaveOpen = leaveOpen;
        }
        private int NextCount(int count) { return (int)Math.Min(count, Math.Max(1, maximum - read + 1)); }
        private int Record(int count)
        {
            read += count;
            if (read > maximum) throw new TeachingMaterialException("The streamed image exceeds 5 MiB.");
            return count;
        }
        public long BytesRead { get { return read; } }
        public override int Read(byte[] buffer, int offset, int count) { return Record(source.Read(buffer, offset, NextCount(count))); }
        public override async Task<int> ReadAsync(byte[] buffer, int offset, int count, CancellationToken cancellationToken)
        {
            return Record(await source.ReadAsync(buffer, offset, NextCount(count), cancellationToken).ConfigureAwait(false));
        }
        public override bool CanRead { get { return true; } }
        public override bool CanSeek { get { return false; } }
        public override bool CanWrite { get { return false; } }
        public override long Length { get { throw new NotSupportedException(); } }
        public override long Position { get { return read; } set { throw new NotSupportedException(); } }
        public override void Flush() { }
        public override long Seek(long offset, SeekOrigin origin) { throw new NotSupportedException(); }
        public override void SetLength(long value) { throw new NotSupportedException(); }
        public override void Write(byte[] buffer, int offset, int count) { throw new NotSupportedException(); }
        protected override void Dispose(bool disposing)
        {
            if (disposing && !leaveOpen) source.Dispose();
            base.Dispose(disposing);
        }
    }
}
