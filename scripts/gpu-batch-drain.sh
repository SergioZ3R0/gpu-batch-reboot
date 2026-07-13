#!/usr/bin/env bash
# gpu-batch-drain.sh <batch1|batch2>
#
# Creates the maintenance reservation (Flags=MAINT,IGNORE_JOBS) that blocks
# new jobs on the specified batch without touching jobs already running
# (the max QOS of 14 days guarantees they will have finished well before
# the actual reboot, which occurs ~15-17 days later at minimum).
#
# Invoked from gpu-batch-drain@<batch>.service via systemd timer.

set -euo pipefail

BATCH="${1:?Usage: gpu-batch-drain.sh <batch1|batch2>}"
CONF="/etc/gpu-batch/${BATCH}.conf"

log() { echo "$(date '+%F %T') gpu-batch-drain[$BATCH]: $*"; }

[ -f "$CONF" ] || { log "ERROR: $CONF does not exist"; exit 1; }
# shellcheck disable=SC1090
source "$CONF"

: "${NODES:?NODES not defined in $CONF}"
: "${RESNAME:?RESNAME not defined in $CONF}"

# Idempotent: if the reservation already exists (e.g. manual retry), do not fail.
if scontrol show reservation "$RESNAME" >/dev/null 2>&1; then
    log "Reservation $RESNAME already exists, skipping creation"
    exit 0
fi

if scontrol create reservation ReservationName="$RESNAME" user=root \
        nodes="$NODES" starttime=now duration=UNLIMITED \
        Flags=MAINT,IGNORE_JOBS; then
    log "Reservation $RESNAME created successfully for $NODES"
else
    log "ERROR: failed to create reservation $RESNAME for $NODES"
    /usr/local/sbin/gpu-batch-alert.sh "$BATCH" \
        "Failed to create drain reservation $RESNAME for $NODES. The scheduled reboot on day 1 may not have the expected job blocking."
    exit 1
fi
