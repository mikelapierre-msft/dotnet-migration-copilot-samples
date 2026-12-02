$r.phase = 'app-identity-read-only-sql'
$r.provider = 'System.Data.SqlClient (Framework diagnostic only; deployed app provider absent)'
$cn = $null
$r.queryResults = @()
try {
    $r.phaseStep = 'identity-token'
    $u = $env:IDENTITY_ENDPOINT + '?api-version=2019-08-01&resource=https%3A%2F%2Fdatabase.windows.net%2F'
    $t = Invoke-RestMethod -Uri $u -Headers @{'X-IDENTITY-HEADER'=$env:IDENTITY_HEADER} -TimeoutSec 10
    $p = $t.access_token.Split('.')[1].Replace('-','+').Replace('_','/')
    while ($p.Length % 4) { $p += '=' }
    $claims = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($p)) | ConvertFrom-Json
    $oid = 'e7d75519-d154-4da3-b379-f7e5ea24758b'
    if ($claims.oid -ne $oid -or $claims.tid -ne '3151c0d6-687a-4590-a989-ca0889354841' -or
        $claims.aud.TrimEnd('/') -ne 'https://database.windows.net' -or
        [long]$claims.exp -le [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()+120) { throw 'IdentityMismatch' }
    $r.tokenObjectIdMatches = $true
    $r.tokenTenantMatches = $true
    $r.tokenAudienceMatches = $true
    $r.tokenSource = 'same-site system-assigned identity endpoint; no client selection'
    Add-Type -AssemblyName System.Data
    $r.phaseStep = 'sql-open'
    $b = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
    $b.set_DataSource('tcp:sqlmi-live-c4rhbhclrcezu.7b66cc21e3ab.database.windows.net,1433')
    $b.set_InitialCatalog('ContosoUniversity')
    $b.set_Encrypt($true)
    $b.set_TrustServerCertificate($false)
    $b.set_ConnectTimeout(15)
    $b.set_Pooling($false)
    $b.set_ApplicationName('Task004-ReadOnlyIdentityProbe')
    $r.phaseStep = 'sql-connection-construction'
    $cn = New-Object System.Data.SqlClient.SqlConnection($b.ConnectionString)
    $r.phaseStep = 'sql-token-assignment'
    $cn.AccessToken = $t.access_token
    $r.phaseStep = 'sql-open-call'
    $r.sqlBytesSent = 'TDS authentication attempted; not measured'
    $cn.Open()
    $r.authenticated = $true
    $r.phaseStep = 'principal-metadata'
    function Query([string]$sql) {
        $cmd = $cn.CreateCommand()
        $cmd.CommandTimeout = 15
        $cmd.CommandText = $sql
        try {
            $reader = $cmd.ExecuteReader()
            try {
                $rows = @()
                while ($reader.Read()) {
                    $row = [ordered]@{}
                    for ($i=0; $i -lt $reader.FieldCount; $i++) {
                        $row[$reader.GetName($i)] = if ($reader.IsDBNull($i)) { $null } else { $reader.GetValue($i) }
                    }
                    $rows += [pscustomobject]$row
                }
                return $rows
            } finally { $reader.Dispose() }
        } finally { $cmd.Dispose() }
    }
    $principal = @(Query @'
SELECT DB_NAME() AS databaseName, USER_NAME() AS principalName,
CONVERT(varchar(130),sid,1) AS sidHex,type_desc AS principalType,
authentication_type_desc AS authenticationType
FROM sys.database_principals WHERE principal_id=USER_ID()
'@)
    $r.principal = $principal
    $expected = '0x' + ((([Guid]$oid).ToByteArray() | ForEach-Object {$_.ToString('X2')}) -join '')
    if ($principal.Count -ne 1 -or $principal[0].databaseName -ne 'ContosoUniversity' -or
        $principal[0].sidHex -ne $expected) { throw 'DatabasePrincipalSidMismatch' }
    $r.sidMatches = $true
    $r.roles = @(Query 'SELECT r.name AS roleName FROM sys.database_role_members m JOIN sys.database_principals r ON r.principal_id=m.role_principal_id WHERE m.member_principal_id=USER_ID()')
    $r.databasePermissions = @(Query "SELECT permission_name AS permissionName FROM sys.fn_my_permissions(NULL,'DATABASE')")
    $r.objects = @(Query @'
SELECT s.name AS schemaName,t.name AS tableName,t.object_id AS objectId,
CONVERT(varchar(33),t.modify_date,126) AS modifyDate
FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id
WHERE t.name IN ('Person','Course','Department','OfficeAssignment','CourseAssignment','Enrollment')
ORDER BY s.name,t.name
'@)
    $r.foreignKeys = @(Query @'
SELECT fk.name,OBJECT_SCHEMA_NAME(fk.parent_object_id) AS parentSchema,
OBJECT_NAME(fk.parent_object_id) AS parentTable,OBJECT_NAME(fk.referenced_object_id) AS referencedTable,
fk.delete_referential_action_desc AS deleteAction,fk.update_referential_action_desc AS updateAction
FROM sys.foreign_keys fk
WHERE OBJECT_NAME(fk.parent_object_id) IN ('Person','Course','Department','OfficeAssignment','CourseAssignment','Enrollment')
ORDER BY fk.name
'@)
    $r.phaseStep = 'object-read-permissions'
    foreach ($o in $r.objects) {
        $qualified = '['+$o.schemaName.Replace(']',']]')+'].['+$o.tableName.Replace(']',']]')+']'
        $q = $qualified.Replace("'","''")
        $r.queryResults += [ordered]@{
            object=$qualified
            effectivePermissions=@(Query ("SELECT permission_name AS permissionName FROM sys.fn_my_permissions(N'"+$q+"','OBJECT')"))
            # COUNT_BIG returns no application row values and cannot invoke app startup.
            counts=@(Query ("SELECT COUNT_BIG(*) AS rowCount FROM "+$qualified))
        }
    }
    $r.success = $true
} catch {
    $r.success = $false
    $e = $_.Exception
    $r.errorType = $e.GetType().FullName
    $r.errorScriptLine = $_.InvocationInfo.ScriptLineNumber
    while ($e.InnerException) { $e = $e.InnerException }
    $r.innerErrorType = $e.GetType().FullName
    if ($e -is [System.Data.SqlClient.SqlException]) {
        $r.sqlErrors = @($e.Errors | ForEach-Object { [ordered]@{number=$_.Number;state=$_.State;class=$_.Class} })
    }
} finally {
    if ($cn) { $cn.Dispose() }
    $t=$null; $claims=$null; $p=$null
}
$r | ConvertTo-Json -Depth 12 -Compress
