#!/usr/bin/env sh
# Check alert.rules.yml and run the promtool unit tests in tests/, with Docker.
#
#   tests/run_rule_tests.sh
#
# alert.rules.yml is a template: the prometheus entrypoint in docker-compose.yml fills in
# ${PC1_ALIAS}, ${EXPECTED_RAM_GB}, ... with sed. This renders it the same way with dummy
# values into alert.rules.rendered.yml (git-ignored), then runs
# `promtool check rules` and `promtool test rules tests/*_test.yml`.
set -eu

cd "$(dirname "$0")/.."
sed -e 's|\${PC1_ALIAS}|Test-Server|g' \
    -e 's|\${PC1_IP}|127.0.0.1|g' \
    -e 's|\${EXPECTED_RAM_GB}|0|g' \
    -e 's|\${EXPECTED_DISK_COUNT}|0|g' \
    -e 's|\${EXPECTED_GPU_COUNT}|0|g' \
    -e 's|\${EXPECTED_GPU_MODEL}|.*|g' \
    -e 's|\${EXPECTED_GPU_UUID}|.*|g' \
    alert.rules.yml > alert.rules.rendered.yml

if grep -n '\${' alert.rules.rendered.yml; then
    echo "run_rule_tests: unrendered \${...} left (add it here and to docker-compose.yml)" >&2
    exit 1
fi

docker run --rm -v "$PWD:/w" -w /w --entrypoint promtool prom/prometheus:latest \
    check rules alert.rules.rendered.yml
docker run --rm -v "$PWD:/w" -w /w --entrypoint promtool prom/prometheus:latest \
    test rules tests/*_test.yml
