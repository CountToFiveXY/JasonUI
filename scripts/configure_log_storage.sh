#!/usr/bin/env bash
set -euo pipefail

bucket=${1:?Usage: configure_log_storage.sh BUCKET_NAME}
project=jasonapp-xm0830
lifecycle=$(mktemp)
trap 'rm -f "$lifecycle"' EXIT
printf '%s\n' '{"rule":[{"action":{"type":"Delete"},"condition":{"age":1}}]}' > "$lifecycle"

gcloud storage buckets create "gs://$bucket" --project="$project" --location=us-west1 \
    --default-storage-class=STANDARD --uniform-bucket-level-access \
    --public-access-prevention --soft-delete-duration=0 --lifecycle-file="$lifecycle"
