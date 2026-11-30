# Teaching Material Image Upload Feature

## Current implementation: private Azure Blob Storage (task 001)

The course UI still supports optional JPG/JPEG/PNG/GIF/BMP images, inline
thumbnails/previews and downloads. Files are now streamed to an **existing
private container**, not written to the web root. The maximum is **5 MiB
(5,242,880 bytes)**, checked against declared length and actual streamed bytes.
The HTTP request envelope limits below remain unchanged. Filename extensions,
not image decoding/antivirus scanning, determine acceptance; this is not a
content-safety/virus scan.

`TeachingMaterialImagePath` and its 255-character schema are unchanged. Only
`~/Uploads/TeachingMaterials/<safe-file-name>` is accepted. Its blob key is
exactly `<safe-file-name>` (no folder prefix). Existing keys such as
`course_1045_<guid>.jpg` map identically. New keys are
`course_<numeric-CourseID>_<32-hex-GUID>.<extension>`; the original upload name is not stored.
Traversal, arbitrary URLs, encoded separators and unsafe references are
rejected. Posted/hidden file paths are ignored; edit/delete/read use
server-loaded course metadata.

Views request `/Courses/TeachingMaterial/{courseID}` for inline rendering and
the same action with `download=true` for a named attachment. The action looks
up the course/reference, applies the existing MVC/application access policy,
streams the private object and returns 404 for absent courses/references/blobs
and 503 for storage/configuration errors. Responses are no-store and nosniff.
There is **no new role/authentication system** and no anonymous Blob URL, SAS,
browser credential, local-file fallback, container listing or runtime creation.
Course Index remains the application list, not a bucket inventory endpoint.

### Explicit settings and identity

Set these non-secret App Service settings (ConfigurationManager); checked-in
values intentionally remain blank so a missing setup fails closed:

| Key | Required value |
|---|---|
| StorageServiceUri | HTTPS Blob service root, no query/SAS/user info/path |
| StorageContainerName | Existing stage-specific private container name |
| DemoStage | Exactly `live` or `golden`; never guessed |
| AzureCredentialMode | `ManagedIdentity` in Azure, explicitly `AzureCli` locally |

`AzureClientConfiguration` is reusable by later checkpoint tasks. In Azure it
constructs **system-assigned ManagedIdentityCredential** without a client ID.
CLI mode is refused in App Service. Locally, explicitly select `AzureCli`, set
an absolute isolated `AZURE_CONFIG_DIR`, and select the intended tenant and
subscription yourself. AzureCliCredential inherits that environment/account;
the application does not modify CLI state, log in, select a subscription, fetch
secrets or fall back to another credential. No key/connection-string/client-
secret credential path exists. SDK client construction itself acquires no token.
Do not put credentials in configuration.

Prerequisites (not performed by this task): a pre-created **private** container,
network access and container-scoped **Storage Blob Data Contributor** for the
app's system-assigned identity and separately approved local operator.
DemoStage validates the explicit stage, not resource existence/access/privacy;
the operator must ensure endpoint/container belong to that stage. Code never
creates resources, changes public access or sets RBAC. Read/write/cleanup have
bounded SDK retries/timeouts; ASP.NET streams downloads without buffering the
whole file and disposes their response streams.

### Failure, cleanup and recovery

- Upload uses a unique key with `If-None-Match: *` (no overwrite).
- Replacement uploads first, then performs normal course persistence, then
  deletes the old object. A failed upload/save keeps the old reference/object;
  only the new key is eligible for compensating cleanup. A 409/412 collision
  never deletes the pre-existing object.
- Delete saves the course deletion **before** cleaning up its authoritative
  object. Failed course saves do not delete the object. Unsafe references block
  deletion rather than losing recovery information.
- Cleanup is bounded, independently of request cancellation. Any cleanup
  failure is surfaced in validation errors or the redirected course-list
  warning **with its exact safe logical reference**, and emitted to
  `Trace.TraceError` for operator recovery. A successful course save/delete
  stays successful; do not repeat it to retry cleanup.
- Operators must retain warnings/trace output, map the reference to its key,
  check whether any current course references that key in a separately
  authorized environment, and explicitly approve/retry removal. No automated
  retry store/outbox/schema, distributed transaction, exactly-once cleanup or
  crash-proof recovery is claimed. A process crash/ambiguous SQL commit can
  require inventory reconciliation; retain storage recovery/backup policies
  independently. No SQL changes are made here.

### Legacy inventory/copy and rollback — separate authorization required

This task runs **no copy**, SQL query/rewrite, cloud operation or asset deletion.
Local inspection found only `.gitkeep` under `Uploads/TeachingMaterials`.
The classic project still references the **missing**
`course_1045_2b7f6522-b007-4c5d-9304-57b3ef4a182c.jpg`; bytes are not fabricated.
Actual deployed/local files and live metadata have not been inventoried.

Before rollout, separately authorize an operator to inventory real files and
references, validate every reference using the same prefix/key rules, back up
files and record hashes. Copy each validated file to its exact filename key in
the selected private container, without overwriting conflicting objects.
Verify hashes/length/types, private course-ID reads and permissions before
switching traffic. No bulk SQL rewrite is needed. Retain all local originals
and a copy manifest; quarantine invalid references for operator review.

Rollback requires a separately approved consistent metadata/file snapshot and
traffic pause: download/verify any newly uploaded Blob-only keys into the legacy
directory using the same filename mapping before restoring the old reader.
Merely reverting code would strand those new files. Reconcile replacements and
deletions from the manifest/backups; do not delete either inventory until verified.

### Validation boundary

Focused offline mocks, SDK construction/transport checks and Windows MSBuild
evidence live under `.github/modernize/code-migration/20261130121507/`.
No app startup, SQL connection/EnsureCreated/seed, token acquisition, live Blob
write/read, RBAC/provisioning/deploy/push was run. Private-container enforcement,
operator permissions and real file round trips need separately authorized
live validation. Unchanged LocalDB/SQL prevents claiming Azure/golden readiness.

---

## Historical local-file implementation (superseded; retained for context)

The remaining original documentation below describes the **old disk-based
implementation**, not current behavior or verified roles. In particular its
directory-write setup, automatic cleanup and role claims do not apply to the
new private Blob workflow above.

This feature allows administrators to upload images for teaching materials (textbooks) associated with courses.

## Features

- **Image Upload**: Upload teaching material images when creating or editing courses
- **File Validation**: Supports JPG, JPEG, PNG, GIF, and BMP formats
- **Size Limits**: Maximum file size of 5MB per image
- **Secure Storage**: Images are stored in `/Uploads/TeachingMaterials/` directory
- **Automatic Cleanup**: Images are automatically deleted when courses are removed
- **Unique Filenames**: Each uploaded image gets a unique filename to prevent conflicts

## Usage

### Creating a Course with Teaching Material Image

1. Navigate to the Courses section
2. Click "Create New" (Admin only)
3. Fill in the course details
4. In the "Teaching Material Image" section, click "Choose File"
5. Select an image file (JPG, JPEG, PNG, GIF, or BMP)
6. Click "Create" to save the course

### Editing a Course's Teaching Material Image

1. Navigate to the Courses section
2. Click "Edit" next to the course you want to modify
3. If a teaching material image already exists, it will be displayed
4. To change the image, click "Choose File" and select a new image
5. Click "Save" to update the course

### Viewing Teaching Material Images

- **Course List**: Small thumbnails (50x50px) are displayed in the courses index
- **Course Details**: Full-size images (max 300x300px) are displayed on the course details page

## Technical Details

### File Storage
- Images are stored in `/Uploads/TeachingMaterials/` directory
- Filenames follow the pattern: `course_{CourseID}_{GUID}.{extension}`
- Old images are automatically deleted when replaced
- **Important**: Uploaded images are excluded from git repository via `.gitignore`

### Git Repository Management
- The `/Uploads/TeachingMaterials/` directory structure is preserved in git with a `.gitkeep` file
- Actual uploaded images are excluded from version control to:
  - Keep repository size manageable
  - Prevent sensitive content from being committed
  - Avoid merge conflicts with binary files
- When deploying to new environments, ensure the upload directory has proper write permissions

### Database Schema
- New field: `TeachingMaterialImagePath` (VARCHAR(255)) added to the Course table
- Stores the relative path to the uploaded image file

### Security
- File type validation prevents uploading of non-image files
- File size validation prevents uploads larger than 5MB
- Only authenticated users with appropriate roles can upload images

### Authorization
- **Create/Upload**: Admin role required
- **Edit/Upload**: Admin or Teacher role required
- **View**: All authenticated users can view images
- **Delete**: Admin role required (deletes both course and associated image)

## Troubleshooting

### Common Issues

1. **"File too large" error**: Ensure your image is under 5MB
2. **"Invalid file type" error**: Only JPG, JPEG, PNG, GIF, and BMP files are supported
3. **Upload fails**: Check that the `/Uploads/TeachingMaterials/` directory exists and has write permissions

### Configuration

The following settings in `Web.config` control file upload limits:
- `maxRequestLength="10240"` (10MB in KB)
- `maxAllowedContentLength="10485760"` (10MB in bytes)
- `executionTimeout="3600"` (1 hour timeout for large uploads)

## Deployment Considerations

### Initial Setup
1. Ensure the `/Uploads/TeachingMaterials/` directory exists on the server
2. Set appropriate write permissions for the application pool identity
3. Verify the web.config upload limits are appropriate for your hosting environment

### File System Permissions
The application needs write access to the `/Uploads/TeachingMaterials/` directory:
- **IIS**: Grant `IIS_IUSRS` or application pool identity write permissions
- **Development**: Ensure the development user has write access

### Backup Strategy
Since uploaded images are not in version control, implement a backup strategy:
- Regular file system backups of the `/Uploads/` directory
- Consider cloud storage integration for production environments
- Document the restore process for disaster recovery

## Future Enhancements

Potential improvements for this feature:
- Image resizing and optimization
- Multiple image support per course
- Image gallery view
- Bulk upload functionality
- Image metadata support (alt text, captions)
