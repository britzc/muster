# Running Muster in a pipeline

Muster makes no pipelines. A pipeline is a few shell lines that run Muster's own commands, so it is written in the CI system's own terms and changed as the repository needs, and every rule Muster applies holds there as on a laptop: a job can only do what `muster` would do at a terminal.

[README.md](README.md) covers Muster itself: the repository, values, versions and the commands a job runs. [MATRIX.md](MATRIX.md) explains the continuous delivery principles behind deploying along a chain of environments.

## What a job runs

A job deploys one environment, one stack after another; the pipeline runs the environments along the chain (`from`, in `muster.yaml`), each after the one before, so a stack that fails in qa never starts in prod:

```bash
for stack in $(muster list stacks --env qa --names); do
  muster deploy --env qa --stack "$stack" --yes
done
```

`muster list … --names` gives what isn't disabled, one per line, so the pipeline names no stack and follows the repository: adding a stack adds it to the job, and disabling one takes it out. The rest is Muster's commands as a person runs them:

| Step | Command |
|---|---|
| Check every change | `muster validate` |
| Show what a change deploys (a merge request) | `muster deploy --env <env> --all-stacks`, no `--yes`: it prints the helm calls |
| Ship a build where the chain starts | `muster versions set <app>=<tag> --env dev --stack <stack> --write`, deploy, commit |
| Take what passed in the environment before | `muster versions promote --env <env> --stack <stack> --write --exit-unchanged`, deploy, commit; exit 3 means nothing new, so skip the deploy ([A release train](#a-release-train)) |
| Roll an app back in one environment | `muster versions set <app>=<older> --env <env> --stack <stack> --confirm <env> --write`, deploy, commit ([Rolling back](README.md#rolling-back)) |
| Which stacks take an app's versions | `muster list stacks --app <app> --env <env> --versioned --names` |
| The environment before, or its kube context | `muster list environments --env <env> --get from` (or `context`) |

Muster never runs git: a job that changes a versions file commits it itself, once the deploy passed, so a versions file records only what deployed and the next environment promotes only what passed. Muster exits 2 for a wrong command line, 1 when the repository refuses or helm fails, and 3 only for `versions promote --exit-unchanged` with nothing new.

## The example pipeline

[examples/hello/.gitlab-ci.yml](examples/hello/.gitlab-ci.yml) is the hello repository's GitLab pipeline: a `check` job and a job per environment, `dev`, `qa` and `prod`, each `needs` the one before. Every environment's job runs the same script, [`ci/deploy.sh <env>`](examples/hello/ci/deploy.sh), which does the steps above for every stack the environment hosts. `ACTION` says what it does:

| `ACTION` | In each stack |
|---|---|
| `deploy` (default) | deploys what the repository records |
| `ship`, with `APP` and `TAG` | where the chain starts, `versions set`; elsewhere, `versions promote --app` from the environment before; then deploys and commits. A tag the environment doesn't take (a release candidate in prod) fails the job, and nothing is committed |
| `promote` | `versions promote --exit-unchanged`: with nothing new, no helm call and no commit; otherwise deploys and commits |
| `rollback`, with `APP`, `TAG` and `ONLY` | `versions set --confirm` in that environment, deploys and commits |

`ONLY=<env>` lets the other environments' jobs end at once. [`ci/versions.sh`](examples/hello/ci/versions.sh) does the git: `pull` the latest main before changing a versions file, `push` once the deploy passed.

| Pipeline | What runs |
|---|---|
| merge request | `check`: `muster validate`, and every environment's deploy printed (no `--yes`), production too, so a review sees what the change does where |
| main | `check`, then `dev`, `qa`, and `prod` once a person starts it |
| Run pipeline, or the API | the inputs' `action` (`deploy`, `promote` or `rollback`), `app`, `version` and `env` |
| triggered by an app's pipeline | `ACTION=ship`, `APP` and `TAG`: dev, then qa, then prod once a person starts it |
| a schedule | `action: promote`, with `env: prod` for prod alone: [a release train](#a-release-train). Its prod job starts by itself |

Only main deploys to prod: off main, the `prod` job isn't there. Protect the production environments in GitLab to enforce it there too; with required approvals, their jobs wait for an approver. Uninstalling and restarting are rare enough to run by hand (`muster uninstall --env qa --stack hello --yes`); add a job for them where a team wants one.

- **Image:** build it from this repository's [Dockerfile](Dockerfile) (`docker build -t registry.example.com/platform/muster:1 .`). It holds `muster`, `helm` with the helm-secrets plugin (checked against its author's signature), `sops` (checked against its release checksums), `kubectl` and `git`.
- **Secrets:** the age key that decrypts the SOPS files, as a GitLab CI/CD variable `SOPS_AGE_KEY_FILE` of type File. It takes precedence over the example's `SOPS_AGE_KEY_FILE`, which points at the demo key.
- **Charts in a registry:** helm needs to be logged in to the registry before a deploy. That is the pipeline's job, done however your platform logs in to it; Muster only names the chart, and depends on nothing but helm. See [Charts in a registry](README.md#charts-in-a-registry).
- **Cluster access:** the job's kubeconfig, from the GitLab agent for Kubernetes (set `cluster.context` to the agent's context, e.g. `platform/agents:qa`) or a `KUBECONFIG` file variable. Muster only names the context.
- **Writing versions back:** a project access token with `write_repository`, in the masked variable `DEPLOY_TOKEN`.

The example is a starting point, not a framework: copy it, and add the jobs, environments and checks your repository needs, such as smoke tests after each deploy that the next environment's job needs.

## A release train

A release train moves an environment on a schedule instead of on every change: prod takes, say on the hour, whatever passed in qa since. In the example it is a pipeline schedule (Build > Pipeline schedules) on `main`, every hour (`0 * * * *`), with the inputs `action: promote` and `env: prod`. Its prod job runs `muster versions promote … --write --exit-unchanged` first, and deploys only what the promotion changed:

- **Nothing new in qa:** the promote leaves the versions file as it is and exits 3, and the job ends there, passing: no helm call, so no new Helm revision and no hook runs, and nothing to commit. `muster rollback` still has the revision before the last real change to go back to.
- **Something new passed qa:** the promote writes prod's versions file, the job deploys it and commits it once the deploy passed. The next tick finds nothing new again.
- **A failed deploy** commits nothing, so the next tick pulls the old file, finds the same change, and tries again.

The committed versions file is the record of what an environment runs, so the train needs no look at the cluster to know whether there is anything to do. It moves versions only: a change to an environment's values reaches it through main's pipeline, and a change made by hand in the cluster is not corrected (that is reconciliation, a GitOps controller's job). A schedule runs as its owner, so protect `main` and keep the schedule's owner someone who may deploy prod. A rollback in prod alone lasts only until the next tick promotes qa's version again, so roll qa back too, or ship a fix.

## A branch's instance

An [ephemeral environment](README.md#branch-environments) has an instance per branch, in a namespace the pipeline names, such as `shop-mr-$CI_MERGE_REQUEST_IID`. `muster list environments --ephemeral=false --names` leaves the ephemeral environments out of main's jobs. A branch's pipeline deploys its instance, with the branch's build and any value only the pipeline knows, given for that run only, and a stop job tears it down, namespace and all:

```yaml
review:
  stage: deploy
  rules: [{ if: $CI_MERGE_REQUEST_IID }]
  environment:
    name: temp/shop-mr-$CI_MERGE_REQUEST_IID
    on_stop: stop-review
    auto_stop_in: 1 week
  script:
    - muster deploy --env temp --stack shop --namespace "shop-mr-$CI_MERGE_REQUEST_IID"
        --version api="$CI_COMMIT_SHORT_SHA" --set global.muster.settings.apiurl="$PREVIEW_URL" --yes
stop-review:
  stage: deploy
  rules: [{ if: $CI_MERGE_REQUEST_IID, when: manual }]
  environment: { name: temp/shop-mr-$CI_MERGE_REQUEST_IID, action: stop }
  script:
    - muster uninstall --env temp --stack shop --namespace "shop-mr-$CI_MERGE_REQUEST_IID" --yes
```

Muster records neither `--version` nor `--set`, so give them from one place, such as a CI variable every job that names the instance uses, and a later `muster values` or `compare` of the instance sees what it runs. The stop job checks out the branch to read the repository; when GitLab runs it after the branch is deleted, keep the checkout of the default branch instead, or have the deploy job save `muster uninstall … --json`'s calls for the stop job to run.
