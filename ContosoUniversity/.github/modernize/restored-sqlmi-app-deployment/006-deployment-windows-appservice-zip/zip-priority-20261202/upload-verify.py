"""Exact-app authenticated ZIP deployment; credentials never persisted or printed."""
import datetime
import hashlib
import importlib.util
import json
from pathlib import Path
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

OUT = Path(__file__).resolve().parent
ROOT = Path.cwd()
legacy = OUT.parent.parent / "004-transform-existing-identity-and-safe-app-configuration/run-task004.py"
spec = importlib.util.spec_from_file_location("existing_bounded_scm", legacy)
scm = importlib.util.module_from_spec(spec)
spec.loader.exec_module(scm)
receipt = {"startedUtc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
           "targetUrl": f"https://{scm.APP}.azurewebsites.net",
           "resourceId": scm.SITE, "settingsChanged": [], "principalChanges": [],
           "startAttempted": False, "sqlReadiness": "App identity SQL login failed 18456/state1/class14 before upload"}


def save():
    (OUT / "deployment-result.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")


def event(value):
    print(json.dumps(value), flush=True)


def summary(deployment):
    return {key: deployment.get(key) for key in
            ("id", "status", "complete", "active", "deployer", "message", "received_time", "start_time", "end_time")}


try:
    package = json.loads((OUT / "package-inventory.json").read_text(encoding="utf-8"))
    artifact = Path(package["zipPath"])
    data = artifact.read_bytes()
    assert hashlib.sha256(data).hexdigest().upper() == package["sha256"]
    receipt["artifact"] = {key: package[key] for key in ("zipPath", "sha256", "bytes", "fileCount")}
    token = scm.az("account", "get-access-token", "--resource", scm.ARM)["accessToken"]
    scm.stopped(token)
    deployments = scm.request(scm.SCM + "/api/deployments", token, timeout=60)
    active = [summary(d) for d in deployments if d.get("status") in (0, 1, 2) or d.get("complete") is False]
    if active:
        receipt["activeConflict"] = active
        raise RuntimeError("ActualActiveKuduDeployment")
    settings_url = scm.ARM + scm.SITE + "/config/appsettings"
    settings = scm.request(settings_url + "/list" + scm.API, token, {}, "POST")["properties"]
    assert settings.get("DatabaseInitializationEnabled") == "false"
    assert settings.get("AzureCredentialMode") == "ManagedIdentity"
    assert settings.get("DemoStage") == "live"
    # This package is already built. Change only this build switch if actually needed.
    if str(settings.get("SCM_DO_BUILD_DURING_DEPLOYMENT", "false")).lower() == "true":
        scm.stopped(token)
        desired = {**settings, "SCM_DO_BUILD_DURING_DEPLOYMENT": "false"}
        scm.request(settings_url + scm.API, token, {"properties": desired}, "PUT", timeout=90)
        receipt["settingsChanged"].append("SCM_DO_BUILD_DURING_DEPLOYMENT=false")
    receipt["safeInitializationSettingsVerified"] = True
    config = scm.remote((legacy.parent / "probe-config.ps1").read_text(), token)
    receipt["currentConfigurationProbe"] = config
    assert config["success"]
    scm.stopped(token)
    # Reuse an already deployed identical, successful operation only with actual hash
    # verification below. Otherwise upload this exact ZIP via bearer-auth ZIP Deploy.
    message = "content-sha256:" + package["sha256"]
    matches = [d for d in deployments if d.get("message") == message and d.get("status") == 4 and d.get("complete")]
    if matches:
        deployment = matches[0]
        receipt["uploadAction"] = "AlreadyDeployedMatchingHashMessage_VerifyingBytes"
    else:
        query = urllib.parse.urlencode({"isAsync": "true", "deployer": "bounded-content-zip", "message": message})
        request = urllib.request.Request(
            scm.SCM + "/api/zipdeploy?" + query, data=data, method="POST",
            headers={"Authorization": "Bearer " + token, "Content-Type": "application/zip"})
        with urllib.request.urlopen(request, timeout=900) as response:
            receipt["uploadHttpStatus"] = response.status
            location = response.headers.get("Location")
            response.read()
        receipt["uploadAction"] = "BearerAuthenticatedZipDeploy"
        event({"uploadHttpStatus": receipt["uploadHttpStatus"], "sha256": package["sha256"]})
        if not location:
            raise RuntimeError("ZipDeployMissingOperationLocation")
        location = urllib.parse.urljoin(scm.SCM, location)
        if urllib.parse.urlparse(location).hostname != urllib.parse.urlparse(scm.SCM).hostname:
            raise RuntimeError("UnexpectedOperationHost")
        deadline = time.monotonic() + 840
        prior = None
        while time.monotonic() < deadline:
            try:
                deployment = scm.request(location, token, timeout=60)
            except urllib.error.HTTPError as error:
                if error.code == 404:
                    time.sleep(5)
                    continue
                raise
            current = summary(deployment)
            if current != prior:
                receipt["deployment"] = current
                save()
                event({"deployment": current})
                prior = current
            if deployment.get("complete") or deployment.get("status") in (3, 4):
                break
            time.sleep(5)
        else:
            raise RuntimeError("DeploymentPollingDeadline")
    receipt["deployment"] = summary(deployment)
    if deployment.get("status") != 4 or deployment.get("complete") is not True:
        raise RuntimeError("DeploymentNotSuccessful")
    deployment_id = deployment["id"]
    # A completed Kudu operation alone is not evidence that the actual bytes match.
    paths = [item["path"] for item in package["inventory"]]
    script = r"""
$ErrorActionPreference='Stop'
$paths=ConvertFrom-Json '__PATHS__'
$files=@(foreach($relative in $paths) {
    $path=Join-Path 'D:\home\site\wwwroot' $relative
    if(Test-Path -LiteralPath $path -PathType Leaf) {
        @{path=$relative;sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash}
    } else { @{path=$relative;missing=$true} }
})
$configPath='D:\home\site\wwwroot\Web.config'
[xml]$config=[IO.File]::ReadAllText($configPath)
$falseInit=$config.configuration.appSettings.add.Where({$_.key -eq 'DatabaseInitializationEnabled'}).value -eq 'false'
$version=[Reflection.AssemblyName]::GetAssemblyName('D:\home\site\wwwroot\bin\Microsoft.Bcl.HashCode.dll').Version.ToString()
@{files=$files;initializationFalse=$falseInit;hashCodeAssemblyVersion=$version;mainAppStarted=$false} | ConvertTo-Json -Depth 6 -Compress
""".replace("__PATHS__", json.dumps(paths, separators=(",", ":")))
    remote = scm.remote(script, token)
    actual = {item["path"]: item.get("sha256") for item in remote["files"]}
    mismatches = [item["path"] for item in package["inventory"] if actual.get(item["path"]) != item["sha256"]]
    receipt["deployedByteVerification"] = {
        "expectedFiles": len(paths), "matchedFiles": len(paths) - len(mismatches),
        "mismatchedPaths": mismatches, "initializationFalse": remote["initializationFalse"],
        "hashCodeAssemblyVersion": remote["hashCodeAssemblyVersion"]}
    if mismatches or not remote["initializationFalse"] or remote["hashCodeAssemblyVersion"] != "1.0.0.0":
        raise RuntimeError("DeployedArtifactMismatch")
    receipt["finalAppState"] = scm.stopped(token)["properties"]["state"]
    receipt["http"] = []
    for path in ("/", "/Students"):
        start = time.monotonic()
        req = urllib.request.Request(receipt["targetUrl"] + path, method="GET",
                                     headers={"User-Agent": "Contoso-Bounded-ReadOnly-ZipVerification/1.0"})
        try:
            with urllib.request.urlopen(req, timeout=45) as response:
                # Do not log page contents, DB rows or a DemoBanner value.
                body = response.read(1024 * 1024)
                result = {"path": path, "status": response.status,
                          "appStoppedPage": b"403" in body and b"stopped" in body.lower()}
        except urllib.error.HTTPError as error:
            body = error.read(65536)
            result = {"path": path, "status": error.code,
                      "appStoppedPage": b"stopped" in body.lower()}
        except Exception as error:
            result = {"path": path, "errorType": type(error).__name__}
        result["elapsedSeconds"] = round(time.monotonic() - start, 3)
        receipt["http"].append(result)
    receipt["terminalOutcome"] = "UPLOAD_SUCCEEDED_VERIFIED_APP_STOPPED_SQL_LOGIN_NOT_READY"
    receipt["finishedUtc"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
    save()
    event(receipt)
except Exception as error:
    receipt["terminalOutcome"] = "FAILED_OR_INCOMPLETE"
    receipt["errorType"] = type(error).__name__
    if isinstance(error, urllib.error.HTTPError):
        receipt["httpErrorStatus"] = error.code
    elif isinstance(error, RuntimeError):
        receipt["safeError"] = str(error)
    save()
    event(receipt)
    sys.exit(1)
