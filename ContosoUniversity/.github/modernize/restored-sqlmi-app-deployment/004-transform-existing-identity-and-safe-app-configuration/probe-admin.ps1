$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$r=[ordered]@{ timestampUtc=[DateTime]::UtcNow.ToString('o'); phase='existing-workstation-admin-read-only' }
$cn=$null
try {
    $root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\..\..'))
    $bin=Join-Path $root 'bin'
    $resolver=[ResolveEventHandler]{
        param($sender,$eventArgs)
        $path=Join-Path $bin ((New-Object Reflection.AssemblyName($eventArgs.Name)).Name+'.dll')
        if(Test-Path -LiteralPath $path) {return [Reflection.Assembly]::LoadFrom($path)}
        return $null
    }
    [AppDomain]::CurrentDomain.add_AssemblyResolve($resolver)
    $provider=[Reflection.Assembly]::LoadFrom((Join-Path $bin 'Microsoft.Data.SqlClient.dll'))
    $r.provider='Microsoft.Data.SqlClient pinned ordinary bin'
    $r.providerVersion=$provider.GetName().Version.ToString()
    $sha=[Security.Cryptography.SHA256]::Create()
    try {$r.providerSha256=([BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes((Join-Path $bin 'Microsoft.Data.SqlClient.dll'))))).Replace('-','')}
    finally {$sha.Dispose()}
    $hostName='sqlmi-live-c4rhbhclrcezu.7b66cc21e3ab.database.windows.net'
    $d=[Net.Dns]::GetHostAddressesAsync($hostName)
    if (-not $d.Wait(5000)) {throw 'DnsTimeout'}
    foreach ($ip in $d.Result) {
        if ($ip.IPAddressToString -notmatch '^10\.42\.0\.(\d+)$' -or [int]$Matches[1] -gt 63) {throw 'UnexpectedDnsAnswer'}
        $c=New-Object Net.Sockets.TcpClient
        try {if (-not $c.ConnectAsync($ip,1433).Wait(5000) -or -not $c.Connected) {throw 'TcpFailed'}}
        finally {$c.Dispose()}
    }
    $r.privateDnsTcp=$true
    # Token is supplied only via anonymous stdin, never argv/file/environment.
    $token=[Console]::In.ReadToEnd().Trim()
    Add-Type -AssemblyName System.Data
    $b=New-Object Microsoft.Data.SqlClient.SqlConnectionStringBuilder
    $b.set_DataSource('tcp:'+ $hostName + ',1433')
    $b.set_InitialCatalog('ContosoUniversity')
    $b.set_Encrypt($true); $b.set_TrustServerCertificate($false)
    $b.set_ConnectTimeout(15); $b.set_Pooling($false)
    $b.set_ApplicationName('Task004-ScopedAdminMetadata')
    $cn=New-Object Microsoft.Data.SqlClient.SqlConnection($b.ConnectionString)
    $cn.AccessToken=$token; $token=$null
    $r.step='admin-open'
    $cn.Open()
    $r.authenticated=$true
    function Query([string]$sql) {
        $cmd=$cn.CreateCommand(); $cmd.CommandText=$sql; $cmd.CommandTimeout=15
        try {
            $reader=$cmd.ExecuteReader()
            try {
                $rows=@()
                while($reader.Read()) {
                    $row=[ordered]@{}
                    for($i=0;$i -lt $reader.FieldCount;$i++) {
                        $row[$reader.GetName($i)]=if($reader.IsDBNull($i)){$null}else{$reader.GetValue($i)}
                    }
                    $rows += [pscustomobject]$row
                }
                return $rows
            } finally {$reader.Dispose()}
        } finally {$cmd.Dispose()}
    }
    $r.step='target-and-admin-permissions'
    $r.context=@(Query "SELECT DB_NAME() AS databaseName,HAS_PERMS_BY_NAME(DB_NAME(),'DATABASE','ALTER ANY USER') AS canAlterAnyUser,HAS_PERMS_BY_NAME(DB_NAME(),'DATABASE','CONTROL') AS hasDatabaseControl")
    if($r.context.Count -ne 1 -or $r.context[0].databaseName -ne 'ContosoUniversity') {throw 'WrongDatabase'}
    $r.principals=@(Query @'
SELECT name,type_desc AS principalType,authentication_type_desc AS authenticationType,
CONVERT(varchar(130),sid,1) AS sidHex,principal_id AS principalId
FROM sys.database_principals
WHERE sid=0x1955D7E754D1A34DB379F7E5EA24758B OR name=N'app-live-c4rhbhclrcezu'
'@)
    $r.objects=@(Query @'
SELECT s.name AS schemaName,t.name AS tableName,t.object_id AS objectId,
CONVERT(varchar(33),t.modify_date,126) AS modifyDate
FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id
WHERE t.name IN ('Person','Course','Department','OfficeAssignment','CourseAssignment','Enrollment')
ORDER BY s.name,t.name
'@)
    $r.foreignKeys=@(Query @'
SELECT fk.name,OBJECT_SCHEMA_NAME(fk.parent_object_id) AS parentSchema,
OBJECT_NAME(fk.parent_object_id) AS parentTable,OBJECT_NAME(fk.referenced_object_id) AS referencedTable,
fk.delete_referential_action_desc AS deleteAction,fk.update_referential_action_desc AS updateAction
FROM sys.foreign_keys fk
WHERE OBJECT_NAME(fk.parent_object_id) IN ('Person','Course','Department','OfficeAssignment','CourseAssignment','Enrollment')
ORDER BY fk.name
'@)
    $r.permissionRows=@(Query @'
SELECT p.state_desc AS state,p.permission_name AS permissionName,p.class_desc AS class,
OBJECT_SCHEMA_NAME(p.major_id) AS schemaName,OBJECT_NAME(p.major_id) AS objectName,p.minor_id AS columnId
FROM sys.database_permissions p JOIN sys.database_principals u ON u.principal_id=p.grantee_principal_id
WHERE u.sid=0x1955D7E754D1A34DB379F7E5EA24758B
'@)
    $r.roles=@(Query @'
SELECT r.name AS roleName FROM sys.database_role_members m
JOIN sys.database_principals r ON r.principal_id=m.role_principal_id
JOIN sys.database_principals u ON u.principal_id=m.member_principal_id
WHERE u.sid=0x1955D7E754D1A34DB379F7E5EA24758B
'@)
    $r.counts=@()
    foreach($o in $r.objects) {
        $q='['+$o.schemaName.Replace(']',']]')+'].['+$o.tableName.Replace(']',']]')+']'
        $r.counts += [ordered]@{object=$q; rows=@(Query ("SELECT COUNT_BIG(*) AS rowCount FROM "+$q))}
    }
    $r.success=$true
} catch {
    $r.success=$false; $e=$_.Exception
    $r.errorType=$e.GetType().FullName; $r.errorScriptLine=$_.InvocationInfo.ScriptLineNumber
    $r.errorChain=@()
    do {
        $r.errorChain += [ordered]@{type=$e.GetType().FullName;hresult=$e.HResult}
        if($e.GetType().FullName -eq 'Microsoft.Data.SqlClient.SqlException' -or $e -is [System.Data.SqlClient.SqlException]) {
            $r.sqlErrors=@($e.Errors | ForEach-Object {[ordered]@{number=$_.Number;state=$_.State;class=$_.Class}})
        }
        if($e -is [System.ComponentModel.Win32Exception]) {$r.nativeErrorCode=$e.NativeErrorCode}
        $next=$e.InnerException
        if($next){$e=$next}
    } while($next)
    $r.innerErrorType=$e.GetType().FullName
    if($e.GetType().FullName -eq 'Microsoft.Data.SqlClient.SqlException' -or $e -is [System.Data.SqlClient.SqlException]) {
        $r.sqlErrors=@($e.Errors | ForEach-Object {[ordered]@{number=$_.Number;state=$_.State;class=$_.Class}})
    }
} finally {
    if($cn){$cn.Dispose()}
    $token=$null
}
$r | ConvertTo-Json -Depth 12 -Compress
