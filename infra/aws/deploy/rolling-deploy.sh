#!/usr/bin/env bash
# Rolling, zero-downtime deploy of a new image tag to the web servers behind the ALB.
#
# One server at a time:
#   1. take it out of the load balancer and wait until in-flight requests finish (draining)
#   2. tell it through SSM Run Command to switch containers to the new tag (update-server.sh)
#   3. put it back and wait until the ALB health check marks it healthy
# The other server keeps serving users the whole time. If a server fails to become healthy,
# it rolls itself back, the servers already updated are rolled back too, and the job fails.
#
# usage: rolling-deploy.sh <image-tag>
# env:   PREFIX (deployed-dev), AWS_REGION (eu-west-2), AWS_CLI (path to aws, default "aws")
set -euo pipefail

TAG=$1
PREFIX=${PREFIX:-deployed-dev}
REGION=${AWS_REGION:-eu-west-2}
AWS_BIN=${AWS_CLI:-aws}
HERE=$(cd "$(dirname "$0")" && pwd)

aws() { command "$AWS_BIN" --region "$REGION" "$@"; }

if ! TG=$(aws elbv2 describe-target-groups --names "$PREFIX-gw-tg" \
  --query 'TargetGroups[0].TargetGroupArn' --output text 2> /dev/null); then
  echo "::notice::Environment $PREFIX is not running (no target group). Images are in ECR; nothing to deploy."
  exit 0
fi

read -r -a SERVERS <<< "$(aws elbv2 describe-target-health --target-group-arn "$TG" \
  --query 'TargetHealthDescriptions[].Target.Id' --output text)"
UNHEALTHY=$(aws elbv2 describe-target-health --target-group-arn "$TG" \
  --query "length(TargetHealthDescriptions[?TargetHealth.State!='healthy'])" --output text)
PARAM="/$PREFIX/image-tag"
LIVE=$(aws ssm get-parameter --name "$PARAM" --query Parameter.Value --output text)

echo "servers: ${SERVERS[*]}   live: $LIVE   new: $TAG"
[ "${#SERVERS[@]}" -ge 2 ] || echo "::warning::Only ${#SERVERS[@]} server(s): this deploy will cause downtime."
if [ "$UNHEALTHY" != 0 ]; then
  echo "::error::$UNHEALTHY server(s) already unhealthy; refusing to make it worse."
  exit 1
fi
if [ "$LIVE" = "$TAG" ]; then
  echo "Tag $TAG is already live."
  exit 0
fi

SCRIPT_B64=$(base64 -w0 "$HERE/update-server.sh")

# Runs update-server.sh on one instance and waits for the result.
run_update() {
  local id=$1 tag=$2 cmd status
  cmd=$(aws ssm send-command --instance-ids "$id" --document-name AWS-RunShellScript \
    --comment "deploy $tag" \
    --parameters "{\"commands\":[\"echo $SCRIPT_B64 | base64 -d > /tmp/update-server.sh && bash /tmp/update-server.sh $tag $REGION\"],\"executionTimeout\":[\"900\"]}" \
    --query Command.CommandId --output text)
  while :; do
    sleep 5
    status=$(aws ssm get-command-invocation --command-id "$cmd" --instance-id "$id" \
      --query Status --output text 2> /dev/null || echo Pending)
    case $status in Pending | InProgress | Delayed) ;; *) break ;; esac
  done
  aws ssm get-command-invocation --command-id "$cmd" --instance-id "$id" \
    --query StandardOutputContent --output text | sed "s/^/  [$id] /"
  [ "$status" = Success ]
}

# Takes one server out of the ALB, updates it, puts it back.
# Called as `if ! deploy_one`, where set -e is off, so every failing step must set rc itself.
deploy_one() {
  local id=$1 tag=$2 rc=0
  echo "== $id: draining from load balancer"
  aws elbv2 deregister-targets --target-group-arn "$TG" --targets "Id=$id,Port=8000" || return 1
  aws elbv2 wait target-deregistered --target-group-arn "$TG" --targets "Id=$id,Port=8000" || rc=1
  if [ "$rc" = 0 ]; then
    echo "== $id: switching to $tag"
    run_update "$id" "$tag" || rc=1
  fi
  echo "== $id: back into load balancer, waiting for health check"
  aws elbv2 register-targets --target-group-arn "$TG" --targets "Id=$id,Port=8000" || rc=1
  if ! aws elbv2 wait target-in-service --target-group-arn "$TG" --targets "Id=$id,Port=8000"; then
    echo "::error::$id did not pass the ALB health check."
    rc=1
  fi
  return $rc
}

DONE=()
for id in "${SERVERS[@]}"; do
  if ! deploy_one "$id" "$TAG"; then
    echo "::error::Deploy of $TAG failed on $id (it rolled itself back to $LIVE)."
    for prev in "${DONE[@]}"; do
      echo "== rolling back $prev to $LIVE"
      deploy_one "$prev" "$LIVE" || echo "::error::Rollback of $prev failed, check it manually."
    done
    exit 1
  fi
  DONE+=("$id")
done

aws ssm put-parameter --name "$PARAM" --value "$TAG" --overwrite > /dev/null
echo "Deployed $TAG to ${#DONE[@]} server(s) with zero downtime."
