# Command reference

Every command and flag of `muster`, as `--help` prints them. It is generated from the binary's own help, so it always matches the binary of the same release.

How the commands fit together is in [README.md](README.md), running them in a pipeline in [CI.md](CI.md); the day-to-day tasks are in [GUIDE.md](GUIDE.md).

## muster

<!-- generated: muster -->
### `muster`

```text
muster: define apps once, bind them per environment, and get what Helm needs.

Every command reads the repository and prints. deploy, uninstall, restart and
rollback print the helm or kubectl calls they would make, and run them only
with --yes.

Every command that selects releases takes the same form, in any order:
  muster <command> --env <env> --stack <stack> [--app <app>]
--stack can be repeated, or replaced by --all-stacks for every stack <env> hosts.
Without --app, every member of the stack. In an ephemeral environment, which has
an instance per branch, --namespace <namespace> names the instance: the
namespace it runs in, which you assemble, such as shop-<branch>. Short forms:
-e, -s, -a and -n.

Exit codes: 2 when the command line is wrong (an unknown command or flag, a
missing, conflicting or malformed one, or a name the repository doesn't have);
1 when the repository has a problem or refuses the change, or helm or kubectl
failed; 3 when versions promote --exit-unchanged has nothing new to promote.

Usage:
  muster [command]

Available Commands:
  compare     What a stack has differently in two environments
  deploy      Deploy the releases with helm, each after the members it requires
  list        The environments, stacks or apps, and whether each is disabled
  releases    The releases, in deploy order, with their parameters
  restart     Restart the releases' workloads with kubectl, each after the members it requires
  rollback    Roll the releases back with helm, each before the members it requires
  uninstall   Remove the releases with helm, each before the members it requires
  validate    Check every file, and every stack in every environment that hosts it
  values      The values one release gets, as Helm reads them
  version     The release of this muster
  versions    Each release's images, the version each gets, and where it comes from

Flags:
      --repo string   repository, or any folder inside it (default ".")

Use "muster [command] --help" for more information about a command.
```

### `muster compare`

```text
What a stack has differently in two environments: each member's mode, chart,
provider and whether it is disabled, then every value Helm would see that
differs, the chart's defaults included, one key per line. A key one
environment doesn't set shows (not set). Values only: secrets, which Muster
never opens, are left out. Nothing printed means no difference. --json gives
stack, app, key, a, b and what (member or value). When either environment is
ephemeral, --namespace names its instance, and only that side takes it, with
any --version and --set.

Usage:
  muster compare --env <env> --with <env> --stack <stack> [flags]

Examples:
  muster compare --env qa --with prod --stack customer-platform
  muster compare --env qa --with prod --stack customer-platform --app payments
  muster compare --env temp --with qa --stack shop --namespace shop-mr-7

Flags:
      --all-stacks            every stack the environment hosts
  -a, --app string            the app; without one, every member
  -e, --env string            the environment
      --json                  print the differences as JSON
  -n, --namespace string      in an ephemeral environment, with one --stack: the namespace of the instance, such as shop-<branch>, which its teardown deletes
      --set stringArray       in an instance of an ephemeral environment: [<app>:]<path>=<value> over its values, as Helm's --set, for this run only; a path in global goes to every release, global.muster.settings.<name> is a setting (repeatable)
  -s, --stack stringArray     a stack the environment hosts (repeatable)
      --version stringArray   in an instance of an ephemeral environment: <app>[.<image>]=<tag>[@<digest>] over its versions file, for this run only (repeatable)
      --with string           the environment to compare --env with

Global Flags:
      --repo string   repository, or any folder inside it (default ".")
```

### `muster deploy`

```text
Prints the helm calls, one per release, and runs them only with --yes,
from the repository root. Each release starts as soon as the members it
requires (requires, in app.yaml) have deployed, so releases that need nothing
of each other deploy at once; a printed call that waits says after what
(# after …). One stack runs after another. After a call fails, nothing more
starts: what is running finishes, and muster says what never started. A
deploy passes each release's values to helm on stdin, and each line helm
prints starts with its release.

External members, and every release in a gitops environment, get no call,
only a "# skip" line with the reason.

Usage:
  muster deploy --env <env> --stack <stack> [-a <app>] [flags]

Examples:
  muster deploy --env qa --stack customer-platform         # print the helm calls
  muster deploy --env qa --stack customer-platform --yes   # run them
  muster deploy --app payments --env qa --all-stacks --yes # one app, in every stack that has it

Flags:
      --all-stacks            every stack the environment hosts
  -a, --app string            the app; without one, every member
  -e, --env string            the environment
      --json                  the calls as a JSON array, each with its argv (or why it gets none), the releases it waits for (needs) and, for a deploy, the values helm reads on stdin; runs nothing
  -n, --namespace string      in an ephemeral environment, with one --stack: the namespace of the instance, such as shop-<branch>, which its teardown deletes
      --set stringArray       in an instance of an ephemeral environment: [<app>:]<path>=<value> over its values, as Helm's --set, for this run only; a path in global goes to every release, global.muster.settings.<name> is a setting (repeatable)
  -s, --stack stringArray     a stack the environment hosts (repeatable)
      --version stringArray   in an instance of an ephemeral environment: <app>[.<image>]=<tag>[@<digest>] over its versions file, for this run only (repeatable)
      --yes                   run the calls instead of printing them

Global Flags:
      --repo string   repository, or any folder inside it (default ".")
```

### `muster list`

```text
The environments, stacks or apps, and whether each is disabled: to know what to
select, and to build pipeline choices from.

A table says for each whether it is disabled, and why: its environment, its
stack in an environment or its member entry says disabled: true. --names
prints only the ones not disabled, one per line, for scripts and pipelines, so
they never offer what is disabled. --json gives name, disabled and reason.

For environments, the table and --json also give each one's tier and kube
context (cluster.context in its environment file), and --json its from,
production, ephemeral, manual and gitops. --get prints one of these for the
environment --env names, alone on a line, for a pipeline step that needs it
before Muster runs, such as kubectl or a cloud CLI writing the kubeconfig. It
fails when the environment has no value for it, so a script never runs kubectl
with an empty context.

Environments come in deploy order: each after the environment it promotes
from (its from in muster.yaml), and otherwise tier by tier, then
by name. Apps of one stack come in its member order.

The filters narrow to where an environment hosts a stack with the app: --env for
an environment, --stack for a stack, --app for an app, --mode for the
app's mode there (helm, mock or external), and --versioned for where it takes
versions (its own chart, with images named in app.yaml or the chart in a
registry). For environments, --production
gives only those whose tier has production: true, and --production=false the
others; --ephemeral those whose tier has ephemeral: true, which take an
instance per branch, and --ephemeral=false the others. A name is
disabled only when it is disabled in every place the filters select.

Usage:
  muster list environments|stacks|apps [flags]
  muster list [command]

Examples:
  muster list environments                          # each, and whether and why it is disabled
  muster list environments --names                  # the ones not disabled, for a pipeline
  muster list environments --ephemeral=false --names # those without instances
  muster list environments --env prod --get context  # prod's kube context, alone
  muster list stacks --app web --env qa             # the stacks in qa that have web
  muster list apps --stack hello                    # its members, in deploy order
  muster list apps --env qa --mode helm,mock --json # what deploying in qa installs
  muster list stacks --app web --env qa --versioned # where versions set web=… works in qa

Available Commands:
  apps         The apps, and whether each is disabled
  environments The environments, and whether each is disabled
  stacks       The stacks, and whether each is disabled
  tiers        The tiers, in deploy order

Global Flags:
      --repo string   repository, or any folder inside it (default ".")

Use "muster list [command] --help" for more information about a command.
```

### `muster list apps`

```text
The apps, and whether each is disabled

Usage:
  muster list apps [-e <env>] [-s <stack>] [--mode <mode>] [--versioned] [flags]

Flags:
  -e, --env string          only what this environment hosts
      --json                a JSON array of name, disabled and reason
      --mode strings        only where the app is in this mode: helm, mock or external (repeatable, or comma-separated)
      --names               only the names of the ones not disabled, one per line, for scripts
  -s, --stack stringArray   only in this stack (repeatable)
      --versioned           only where the app runs its own chart and names images or has its chart in a registry: where versions set can change its versions

Global Flags:
      --repo string   repository, or any folder inside it (default ".")
```

### `muster list environments`

```text
The environments, and whether each is disabled

Usage:
  muster list environments [-e <env>] [-a <app>] [-s <stack>] [--mode <mode>] [--versioned] [--production] [--ephemeral] [--get <field>] [flags]

Flags:
  -a, --app string          only where this app is
  -e, --env string          only this environment
      --ephemeral           only ephemeral environments; --ephemeral=false for only the others
      --get string          with --env, print only this of it: context, ephemeral, from, gitops, manual, production, tier
      --json                a JSON array of name, disabled, reason, tier, from, production, ephemeral, manual, gitops and context
      --mode strings        only where the app is in this mode: helm, mock or external (repeatable, or comma-separated)
      --names               only the names of the ones not disabled, one per line, for scripts
      --production          only production environments; --production=false for only the others
  -s, --stack stringArray   only in this stack (repeatable)
      --versioned           only where the app runs its own chart and names images or has its chart in a registry: where versions set can change its versions

Global Flags:
      --repo string   repository, or any folder inside it (default ".")
```

### `muster list stacks`

```text
The stacks, and whether each is disabled

Usage:
  muster list stacks [-a <app>] [-e <env>] [--mode <mode>] [--versioned] [flags]

Flags:
  -a, --app string     only where this app is
  -e, --env string     only what this environment hosts
      --json           a JSON array of name, disabled and reason
      --mode strings   only where the app is in this mode: helm, mock or external (repeatable, or comma-separated)
      --names          only the names of the ones not disabled, one per line, for scripts
      --versioned      only where the app runs its own chart and names images or has its chart in a registry: where versions set can change its versions

Global Flags:
      --repo string   repository, or any folder inside it (default ".")
```

### `muster list tiers`

```text
The tiers muster.yaml lists, in its order, which is deploy order: a
pipeline deploys one tier after another. --json gives each one's name,
production and ephemeral.

Usage:
  muster list tiers [flags]

Flags:
      --json   a JSON array of name, production and ephemeral

Global Flags:
      --repo string   repository, or any folder inside it (default ".")
```

### `muster releases`

```text
The releases, in deploy order, with everything needed to act on them.
External members are included, marked by their mode. --json gives one object
per release, for scripts and pipelines.

Usage:
  muster releases --env <env> --stack <stack> [-a <app>] [flags]

Examples:
  muster releases --env qa --stack customer-platform
  muster releases --app payments --env qa --all-stacks --json

Flags:
      --all-stacks            every stack the environment hosts
  -a, --app string            the app; without one, every member
  -e, --env string            the environment
      --json                  JSON instead of a table
  -n, --namespace string      in an ephemeral environment, with one --stack: the namespace of the instance, such as shop-<branch>, which its teardown deletes
      --set stringArray       in an instance of an ephemeral environment: [<app>:]<path>=<value> over its values, as Helm's --set, for this run only; a path in global goes to every release, global.muster.settings.<name> is a setting (repeatable)
  -s, --stack stringArray     a stack the environment hosts (repeatable)
      --version stringArray   in an instance of an ephemeral environment: <app>[.<image>]=<tag>[@<digest>] over its versions file, for this run only (repeatable)

Global Flags:
      --repo string   repository, or any folder inside it (default ".")
```

### `muster restart`

```text
Prints a kubectl rollout restart per release, for its deployments,
statefulsets and daemonsets with the label app.kubernetes.io/instance=<release>,
and runs them only with --yes, in the order deploy runs, stopping at the first
that fails. In an
environment with helm.wait, each restart is followed by a kubectl rollout
status that waits up to helm.timeout.

External members, disabled ones, and every release in a gitops environment,
get no call, only a "# skip" line with the reason. A workload without the
label is not restarted, and kubectl reports "No resources found".

Usage:
  muster restart --env <env> --stack <stack> [-a <app>] [flags]

Examples:
  muster restart --app web --env qa --stack hello --yes # one app
  muster restart --env qa --stack hello --yes           # every member

Flags:
      --all-stacks          every stack the environment hosts
  -a, --app string          the app; without one, every member
  -e, --env string          the environment
      --json                the calls as a JSON array, each with its argv (or why it gets none), the releases it waits for (needs) and, for a deploy, the values helm reads on stdin; runs nothing
  -n, --namespace string    in an ephemeral environment, with one --stack: the namespace of the instance, such as shop-<branch>, which its teardown deletes
  -s, --stack stringArray   a stack the environment hosts (repeatable)
      --yes                 run the calls instead of printing them

Global Flags:
      --repo string   repository, or any folder inside it (default ".")
```

### `muster rollback`

```text
Prints a helm rollback per release, and runs them only with --yes, in the
order uninstall runs, stopping at the first that fails. Without --to, each release
goes back to its previous revision; --to <revision> names one, for a single
release ('helm history <release>' lists them).

A rollback changes the cluster only: the repository still records what was
rolled back, so the next deploy brings it back. It's for a person in a hurry.
The rollback that lasts is in the repository: 'muster versions set
<app>=<version> --env <env> --stack <stack> --confirm <env> --write', committed
and deployed.

External members, and every release in a gitops environment, get no call,
only a "# skip" line with the reason.

Usage:
  muster rollback --env <env> --stack <stack> [-a <app>] [flags]

Examples:
  muster rollback --app web --env prod --stack hello --yes        # web, to its previous revision
  muster rollback --app web --env prod --stack hello --to 3 --yes # web, to revision 3
  muster rollback --env qa --stack hello --yes                    # every member, dependents first

Flags:
      --all-stacks          every stack the environment hosts
  -a, --app string          the app; without one, every member
  -e, --env string          the environment
      --json                the calls as a JSON array, each with its argv (or why it gets none), the releases it waits for (needs) and, for a deploy, the values helm reads on stdin; runs nothing
  -n, --namespace string    in an ephemeral environment, with one --stack: the namespace of the instance, such as shop-<branch>, which its teardown deletes
  -s, --stack stringArray   a stack the environment hosts (repeatable)
      --to string           the revision to go back to, for a single release (default: the previous one)
      --yes                 run the calls instead of printing them

Global Flags:
      --repo string   repository, or any folder inside it (default ".")
```

### `muster uninstall`

```text
Prints the helm calls, one per release, and runs them only with --yes:
the other way round from deploy, each release once the members that require
it are gone, those that need nothing of each other at once, stopping at the
first that fails. An uninstall from a
production environment also needs --confirm <env>.

External members, and every release in a gitops environment, get no call,
only a "# skip" line with the reason. A protected release never gets an
uninstall, and there is no flag to change that, except in a teardown.

A teardown is an uninstall of a whole stack in an instance of an ephemeral
environment (--namespace): it removes every release, protected ones too, then
deletes the instance's namespace with kubectl, unless a member is disabled.

Usage:
  muster uninstall --env <env> --stack <stack> [-a <app>] [flags]

Examples:
  muster uninstall --env qa --stack customer-platform --yes
  muster uninstall --env prod --stack customer-platform --yes --confirm prod
  muster uninstall --env temp --stack shop --namespace shop-pr-142 --yes # tear down a branch's instance

Flags:
      --all-stacks          every stack the environment hosts
  -a, --app string          the app; without one, every member
      --confirm string      the production environment being changed (required to uninstall from one)
  -e, --env string          the environment
      --json                the calls as a JSON array, each with its argv (or why it gets none), the releases it waits for (needs) and, for a deploy, the values helm reads on stdin; runs nothing
  -n, --namespace string    in an ephemeral environment, with one --stack: the namespace of the instance, such as shop-<branch>, which its teardown deletes
  -s, --stack stringArray   a stack the environment hosts (repeatable)
      --yes                 run the calls instead of printing them

Global Flags:
      --repo string   repository, or any folder inside it (default ".")
```

### `muster validate`

```text
Check every file, and every stack in every environment that hosts it.

Secrets files are checked without decrypting them: each is a map of Helm
values with SOPS metadata. --decrypt also decrypts every one with helm-secrets
(helm secrets decrypt), which needs the keys, as a deploy does: for a pipeline
that has them.

Usage:
  muster validate [flags]

Examples:
  muster validate
  muster validate --decrypt   # and every secrets file decrypts

Flags:
      --decrypt   also decrypt every secrets file with helm-secrets (needs the keys)

Global Flags:
      --repo string   repository, or any folder inside it (default ".")
```

### `muster values`

```text
The values one release gets: every layer merged, with a comment on every key
naming the file that set it. Every release also gets global.muster (its
environment, stack and app, marked "# muster") and the environment's settings
as global.muster.settings; in an instance, --set goes over them all ("# --set"). Helm
ignores the comments, so the output is the file for helm -f. --explain adds the chart's defaults and a header per
release, for review; with --explain --app is optional.

Usage:
  muster values --app <app> --env <env> --stack <stack> [flags]

Examples:
  muster values --app payments --env qa --stack customer-platform
  muster values --env qa --stack customer-platform --explain
  muster values --app payments --env qa --stack customer-platform | helm template x charts/payments -f -

Flags:
      --all-stacks            every stack the environment hosts
  -a, --app string            the app; without one, every member
  -e, --env string            the environment
      --explain               add the chart's defaults and a header per release
  -n, --namespace string      in an ephemeral environment, with one --stack: the namespace of the instance, such as shop-<branch>, which its teardown deletes
      --set stringArray       in an instance of an ephemeral environment: [<app>:]<path>=<value> over its values, as Helm's --set, for this run only; a path in global goes to every release, global.muster.settings.<name> is a setting (repeatable)
  -s, --stack stringArray     a stack the environment hosts (repeatable)
      --version stringArray   in an instance of an ephemeral environment: <app>[.<image>]=<tag>[@<digest>] over its versions file, for this run only (repeatable)

Global Flags:
      --repo string   repository, or any folder inside it (default ".")
```

### `muster version`

```text
The release of this muster

Usage:
  muster version [flags]

Flags:
      --json   the release as JSON

Global Flags:
      --repo string   repository, or any folder inside it (default ".")
```

### `muster versions`

```text
Each release's images (named in app.yaml), the version each gets, where it
comes from (the stack's versions file, a values file, or the chart's default).
set and promote change the versions file.

Usage:
  muster versions --env <env> --stack <stack> [-a <app>] [flags]
  muster versions [command]

Available Commands:
  promote     Copy image versions from another environment into one stack's versions file
  set         Set image versions in one stack's versions file

Flags:
      --all-stacks          every stack the environment hosts
  -a, --app string          the app; without one, every member
  -e, --env string          the environment
      --json                JSON instead of a table
  -n, --namespace string    in an ephemeral environment, with one --stack: the namespace of the instance, such as shop-<branch>, which its teardown deletes
  -s, --stack stringArray   a stack the environment hosts (repeatable)

Global Flags:
      --repo string   repository, or any folder inside it (default ".")

Use "muster versions [command] --help" for more information about a command.
```

### `muster versions promote`

```text
Copies image versions from another environment into one stack's versions
file. An environment with a from takes them only from that
environment, which --from defaults to; without one, name it with
--from.

Usage:
  muster versions promote --env <env> --stack <stack> [--from <env>] [-a <app>...] [flags]

Examples:
  muster versions promote --env prod --stack customer-platform --write   # from prod's from
  muster versions promote --env prod --stack customer-platform --app payments --write
  muster versions promote --from qa --env prod --stack customer-platform --write

Flags:
  -a, --app stringArray     only this app (repeatable); without one, every app
  -e, --env string          the environment
      --exit-unchanged      exit 3 when there is nothing new to promote (the file would not change), so a job deploys only what a promotion changed
      --from string         the environment to copy versions from (default: the environment's from in muster.yaml)
  -s, --stack stringArray   the stack whose versions file changes
      --write               update the versions file (the only file Muster writes)

Global Flags:
      --repo string   repository, or any folder inside it (default ".")
```

### `muster versions set`

```text
Sets image versions in one stack's versions file. <app>=<tag> sets the app's
only image, or the one named app when it has several (beside an init container
or a sidecar, say); <app>.<image>=<tag> sets any image the app names in its
app.yaml, and <app>.chart=<version> the version of its chart in a registry.

Only an environment without a from (muster.yaml) takes versions set directly: the
first of a chain, such as dev. Every later one takes them by promote, from the
environment before it. To set one there anyway, such as rolling prod back to
the version it ran before, name the environment with --confirm <env>: the
version then skips the chain, and the commit of the file records it.

In an ephemeral environment, set is the only way to change the versions file;
a deploy overrides it with --version for one run.

Usage:
  muster versions set <app>[.<image>]=<tag>[@<digest>]... --env <env> --stack <stack> [flags]

Examples:
  muster versions set payments=1.4.2 --env dev --stack customer-platform --write
  muster versions set web.sidecar=1.37.0 --env dev --stack hello --write
  muster versions set web=1.0.0 --env prod --stack hello --confirm prod --write  # roll prod back

Flags:
      --confirm string      the environment being changed: sets a version where it would otherwise come only by promote, such as a rollback
  -e, --env string          the environment
  -s, --stack stringArray   the stack whose versions file changes
      --write               update the versions file (the only file Muster writes)

Global Flags:
      --repo string   repository, or any folder inside it (default ".")
```
<!-- /generated: muster -->
