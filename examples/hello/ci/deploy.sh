#!/bin/sh
# One environment's job in the hello pipeline: every stack the environment
# hosts, one after another, with Muster's own commands. The pipeline runs it
# once per environment, each after the one before (.gitlab-ci.yml).
#
#   ci/deploy.sh <env>
#
# ACTION says what the job does in each stack:
#   deploy    (the default) deploy what the repository records
#   ship      APP at TAG, from an app's pipeline: set where the chain starts
#             (an environment with no from), promoted from the environment
#             before everywhere else; then deploy and commit
#   promote   take what passed in the environment before; deploy and commit
#             only what changed (nothing new: no helm call, nothing committed)
#   rollback  APP back to TAG in this environment alone (versions set
#             --confirm); deploy and commit
# ONLY=<env> runs the job in that environment alone: the others end at once.
#
# ci/versions.sh commits the versions files, only once the deploy passed, so
# a versions file records only what deployed and the next environment takes
# only what passed here. Muster runs no git: this pipeline does.
set -eu

env=$1
action=${ACTION:-deploy}
if [ -n "${ONLY:-}" ] && [ "$ONLY" != "$env" ]; then
  echo "ONLY=$ONLY: nothing to do in $env"
  exit 0
fi
from=$(muster list environments --env "$env" --get from 2>/dev/null) || from=

case $action in
deploy) stacks=$(muster list stacks --env "$env" --names) ;;
promote)
  [ -n "$from" ] || { echo "$env takes its versions from no environment: nothing to promote"; exit 0; }
  stacks=$(muster list stacks --env "$env" --names)
  ;;
ship | rollback)
  : "${APP:?$action needs APP}" "${TAG:?$action needs TAG}"
  stacks=$(muster list stacks --app "$APP" --env "$env" --versioned --names)
  ;;
*) echo "ACTION=$action: deploy, ship, promote or rollback" >&2; exit 2 ;;
esac
[ "$action" = deploy ] || ci/versions.sh pull

for stack in $stacks; do
  case $action in
  ship)
    if [ -z "$from" ]; then
      muster versions set "$APP=$TAG" --env "$env" --stack "$stack" --write
      message="ship $APP=$TAG to $env ($stack)"
    else
      muster versions promote --app "$APP" --env "$env" --stack "$stack" --write
      message="promote $APP to $env ($stack)"
    fi
    ;;
  promote)
    code=0
    muster versions promote --env "$env" --stack "$stack" --write --exit-unchanged || code=$?
    if [ "$code" = 3 ]; then echo "nothing new to promote into $stack in $env"; continue; fi
    [ "$code" = 0 ] || exit "$code"
    message="promote $stack to $env"
    ;;
  rollback)
    muster versions set "$APP=$TAG" --env "$env" --stack "$stack" --confirm "$env" --write
    message="roll back $APP=$TAG in $env ($stack)"
    ;;
  esac
  muster deploy --env "$env" --stack "$stack" --yes
  [ "$action" = deploy ] || ci/versions.sh push "$message"
done
