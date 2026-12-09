# Muster day to day

One page for working with a Muster repository. The commands use [examples/hello](examples/hello): an app `web` with `nginx` in front, in one stack `hello`, in `dev`, `qa` and `prod`. Every command prints; the ones that change a cluster run only with `--yes`. The details are in the [README](README.md).

## Three ideas

```
environment  →  one cluster (an AWS account and region) and its shared settings
  stack      →  usually one namespace; apps deployed together, in order
    app      →  one Helm release
```

| You change… | In |
|---|---|
| An app's values everywhere | `apps/<app>/values.yaml` |
| Everything about a stack in one environment: replicas, hosts, resources | `stacks/<stack>/<env>.yaml` |
| What is the same for a stack in every environment it runs in | `defaults` in `stacks/<stack>/stack.yaml` |
| What every release in an environment gets: ingress class, storage, pull policy | `environments/<env>.yaml` |
| A fact several apps in an environment need: a connection string, a host, a domain | `settings` in `environments/<env>.yaml`, written once; each app's values refer to it as `"{env.<name>}"` at their own key |
| A value that differs per namespace, app or release: a database name, a hostname | `{namespace}`, `{app}`, `{release}`, `{stack}` or `{env}` in a setting or any value, filled in from the selection: `dbname: "{stack}_{namespace}"` ([SCHEMA](SCHEMA.md#placeholders-in-values)) |
| A value only the pipeline knows, for one branch's instance | `--setting <name>=<value>` on the deploy, over a setting `environments/<env>.yaml` must also have; never written to a file |
| Which version an environment runs | `stacks/<stack>/<env>.versions.yaml`, only with `muster versions` |
| The tiers, the order of environments, and where each takes versions from | `tiers` in `muster.yaml` |
| Where a stack runs | `environments` in `stacks/<stack>/stack.yaml` |

## Static and ephemeral environments

An environment that **stays** (dev, qa, prod) has its namespace in its file, and everything it runs is in the repository. An **ephemeral** one (temp) has an instance per branch, each in the namespace the command names with `--namespace`; a deploy may override a version or a setting for that run. Both resolve values the same way. The examples use [examples/cache](examples/cache), stack `shop`, app `api`.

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
settings:
  dbname: "{stack}_{env}"                 # shop_qa
  apiurl: https://api.qa.example.com
values:
  global: { environment: qa }
```

```yaml
# environments/temp.yaml: ephemeral, so no namespace
cluster: { context: review-cluster }
helm: { createNamespace: true }           # each instance's deploy creates its namespace
settings:
  label: "temp {namespace}"               # temp shop-mr-7
  dbname: "{stack}_{namespace}"           # shop_shop-mr-7: a database per instance, with no flag
  apiurl: https://api.review.example.com  # the default; a deploy may override it
values:
  global: { environment: "{env.label}" }
```

```yaml
# apps/api/values.yaml: one file for every environment
dbName: "{env.dbname}"
apiUrl: "{env.apiurl}"
ingressHost: "{app}.{namespace}.example.com"
```

**Call** them: the same commands, plus `--namespace` for an instance.

| To… | Stays (qa) | Ephemeral (temp, the branch `mr-7`) |
|---|---|---|
| Check the files | `muster validate`: every setting a value refers to must be in each environment's file, temp's included | |
| See the values | `muster values -e qa -s shop -a api` | `muster values -e temp -s shop -a api -n shop-mr-7` |
| Deploy | `muster deploy -e qa -s shop --yes` | `muster deploy -e temp -s shop -n shop-mr-7 --version api=<tag> --yes` |
| Compare | `muster compare -e qa --with prod -s shop` | `muster compare -e temp --with qa -s shop -n shop-mr-7` |
| Tear down | `muster uninstall -e qa -s shop --yes` (keeps databases) | `muster uninstall -e temp -s shop -n shop-mr-7 --yes` (deletes everything, then the namespace) |
| In CI | main's pipeline: `muster ci gitlab --yes …` | a branch's: `muster ci gitlab --yes --stack shop --namespace shop-mr-7 --version api=$CI_COMMIT_SHORT_SHA` |

What `api` gets from the files above:

| Value | qa | temp, `-n shop-mr-7` |
|---|---|---|
| `global.environment` | `qa` | `temp shop-mr-7` |
| `dbName` | `shop_qa` | `shop_shop-mr-7` |
| `apiUrl` | `https://api.qa.example.com` | `https://api.review.example.com` |
| `ingressHost` | `api.shop-qa.example.com` | `api.shop-mr-7.example.com` |

**Override a setting with `--setting <name>=<value>`**, only in an instance, for one run. It replaces the file's value as soon as it is read, and every value that refers to the setting gets the new one:

| | Stays (qa) | Ephemeral (temp) |
|---|---|---|
| Override | refused, E005: change `environments/qa.yaml` and commit | `muster deploy -e temp -s shop -n shop-mr-7 --version api=<tag> --setting apiurl=https://mr-7.preview.example.com --setting dbname=legacy --yes` gives `apiUrl: https://mr-7.preview.example.com` and `dbName: legacy` |
| Placeholders in an override | — | filled in: `--setting dbname={stack}_x_{namespace}` gives `shop_x_shop-mr-7` |
| Types | — | `--setting replicas=3` is a number, `tls=true` a bool, anything else a string; `version="1.10"` keeps a string |
| A name the file lacks | — | refused, R006: `environment temp has no setting "apiur"`; a setting needs a value in the file first |
| In CI | — | `muster ci gitlab --yes --stack shop --namespace shop-mr-7 --version api=… --setting apiurl=$PREVIEW_URL` passes it to the deploy job |
| See it | — | `muster values … -n shop-mr-7 --setting apiurl=… --explain` shows `apiUrl: https://mr-7.preview.example.com  # apps/api/values.yaml ← --setting apiurl`; `compare` takes it too |

Nothing records an override: a later deploy, `values` or `compare` without it has the file's value. Keep what follows from the namespace in a setting with a placeholder, and pass only what comes from outside the repository, from one CI variable every job of the instance uses ([CI.md](CI.md#a-branchs-instance)). The details are in [SCHEMA.md](SCHEMA.md#placeholders-in-values).

## Start small

[examples/basic](examples/basic) is all most repositories need: apps with their charts and values, a stack, its environments in order (qa promotes from dev), and image versions. Add the rest only when a stack needs it:

| When | Add | See |
|---|---|---|
| An app needs another's address or a database's connection | `requires` and `provides`, which wire themselves | [CONCEPT.md §4](CONCEPT.md#4-dependencies-members-providers-externals-and-mocks) |
| A database is Postgres in one environment and MSSQL in another | a provider | [SCHEMA.md §6](SCHEMA.md#6-providers-providersproviderprovideryaml), [examples/cache](examples/cache) (Redis, ElastiCache in prod) |
| Part of the stack runs outside the cluster (RDS, ElastiCache, EC2) | an `external` member | [CONCEPT.md §4](CONCEPT.md#4-dependencies-members-providers-externals-and-mocks), [examples/cache](examples/cache) |
| A test environment fakes an integration | a `mock` member | [CONCEPT.md](CONCEPT.md#members-and-their-modes) |
| A secret per environment | a SOPS file | [README](README.md#secrets-sops) |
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
| See what differs between two environments | `muster compare --env qa --with prod --stack hello` |
| Compare two environments | `muster compare --env qa --with prod --stack hello`, or `diff stacks/hello/qa.yaml stacks/hello/prod.yaml` for what is written |
| See which versions run where | `muster versions --env prod --stack hello` |
| Ship a version | `muster versions set web=1.2.0 --env dev --stack hello --write`, `muster deploy --app web --env dev --stack hello --yes`, and commit once it passes. Only the first environment of the chain takes `set` |
| Ship an init container's or a sidecar's version | `muster versions set web.sidecar=1.37.0 --env dev --stack hello --write` (`web=…` alone sets web's image named `app`) |
| Pin an image by digest | `muster versions set web=1.2.0@sha256:… …` |
| Promote to the next environment | `muster versions promote --env qa --stack hello --write` (from dev, qa's `from` in `muster.yaml`), `muster deploy --env qa --stack hello --yes`, and commit once it passes; then the same for prod, from qa |
| Ship through CI | `muster ci gitlab --yes --app web --tag 1.2.0 --auto --commit ci/versions.sh` writes the pipeline: dev, then qa, then prod, each committing once it passed. `--to dev` stops in dev; a later `--action promote` takes it on |
| Put environments in order | `prod: { from: qa }` under its tier in `muster.yaml`: prod deploys after qa and takes versions only from it. `manual`, on the tier or the environment, says whether a person starts its jobs (default: the tier's `production`) |
| Deploy a stack, or one app | `muster deploy --env qa --stack hello --yes`, `muster deploy --app web --env qa --stack hello --yes` |
| Restart | `muster restart --app web --env qa --stack hello --yes` |
| Roll back | `muster versions set web=1.0.0 --env prod --stack hello --confirm prod --write`, deploy, commit; or a pipeline with `ACTION=rollback`. Roll the environment before back too, or the next promote brings the version back ([README](README.md#rolling-back)) |
| Roll back fast, in the cluster only | `muster rollback --app web --env prod --stack hello --yes`: helm's previous revision, until the next deploy brings the repository's version back |
| Freeze an environment, a stack or an app | `disabled: true` and a `reason` in its file, committed ([README](README.md#disabling-an-environment-a-stack-or-an-app)) |
| Tear down | `muster uninstall --env qa --stack hello --yes` (`--confirm prod` for production; databases are never removed, except with a branch's instance) |
| Deploy a branch, and tear it down | `muster deploy --env temp --stack shop --namespace shop-pr-142 --version api=<tag> --setting apiurl=<url> --yes` (`--version` overrides `stacks/shop/temp.versions.yaml` and `--setting` a setting of `environments/temp.yaml`, for that run only), then `muster uninstall --env temp --stack shop --namespace shop-pr-142 --yes`, which also deletes the namespace ([README](README.md#branch-environments)); in CI, `muster ci gitlab --stack shop --namespace shop-pr-142 --version … --setting … --auto` |
| See an instance's values, or how it differs from qa | `muster values --app api --env temp --stack shop --namespace shop-pr-142 --explain` and `muster compare --env temp --with qa --stack shop --namespace shop-pr-142`, with the same `--version` and `--setting` as its deploy |

Without `--yes`, `deploy`, `uninstall`, `restart` and `rollback` print the `helm` or `kubectl` calls they would make: run them that way first. The same holds for a generated pipeline: its jobs only print unless it was generated with `--yes`, and `versions set`, `promote` and `rollback` only print the new file unless given `--write`.

## Adding things

| To add… | Create | Then |
|---|---|---|
| An app | `charts/<app>/` (or `chart: oci://…`), `apps/<app>/app.yaml`, `apps/<app>/values.yaml` | List it in a stack's `stack.yaml` |
| A stack | `stacks/<stack>/stack.yaml` with its members in deploy order, and the environments it runs in | `stacks/<stack>/<env>.yaml` where something differs |
| An environment | `environments/<env>.yaml`: kube context, namespace, values | its name under `environments` in each stack it hosts (and `stacks/<stack>/<env>.yaml` where something differs), an entry under a tier in `muster.yaml` for its kind and where it sits in the chain, and its versions by `muster versions promote` (or `set`, if it is first) |
| An environment per branch | an environment as above, in a tier with `ephemeral: true`, with no namespace, `helm.createNamespace: true`, and no `from`; each branch is an instance of it, in the namespace `--namespace` names ([README](README.md#branch-environments)) | `muster validate` |

`muster validate` says what is missing. The GitLab pipeline picks up new environments, stacks and apps by itself ([CI.md](CI.md#the-example-pipeline)); an ephemeral environment only in a pipeline generated with `--namespace` ([README](README.md#branch-environments)).

## When a command fails

Exit code 2: the command line is wrong (a flag, or a name the repository doesn't have); the message says what exists. Exit code 1: the repository refuses or has a problem (a rule code such as `V004` or `D001`, listed in [SCHEMA.md §12](SCHEMA.md#12-validation)), or helm or kubectl failed.
