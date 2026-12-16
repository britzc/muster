# Changelog

What changed in each release of Muster, newest first. What Muster does today is in [README.md](README.md), [CI.md](CI.md) and [CLI.md](CLI.md).

## v0.25.0 (2026-12-16)

**Breaking**

- **`muster-ci` and `muster ci` are gone: Muster makes no pipelines.** Muster's job is the Helm side, composing values and running helm and kubectl safely; a pipeline is a few shell lines that run its commands, written in the CI system's own terms. `muster ci` now exits 2 and points to [CI.md](CI.md), which has the commands a job runs, a release train and a branch's instance as plain GitLab jobs. A pipeline that ran `muster ci gitlab` runs those commands itself: copy the example's jobs.
- **One binary.** A release has `muster-<os>-<arch>` and `SHA256SUMS`, with no `muster-ci-*` and no `muster-bundle-*`; the CI image holds `muster` alone.
- **`muster version` reports the release only:** `muster v1.2.0`, and `{"version": …}` with `--json`. The JSON contract was muster-ci's, and went with it.

**Changed**

- **The hello example's pipeline is written by hand** ([examples/hello/.gitlab-ci.yml](examples/hello/.gitlab-ci.yml)): a `check` job and a job per environment, dev, qa and prod, each running [`ci/deploy.sh <env>`](examples/hello/ci/deploy.sh). The script deploys every stack the environment hosts, or with `ACTION` ships an app's build, promotes (deploying only what changed) or rolls an app back, committing through `ci/versions.sh` once the deploy passed. Run pipeline offers deploy, promote and rollback; uninstall and restart are run by hand. The end-to-end test runs the script environment by environment on minikube.

**Added**

- **Releases that need nothing of each other deploy at once.** `deploy --yes` starts each release as soon as the members it requires (`requires`) have deployed, instead of one after another in member order: with c and d requiring a, and e requiring a and b, a and b start together, c and d once a is done, and e once a and b are. `uninstall` and `rollback` go the other way, each release once what requires it is gone, and `restart` goes as `deploy`. Printed calls say what they wait for (`# after shop-db, shop-cache`), `--json` gives it as `needs`, and each line helm prints starts with its release. After a failure nothing more starts; what is running finishes, and Muster says what never started. Stacks still run one after another. Members that must go in order without requiring each other need a requirement now: member order only decides between releases that don't depend on each other. Muster warns of members that require each other in a loop (M007), and deploys those in member order.
- **A stack's secrets file for an environment, `stacks/<stack>/<env>.secrets.yaml`,** for secrets several charts read as Helm values, not only as a reference to a Kubernetes Secret. Every release Muster deploys in the stack and environment gets it, mocks and an ephemeral environment's instances too, as `-f secrets://…` after the values and before the app's own secrets file, whose value wins for a key both set. Muster warns of such a key (S010), read without decrypting since SOPS leaves keys readable. `validate` checks the file as it checks an app's: named for an environment the stack runs in, a map of Helm values, with SOPS metadata (S005, S006). `values --explain` lists each secrets file's keys in the order Helm gets them, and the file a key overrides. The hello example's stack has one per environment, with a session secret web's chart reads.
- **`validate --decrypt`** also decrypts every secrets file with `helm secrets decrypt`, as a deploy would, and checks it gives a map of Helm values (S009). It needs the keys, so it is for a pipeline that has them; without it, Muster still never decrypts.

## v0.24.0 (2026-12-10)

**Breaking**

- **Settings are under `global.muster.settings`, not `global.env`.** `global.env` is a common name, often a chart's own list of container environment variables, which Muster's map would have replaced. Everything Muster adds is now under `global.muster`: `env`, `stack`, `app` and `settings`. A chart reads `.Values.global.muster.settings.<name>`, and a setting is overridden with `--set global.muster.settings.<name>=<value>`. A chart's own `global.env` is untouched, and an environment's `values` may set it again; only `global.muster` is refused there (S008).

**Changed**

- **R007 warns only of a key beside the chart's own.** A `--set` key is suspect when the releases it goes to have the map that would hold it but not the key (`replicaCont` beside `replicaCount`). A key under a map the chart has no default for, such as `resources.limits.cpu`, no longer warns.
- **`compare` shows settings that differ;** it leaves out only `global.muster.env`, which differs between any two environments.

**Added**

- **`validate` warns of a setting no chart reads (R004)**: one whose name is in no template of the charts the environment's releases run. An environment with a chart in a registry, which Muster can't read, is skipped.
- **`globals` in `muster.yaml` names the block Muster gives every release** (default `muster`): `globals: platform` gives `global.platform.env`, `.stack`, `.app` and `.settings`, so charts needn't name a tool. Checked as a key (S002); S008, R002, R004, R005 and `compare` follow it.
- **Charts keep their own keys as their interface, with the block as a fallback.** The docs show the pattern, `.Values.database.connection | default (dig "muster" "settings" "dbconn" "" .Values.global)`, so a chart still works with plain `helm`. examples/cache's api chart has its own `environmentLabel` first and the `label` setting as the fallback; the end-to-end test renders it with plain `helm template`, and checks that its own key wins over the setting.
- **Docs:** `\:` escapes a colon in a `--set` key; CONCEPT says why an environment that stays changes only by a commit; R005 says a chart you don't change keeps a shared value at its own key.

## v0.23.0 (2026-12-10)

**Breaking**

- **Values are plain Helm: Muster no longer fills in setting references or placeholders in them.** `"{env.<name>}"`, `{env}`, `{stack}`, `{app}`, `{release}` and `{namespace}` in an app's, provider's, environment's or stack's values, or in a setting, are now an error (R002) that says where the chart finds the value instead: `.Values.global.env.<name>`, `.Values.global.muster.<env|stack|app>`, `.Release.Name` or `.Release.Namespace`. A chart derives what it needs in its helpers; a chart you don't change gets the value at its own key in `stacks/<stack>/<env>.yaml`. Placeholders stay in output templates and `namespace`, which Muster reads itself.
- **`--setting <name>=<value>` is now `--set [<app>:]<path>=<value>`**, Helm's `--set`, on `values`, `releases`, `deploy`, `compare` and `muster ci gitlab --namespace`. A setting is `--set global.env.<name>=<value>`.
- **R003 (an unquoted reference) and R004 (an unused setting) are gone**, with the references they checked.

**Added**

- **Every release gets `global.muster` and `global.env`.** `global.muster` names its environment, stack and app; `global.env` holds the environment's settings, with their types. Both are a layer after the app's values and before the environment's, so a stack can still change one for an app. An environment's `values` can't set either (S008). `values --explain` marks them `# muster` and `# environments/<env>.yaml › settings`, and `compare` leaves `global.muster` out.
- **`--set [<app>:]<path>=<value>` overrides any value of an instance for one run** (repeatable), in Helm's syntax: `a=1,b=2`, `\.` and `\,` escapes, `{a,b}` lists, and Helm's types (`true`, `false`, `null`, integers; `1.10` stays a string). A path in `global` goes to every release of the stack; any other names the app, `api:replicaCount=1`. It is a layer after the versions and before the secrets file, so `values --explain` marks it `# --set` and `compare` shows it. Refused for an image's tag (`--version` gives it), a value wiring fills in, a list index, or an app outside the stack (R006); a path no release has in its values or chart's defaults is a warning (R007). Only in an ephemeral environment (E005), and never recorded. A test checks each form against Helm's own `--set`.
- **examples/cache:** the api chart's `_helpers.tpl` names each instance from `global.env.label` and its namespace (`temp shop-mr-7`), and the end-to-end test overrides it with `--set`, by hand and in a generated pipeline.

## v0.22.0 (2026-12-09)

**Breaking**

- **`{env}`, `{stack}`, `{app}`, `{release}` and `{namespace}` in a value are filled in.** A value that held one of them as text, for a chart that reads it so, now gets the environment's, the stack's and so on; write it `{{namespace}}` to keep the text. Nothing else that looks like a placeholder is touched, Helm templates (`"{{ .Release.Name }}"`) included.

**Added**

- **Placeholders in values.** `{env}`, `{stack}`, `{app}`, `{release}` and `{namespace}` are filled in in the values people write (an app's or provider's `values.yaml`, an environment's `values`, a stack's `values.<app>` and `defaults`), and in settings, once the layers are merged: setting references first, then the placeholders in the result. So `dbname: "{stack}_{namespace}"` in `environments/temp.yaml` gives each branch's instance its own (`shop_shop-mr-7`), with no flag; in an environment that stays, `{namespace}` is its own. `{{namespace}}` gives the literal text, and a Helm template such as `"{{ .Release.Namespace }}"` passes through. See [Placeholders in values](SCHEMA.md#placeholders-in-values).
- **`--setting <name>=<value>` overrides a setting for one run of an instance** (repeatable), on `values`, `releases`, `deploy` and `compare`, and on `muster ci gitlab --namespace`, which passes it to the deploy job: for a value only the pipeline knows, such as a URL it made. It replaces the environment's value as soon as it is read, so every reference sees it, with its placeholders filled in. It names a setting the environment has (R006), so `validate` checks the files alone and a typo fails, and is a number or bool when it reads as one (`replicas=3`), else a string (`version="1.10"` quoted). Only in an ephemeral environment (E005); nothing records it, so `values` and `compare` take it again. `values --explain` names it: `← --setting apiurl`.
- **examples/cache:** each `temp` instance names itself after its namespace (`label: "temp {namespace}"`, as `global.environment`), and the end-to-end test overrides it with `--setting`, by hand and in a generated pipeline's deploy job.

**Fixed**

- **`muster compare` with an ephemeral environment.** `--namespace`, and `--version` and `--setting`, go to the side whose environment is ephemeral, so `compare --env temp --with qa --stack shop --namespace shop-mr-7` works instead of refusing the namespace for qa; and either side being ephemeral requires `--namespace`, instead of comparing hosts with an empty namespace (`shop-cache..svc.cluster.local`).

## v0.21.0 (2026-12-09)

**Breaking**

- **An environment's `values` hold only `global:` (S008).** They go to every chart in the environment, so anything else is one app's value, which goes in `stacks/<stack>/<env>.yaml`, or a value several apps need, which is a setting.

**Added**

- **`muster compare --env qa --with prod --stack <stack>`:** what each member has differently in two environments, how it runs and then every value Helm would get that differs, the chart's defaults included; `--json` for scripts.
- **`validate` warns of repetition:** a member entry or value the same in every environment file of a stack is a default (M006); strings alike at several places in each environment, and differing between environments, are a setting (R005).
- **Settings: a fact about an environment, written once.** `settings` in `environments/<env>.yaml` holds flat values, such as a connection string or a host, and any app's values refer to one as `"{env.<name>}"`, at whatever key its chart uses: `dbcon: "{env.dbconn}"` in one app, `connstring: "{env.dbconn}"` in another. A string that is only a reference takes the setting's type; one inside a longer string gives a string, and `{{env.x}}` is the literal text. References are filled in after the app, environment and stack layers are merged, so a stack that sets the key itself replaces the reference. `values --explain` names both the layer and the setting. `validate` checks setting names and types (R001), every reference in every environment that deploys it (R002) and references left unquoted (R003), and warns of a setting nothing refers to (R004). See [Setting references](SCHEMA.md#setting-references).
- **Stack defaults: what is the same in every environment, written once.** `defaults` in `stacks/<stack>/stack.yaml` holds member entries and values as if written in every `<env>.yaml`. An entry there replaces the default entry whole; values there merge over the default values. So each environment file holds only what differs, and a stack the same everywhere needs none. See [Stacks](SCHEMA.md#7-stacks-stacksstackstackyaml).

**Fixed**

- **An empty map or list in a values file (`resources: {}`) no longer breaks the values Helm gets.** Muster wrote it on its own line, which isn't YAML, so `helm` failed to read the document. A chart default of `{}` that a later layer fills in is written as a block.

## v0.20.0 (2026-12-03)

**Tested**

- **The end-to-end test on minikube covers V009:** a deploy of an instance skips a `--version` for an app of another stack and for a provider's chart, and runs what it ran; one for an image the app lacks is still V002; and `muster ci gitlab` leaves another stack's version out of the deploy job.

## v0.19.0 (2026-12-03)

**Breaking**

- **A branch instance is named by its namespace: `--namespace` replaces `--instance`.** An ephemeral environment has no `namespace` pattern any more: each command that acts on an instance names the namespace it runs in, which you assemble, such as `shop-mr-7`. `muster deploy --env temp --stack shop --instance mr-7` is now `muster deploy --env temp --stack shop --namespace shop-mr-7` (`-n`). `releases`, `values`, `deploy`, `uninstall`, `restart` and `rollback` require it in an ephemeral environment and refuse it elsewhere; it names one `--stack`. A teardown deletes that namespace, so Muster refuses one of Kubernetes' own (`default`, `kube-*`) and one where a stack of the repository runs in an environment that stays (E004). Since there is no pattern, a teardown without `--namespace` is refused instead of aimed at one. See [Branch environments](README.md#branch-environments).
- **Drop `namespace` from an ephemeral environment's file.** `validate` refuses one there (E002), and `{instance}` is no placeholder anywhere.
- **`muster ci gitlab --namespace <namespace> --stack <stack>`** replaces `--instance <name>`: a pipeline per stack of a branch, in GitLab environment `<env>/<namespace>`, with its own stop job, which deletes that namespace. A branch with several stacks runs a pipeline for each. The stack must be in one ephemeral environment, or `--env` names one. Stop the instances an older pipeline deployed by hand, or let `auto_stop_in` stop them: their stop jobs still hold their calls.
- **`releases --json` has no `instance`**; each member's `namespace` is the instance's.
- **Install `muster` and `muster-ci` from one release.** The JSON contract between them is 3.

**Changed**

- **A `--version` for an app the stack doesn't version is skipped, with warning V009, not refused.** So a caller can pass every build it has (`--version api=abc-123 --version web=abc-123`) to each stack's instance: each applies the ones for apps it runs as its own chart, as `muster ci gitlab` already did. One naming an image the app lacks (`api.nope=…`) is still V002.

## v0.18.0 (2026-11-25)

**Added**

- `muster ci gitlab --json`: the pipeline as JSON instead of YAML, from the same flags and checks: its stages, and each job's name, environment, target, stack, app, whether it is manual, what it needs, its timeout and its script. A pipeline's own checks read it instead of matching job names. See [Checking a pipeline](CI.md#checking-a-pipeline).
- **A bundle per platform in each release.** `muster-bundle-<os>-<arch>.tar.gz` holds `muster` and `muster-ci` (`.exe` on Windows), from one release, under the names `muster ci` looks for: one download and one checksum (in `SHA256SUMS`) installs both. The separate binaries are still there.
- CI.md: [One environment, or a chain up to one](CI.md#one-environment-or-a-chain-up-to-one): `--env` for one of several peer environments, `--to` for a chain.

**Changed**

- **`muster ci gitlab` exits 3 when there is no job.** A selection that is valid, and names only what the repository has, but has no job (a promote where no environment it covers has a `from`, an app that is disabled everywhere, no ephemeral environment for `--instance`) now prints no pipeline and exits 3 with the reason on stderr, instead of exiting 1. A parent pipeline can skip its child, or run a placeholder, on 3 alone, and still fail on 1 or 2. A promote with no `from` says so: `nothing to promote: no environment the selection covers takes its versions from another (from, in muster.yaml): dev`. The hello example's `plan` job turns exit 3 into a child of one job that says there is nothing to do.

## v0.17.0 (2026-11-24)

**Added**

- **A release train in the hello example.** A pipeline schedule on `main`, on the hour, with the inputs `action: promote` and `env: prod` and the variable `APPROVE_ENVIRONMENT=prod`, promotes prod from qa by itself, and changes prod only when something new passed qa. Only a schedule's pipeline honours `APPROVE_ENVIRONMENT`. See [A release train](CI.md#a-release-train).
- `muster ci gitlab --env <env>`: only that environment, such as the one a release train promotes into (`--to` is a chain up to one).
- `muster ci gitlab --approve <env>` with `--auto`: that manual environment's jobs start themselves too, in this pipeline only; naming it is the approval, as a schedule gives it. Every other pipeline still waits for a person there.

## v0.16.0 (2026-11-24)

**Added**

- **Release trains: a promote deploys only what it changed.** Every `--action promote` job runs `muster versions promote … --write --exit-unchanged` first; with nothing new to promote, the job ends there, passing, with no helm call (no new Helm revision, no hooks) and nothing committed. So a pipeline schedule can promote an environment on the hour, and it changes only when something new passed the environment before. See [A release train](CI.md#a-release-train).
- `muster versions promote --exit-unchanged`: exit 3 when the environment already holds the versions it would promote. `versions set` and `promote` no longer rewrite a file whose content would not change.

## v0.15.0 (2026-11-24)

**Breaking**

- **A pipeline's jobs follow where apps are defined in stacks.** `muster ci gitlab` has a job per stack (`--by stack`, the default) or per app in each stack (`--by app`): every job is one stack's, so none deploys outside it, and an app in several stacks has a job in each, moving on in each by itself. `--by app` used to give one job per app across every stack that has it (`--all-stacks`); it now gives what `--by cell` did, and `--by cell` is gone (it says to use `--by app`). `--stack` and `--app` can be given together. Jobs per app are named `<stack>/<app>` (`deploy hello/web in qa`), and their commits name the stack (`ship web=1.2.0 to dev (hello)`). The hello pipeline's `deploy` input offers `stack` or `app`.
- **Install `muster` and `muster-ci` v0.15.0 together.** The JSON contract between them is 2: each call in `deploy`, `uninstall`, `restart` and `rollback --json` names its `stack` and `app`. `muster-ci` refuses a `muster` of contract 1, and the other way round, with a message that says to install both from one release.

**Changed**

- Generating a pipeline makes a few `muster` calls per environment, not one per job: each environment's calls and members come in one `--json` call, and each job takes its own. The pipelines are the same as before; a large matrix generates in a fraction of the time.

## v0.14.0 (2026-11-24)

The same as v0.13.1: it carries v0.13's changes (above all `muster ci gitlab` and the second binary, `muster-ci`) under a new minor version. Upgrading from v0.12 or earlier, read v0.13.0's breaking changes.

## v0.13.1 (2026-11-24)

**Fixed**

- Release notes link to the files they name at the release's tag: a relative link such as `CI.md` led to a page that doesn't exist on the release page.

## v0.13.0 (2026-11-24)

**Breaking**

- **Pipelines are `muster ci gitlab`.** Pipeline generation moved out of `muster` into a second binary, `muster-ci`, which `muster ci` runs (beside `muster`, or on the `PATH`). `muster generate gitlab-ci` is gone, and says to use `muster ci gitlab`, which takes the same flags. Install both binaries, from one release; the CI image carries both. See [CI.md](CI.md).
- **A rollback is `versions set --confirm <env>`.** `versions rollback`, `rejected:` in versions files, and `--current` and `--accept` are gone. `muster versions set <app>=<older> --env <env> --stack <stack> --confirm <env> --write` takes a version back in one environment, past the chain; `muster ci gitlab --action rollback` gives the same as a job. A later promote copies what the environment before runs, so roll that one back too, or ship a fix through the chain. Delete any `rejected:` block from your versions files.
- **No bases for branch environments.** `bases:` in `muster.yaml` and `base:` on an environment are gone (and E005 with them). An ephemeral environment has its own files like any other, `environments/<env>.yaml` and `stacks/<stack>/<env>.yaml`, and each branch is an instance of it with `--instance`. Rename a base's files to the environment's name.
- **Stricter checks of where releases land**, so `muster validate` may now fail on a repository that passed before:
  - a release is unique per kube context, namespace and name across every environment (X006), so two environments on one cluster can no longer share a namespace and reach each other's releases: give them their own;
  - an ephemeral environment's namespace needs `{env}` as well as `{stack}` and `{instance}`;
  - a namespace, with its placeholders filled in, must be a valid Kubernetes namespace of at most 63 characters (S002).
- **An invalid tag in a pipeline is Muster's own error.** `muster ci gitlab --tag` and `--chart` are checked by `muster versions set`, so a bad one fails generating with V003 or V006 (exit 1) instead of a separate check (exit 2).

**Added**

- `muster version [--json]`: the release, and the contract of the JSON `muster-ci` reads. `muster-ci` refuses a `muster` whose contract is not its own; `muster ci version` shows both.
- `deploy`, `uninstall`, `restart` and `rollback --json`: the calls as data, each one's `argv` (or the reason it gets none) and a deploy's `values`, for a tool that writes them into a job. It runs nothing, so it refuses `--yes`.
- `muster list tiers [--json]`: the tiers in deploy order, a pipeline stage each. `list environments` gives `manual` too, in `--json` and `--get`.
- A values file that exists but can't be read is an error (S001), instead of a layer left out.
- Each release has `muster-ci-<os>-<arch>` beside `muster-<os>-<arch>`, both reporting the release as their version, all in `SHA256SUMS`.

**Docs**

- [CI.md](CI.md): `muster ci gitlab`, its pipelines, a branch's instance in GitLab, and the example's GitLab pipeline, apart from Muster itself.
- [CLI.md](CLI.md): every command and flag, as `--help` prints them, generated from the binaries.
- This changelog, from v0.1.0.

## v0.12.0 (2026-11-17)

- Branch environments take their versions from their own versions file, which only `versions set` changes; `deploy`, `values` and `releases` take `--version <app>[.<image>]=<tag>` to override one for that run, never written. An instance never runs a tag from a values file or a chart's default: a deploy missing a version fails. `generate gitlab-ci --instance --version` passes the overrides to its jobs.
- Branch environments could be built from a base (removed again since).

## v0.11.0 (2026-11-10)

- **Breaking:** a generated pipeline acts only with `--yes` written out; without it, its jobs print their calls, as every command does. `--yes false` is refused as a typo.
- Flags come from the command line only: never from environment variables or a config file, so `--yes`, `--write` and `--confirm` are always what was typed.
- Rollback jobs wait for a person only in manual environments.

## v0.10.0 (2026-11-10)

- `versions rollback`, recording the version it replaced as rejected (replaced since by `versions set --confirm`).
- `versions set` and `promote` say when they only print.
- A namespace belongs to one repository; a namespace shared with something else is a risk Muster can't see, and the docs say so.
- The hello pipeline gets each environment's kube context with `list environments --get context`, for a login step.

## v0.9.0 (2026-11-10)

- `list environments` gives each environment's tier and kube context; `--env <env> --get <field>` prints one value alone, for a pipeline step that needs it before Muster runs.

## v0.8.0 (2026-11-03)

- Pipeline generation knows no CI system: a pipeline is built once and written for GitLab by a writer of its own, so another CI system is another writer. Output unchanged.

## v0.7.0 (2026-11-02)

- Branch environments: `ephemeral: true` on a tier gives its environments an instance per branch, named with `--instance` and put in a namespace of its own. Uninstalling a whole stack from an instance tears it down: every release, protected ones too, then the namespace. `generate gitlab-ci --instance` gives a branch's deploy jobs and a stop job GitLab runs when the branch goes, without a checkout.
- [examples/cache](examples/cache): Postgres and Redis in the cluster in dev, qa and each branch's instance, RDS and ElastiCache in prod, and a Liquibase migration versioned as the api's second image.

## v0.6.0 (2026-10-29)

- **Breaking:** tiers in `muster.yaml` hold the release flow: the environments in deploy order, where each takes its changes from (`from`), `production` and `manual`. Environment files keep only what the environment is. A generated pipeline has a stage per tier; a tier named as a GitLab deployment tier sets `deployment_tier`.
- **Breaking:** a stack lists the environments it runs in (`environments` in `stack.yaml`); `stacks/<stack>/<env>.yaml` is optional and holds only what differs.
- `generate gitlab-ci --by cell`: a job per app in each stack.
- A `stack.yaml` that can't be read stops every command.

## v0.5.0 (2026-10-28)

- `generate gitlab-ci --app` is per app without `--by`; jobs get a timeout from their helm calls' timeouts, plus 10 minutes.

## v0.4.0 (2026-10-28)

- `generate gitlab-ci`: a stage per environment, `--stack`, and `--to <env>` to stop at an environment on the chain.

## v0.3.0 (2026-10-22)

- A promotion chain: environments in order, versions reaching one only by promotion from the one before.
- Ship and promote along the chain as a generated pipeline, each job committing its versions file once its deploy passed, through the pipeline's own script (`--commit`).

## v0.2.0 (2026-10-22)

- **Breaking:** the environment, stack and app are named with flags only (`--env`, `--stack`, `--app`), in any order.
- An optional release name prefix and suffix per environment.
- [MATRIX.md](MATRIX.md): matrix deployments as a continuous delivery principle.

## v0.1.0 (2026-10-22)

First release: apps defined once and bound per environment; stacks and their members in deploy order; values composed in layers, each key traceable to its file (`values --explain`); requirements wired to providers; `deploy`, `uninstall`, `restart` and `rollback`, which print their helm or kubectl calls and run them only with `--yes`; image versions per stack and environment, with the tags each environment takes; apps with several images (an init container, a sidecar), each versioned on its own; `disabled` with a reason; `list` with `--names` for pipelines; `generate gitlab-ci`, a GitLab child pipeline for a matrix, and the hello example's GitLab pipeline; SOPS secrets through helm-secrets; charts in an OCI registry or a chart repository; exit code 2 for a wrong command line and 1 for a refusal; [GUIDE.md](GUIDE.md) and [examples/basic](examples/basic); binaries for macOS, Linux and Windows.
