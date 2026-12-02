"""Bounded Task004 diagnostics; tokens/connection strings remain in memory only."""
import base64
import datetime
import gzip
import json
import pathlib
import shutil
import subprocess
import sys
import time
import urllib.request
import urllib.error

SUB = "cbc6ae87-6c2e-47ce-8809-5c90c22f0ff2"
RG = "rg-catalyst-demo-mod"
APP = "app-live-c4rhbhclrcezu"
SITE = f"/subscriptions/{SUB}/resourceGroups/{RG}/providers/Microsoft.Web/sites/{APP}"
ARM = "https://management.azure.com"
SCM = f"https://{APP}.scm.azurewebsites.net"
HERE = pathlib.Path(__file__).resolve().parent
API = "?api-version=2023-12-01"


def az(*args):
    p = subprocess.run(
        [shutil.which("az"), *args, "--subscription", SUB, "--only-show-errors", "-o", "json"],
        capture_output=True, text=True, timeout=60, check=False)
    if p.returncode:
        raise RuntimeError("AzureCliFailed_RawErrorSuppressed")
    return json.loads(p.stdout) if p.stdout.strip() else None


def request(url, token, body=None, method=None, timeout=60):
    headers = {"Authorization": "Bearer " + token}
    if body is not None:
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(
        url, data=json.dumps(body).encode() if body is not None else None,
        headers=headers, method=method)
    with urllib.request.urlopen(req, timeout=timeout) as response:
        data = response.read()
        return json.loads(data) if data else None


def remote(script, token):
    # Compressed script contains no credentials, tokens or resolved connection strings.
    packed = base64.b64encode(gzip.compress(script.encode("utf-8"))).decode()
    loader = (
        "$b=[Convert]::FromBase64String('" + packed + "');"
        "$m=New-Object IO.MemoryStream(,$b);"
        "$g=New-Object IO.Compression.GZipStream($m,[IO.Compression.CompressionMode]::Decompress);"
        "$r=New-Object IO.StreamReader($g);"
        "& ([scriptblock]::Create($r.ReadToEnd()))"
    )
    command = 'powershell.exe -NoProfile -NonInteractive -Command "' + loader + '"'
    if len(command) > 8000:
        raise RuntimeError("CommandLengthLimit")
    result = request(SCM + "/api/command", token,
                     {"command": command, "dir": "D:\\home"}, timeout=110)
    if result.get("ExitCode") != 0 or result.get("Error", "").strip():
        raise RuntimeError("ScmCommandFailed_RawOutputSuppressed")
    return json.loads(result["Output"].lstrip("\ufeff").strip())


def stopped(token):
    site = request(ARM + SITE + API, token)
    if (site["properties"]["state"] != "Stopped"
            or site["identity"]["principalId"] != "e7d75519-d154-4da3-b379-f7e5ea24758b"
            or site["properties"]["defaultHostName"] != APP + ".azurewebsites.net"):
        raise RuntimeError("StoppedSiteBindingRequired")
    return site


def configure(token):
    stopped(token)
    arm_deployments = az("deployment", "group", "list", "-g", RG)
    if any(d["properties"]["provisioningState"] not in
           ("Succeeded", "Failed", "Canceled") for d in arm_deployments):
        raise RuntimeError("ActiveArmDeployment")
    scm_deployments = request(SCM + "/api/deployments", token, timeout=30)
    if any(d.get("status") in (0, 1, 2) or d.get("complete") is False
           for d in scm_deployments):
        raise RuntimeError("ActiveScmDeployment")
    settings_url = ARM + SITE + "/config/appsettings"
    conn_url = ARM + SITE + "/config/connectionstrings"
    slots_url = ARM + SITE + "/config/slotConfigNames"
    settings = request(settings_url + "/list" + API, token, {}, "POST")["properties"]
    connections = request(conn_url + "/list" + API, token, {}, "POST")["properties"]
    slots = request(slots_url + API, token)["properties"]
    expected_features = {
        "AzureCredentialMode": "ManagedIdentity", "DemoStage": "live",
        "StorageServiceUri": "https://stlivec4rhbhclrcezu.blob.core.windows.net/",
        "StorageContainerName": "teaching-materials-live-c4rhbhclrcezu",
        "ServiceBusFullyQualifiedNamespace": "sb-live-c4rhbhclrcezu.servicebus.windows.net",
        "ServiceBusQueueName": "notifications-live-c4rhbhclrcezu",
        "KeyVaultUri": "https://kv-live-c4rhbhclrcezu.vault.azure.net/",
        "DemoBannerSecretName": "DemoBanner",
    }
    if any(settings.get(k) != v for k, v in expected_features.items()):
        raise RuntimeError("OwnedFeatureBindingChanged_NoWrite")
    desired_settings = {**settings, "DatabaseInitializationEnabled": "false"}
    # App Service SQLAzure connection-string ENTRY, not an app-setting shadow.
    # Construct and use only in memory; no resolved string is emitted or persisted.
    desired_connection = {
        "type": "SQLAzure",
        "value": "Data Source=tcp:sqlmi-live-c4rhbhclrcezu.7b66cc21e3ab.database.windows.net,1433;"
                 "Initial Catalog=ContosoUniversity;Encrypt=True;TrustServerCertificate=False;"
                 "Connect Timeout=15;Pooling=False;MultipleActiveResultSets=True",
    }
    desired_connections = {**connections, "DefaultConnection": desired_connection}
    # Minimal rollback state exists only in this process. No unrelated settings dump.
    # Abort on drift immediately before each write; keep app stopped on any failure.
    if request(settings_url + "/list" + API, token, {}, "POST")["properties"] != settings:
        raise RuntimeError("SettingsConcurrencyDrift")
    stopped(token)
    changed = []
    if desired_settings != settings:
        request(settings_url + API, token, {"properties": desired_settings}, "PUT")
        changed.append("DatabaseInitializationEnabled")
        print(json.dumps({"mutation": "appsettings", "changedKeyNames": ["DatabaseInitializationEnabled"],
                          "mainAppStateBeforeWrite": "Stopped",
                          "previousEntryAbsent": "DatabaseInitializationEnabled" not in settings}))
    if request(conn_url + "/list" + API, token, {}, "POST")["properties"] != connections:
        raise RuntimeError("ConnectionEntryConcurrencyDrift")
    stopped(token)
    if desired_connections != connections:
        request(conn_url + API, token, {"properties": desired_connections}, "PUT")
        changed.append("DefaultConnection")
        print(json.dumps({"mutation": "connection-string-entry", "changedKeyNames": ["DefaultConnection"],
                          "mainAppStateBeforeWrite": "Stopped",
                          "previousEntryAbsent": "DefaultConnection" not in connections}))
    after_settings = request(settings_url + "/list" + API, token, {}, "POST")["properties"]
    after_connections = request(conn_url + "/list" + API, token, {}, "POST")["properties"]
    after_slots = request(slots_url + API, token)["properties"]
    after_site = stopped(token)
    result = {
        "changedKeyNames": changed,
        "ownedFeatureSettingsUnchangedAndMatched": True,
        "appSettingsExactlyExpected": after_settings == desired_settings,
        "connectionEntriesExactlyExpected": after_connections == desired_connections,
        "slotFlagsUnchanged": after_slots == slots,
        "unrelatedAppSettingsPreserved": {k: v for k, v in after_settings.items()
                                        if k != "DatabaseInitializationEnabled"} ==
                                       {k: v for k, v in settings.items()
                                        if k != "DatabaseInitializationEnabled"},
        "unrelatedConnectionEntriesPreserved": {k: v for k, v in after_connections.items()
                                               if k != "DefaultConnection"} ==
                                              {k: v for k, v in connections.items()
                                               if k != "DefaultConnection"},
        "appSettingShadowPresent": "DefaultConnection" in after_settings,
        "actualMainAppState": after_site["properties"]["state"],
        "rollbackMaterial": "Only changed-key prior absence receipt; transient in-memory snapshot discarded",
        "previousArtifact": "No SCM deployments/provider binaries; no safe previous artifact established; never auto-start rollback",
    }
    print(json.dumps(result))
    if not all(result[k] for k in (
            "appSettingsExactlyExpected", "connectionEntriesExactlyExpected", "slotFlagsUnchanged",
            "unrelatedAppSettingsPreserved", "unrelatedConnectionEntriesPreserved")):
        raise RuntimeError("PostWriteVerificationFailed_LeaveStopped")


def main():
    mode = sys.argv[1]
    token = az("account", "get-access-token", "--resource", ARM)["accessToken"]
    if mode == "context":
        deployments = request(SCM + "/api/deployments", token, timeout=30)
        statuses = [{"id": d.get("id"), "status": d.get("status"),
                     "complete": d.get("complete"), "active": d.get("active"),
                     "receivedTime": d.get("received_time")} for d in deployments]
        print(json.dumps({"scmDeployments": statuses}))
        if any(d.get("status") in (0, 1, 2) or d.get("complete") is False
               for d in deployments):
            raise RuntimeError("ActiveScmDeployment")
        print(json.dumps(remote((HERE / "probe-context.ps1").read_text(), token)))
    elif mode == "sql":
        script = (HERE / "probe-context.ps1").read_text()
        # Stop after a failed network/context check, before token/SQL work.
        script = script.replace("$r | ConvertTo-Json -Depth 8 -Compress",
                                "if (-not $r.success) { $r | ConvertTo-Json -Depth 8 -Compress; return }")
        script += "\n" + (HERE / "probe-sql.ps1").read_text()
        print(json.dumps(remote(script, token)))
    elif mode == "admin":
        sql_token = az("account", "get-access-token", "--resource", "https://database.windows.net/")["accessToken"]
        p = subprocess.run(
            ["powershell.exe", "-NoProfile", "-NonInteractive", "-File", str(HERE / "probe-admin.ps1")],
            input=sql_token, capture_output=True, text=True, timeout=100)
        sql_token = None
        if p.returncode or p.stderr.strip():
            raise RuntimeError("AdminDiagnosticFailed_RawOutputSuppressed")
        print(json.dumps(json.loads(p.stdout.lstrip("\ufeff").strip())))
    elif mode == "configure":
        configure(token)
    elif mode == "config-probe":
        stopped(token)
        print(json.dumps(remote((HERE / "probe-config.ps1").read_text(), token)))
        stopped(token)
    elif mode == "state":
        deployments = request(SCM + "/api/deployments", token, timeout=30)
        site = request(ARM + SITE + API, token)
        print(json.dumps({"timestampUtc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                          "actualState": site["properties"]["state"],
                          "scmDeploymentStates": [{"id": d.get("id"), "status": d.get("status"),
                                                   "complete": d.get("complete")} for d in deployments],
                          "identityMatches": site["identity"]["principalId"] == "e7d75519-d154-4da3-b379-f7e5ea24758b"}))
    elif mode == "stop":
        deployments = az("deployment", "group", "list", "-g", RG)
        if any(d["properties"]["provisioningState"] not in
               ("Succeeded", "Failed", "Canceled") for d in deployments):
            raise RuntimeError("ActiveArmDeployment")
        deployments = request(SCM + "/api/deployments", token, timeout=30)
        if any(d.get("status") in (0, 1, 2) or d.get("complete") is False
               for d in deployments):
            raise RuntimeError("ActiveScmDeployment")
        site = request(ARM + SITE + "?api-version=2023-12-01", token)
        if (site["identity"]["principalId"] != "e7d75519-d154-4da3-b379-f7e5ea24758b"
                or site["properties"]["defaultHostName"] != APP + ".azurewebsites.net"):
            raise RuntimeError("BindingChanged")
        prior = site["properties"]["state"]
        request(ARM + SITE + "/stop?api-version=2023-12-01", token, {}, "POST")
        for _ in range(6):
            site = request(ARM + SITE + "?api-version=2023-12-01", token, timeout=20)
            if site["properties"]["state"] == "Stopped":
                print(json.dumps({"priorState": prior, "actualState": "Stopped",
                                  "reason": "Task004 mutation safety interlock",
                                  "activeArmDeployments": 0, "activeScmDeployments": 0}))
                break
            time.sleep(2)
        else:
            raise RuntimeError("StoppedStateNotConfirmed")
    else:
        raise RuntimeError("UnknownMode")


if __name__ == "__main__":
    try:
        main()
    except urllib.error.HTTPError as ex:
        print(json.dumps({"success": False, "error": "HttpStatus", "status": ex.code}))
        sys.exit(1)
    except Exception as ex:
        # No raw SDK/CLI/HTTP exceptions; they may contain sensitive response data.
        print(json.dumps({"success": False, "errorType": type(ex).__name__}))
        sys.exit(1)
