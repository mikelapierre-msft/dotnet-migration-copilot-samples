# Task003 execution record (existing approved plan)

Session: c41c2159-bcc1-4adc-a48e-82001e9786b4; language: dotnet (classic C# project verified).
Branch supplied/already checked out: modernize/dotnet-20261130171430.
Approval: explicit execution retry and local commits supersede old PLAN ONLY text.
No new assessment or replanning. Source of scope:
`../../playbook/catalyst-demo.md`, `../../catalyst-demo-checkpoint/plan.md`,
task `003-transform-key-vault-demobanner` in its `.metadata/tasks.json`.

## Execution sequence

1. Retain tasks001/002 and all protected SQL, Global.asax.cs, Data/, net48,
   MVC5/classic/Windows configuration. Capture pre-task source hashes offline.
   Branch setup delegated; no create/switch/query or global edit handling.
2. Add only Azure.Security.KeyVault.Secrets **4.6.0**, whose actual cached
   nuspec selects netstandard2.0 and requires Core>=1.37.0, Memory>=4.5.4,
   Json>=4.7.2, Tasks.Extensions>=4.5.4. Existing pins meet these; no shared
   package or redirect changes expected. Install from local cached nupkg
   after manifest change. Public NuGet TLS metadata request failed; cached
   signed package/nuspec/assets provide actual evidence, not a latest claim.
3. Add Services/DemoBannerService.cs: direct SecretClient.GetSecretAsync
   for literal DemoBanner only; validate exact settings and HTTPS endpoint;
   reuse AzureClientConfiguration (stage + explicit MI/isolated CLI).
   Bounded cancellation/retry/network budget; only safe unavailable states,
   no exception details, SDK content logging, local success or secret writes.
4. Wire HomeController.Index async and normally encoded Views/Home/Index.cshtml
   via a minimal typed banner result. Preserve all existing links/content and
   other controller actions. Web.config adds empty KeyVaultUri and fixed
   DemoBannerSecretName=DemoBanner only. Classic csproj adds source/reference;
   packages.config adds single pin.
5. Add Validation/Task003 focused source-compiled offline harness:
   real SDK fake transport/no-token credential, actual controller and Razor
   compilation/rendering with SQL base stub, settings/encoding/no-leakage,
   errors/cancellation/timeouts/exact-name GET only. No app startup or Azure.
6. Mandatory build-tool invocation first; CVE-tool attempt; consistency and
   completeness tools plus actual searches; standard test-tool attempt.
   Final exact Windows Release MSBuild Rebuild, no publish/startup.
   Freshly run Blob, ServiceBus send AND receive/settlement/lifecycle, shared
   and isolated harnesses into new evidence (never overwrite old evidence).
7. Extend saved NuGet FrameworkReducer/CLR scanner: full union rooted in all
   original SDK-fix package changes + ServiceBus + KeyVault, separately count
   KeyVault incremental closure. Compare to immutable original graph (14 old
   unresolved) and pre-task002 graph (9 unresolved); no new ranges/edges,
   exact assets/redirects, protected source/config/packages.
8. Write minimal truthful result/progress/summary; check own file allowlist and
   commit locally using workflow tool with required exact trailers. No push,
   cloud/GitHub/provisioning/live-security readiness claim.

KBs: dotnet-dependency-management (trust148.67, exact legacy dependency management);
dotnet-azure-keyvault-secret (trust227.41, similar added direct SDK demonstration).
Only relevant legacy/reference/direct-read guidance applies. Approved explicit
credential seam overrides discovery-chain examples; enumeration/write/config
builder and unrelated SQL migration examples are excluded.

Limitations to preserve: original whole-app missing pins/metadata, SqlClient/EF
assembly gaps and inherited SqlClient advisory. Audit/test wrappers may be
unavailable; report actual results, do not claim clean security/live readiness.
