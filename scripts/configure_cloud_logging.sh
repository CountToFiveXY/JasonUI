#!/usr/bin/env bash
set -euo pipefail

project=jasonapp-xm0830
bucket=jasonapp
location=global
destination="logging.googleapis.com/projects/$project/locations/$location/buckets/$bucket"
filter='logName =~ "^projects/jasonapp-xm0830/logs/(jasonui|jasonpython|jasonjava)-[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{2}$"'

if gcloud logging buckets describe "$bucket" --project="$project" --location="$location" >/dev/null 2>&1; then
    gcloud logging buckets update "$bucket" --project="$project" --location="$location" --retention-days=1
else
    gcloud logging buckets create "$bucket" --project="$project" --location="$location" --retention-days=1
fi

if gcloud logging sinks describe "$bucket" --project="$project" >/dev/null 2>&1; then
    gcloud logging sinks update "$bucket" "$destination" --project="$project" --log-filter="$filter" --no-disabled
else
    gcloud logging sinks create "$bucket" "$destination" --project="$project" --log-filter="$filter"
fi

exclusions=$(gcloud logging sinks describe _Default --project="$project" --format='value(exclusions.name)')
exclusion="name=jasonapp-hourly-logs,filter=$filter,disabled=false"
case ";$exclusions;" in
    *';jasonapp-hourly-logs;'*) option=--update-exclusion ;;
    *) option=--add-exclusion ;;
esac
gcloud logging sinks update _Default --project="$project" "$option=$exclusion"
