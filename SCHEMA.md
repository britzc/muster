# Muster — MVP schema

Status: **draft v1alpha1**. This is the contract for Muster's files and rules: what each file holds, how a stack resolves, and what `validate` checks. Why it is this way is in [CONCEPT.md](CONCEPT.md), how to use it in [README.md](README.md). Decisions still open are listed in section 13.

**Design goal: a repo people can maintain and compare at a glance.** Everything about one stack in one environment lives in one file, inside the stack's folder. What is the same in every environment is written once, in `stack.yaml`, so comparing qa with prod is a diff of two short files, and `muster compare` shows every value that differs once merged.

---

## 1. General rules

- **Every Muster file starts with `apiVersion: muster/v1alpha1`.** Its kind comes from its name and place (`app.yaml`, `stack.yaml`, `<env>.yaml` …), so there is no `kind:` field.
- **Unknown fields are errors.** A typo such as `memebers:` fails `validate` rather than being ignored.
- **Values are plain Helm YAML.** Under a `values:` key, or in an app's `values.yaml`, they are what Helm would take: no Muster keys, no includes, nothing filled in. Muster merges the layers with Helm's own rules into one document per release, adds `global.muster`, with the environment's settings under `global.muster.settings` ([What Muster adds](#what-muster-adds-to-the-values)), and prints it (section 11).
- **Names** of apps, stacks, environments, providers and types are DNS-1123 labels: lowercase letters, digits and `-`, starting with a letter, at most 40 characters. The release name `<stack>-<app>`, with the environment's `release.prefix` and `release.suffix` if it sets them, must fit Helm's 53-character limit; `validate` checks it.
- **Paths** are relative to the repository root and must stay inside it.
- **Charts** are named in three ways, wherever a chart is named (an app's `chart`, a provider's, a mock member's):

  | Written as | The chart | Its version |
  |---|---|---|
  | `payments` | The folder `charts/payments/` | The one in the folder |
  | `oci://<registry>/<path>/<chart>`, e.g. `oci://123456789012.dkr.ecr.eu-west-1.amazonaws.com/charts/payments` | In an OCI registry, such as ECR | Pinned (below) |
  | `https://<repository>/<chart>`, e.g. `https://charts.example.com/stable/postgresql` | In a classic chart repository: its URL, then the chart's name | Pinned (below) |

  A chart in a registry is pinned to an exact version (`1.4.2`, `1.5.0-rc.1`; no ranges), so the same files always deploy the same chart: an app's own chart in its stack's versions file, as `<app>.chart` (section 10), so it moves between environments with `versions set` and `promote`; a provider's or a mock's in `chartVersion` beside it. **Muster never fetches a chart:** helm does, at deploy time, with the credentials it has (`helm registry login`, `helm repo add`), and the reference never holds credentials. So Muster can't read a remote chart's defaults: `values --explain` leaves them out, and each image of an app whose chart is in a registry must get its tag from the versions file or the values (V007).
- **Placeholders.** A small fixed set, only where Muster itself reads the result: `{env}`, `{stack}`, `{app}`, `{release}` and `{namespace}` in output templates, and `{stack}` and `{env}` in `namespace`. Never in values: a chart has `.Release` and `global.muster` ([What Muster adds](#what-muster-adds-to-the-values)). There are no expressions, functions or conditionals.

## 2. Repository layout

```
muster.yaml                                # root marker
charts/<chart>/                           # unmodified Helm charts in the repository: apps, mocks, provider charts (or name one in a registry: section 1)

apps/<app>/app.yaml                       # what the app needs and provides
apps/<app>/values.yaml                    # the app's values, everywhere (plain Helm values file)

stacks/<stack>/stack.yaml                 # members in deploy order, wiring, defaults for every environment
stacks/<stack>/<env>.yaml                 # this stack in <env>: member modes, each member's values
stacks/<stack>/<env>.externals.yaml       # outputs of external members in <env>, written by other tools
stacks/<stack>/<env>.versions.yaml        # image versions to deploy in <env>, written by muster versions set or promote --write
stacks/<stack>/<env>.secrets.yaml         # SOPS-encrypted values for every release of the stack in <env>
stacks/<stack>/<env>.<app>.secrets.yaml   # SOPS-encrypted values for one app in <env>

environments/<env>.yaml                   # kube context, namespace, Helm settings, settings (global.muster.settings), values for every release in <env>

providers/<provider>/provider.yaml        # optional: user-defined providers
providers/<provider>/values.yaml          # optional: defaults for a provider's chart
```

A stack folder in practice:

```
stacks/customer-platform/
  stack.yaml
  local.yaml
  qa.yaml
  qa.externals.yaml
  qa.versions.yaml
  prod.yaml
  prod.externals.yaml
  prod.versions.yaml
  prod.payments.secrets.yaml
```

- **A stack says where it runs.** `environments` in `stacks/<stack>/stack.yaml` lists the environments that host it, and nothing else does. `stacks/<stack>/<env>.yaml` is optional: it holds only what differs in that environment, so a stack that runs with its defaults (`defaults` in `stack.yaml`) there needs no file.
- **Discovery is by folder.** An app exists if `apps/<app>/app.yaml` exists, a stack if `stacks/<stack>/stack.yaml` exists, an environment if `environments/<env>.yaml` exists.
- **A stack file for an unknown environment, or one the stack doesn't list, is an error.** `stacks/customer-platform/qq.yaml` fails `validate` with "no environment `qq`; environments are: local, qa, prod", and a file for an environment missing from `environments` with "stack `customer-platform` does not run in …".
- **What stays outside the stack folder, and why:** the app definition and its values (owned by the app team, shared by every stack), the environment (shared by every stack in it), and providers (shared by everything).
- **Values live in three places**: the app (`apps/<app>/values.yaml`), the environment (`values` in `environments/<env>.yaml`) and the stack in the environment (`values.<app>` in `stacks/<stack>/<env>.yaml`). Anything that isn't the app's own default goes in the stack's environment file (section 11).
- **A fact about an environment is written once, in the environment.** A database connection or a domain that every app in an environment uses is a setting (`settings` in `environments/<env>.yaml`), which every release gets as `global.muster.settings.<name>` and each chart reads where it wants it. The environment knows no chart's layout (section 9).

## 3. Root: `muster.yaml`

The release flow: the kinds of environment (tiers) in deploy order, the environments in each, and where each takes its changes from. An environment's own file (section 9) says only what the environment is.

```yaml
apiVersion: muster/v1alpha1
tiers:                                # in deploy order
  - name: development
    environments:
      dev: {}                         # first in its chain: versions are set here
  - name: review
    ephemeral: true                   # an instance per branch: commands take --namespace
    environments:
      temp: {}                        # an instance per branch, --namespace <stack>-<branch>
  - name: testing
    environments:
      qa: { from: dev }               # qa deploys after dev, and takes versions only from it
  - name: production
    production: true                  # no mocks; an uninstall needs --confirm <env>
    manual: true                      # a person starts each job (default: production)
    environments:
      prod-eu: { from: qa }
      prod-us: { from: qa, manual: false }   # starts itself once qa passed
```

| Field | Type | Default | Meaning |
|---|---|---|---|
| `tiers` | list | — | Required. The kinds of environment, in deploy order: a pipeline deploys one tier after another |
| `tiers[].name` | name | — | A valid DNS-1123 label (S002), each tier once (S001) |
| `tiers[].production` | bool | `false` | Its environments are production: `mock` members are an error (X003), `muster uninstall --yes` also needs `--confirm <env>`, and P005 warns when one takes its changes from nowhere |
| `tiers[].ephemeral` | bool | `false` | Its environments have an instance per branch, each stack of each in the namespace `--namespace` names, which the instance's teardown deletes ([README](README.md#branch-environments)). Never production, no `from` to or from them (E001), and section 9 has what their files need (E002) |
| `tiers[].manual` | bool | `production` | A person should start each deploy of its environments: for a pipeline to read (`muster list environments --env <env> --get manual`); Muster itself only reports it |
| `tiers[].environments` | map | — | The tier's environments, by name. Every `environments/<env>.yaml` is in exactly one tier, and every name here has that file (S001, S004) |
| `tiers[].environments.<env>.from` | environment name | — | The environment before this one: the start of a chain when left out. This one comes after it in deploy order, so a pipeline's job here waits for the one there, and versions reach this one only by `versions promote` from it (V008). It hosts every stack this one hosts (P003, a warning) and runs as its own chart every app this one takes versions for (P004, a warning); an app it doesn't is set here directly. No loops (P002), and not from a later tier (P006, a warning: a pipeline that deploys tier by tier can't wait for a later one). Two environments may promote from the same one |
| `tiers[].environments.<env>.manual` | bool | the tier's `manual` | The same as the tier's, for this environment only |
| `globals` | key | `muster` | The key under `global` that Muster gives every release: `global.<globals>.env`, `.stack`, `.app` and `.settings` ([What Muster adds](#what-muster-adds-to-the-values)). A letter, then letters, digits and `_` (S002). Name it after your platform (`platform`) to keep tool names out of your charts; renaming it changes what every chart reads |

It also marks the repository root, so Muster can run from any subfolder. `--repo` overrides it.

Muster keeps to these rules and no more: who may start a job, approvals and deploy windows belong to the CI tool (in GitLab, protected environments and deployment approvals).

## 4. Types

A type is the contract between something that requires a thing and whatever provides it: a name that apps agree on, such as `sql` or `sanctions-api`. There are no type files and no built-in types. A type's contract is whatever its consumers map: within a stack and environment, the source of a requirement must deliver every output that the requiring app lists in `requires.<r>.values`. Types say nothing about state: an app whose data must outlive a teardown sets `protected: true` (section 5).

Types are checked per stack: two apps can spell an output differently (`url` and `endpoint`), and validation only notices when they share a source. If that becomes a problem, type files can be added later (section 13).

## 5. Apps: `apps/<app>/app.yaml`

Everything about the app that is the same in every stack and environment.

```yaml
apiVersion: muster/v1alpha1
chart: payments              # folder in charts/, or in a registry: oci://… or https://… (section 1); default: the app's name
requires:
  db:
    type: sql
    values:                  # where each output goes in this app's chart
      host:       database.host
      port:       database.port
      database:   database.name
      secretName: database.existingSecret
      driver:     database.driver
  sanctions:
    type: sanctions-api
    values:
      url: integrations.sanctions.url
```

```yaml
# apps/sanctions-gateway/app.yaml
apiVersion: muster/v1alpha1
provides:
  - type: sanctions-api
    outputs:
      url: "http://{release}.{namespace}.svc:8080"
```

```yaml
# apps/orders-db/app.yaml — a slot: each environment chooses the provider that fills it
apiVersion: muster/v1alpha1
chart: none
provides:
  - type: sql
protected: true              # a database: never uninstalled
```

```yaml
# apps/ledger-service/app.yaml — runs on EC2, never deployed by Muster
apiVersion: muster/v1alpha1
chart: none
provides:
  - type: http-api
```

| Field | Type | Default | Meaning |
|---|---|---|---|
| `chart` | string | the app's name | Folder under `charts/`, a chart in a registry (`oci://…`, `https://…`; its version is in each versions file, section 10), or `none` for an app with no chart of its own |
| `requires` | map of name → requirement | `{}` | What the app needs. Names are camelCase |
| `requires.<r>.type` | type name | — | The type it needs (section 4) |
| `requires.<r>.values` | map of output → values path | — | Where each output goes in **this app's** chart values (dotted path). It also defines the outputs the source must deliver |
| `provides` | list of `{ type, outputs }` | `[]` | Types this app delivers to other members |
| `provides[].outputs` | map of output → string | `{}` | How each output is built when the app runs as `helm` or `mock`, with placeholders. An output a consumer maps must be given (X005) |
| `protected` | bool | `false` | A protected release never gets an `uninstall`. Set it on databases and anything else whose data must outlive a teardown |
| `images` | map of image name → values path | none | The images the app's chart runs, and where each one's tag goes. Versions files (section 10) fill them. Name them when the chart runs several images, such as an init container or a sidecar (`app: image.tag`, `migrator: migrations.image.tag`), or takes its tag elsewhere. A values path is dotted map keys, so the chart must take each tag at a map path, not inside a list. `chart` is not an image name: it holds the chart's version |

`apps/<app>/values.yaml` is the app's values file, applied everywhere. It stays a separate plain file because it's the one the app team already has, and it works with `helm` on its own. It is the only values file in the app's folder: values for the app in one environment go in each stack's environment file, under `values.<app>` (section 8).

## 6. Providers: `providers/<provider>/provider.yaml`

A reusable way to fill a slot app (a `chart: none` member): a chart, or an external service of a known shape.

```yaml
# providers/postgres/provider.yaml
apiVersion: muster/v1alpha1
type: sql
chart: postgresql            # folder in charts/, or in a registry; omit for an external-only provider
outputs:
  host:       "{release}-postgresql.{namespace}.svc.cluster.local"
  port:       "5432"
  database:   "app"
  secretName: "{release}-postgresql"
  secretKey:  "password"
  driver:     "postgres"
```

```yaml
# providers/mssql/provider.yaml: no chart, so its members are external
apiVersion: muster/v1alpha1
type: sql
outputs:
  port:      "1433"
  driver:    "sqlserver"
  secretKey: "password"
# host, database, secretName come from <env>.externals.yaml or the member entry
```

| Field | Type | Default | Meaning |
|---|---|---|---|
| `type` | type name | — | The type this provider delivers |
| `chart` | string | none | Folder under `charts/` or a chart in a registry (section 1), used when the member is `helm`. Without one, members it fills must be `mode: external` |
| `chartVersion` | string | — | Required for a chart in a registry, and only then: its exact version |
| `outputs` | map of output → string | `{}` | Constant or placeholder outputs. For external use these are defaults that the externals file and the member entry override |

Muster has no built-in providers: what you see in `providers/` is all there is. `postgres` above needs `charts/postgresql/` in the repo (e.g. `helm pull --untar`), or names the chart in a registry:

```yaml
chart: oci://registry-1.docker.io/bitnamicharts/postgresql
chartVersion: 15.5.0
```

## 7. Stacks: `stacks/<stack>/stack.yaml`

What the stack is: where it runs, its members and how they connect, and what is the same in every environment it runs in.

```yaml
apiVersion: muster/v1alpha1
environments: [local, qa, prod]  # where it runs
members:                     # deploy order
  - orders-db
  - sanctions-gateway
  - ledger-service
  - payments
  - billing
wiring:                      # only when more than one member could meet a requirement
  payments.db: orders-db
defaults:                    # as if written in every stacks/customer-platform/<env>.yaml
  members:
    ledger-service: { mode: external }
  values:
    payments:
      global: { tenant: customer-platform }
```

| Field | Type | Meaning |
|---|---|---|
| `environments` | list of environment names | The environments that host the stack. Each exists (S004), once (S001). A stack listing none runs nowhere |
| `members` | list of app names | The stack's apps. A member deploys once the members it requires have, and at the same time as those it doesn't depend on; between those, this order decides what is printed first. No duplicates |
| `wiring` | map of `<app>.<requirement>` → member | Picks the member that meets a requirement when more than one provides its type |
| `defaults.members.<app>` | member entry (section 8) | The member's entry in every environment whose `<env>.yaml` has none. An entry there replaces this one whole, so `payments: {}` there means `helm` mode, enabled |
| `defaults.values.<app>` | values | The member's values in every environment, merged under the values in `<env>.yaml`, which win. A member that is external in an environment takes none: it has no chart |

**Defaults are the stack's environment file, written once.** Whatever is the same in every environment goes in `defaults`, and `<env>.yaml` holds only what differs, so a stack that differs only in replica counts has an environment file of replica counts. `muster values --explain` names `stack.yaml › defaults` on every key it sets.

## 8. Stack in an environment: `stacks/<stack>/<env>.yaml`

**The main file people edit.** Everything that makes this stack different in this environment. Optional: an environment the stack lists (section 7) hosts it without one, with every member in `helm` mode and no values of its own.

```yaml
# stacks/customer-platform/qa.yaml
apiVersion: muster/v1alpha1
members:
  orders-db:         { mode: external, provider: mssql, outputs: { secretName: orders-mssql } }
  ledger-service:    { mode: external }
  sanctions-gateway: { mode: mock, chart: sanctions-mock }
  billing:           { mode: mock, chart: stub }
values:
  sanctions-gateway:                  # the mock's values
    latencyMs: 50
  payments:
    replicaCount: 1
    ingress: { enabled: true, host: pay.qa.example }
    logLevel: debug
    global: { tenant: customer-platform }
```

```yaml
# stacks/customer-platform/prod.yaml
apiVersion: muster/v1alpha1
members:
  orders-db:         { provider: postgres }
  ledger-service:    { mode: external }
  sanctions-gateway: { mode: external }
values:
  orders-db:                          # the postgresql chart's values
    primary: { persistence: { size: 200Gi } }
  payments:
    replicaCount: 6
    ingress: { enabled: true, host: pay.example }
    logLevel: warn
    global: { tenant: customer-platform }
  billing:
    schedule: "0 2 * * *"
```

| Field | Type | Default | Meaning |
|---|---|---|---|
| `disabled` / `reason` | bool / string | `false` | `disabled: true` turns the stack off for changes in this environment; `reason` says why, and is required with it ([Disabling](README.md#disabling-an-environment-a-stack-or-an-app)) |
| `members.<app>` | member entry | `helm` with the app's chart | How a member is present in this environment |
| `values.<app>` | values | — | Values for whatever chart the member runs here: its own, the mock or the provider's. Everything about it here that isn't a default (replicas, hosts, resources, log level). An error for an `external` member, which runs no chart |

**Member entry**

| Field | Meaning |
|---|---|
| `mode` | `helm`, `external` or `mock`. Default `helm`. A provider never changes it |
| `provider` | Only for `chart: none` apps: the provider filling the slot. Its type must match the app's `provides` |
| `chart` | Only with `mode: mock` (an error otherwise): the mock's folder under `charts/` or a chart in a registry (section 1), e.g. a generic stub chart that answers health checks |
| `chartVersion` | Only with a `chart` in a registry, and required then: its exact version |
| `outputs` | Output overrides, highest precedence. Mainly for `external` |
| `disabled` / `reason` | `disabled: true` turns this member off for changes in this environment; `reason` says why, and is required with it ([Disabling](README.md#disabling-an-environment-a-stack-or-an-app)) |

**Every requirement is met by a member.** Something outside Muster that an app needs, such as a shared database, is added to the stack as a member with `mode: external`, optionally with a provider for default outputs. It gets no helm call, and its outputs come from the entry, the provider and `<env>.externals.yaml`.

## 9. Environment: `environments/<env>.yaml`

Only what every stack in the environment shares: where it is and how it's deployed.

```yaml
apiVersion: muster/v1alpha1
gitops: false                         # true: a GitOps controller owns the releases
versions:
  tags: '.+'                          # the image tags it takes, matched in full
cluster:
  context: qa-cluster                 # --kube-context on every helm call: it picks the cluster
namespace: "{stack}"                  # one namespace per stack, or a fixed name
release:                              # optional: added to every release name in qa
  prefix: ""
  suffix: "-qa"                       # hello-web becomes hello-web-qa
helm:
  wait: true
  timeout: 10m
  createNamespace: true
settings:                             # facts about qa: every release gets them as global.muster.settings
  dbconn: Server=orders-db.qa.internal;Database=orders
  redishost: redis.qa.internal
  domain: qa.example.com
values:                               # every release in qa
  global:
    environment: qa
    ingressClassName: nginx
    storageClassName: standard
```

| Field | Type | Default | Meaning |
|---|---|---|---|
| `settings` | map of name → string, number or bool | — | Facts about the environment that several apps need, each written once: a connection string, a host, a domain. Every release gets them as `global.muster.settings.<name>`, which a chart reads (below). A name starts with a letter and has only letters, digits and `_` (R001). In an instance, `--set global.muster.settings.<name>=<value>` overrides one for a run ([`--set`](#overriding-values-in-an-instance---set)). Plain text in Git, so no credentials: a password stays in a Kubernetes Secret, or in the stack's secrets file |
| `values` | values | — | Every release in the environment gets them, mocks and provider charts included: platform settings such as the ingress class, storage class or image pull policy. Only `global:`, which every chart accepts (S008): one app's value goes in the stack's file, and a value several apps need is a setting. Not `global.muster.settings` or `global.muster`, which Muster fills in |
| `gitops` | bool | `false` | A GitOps controller owns the releases: `muster deploy`, `uninstall`, `restart` and `rollback` make no call for them, and `releases` reports `gitops: true` so other callers skip them too |
| `disabled` / `reason` | bool / string | `false` | `disabled: true` turns the whole environment off for changes; `reason` says why, and is required with it ([Disabling](README.md#disabling-an-environment-a-stack-or-an-app)) |
| `versions.tags` | regular expression | any tag | The image tags the environment takes, matched in full, e.g. `'[0-9]+\.[0-9]+\.[0-9]+'` for release tags only. Checked for every image of an app's own chart, wherever its tag comes from: the versions file, a values file or the chart's default (V004) |
| `cluster.context` | string | — | Required unless `gitops` is `true`. `muster list environments --env <env> --get context` prints it, for a pipeline step that writes the kubeconfig |
| `namespace` | string | — | Required, except in an ephemeral tier, which has none: each instance's is named with `--namespace` (E002). May use `{stack}` and `{env}`; filled in, it is a valid namespace of at most 63 characters: lowercase letters, digits and `-`, starting and ending with a letter or digit (S002). A namespace belongs to one repository: a teardown deletes all of it, and Muster can't see what another repository put there ([CONCEPT](CONCEPT.md) section 11) |
| `release.prefix` / `release.suffix` | string / string | `""` / `""` | Added to every release name in the environment, like a Kustomize overlay's `namePrefix` and `nameSuffix`: `<prefix><stack>-<app><suffix>`. Lowercase letters, digits and `-`; a prefix doesn't start with `-` and a suffix doesn't end with it (S002). `{release}` in outputs, and so the wiring, uses the full name. Changing either renames every release: the next deploy installs new releases beside the old ones, which Muster doesn't remove, so uninstall the old ones first, and move a protected release's data by hand (CONCEPT.md section 11) |
| `helm.wait` / `helm.timeout` / `helm.createNamespace` | bool / duration / bool | `true` / `5m` / `false` | `--wait` and `--timeout` on every helm call, and on the `kubectl delete namespace` of a teardown; `--create-namespace` on deploys, which an ephemeral environment requires (E002). With `wait`, `muster restart` waits for each restart with `kubectl rollout status --timeout`. A release waits for the members it requires, so a pipeline job's timeout should cover the timeouts along the longest chain of requirements, added up |

### What Muster adds to the values

**Values reach Helm as written; Muster adds one block under `global`, which every chart accepts.** It is `global.muster` unless `globals` in `muster.yaml` names it otherwise (section 3), such as `global.platform` for charts that shouldn't name a tool:

| Key | What | From |
|---|---|---|
| `global.muster.env`, `.stack`, `.app` | The environment, the stack and the member the release is | The selection |
| `global.muster.settings.<name>` | Each of the environment's settings, with its type | `settings` in `environments/<env>.yaml` |

The block is a layer of its own, after the app's (or provider's) values and before the environment's (section 11), so a stack can still change one for one app in `values.<app>`, as Helm would. Helm gives the rest: `.Release.Name` (the full release name) and `.Release.Namespace` (an instance's own, in an ephemeral environment).

**A chart's own keys are its interface; the block is a fallback.** A chart that reads only `global.muster` works only where something fills it in. One that reads its own key first, and the block when the key is empty, stays an ordinary chart: plain `helm install` and any other tool set the key, and under Muster the setting fills it in, written once per environment. `dig` gives an empty default when the block isn't there:

```yaml
# environments/qa.yaml
settings:
  dbconn: Server=orders-db.qa.internal;Database=orders

# charts/orders/values.yaml: the chart's documented key
database:
  connection: ""

# charts/orders/templates/_helpers.tpl
{{- define "orders.dbconn" -}}
{{ .Values.database.connection | default (dig "muster" "settings" "dbconn" "" .Values.global) }}
{{- end -}}
{{- define "orders.dbname" -}}
{{ .Values.database.name | default (printf "%s_%s" (dig "muster" "stack" "orders" .Values.global) (.Release.Namespace | replace "-" "_")) }}
{{- end -}}
```

[examples/cache](examples/cache)'s api chart does this with `environmentLabel` and the `label` setting; the end-to-end test renders it with plain `helm template` too.

- **A chart you don't change** reads its own keys, not `global.muster.settings`. Write the value at its key in `stacks/<stack>/<env>.yaml` (`values.<app>`); `validate` warns where the same value is written for several apps (R005).
- **Not in an environment's `values`:** the block is Muster's, its `settings` from `settings` (S008). A chart's own globals, `global.env` included, are untouched.
- **Nothing in a value is filled in.** Up to v0.22, Muster filled in `{env.<name>}`, `{env}`, `{stack}`, `{app}`, `{release}` and `{namespace}` in values and settings; one left there is an error naming where the chart finds it instead (R002), so it doesn't reach a chart as text. `{{namespace}}` is text, and a Helm `tpl` string such as `"{{ .Release.Name }}"` passes through.
- **Shown by `values --explain`:** `dbconn: Server=… # environments/qa.yaml › settings` and `app: orders # muster`. `compare` leaves out `global.muster.env`, which differs between any two environments; the settings it compares.

### Overriding values in an instance: `--set`

**`--set [<app>:]<path>=<value>` puts a value over an instance's values for one run** (repeatable): on `values`, `releases`, `deploy` and `compare`. It is Helm's `--set`, merged by Muster as one more layer after the versions and before the secrets file (section 11), so `values`, `--explain` and `compare` show it: `apiurl: https://mr-7.preview.example.com # --set`.

- **Whose.** A path in `global` goes to every release of the stack: `--set global.muster.settings.apiurl=https://mr-7.preview.example.com` overrides a setting. Any other path names the app: `--set api:replicaCount=1`. Without one it is an error, as is an app that isn't a member or is external (R006).
- **Helm's syntax**, all but list indexes: `a=1,b=2` for several, `\.` for a dot in a key, `\,` for a comma in a value, `{a,b}` for a list; `\:` for a colon in a key, since `:` ends the app. Typed as Helm types it: `true`, `false`, an integer without a leading zero, and `null`, which deletes the chart's default; anything else is a string, `1.10` and `007` included. A test renders each form with Helm's own `--set` and requires the same values.
- **Not what Muster sets.** An image's tag comes from the versions file or `--version`, and a value wiring fills in from the member that meets the requirement: a path at or around either is an error (R006).
- **A path written wrong** still gets set, as in Helm, so it changes nothing the chart reads. Muster warns when the releases it goes to have the map that would hold the last key but not the key, such as `replicaCont` beside `replicaCount` (R007). A key under a map the chart has no default for, such as `resources.limits.cpu`, is taken as meant, and a chart in a registry, whose defaults Muster can't read, as having it.
- **Only in an instance.** An environment that stays has its values in its files, and refuses `--set` (E005). Nothing records a value given this way: `values`, `compare` and a redeploy of the instance show it only when given it again.

**Settings or a member?** Something the stack deploys in some environments and not others, such as Redis in the cluster in dev and ElastiCache in prod, is a member with a requirement (section 5): it gets a place in the deploy order and its wiring is checked. Settings are for facts that are only values in every environment: an endpoint run elsewhere, a domain, a region.

## 10. Externals and secrets

### `stacks/<stack>/<env>.externals.yaml`

Written by whatever deploys the external members (an Ansible or Terraform pipeline). One file per stack and environment, keyed by member:

```yaml
apiVersion: muster/v1alpha1
writtenBy: ansible/ledger-deploy      # optional, for people reading the file
writtenAt: 2026-10-19T08:12:00Z       # optional
outputs:
  ledger-service:
    url: https://ledger.internal.acme.example:8443
  orders-db:
    host: sql01.qa.internal
    database: orders
```

It's kept separate from `<env>.yaml` so machines write one file and people edit the other. The file is optional: an external member whose outputs all come from its provider and member entry doesn't need it. Unknown member names are errors, and a missing output a consumer needs is caught by X005, as is an external member with no outputs from any source.

### `stacks/<stack>/<env>.versions.yaml`

The image versions to deploy for a stack in one environment, and the versions of apps' charts that are in a registry. CI or a developer changes it with `muster versions`, never by hand:

```bash
muster versions set payments=1.4.2 --env qa --stack customer-platform --write # qa starts the chain
muster versions promote --env prod --stack customer-platform --write          # what qa runs, into prod (prod: { from: qa } in muster.yaml)
```

```yaml
apiVersion: muster/v1alpha1
versions:
  payments:
    app: 1.4.2
    migrator: 1.4.2
    chart: 1.4.0               # payments' chart is in a registry (app.yaml: chart: oci://…)
  billing:
    app: latest
```

- **Keyed by app, then image** (the app's `images`). In `set`, the image can be left out when the app has only one, or has one named `app`, which it then means: `payments=1.4.2` is `payments.app=1.4.2`. Name the others: `payments.migrator=1.4.2`.
- **A version is a tag** (`1.4.2`, `latest`), which the chart gets at the image's tag path. A digest may follow, `1.4.2@sha256:…`: it goes to the chart as written, and Muster doesn't check it. The environment's `versions.tags` says which tags it takes (§9). Muster never asks a registry.
- **It is optional, per app and per image.** An app or image it leaves out gets whatever tag the values files give, or the chart's default.
- **It persists.** Every later deploy of the stack in that environment uses it, until it is changed. Commit it, so the next pipeline deploys what the last one did. Git records who changed it and when, so the file holds only versions: writing the same versions again leaves it unchanged.
- **`chart` is the version of the app's chart, when it is in a registry** (section 1), set with `versions set payments.chart=1.4.0` and copied by `promote` like a tag. Such an app needs it in every environment that hosts it (V006); an app whose chart is in `charts/` has none. It is an exact chart version, and `versions.tags` doesn't apply to it.
- **It only applies to an app running its own chart** that names `images` or whose chart is in a registry: never to a mock or to a provider's chart filling a slot. `muster list … --versioned` gives where that holds.
- **It moves along the chain** (§3, `from`). In an environment with a `from`, `set` is refused for every app that environment runs as its own chart, unless `--confirm <env>` names it, and `promote` copies from it alone, which `--from` defaults to (V008). Without one, `promote` needs `--from`.
- **A rollback is `set --confirm <env>`.** `muster versions set payments=1.4.2 --confirm prod` sets a version in an environment with a `from` directly, the one way past the chain; the tag is still checked (V004). A later promote copies what the environment before runs, so roll that one back too, or ship a fix.
- `set` and `promote` print the new file; with `--write` they replace it atomically.

### `stacks/<stack>/<env>.secrets.yaml` and `stacks/<stack>/<env>.<app>.secrets.yaml`

SOPS-encrypted Helm values files, as used with the helm-secrets plugin: the stack's for an environment, which every release of the stack there gets, and one app's, which only that app's release gets.

- **The stack's file is for secrets several releases read as values,** such as a token or a database password that charts take at a key of their own (`global.sessionSecret`), not only as a reference to a Kubernetes Secret. Every release Muster deploys in the stack and environment gets it, a mock too; an instance of an ephemeral environment gets `<env>.secrets.yaml` like any release there. Put only what several releases need in it: each of them receives all of it.
- **The app's file is for that app alone,** and comes after the stack's, so its value wins for a key both set. Muster warns of such a key (S010): one of the two is likely a copy left behind. A mock member is not the app, so it never gets the app's file.
- **Muster never decrypts them to deploy.** It puts them in the layer order and emits them after the values, the stack's first: `-f - -f secrets://stacks/customer-platform/prod.secrets.yaml -f secrets://stacks/customer-platform/prod.payments.secrets.yaml`. helm-secrets decrypts them at deploy time, so Muster stays in line with "no secrets" (`CONCEPT.md` §10). SOPS encrypts values, not keys, so Muster reads the keys without the key to decrypt: `values --explain` lists each file's keys in the order Helm gets them, and names the file a key overrides.
- **`validate` checks them without decrypting:** each is a map of Helm values with SOPS metadata (S006), and is named for an environment the stack runs in and, for an app's, a member (S005). `validate --decrypt` also decrypts each with `helm secrets decrypt`, as a deploy would, which needs the keys (S009): for a pipeline that has them.
- **References are still preferred.** Where a chart supports `existingSecret` or External Secrets, a secret *name* in `values:` or `outputs:` avoids SOPS files altogether.

## 11. Resolution

Muster resolves one whole stack in one environment at a time, in one pass, always in the same order. Every file is read once, every cell is complete when resolution ends, and a command then prints the cells it was asked for (one app, or all of them).

1. **Load** the stack's Muster files: environment, stack, stack in environment, externals and versions.
2. **Check** them (section 12, structure rules).
3. **Resolve each member** in member order: its mode, chart and outputs (placeholders filled in: `{release}` is `<prefix><stack>-<app><suffix>`, with the environment's `release.prefix` and `release.suffix`, `{namespace}` the environment's namespace for the stack, or the instance's), and which images it has.

   | `mode` (default `helm`) | Chart | Outputs, lowest → highest precedence |
   |---|---|---|
   | `helm` | app chart, or the provider's chart | app `provides[].outputs`, or provider `outputs` → entry `outputs` |
   | `mock` | entry `chart` | app `provides[].outputs` (same release name) → entry `outputs` |
   | `external` | none | provider `outputs` → `<env>.externals.yaml` → entry `outputs` |

4. **Check the versions file** against those members and images.
5. **Wire requirements.** For each requirement of each `helm` or `mock` cell: the member of the same stack providing the type, through `wiring` if more than one does. Exactly one source; a requirement no member meets is an error (add an external member for it). Resolution stops here if anything so far is an error.
6. **Build each deployed cell's values**: its layers in order (below), merged into the values Helm gets, and merged over the chart's defaults for `values --explain`. Nothing in them is filled in; a setting reference or placeholder Muster filled in up to v0.22 is an error (R002).
7. **Print** the selected cells. `muster deploy`, `uninstall`, `restart` and `rollback` build a call for each `helm` and `mock` cell, and run them with `--yes`; external cells, and every cell in a `gitops` environment, keep their place in the order with a reason instead. An uninstall of a whole stack in an ephemeral instance ends by deleting its namespace.

### Layer order

| # | Layer | App's own chart | Provider chart filling a slot | Mock |
|---|---|---|---|---|
| 0 | Chart defaults | chart's `values.yaml` (applied by Helm) | same | same |
| 1 | App | `apps/<app>/values.yaml` | `providers/<prov>/values.yaml` | — |
| 2a | Muster | `global.muster` (`env`, `stack`, `app`), then `environments/<env>.yaml` → `settings` as `global.muster.settings` | same | same |
| 2b | Environment | `environments/<env>.yaml` → `values` | same | same |
| 3 | Stack | `stacks/<stack>/stack.yaml` → `defaults.values.<app>`, then `stacks/<stack>/<env>.yaml` → `values.<app>` | same | same |
| 4 | Outputs | generated from wiring | same | same |
| 5a | Versions | `<env>.versions.yaml` → `versions.<app>.<image>`, at each image's tag path | — | — |
| 5b | `--set` | in an instance, the command's `--set` for every release (a path in `global`) or this app | same | same |
| 6 | Secrets | `<env>.secrets.yaml`, then `<env>.<app>.secrets.yaml` (via `secrets://`) | same | `<env>.secrets.yaml` only |

In an ephemeral environment, layer 5a is the versions file with the command's `--version` over it, and an image in neither takes no tag from the layers before: the deploy fails (E003).

**The rule: general to specific, and the stack's environment file has the last word.** The app's values hold its defaults, the environment adds what every release there needs, and the stack's environment file sets everything else about the app in that stack and environment. A `replicaCount` in `stacks/customer-platform/prod.yaml` wins over one in `apps/payments/values.yaml`. Only outputs, versions, `--set` and secrets come later.

**Muster merges, Helm applies chart defaults.** Layers 1 to 5 are merged into one document the way Helm merges several `-f` files: maps merge, scalars and lists replace, and an explicit `null` is kept so Helm still deletes that key from the chart's defaults. Keys are compared the way Helm reads them (YAML 1.1, so `on`, `yes` and `true` are one key and `"on"` is another), and anchors, aliases and `<<` merge keys are resolved first. Helm receives the document on stdin (`-f -`) and applies the chart's `values.yaml` itself. A test renders every example release through `helm template` both ways (the layers as separate files, and Muster's document) and requires identical values, and another renders `--set` both ways (Muster's document, and the layers before it with Helm's own `--set`). Secrets come last, as `-f secrets://…` after stdin, the stack's file then the app's, because Muster never decrypts them. Wiring outputs, image versions and `--set` therefore sit just before secrets, so a version from the versions file beats any tag in the values files. Helm's own `--set` would beat secrets too; Muster's comes before them, and can't change an image's tag or a wired value (R006).

### Output

Every command prints to stdout; what Muster may and may not do is its safety model ([CONCEPT.md §11](CONCEPT.md#11-safety-model)). The commands and their output are described in the [README](README.md#commands). The JSON of `releases --json` is a public contract: one object per member, external members included and marked by `mode`. `order` is the position in the stack's member list. `ephemeral` says the environment has an instance per branch, and `namespace` is the selected instance's (`--namespace`). A caller that runs other operations itself (restart, rollback) skips `mode: external` and `gitops: true`; `deploy` and `uninstall` apply these rules, and never uninstall `protected: true`, except in the teardown of an ephemeral instance, which also deletes its namespace.

## 12. Validation

Errors stop every command except `validate`. `validate` reports every problem, not just the first. Each message names the file, the field and, where useful, the valid options.

**Structure**

| Code | Rule |
|---|---|
| S001 | Every Muster file has `apiVersion: muster/v1alpha1`, no unknown fields, and the fields it requires (`tiers` in `muster.yaml`, each tier once; an environment's `namespace`, and `cluster.context` unless `gitops`; a path for every image; a `reason` with `disabled: true`, and only then). Every environment is in exactly one tier |
| S002 | Names of apps, stacks, environments, tiers, images and types are valid DNS-1123 labels of at most 40 characters; no image is named `chart` |
| S003 | Every referenced chart folder exists and contains `Chart.yaml` |
| S004 | Every referenced environment, stack, app and provider exists, including each environment a tier lists |
| S005 | Every `stacks/<stack>/<env>*.yaml` file is one of `<env>.yaml`, `<env>.externals.yaml`, `<env>.versions.yaml`, `<env>.secrets.yaml` and `<env>.<app>.secrets.yaml`, and names an existing environment the stack lists in `environments` and, for an app's secrets file, a member of the stack; `apps/<app>/` holds only `app.yaml` and `values.yaml` |
| S006 | Every `*.secrets.yaml` file is a map of Helm values with SOPS metadata (checked without decrypting) |
| S009 | With `validate --decrypt`: every `*.secrets.yaml` file decrypts with `helm secrets decrypt` to a map of Helm values |
| S010 | Warning: a key in an app's secrets file is in the stack's secrets file for the environment too; the app's wins |
| S008 | An environment's `values` hold only `global` |
| S007 | A chart in a registry is `oci://<registry>/<path>/<chart>` or `https://<repository>/<chart>`, without credentials; a provider's or mock's has a `chartVersion` that is an exact version, and a chart in `charts/` has none |

**Model**

| Code | Rule |
|---|---|
| M003 | A `chart: none` app has at least one `provides` entry |
| M004 | A stack lists each member once |
| M005 | Warning: a member is listed before a member it requires; it deploys after it all the same |
| M007 | Warning: members require each other in a loop; those members deploy in member order |
| M006 | Warning: a member entry, or a value under `values.<app>`, is the same in every environment file of a stack: it is a default (`defaults` in `stack.yaml`) |

**Matrix** (every hosted stack in every environment)

| Code | Rule |
|---|---|
| X001 | A `chart: none` member in `helm` mode has a provider with a chart; otherwise it is `external` or `mock` |
| X002 | `provider` is used only on `chart: none` apps and never with `mock`, its type matches the app's `provides`, and a provider without a chart is used only with `mode: external` |
| X003 | `mock` needs `chart`; `mock` is not allowed in an environment whose tier has `production: true` |
| X004 | Every requirement of a `helm` or `mock` cell has exactly one source: a member of the same stack, through `wiring` if more than one provides its type |
| X005 | Every source delivers every output its consumers map: from `provides[].outputs`, provider, externals file and entry combined |
| X006 | Release names are at most 53 characters, and unique per kube context and namespace, across every stack and environment: two stacks that make the same name (stack `a-b` with app `c` and stack `a` with app `b-c` both make `a-b-c`), or two environments on one context that give a stack the same namespace, would deploy and uninstall each other's releases |
| X007 | Every key under `members`, `values`, `wiring` and an externals file's `outputs` names a member; `values.<app>` is not set for an `external` member; a member entry's `chart` is only set with `mode: mock` |

**Versions** (`<env>.versions.yaml`, and the tags an environment takes)

| Code | Rule |
|---|---|
| V001 | Every app in the file is a member of the stack running its own chart (not `mock`, `external` or a provider's chart) |
| V002 | Every image is one of the app's `images` |
| V003 | Every version is a valid image tag, optionally followed by `@<digest>`, which is not checked |
| V004 | Every image tag an environment deploys (the part before any `@`) matches its `versions.tags`, whether it comes from the versions file, a values file or the chart's default. `versions set` and `promote` refuse such a tag, and are how to replace one |
| V005 | Warning: the stack's `defaults.values.<app>` or its `values.<app>` for the same environment also set an image's tag path. The versions file wins, so remove one. A tag in `apps/<app>/values.yaml` is the fallback and is not reported |
| V006 | An app whose own chart is in a registry has `<app>.chart` in the versions file of every environment that hosts it, an exact chart version; an app whose chart is in `charts/` has none |
| V007 | Each image of an app whose chart is in a registry gets its tag from the versions file or a values file, never the chart's default, which Muster can't read |
| V009 | Warning: a `--version` for an app the stack doesn't version there (not a member, disabled, or not running its own chart) is skipped, so a caller can pass every build to each stack; one for an image the app lacks is still V002 |
| V008 | An environment with a `from` takes versions only by `promote` from that environment, or by `rollback`: `set` is refused for an app the environment before runs as its own chart, and `promote --from` any other environment is refused |

**Promotion** (`from` in `muster.yaml`, the order of environments)

| Code | Rule |
|---|---|
| P001 | `from` names an existing environment, not the environment itself |
| P002 | `from` makes no loop |
| P003 | Warning: the environment before hosts every stack this one hosts; one it doesn't takes versions set directly, and its deploys wait for no other environment |
| P004 | Warning: the environment before runs as its own chart every app this one takes versions for; one it mocks, or runs from a provider or as external, takes versions set directly, without running there first |
| P005 | Warning: a production environment has a `from` when there are other environments, so nothing reaches it untested |
| P006 | Warning: `from` names an environment in a later tier. A pipeline that deploys tier by tier can't wait for a later one |

**Ephemeral** (`ephemeral: true` on a tier: an instance per branch)

| Code | Rule |
|---|---|
| E001 | An ephemeral tier is not production; its environments have no `from`, and no environment's `from` names one |
| E002 | An ephemeral environment has no `namespace`, since each instance's is named with `--namespace`; it sets `helm.createNamespace: true`, and it is not `gitops`. `{instance}` is no placeholder in any `namespace` |
| E003 | An ephemeral environment's versions file changes only by `versions set` (`promote` and `rollback` refuse it), and a base has none. `--version` overrides it for one run, and only an ephemeral environment takes it. `deploy` and `values` need a version, from one or the other, for each image of each app that runs its own chart, and for that chart when it is in a registry |
| E004 | `releases`, `values`, `deploy`, `uninstall`, `restart` and `rollback` require `--namespace` in an ephemeral environment, and every command refuses it in any other. It names one `--stack`, and is a valid namespace of at most 63 characters that is not `default` or `kube-*` and not where a stack runs in an environment that stays, since the teardown deletes it |
| E005 | `--set` is only for an instance of an ephemeral environment |

**Settings and `--set`** (`settings` in an environment, values given on the command line)

| Code | Rule |
|---|---|
| R001 | Every setting's name starts with a letter and has only letters, digits and `_`; its value is a string, number or bool |
| R002 | No value of layers 1 to 3, and no setting, holds a setting reference (`{env.<name>}`) or a placeholder (`{env}`, `{stack}`, `{app}`, `{release}`, `{namespace}`): Muster no longer fills them in, and the error says where the chart finds the value instead. `{{name}}` is text |
| R005 | Warning: strings at several places in the stacks' environment files are alike in each environment and differ between environments: a fact about each environment, which is a setting |
| R006 | Each `--set` is `[<app>:]<path>=<value>` in Helm's syntax, without a list index; a path outside `global` names an app, which is a member that runs a chart; and the path isn't an image's tag or a value wiring fills in |
| R004 | Warning: a setting whose name is in no template of the charts its environment's releases run. An environment with a chart in a registry, which Muster can't read, is skipped |
| R007 | Warning: a `--set` key that no release it goes to has, though each has the map that would hold it |

**Disabled** (`disabled: true`)

| Code | Rule |
|---|---|
| D001 | Nothing changes what is disabled: `deploy`, `uninstall`, `restart`, `rollback`, `versions set` and `promote` refuse a disabled environment, a disabled stack named with `--stack`, or a disabled app named in one, and skip what is disabled in a wider selection |

**Selection**

| Code | Rule |
|---|---|
| L001 | The environment hosts every named stack (`environments` in its `stack.yaml`); the error lists the stacks it does host |
| L002 | The app is a member of every named stack; the error lists the stack's members |
| L003 | Every command names its stacks with `--stack` or `--all-stacks`; an app with `--all-stacks` is in at least one hosted stack |

## 13. Open decisions

1. **Placeholders only where Muster reads them; values stay Helm's.** Output templates such as `"{release}-postgresql.{namespace}.svc.cluster.local"` use five fixed names, which Muster fills in for the wiring. Values are not filled in: a chart derives what it needs from `.Release`, `global.muster` and `global.muster.settings` in its helpers, and `--set` overrides a value for one run of an instance as Helm's does. The price: a chart Muster can't change reads only its own keys, so a fact several such charts need is written at each one's key. The alternative, providers written as code, breaks "no execution from config".
2. **Environment values and strict charts.** An environment's `values` go to every chart in it, so they are only `global:` (S008), which a chart with a strict `values.schema.json` still accepts.
3. **Helm calls reference repo files.** The values come from Muster, but the chart folder and any secrets file are paths, so `deploy` runs helm from the repository root, and a pipeline needs a checkout of the same revision. `helm package` output or an OCI chart reference would remove that, later.
4. **Comparing environments.** `diff stacks/customer-platform/qa.yaml stacks/customer-platform/prod.yaml` shows what is written differently; `muster compare --env qa --with prod --stack customer-platform` shows what Helm gets differently, with the chart's defaults, defaults, settings and wiring applied. Secrets stay out of it, since Muster never opens them.
5. **Repetition across stacks and environments.** A value that differs per environment and is shared by several apps, such as a connection string, is a setting: written once per environment, read by each chart from `global.muster.settings`. A value or member entry that is the same in every environment of a stack is a default in `stack.yaml`; the price is that `diff qa.yaml prod.yaml` shows what is written differently, and `muster compare` the whole. `validate` warns where either could replace repetition (M006, R005).
6. **No type files.** `types/<type>.yaml` was dropped to see whether it is needed. A type's contract is inferred from what its consumers map (section 4). Bring type files back if consumers disagree on output names in practice, or if a type needs optional outputs.
