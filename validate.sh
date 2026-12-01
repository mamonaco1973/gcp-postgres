#!/bin/bash
# ===============================================================================
# FILE: validate.sh
# ===============================================================================
# Waits for pgweb to become reachable, then prints everything needed to
# connect: the pgweb URL, the settings for pgweb's sign-in form (host,
# database, user, password, SSL mode) and the command to SSH to the VM.
#
# The password is read back from Secret Manager, which stays the source of
# truth. If the lookup fails, the command to read it is printed instead.
# ===============================================================================

# Enable strict shell behavior:
#   -e  Exit immediately on error
#   -u  Treat unset variables as errors
#   -o pipefail  Fail pipelines if any command fails
set -euo pipefail


# ===============================================================================
# CONFIGURATION
# ===============================================================================
PGWEB_INSTANCE_NAME="pgweb-vm"
PGWEB_ZONE="us-central1-a"
POSTGRES_DNS_NAME="postgres.internal.db-zone.local"
SECRET_NAME="postgres-credentials"

MAX_ATTEMPTS=30
SLEEP_SECONDS=30


# ===============================================================================
# RESOLVE PGWEB PUBLIC IP
# ===============================================================================
PGWEB_IP="$(gcloud compute instances describe "${PGWEB_INSTANCE_NAME}" \
  --zone="${PGWEB_ZONE}" \
  --format="value(networkInterfaces[0].accessConfigs[0].natIP)")"

if [ -z "${PGWEB_IP}" ]; then
  echo "ERROR: Could not resolve pgweb public IP."
  echo "ERROR: Ensure instance '${PGWEB_INSTANCE_NAME}' exists."
  exit 1
fi

PGWEB_URL="http://${PGWEB_IP}/"


# ===============================================================================
# WAIT FOR PGWEB TO BECOME REACHABLE
# ===============================================================================
echo "NOTE: Waiting for pgweb to become available:"

attempt=1
until curl -sS --fail "${PGWEB_URL}" >/dev/null 2>&1; do
  if [ "${attempt}" -ge "${MAX_ATTEMPTS}" ]; then
    echo "ERROR: pgweb did not become available after ${MAX_ATTEMPTS} attempts."
    echo "ERROR: Last checked URL: ${PGWEB_URL}"
    exit 1
  fi

  echo "NOTE: pgweb not reachable yet. Retry ${attempt}/${MAX_ATTEMPTS}."
  sleep "${SLEEP_SECONDS}"
  attempt=$((attempt + 1))
done


# ===============================================================================
# READ CREDENTIALS FROM SECRET MANAGER
# ===============================================================================
# The secret is JSON {username, password}.
# ===============================================================================
read -r PG_USER PG_PASSWORD <<<"$(gcloud secrets versions access latest \
  --secret="${SECRET_NAME}" 2>/dev/null \
  | jq -r '"\(.username) \(.password)"' 2>/dev/null || true)" || true

PG_USER="${PG_USER:-postgres}"
PG_PASSWORD="${PG_PASSWORD:-<unavailable> - run: gcloud secrets versions \
access latest --secret=${SECRET_NAME}}"


# ===============================================================================
# OUTPUT SUMMARY
# ===============================================================================
# The NOTE lines mirror pgweb's sign-in form, top to bottom.
# ===============================================================================
echo ""
echo "========================================"
echo "BUILD VALIDATION RESULTS"
echo "========================================"
echo ""
printf "%-24s %s\n" "NOTE: pgweb URL:"   "${PGWEB_URL}"
echo ""
printf "%-24s %s\n" "NOTE: Host:"        "${POSTGRES_DNS_NAME}"
printf "%-24s %s\n" "NOTE: Port:"        "5432"
printf "%-24s %s\n" "NOTE: Database:"    "pagila"
printf "%-24s %s\n" "NOTE: Username:"    "${PG_USER}"
printf "%-24s %s\n" "NOTE: Password:"    "${PG_PASSWORD}"
printf "%-24s %s\n" "NOTE: SSL mode:"    "require"
echo ""
printf "%-24s %s\n" "NOTE: VM SSH:" \
  "gcloud compute ssh ${PGWEB_INSTANCE_NAME} --zone ${PGWEB_ZONE}"
echo ""
