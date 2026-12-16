# Muster day to day

One page for working with a Muster repository. The commands use [examples/hello](examples/hello): an app `web` with `nginx` in front, in one stack `hello`, in `dev`, `qa` and `prod`. Every command prints; the ones that change a cluster run only with `--yes`. The details are in the [README](README.md).

## Three ideas

```
environment  →  one cluster (an AWS account and region) and its shared settings
  stack      →  usually one namespace; apps deployed together, each after what it requires
    app      →  one Helm release
```

| You change… | In |
|---|---|
| An app's values everywhere | `apps/<app>/values.yaml` |
| Everything about a stack in one environment: replicas, hosts, resources | `stacks/<stack>/<env>.yaml` |
| What is the same for a stack in every environment it runs in | `defaults` in `stacks/<stack>/stack.yaml` |
| What every release in an environment gets: ingress class, storage, pull policy | `environments/<env>.yaml` |
| A fact several apps in an environment need: a connection string, a host, a domain | `settings` in `environments/<env>.yaml`, written once; every release gets them as `global.muster.settings.<name>`, which your charts read. A chart you don't change gets the value at its own key in `stacks/<stack>/<env>.yaml` |
| A value that follows from the namespace, app or release: a database name, a hostname | The chart, from `.Release.Namespace`, `.Release.Name` and `.Values.global.muster` (`env`, `stack`, `app`), in a helper in `_helpers.tpl` ([SCHEMA](SCHEMA.md#what-muster-adds-to-the-values)) |
| A value only the pipeline knows, for one branch's instance | `--set [<app>:]<path>=<value>` on the deploy, as Helm's `--set`; never written to a file |
| A secret | `stacks/<stack>/<env>.<app>.secrets.yaml`, encrypted with SOPS; one every release of the stack in the environment reads, `stacks/<stack>/<env>.secrets.yaml` |
| Which version an environment runs | `stacks/<stack>/<env>.versions.yaml`, only with `muster versions` |
| The tiers, the order of environments, and where each takes versions from | `tiers` in `muster.yaml` |
| Where a stack runs | `environments` in `stacks/<stack>/stack.yaml` |

## Values, in one screen

Values are plain Helm. Muster merges the layers, later wins, and fills nothing in:

```
app values  →  global.muster (with settings)  →  environment values (global only)  →  stack defaults  →  stack in the environment
            →  wiring  →  versions  →  --set (an instance only)  →  secrets
```

| In every release | Is | Read it in a chart as |
|---|---|---|
| `global.muster.env`, `.stack`, `.app` | where the release is | `{{ dig "muster" "stack" "" .Values.global }}` |
| `global.muster.settings.<name>` | the environment's `settings`, with their types | `{{ .Values.database.connection \| default (dig "muster" "settings" "dbconn" "" .Values.global) }}` |
| (from Helm) | the release's name and namespace | `{{ .Release.Name }}`, `{{ .Release.Namespace }}` |

| `muster values --explain` marks a key | It came from |
|---|---|
| `# apps/api/values.yaml`, `# stacks/shop/qa.yaml › values.api` … | that file |
| `# muster` | `global.muster` |
| `# environments/qa.yaml › settings` | a setting |
| `# wiring: cache ← member cache …` | the member that meets the requirement |
| `# stacks/shop/qa.versions.yaml › versions.api.app`, `# --version …` | the versions file, or the command |
| `# --set` | the command, in an instance |
| `# charts/api/values.yaml (chart default)` | the chart; only with `--explain` |

`globals: platform` in `muster.yaml` renames the block to `global.platform`, to keep tool names out of your charts.

**Where logic goes:** anything derived (a database name from the namespace, a URL from a setting, a default when a setting is missing) is a helper in the chart's `templates/_helpers.tpl`. **Keep the chart's own keys as its interface** and read the block only as the fallback, as above, so the chart still works with plain `helm` and any other tool. A chart you don't change, such as a public Postgres chart, reads only its own keys: write the value at its key in `stacks/<stack>/<env>.yaml`, or once in the provider's `values.yaml`.

**From v0.22:** a `{env.<name>}` or placeholder left in a value or setting fails `validate` with R002, which says what replaces it:

| Was, in values | Now, in the chart |
|---|---|
| `"{env.dbconn}"` | `{{ .Values.global.muster.settings.dbconn }}`, or the literal at the key of a chart you don't change |
| `{namespace}`, `{release}` | `{{ .Release.Namespace }}`, `{{ .Release.Name }}` |
| `{env}`, `{stack}`, `{app}` | `{{ .Values.global.muster.env }}`, `.stack`, `.app` |
| `--setting dbname=x` | `--set global.muster.settings.dbname=x` |

## Static and ephemeral environments

An environment that **stays** (dev, qa, prod) has its namespace in its file, and everything it runs is in the repository. An **ephemeral** one (temp) has an instance per branch, each in the namespace the command names with `--namespace`; a deploy may override a version or a value for that run. Both resolve values the same way: the layers are merged into plain Helm values, and the charts do the rest. The examples use [examples/cache](examples/cache), stack `shop`, app `api`.

**Configure** a tier for each kind in `muster.yaml`, then an environment file each:

```yaml
# muster.yaml
tiers:
  - name: testing
    environments:
      qa: { from: dev }
  - name: review
    ephemeral: true                       # an instance per branch
    environments:
      temp: {}
```

```yaml
# environments/qa.yaml: stays
cluster: { context: qa-cluster }
namespace: "{stack}-{env}"                # shop-qa
settings:                                 # every release: global.muster.settings.*
  label: qa
  apiurl: https://api.qa.example.com
```

```yaml
# environments/temp.yaml: ephemeral, so no namespace
cluster: { context: review-cluster }
helm: { createNamespace: true }           # each instance's deploy creates its namespace
settings:
  label: temp
  apiurl: https://api.review.example.com  # the default; a deploy may override it
```

```yaml
{{/* charts/api/templates/_helpers.tpl: its own keys first, the settings as the fallback */}}
{{- define "api.dbName" -}}
{{ .Values.dbName | default (printf "%s_%s" (dig "muster" "stack" "api" .Values.global) (.Release.Namespace | replace "-" "_")) }}
{{- end -}}
{{- define "api.environment" -}}
{{ .Values.environmentLabel | default (dig "muster" "settings" "label" "" .Values.global) }} {{ .Release.Namespace }}
{{- end -}}
```

**Call** them: the same commands, plus `--namespace` for an instance.

| To… | Stays (qa) | Ephemeral (temp, the branch `mr-7`) |
|---|---|---|
| Check the files | `muster validate`, temp's included | |
| See the values | `muster values -e qa -s shop -a api` | `muster values -e temp -s shop -a api -n shop-mr-7` |
| Deploy | `muster deploy -e qa -s shop --yes` | `muster deploy -e temp -s shop -n shop-mr-7 --version api=<tag> --yes` |
| Compare | `muster compare -e qa --with prod -s shop` | `muster compare -e temp --with qa -s shop -n shop-mr-7` |
| Tear down | `muster uninstall -e qa -s shop --yes` (keeps databases) | `muster uninstall -e temp -s shop -n shop-mr-7 --yes` (deletes everything, then the namespace) |
| In CI | main's pipeline: a job per environment ([CI.md](CI.md)) | a branch's: `muster deploy -e temp -s shop -n shop-mr-$CI_MERGE_REQUEST_IID --version api=$CI_COMMIT_SHORT_SHA --yes` |

What `api` gets from the files above:

| Value | qa | temp, `-n shop-mr-7` |
|---|---|---|
| `global.muster.settings.label`, `global.muster.settings.apiurl` | `qa`, `https://api.qa.example.com` | `temp`, `https://api.review.example.com` |
| `global.muster.env`, `.stack`, `.app` | `qa`, `shop`, `api` | `temp`, `shop`, `api` |
| the chart's `api.dbName` | `shop_shop_qa` | `shop_shop_mr_7` |
| the chart's `api.environment` | `qa shop-qa` | `temp shop-mr-7` |

**Override a value with `--set [<app>:]<path>=<value>`**, only in an instance, for one run. It is Helm's `--set`, put over the merged values before the secrets file:

| | Stays (qa) | Ephemeral (temp) |
|---|---|---|
| Override | refused, E005: change the files and commit | `muster deploy -e temp -s shop -n shop-mr-7 --version api=<tag> --set global.muster.settings.apiurl=https://mr-7.preview.example.com --set api:replicaCount=1 --yes` |
| Whose | — | a path in `global` goes to every release; any other names the app, `api:…` (R006 without one) |
| Syntax and types | — | as Helm's: `a=1,b=2`, `\.` for a dot in a key, `\,` for a comma, `\:` for a colon in a key, `{a,b}` for a list; `3` is a number, `true` a bool, `null` deletes the chart's default, anything else a string (`1.10` included). No list index (`a[0]`) |
| What it can't change | — | an image's tag (`--version`) or a value wiring fills in, R006 |
| A key written wrong | — | warning R007 for a key beside the chart's own, such as `replicaCont`; Helm sets it all the same |
| In CI | — | the branch's deploy job passes it: `muster deploy … -n shop-mr-7 --set global.muster.settings.apiurl=$PREVIEW_URL --yes` |
| See it | — | `muster values … -n shop-mr-7 --set … --explain` marks it `# --set`; `compare` takes it too |

Nothing records an override: a later deploy, `values` or `compare` without it has the files' values. Keep what follows from the namespace in the chart, and pass only what comes from outside the repository, from one CI variable every job of the instance uses ([CI.md](CI.md#a-branchs-instance)). The details are in [SCHEMA.md](SCHEMA.md#what-muster-adds-to-the-values).

## Start small

[examples/basic](examples/basic) is all most repositories need: apps with their charts and values, a stack, its environments in order (qa promotes from dev), and image versions. Add the rest only when a stack needs it:

| When | Add | See |
|---|---|---|
| An app needs another's address or a database's connection | `requires` and `provides`, which wire themselves | [CONCEPT.md §4](CONCEPT.md#4-dependencies-members-providers-externals-and-mocks) |
| A database is Postgres in one environment and MSSQL in another | a provider | [SCHEMA.md §6](SCHEMA.md#6-providers-providersproviderprovideryaml), [examples/cache](examples/cache) (Redis, ElastiCache in prod) |
| Part of the stack runs outside the cluster (RDS, ElastiCache, EC2) | an `external` member | [CONCEPT.md §4](CONCEPT.md#4-dependencies-members-providers-externals-and-mocks), [examples/cache](examples/cache) |
| A test environment fakes an integration | a `mock` member | [CONCEPT.md](CONCEPT.md#members-and-their-modes) |
| A secret per environment | a SOPS file, the app's or the stack's | [README](README.md#secrets-sops) |
| A chart is published, not in the repository | `chart: oci://…` | [README](README.md#charts-in-a-registry) |
| A database migration (Liquibase, Flyway) with each deploy | a `pre-install,pre-upgrade` hook Job in the app's chart, its image under `images` | [README](README.md#database-migrations), [examples/cache](examples/cache) |
| A deployment per branch, torn down when the branch goes | an `ephemeral` tier, and `--namespace` | [README](README.md#branch-environments), [examples/cache](examples/cache) |

## Tasks

| To… | Run |
|---|---|
| Check the repository (CI does on every merge request) | `muster validate` |
| See what there is | `muster list environments`, `muster list apps --stack hello` |
| See what a stack deploys where | `muster releases --env qa --stack hello` |
| See the values a release gets, and where each came from | `muster values --app web --env qa --stack hello` (`--explain` adds the chart's defaults) |
| See what differs between two environments | `muster compare --env qa --with prod --stack hello` for what Helm gets, or `diff stacks/hello/qa.yaml stacks/hello/prod.yaml` for what is written |
| Give every app in an environment a fact | a `settings` entry in `environments/<env>.yaml`; each chart reads `.Values.global.muster.settings.<name>`, and `validate` warns of one no chart reads (R004) |
| Override a value in a branch's instance | `--set global.muster.settings.<name>=…` (every release) or `--set <app>:<path>=…` (one), on `deploy`, `values` and `compare` |
| See which versions run where | `muster versions --env prod --stack hello` |
| Ship a version | `muster versions set web=1.2.0 --env dev --stack hello --write`, `muster deploy --app web --env dev --stack hello --yes`, and commit once it passes. Only the first environment of the chain takes `set` |
| Ship an init container's or a sidecar's version | `muster versions set web.sidecar=1.37.0 --env dev --stack hello --write` (`web=…` alone sets web's image named `app`) |
| Pin an image by digest | `muster versions set web=1.2.0@sha256:… …` |
| Promote to the next environment | `muster versions promote --env qa --stack hello --write` (from dev, qa's `from` in `muster.yaml`), `muster deploy --env qa --stack hello --yes`, and commit once it passes; then the same for prod, from qa |
| Ship through CI | the example pipeline, triggered with `ACTION=ship APP=web TAG=1.2.0`: dev, then qa, then prod, each job running `ci/deploy.sh <env>` and committing once it passed ([CI.md](CI.md#the-example-pipeline)) |
| Put environments in order | `prod: { from: qa }` under its tier in `muster.yaml`: prod deploys after qa and takes versions only from it. `manual`, on the tier or the environment, says whether a person should start its deploys (default: the tier's `production`; `muster list environments --env prod --get manual`) |
| Deploy a stack, or one app | `muster deploy --env qa --stack hello --yes`, `muster deploy --app web --env qa --stack hello --yes`. Each release starts once the members it requires have deployed; those that need nothing of each other go at once, and printed calls say what they wait for (`# after hello-web`) |
| Make one app deploy after another | `requires` in the later one's `app.yaml`, met by the earlier one in the stack: the member list alone doesn't order deploys |
| Restart | `muster restart --app web --env qa --stack hello --yes` |
| Roll back | `muster versions set web=1.0.0 --env prod --stack hello --confirm prod --write`, deploy, commit; or a pipeline with `ACTION=rollback`. Roll the environment before back too, or the next promote brings the version back ([README](README.md#rolling-back)) |
| Roll back fast, in the cluster only | `muster rollback --app web --env prod --stack hello --yes`: helm's previous revision, until the next deploy brings the repository's version back |
| Share a secret among every release of a stack in an environment | `sops edit stacks/hello/qa.secrets.yaml`: each release gets it before its own `qa.<app>.secrets.yaml`, whose value wins; `validate` warns of a key in both (S010) |
| Check that every secrets file decrypts (needs the key) | `muster validate --decrypt` |
| Freeze an environment, a stack or an app | `disabled: true` and a `reason` in its file, committed ([README](README.md#disabling-an-environment-a-stack-or-an-app)) |
| Tear down | `muster uninstall --env qa --stack hello --yes` (`--confirm prod` for production; databases are never removed, except with a branch's instance) |
| Deploy a branch, and tear it down | `muster deploy --env temp --stack shop --namespace shop-pr-142 --version api=<tag> --set global.muster.settings.apiurl=<url> --yes` (`--version` overrides `stacks/shop/temp.versions.yaml` and `--set` a value, as Helm's, for that run only), then `muster uninstall --env temp --stack shop --namespace shop-pr-142 --yes`, which also deletes the namespace ([README](README.md#branch-environments)); in CI, the same two commands as a deploy job and a stop job ([CI.md](CI.md#a-branchs-instance)) |
| See an instance's values, or how it differs from qa | `muster values --app api --env temp --stack shop --namespace shop-pr-142 --explain` and `muster compare --env temp --with qa --stack shop --namespace shop-pr-142`, with the same `--version` and `--set` as its deploy |

Without `--yes`, `deploy`, `uninstall`, `restart` and `rollback` print the `helm` or `kubectl` calls they would make: run them that way first. `versions set`, `promote` and `rollback` only print the new file unless given `--write`.

## Adding things

| To add… | Create | Then |
|---|---|---|
| An app | `charts/<app>/` (or `chart: oci://…`), `apps/<app>/app.yaml`, `apps/<app>/values.yaml` | List it in a stack's `stack.yaml` |
| A stack | `stacks/<stack>/stack.yaml` with its members and the environments it runs in; `requires` orders their deploys | `stacks/<stack>/<env>.yaml` where something differs |
| An environment | `environments/<env>.yaml`: kube context, namespace, settings, `global` values | its name under `environments` in each stack it hosts (and `stacks/<stack>/<env>.yaml` where something differs), an entry under a tier in `muster.yaml` for its kind and where it sits in the chain, and its versions by `muster versions promote` (or `set`, if it is first) |
| An environment per branch | an environment as above, in a tier with `ephemeral: true`, with no namespace, `helm.createNamespace: true`, and no `from`; each branch is an instance of it, in the namespace `--namespace` names ([README](README.md#branch-environments)) | `muster validate` |

`muster validate` says what is missing. The example pipeline's jobs pick up new stacks and apps by themselves, since `ci/deploy.sh` asks `muster list`; a new environment needs its job in `.gitlab-ci.yml`, and an ephemeral one a branch's deploy and stop jobs ([CI.md](CI.md#a-branchs-instance)).

## When a command fails

Exit code 2: the command line is wrong (a flag, or a name the repository doesn't have); the message says what exists. Exit code 1: the repository refuses or has a problem (a rule code such as `V004` or `D001`, listed in [SCHEMA.md §12](SCHEMA.md#12-validation)), or helm or kubectl failed.

A deploy that fails starts nothing more: the releases already running finish, and Muster names those that never started (`muster: not started, after the failure: …`). Each line helm printed starts with its release, so the failing one is easy to find. Fix the cause and run the same command again; what deployed already deploys again with no change.

Warnings don't fail a command, but say something is likely wrong: a member listed before one it requires (M005) or members that require each other in a loop (M007); a key in both a stack's and an app's secrets file (S010); a setting no chart reads (R004).
