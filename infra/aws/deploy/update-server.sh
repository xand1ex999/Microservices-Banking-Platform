#!/bin/bash
# Runs ON a web server (sent by rolling-deploy.sh through SSM Run Command).
# Switches the 4 containers to a new image tag; if the new version does not become
# healthy, switches back to the previous tag and exits with an error.
# usage: update-server.sh <new-tag> <region>
set -uo pipefail
NEW=$1
REGION=$2
cd /opt/app
OLD=$(sed -n 's/^TAG=//p' .env)
REGISTRY=$(grep -om1 '[0-9]*\.dkr\.ecr\.[a-z0-9-]*\.amazonaws\.com' compose.yml)

switch_to() {
  echo "TAG=$1" > .env
  aws ecr get-login-password --region "$REGION" | docker login -u AWS --password-stdin "$REGISTRY" > /dev/null &&
    docker compose pull -q &&
    docker compose up -d
}

# Healthy = gateway answers on the host port and every service reports UP from inside its container.
healthy() {
  for _ in $(seq 1 60); do
    ok=1
    curl -fs localhost:8000/actuator/health | grep -q '"UP"' || ok=0
    for svc in auth-service:8080 banking-service:8082 notification-service:8084; do
      docker compose exec -T "${svc%:*}" wget -qO- "localhost:${svc#*:}/actuator/health" 2> /dev/null |
        grep -q '"UP"' || ok=0
    done
    [ "$ok" = 1 ] && return 0
    sleep 5
  done
  return 1
}

echo "switching $OLD -> $NEW"
if switch_to "$NEW" && healthy; then
  docker image prune -af --filter "until=1h" > /dev/null || true
  echo "DEPLOY_OK $NEW"
  exit 0
fi

echo "new version $NEW is not healthy, rolling back to $OLD"
docker compose logs --tail 30 || true
switch_to "$OLD" && healthy && echo "ROLLED_BACK $OLD"
exit 1
