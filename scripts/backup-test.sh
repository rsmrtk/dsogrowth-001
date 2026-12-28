#!/usr/bin/env bash
# Запускає restore-тест БД тим самим CronJob, що й щотижневий, і показує його вивід.
set -euo pipefail
K="kubectl --context k3d-dsogrowth -n openmrs"
job="restore-test-manual-$(date +%s)"
$K create job "$job" --from=cronjob/restore-test >/dev/null
$K wait --for=jsonpath='{.status.phase}'=Running pod -l "job-name=$job" --timeout=300s >/dev/null
$K logs -f "job/$job"
$K wait --for=condition=Complete "job/$job" --timeout=60s >/dev/null
