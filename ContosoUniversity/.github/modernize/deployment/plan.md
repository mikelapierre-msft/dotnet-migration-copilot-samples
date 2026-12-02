# Bounded ZIP execution

Source of truth: `../restored-sqlmi-app-deployment/plan.md`, packaging section and task006, with the current user's ZIP-priority overrides. This is an execution receipt, not a new modernization assessment or DAG.

- Existing Windows .NET Framework 4.8/MVC5 app only: subscription `cbc6ae87-6c2e-47ce-8809-5c90c22f0ff2`, RG `rg-catalyst-demo-mod`, app `app-live-c4rhbhclrcezu`.
- Supplied/current branch: `modernize/dotnet-20261202151712`; no branch operations.
- Preserve current implementation and pinned dependencies. No infrastructure, restore/upgrade, SQL bootstrap, source changes, or optional feature-test gates.
- Read current startup policy, frozen/provider harness, prior task003/task004 evidence and scoped app/deployment state.
- Run existing focused checks (sole approved TC-CU-014 one-read amendment); Release Windows MSBuild filesystem publish with cached packages.
- Place content ZIP, logs, file SHA256 inventory and terminal receipt under the existing plan's `006-deployment-windows-appservice-zip/zip-priority-20261202` folder. ZIP root must contain Web.config, bin and Views; exclude source, packages, history, tests/evidence and user uploads.
- Verify false published initialization, actual Azure guard/stale-true denials, local behavior and actual pinned HashCode DLL in ZIP.
- Keep app stopped before target-changing settings. Merge only required safe settings using the current connected CLI with explicit subscription. No credentials in evidence.
- Authenticate ZIP upload using bearer/CLI route, not Git or publishing passwords; bounded terminal deployment polling.
- Start only with verified safe artifact/settings and adequate database readiness; otherwise leave STOPPED and distinguish successful upload from blocked runtime.
- Bounded raw read-only HTTP GET root and Students; no JavaScript, CRUD, schema/data writes, notification consume or optional Blob/queue gates.
- Record actual build/test counts, ZIP full hash/path, deployment ID/status, settings/principal delta, HTTP status and precise remaining readiness; stop owned helpers.
