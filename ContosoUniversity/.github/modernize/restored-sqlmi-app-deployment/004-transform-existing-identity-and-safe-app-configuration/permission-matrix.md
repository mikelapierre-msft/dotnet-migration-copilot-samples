# Task004 reviewed permission matrix

Source: `Controllers/{Students,Courses,Departments,Instructors}Controller.cs`,
`Data/SchoolContext.cs`. This is a proposed **object** matrix, not database-role
membership and not permission to exercise writes during validation.

| Mapped table (schema unresolved until SQL metadata) | SELECT | INSERT | UPDATE | DELETE | Reason |
|---|---|---|---|---|---|
| Person | yes | yes | yes | yes | Student/instructor TPH controller operations |
| Course | yes | yes | yes | yes | Course controller operations |
| Department | yes | yes | yes | yes | Department operations; instructor deletion clears administrator |
| OfficeAssignment | yes | yes | yes | yes | Included instructor owned relationship; location edit/removal |
| CourseAssignment | yes | yes | no | yes | Instructor assignment add/remove; composite join keys |
| Enrollment | yes | no | no | no | Student/course/instructor read paths only |

No Notification grant: notifications use Service Bus. No EXECUTE, DDL, schema/
database-wide rights, custom roles, db_datareader/db_datawriter shortcut,
db_owner, db_ddladmin, server login/role or Graph access.

FK delete/update actions must be read from restored metadata before granting.
Expected required dependent deletes (Enrollment/CourseAssignment/OfficeAssignment)
must be server cascades or fail closed; this matrix does not authorize direct
Enrollment writes. No permission is inferred solely from a DbSet. No application
CRUD/offline SQL generation against live data is allowed.

Expected identity object ID: `e7d75519-d154-4da3-b379-f7e5ea24758b`.
Expected contained SID bytes (GUID byte order):
`0x1955D7E754D1A34DB379F7E5EA24758B`.
Same-name/wrong-SID is a blocker; never drop/replace. Auth failure alone does
not prove absence of a user or any individual object permission.
