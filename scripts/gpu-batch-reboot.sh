#!/usr/bin/env bash
# gpu-batch-reboot.sh <batch1|batch2>
#
# Full scheduled reboot cycle (workaround for NVIDIA B200 bug, 66d uptime):
#   1. explicit drain of the node
#   2. power cycle via IPMI (credentials from file, not in plaintext)
#   3. active polling until the node responds and nvidia-smi works
#      (instead of a fixed sleep)
#   4. check for recent Xid errors (alert, does not block the resume)
#   5. delete maintenance reservation and resume
#
# If any critical step fails, the node is intentionally left in DRAIN state
# (never resumes "blindly") and an alert is triggered.

set -euo pipefail

BATCH="${1:?Usage: gpu-batch-reboot.sh <batch1|batch2>}"
CONF="/etc/gpu-batch/${BATCH}.conf"
IPMI_CRED="/etc/gpu-batch/ipmi-${BATCH}.cred"

POLL_INTERVAL=30      # seconds between checks
POLL_TIMEOUT=900      # 15 min max waiting for a node to come back healthy
SSH_OPTS=(-o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new -o BatchMode=yes)

log()   { echo "$(date '+%F %T') gpu-batch-reboot[$BATCH]: $*"; }
alert() { /usr/local/sbin/gpu-batch-alert.sh "$BATCH" "$*" || true; }
fail() {
    log "ERROR: $*"
    alert "REBOOT FAILURE in $BATCH ($NODES): $*. The node(s) may be left in DRAIN, manual review required."
    exit 1
}

[ -f "$CONF" ] || { log "ERROR: $CONF does not exist"; exit 1; }
# shellcheck disable=SC1090
source "$CONF"
: "${NODES:?NODES not defined in $CONF}"
: "${RESNAME:?RESNAME not defined in $CONF}"
[ -f "$IPMI_CRED" ] || { log "ERROR: credentials file $IPMI_CRED does not exist"; exit 1; }
# shellcheck disable=SC1090
source "$IPMI_CRED"
: "${IPMI_USER:?IPMI_USER not defined in $IPMI_CRED}"
: "${IPMI_PASSWORD:?IPMI_PASSWORD not defined in $IPMI_CRED}"

log "Starting reboot cycle for $NODES"

# 1. Explicit drain before touching hardware (in case the reservation did not block everything)
scontrol update nodename="$NODES" state=drain reason="Scheduled reboot (B200 66d uptime bug)" \
    || fail "could not set $NODES to drain state"

# 2. Power cycle via IPMI (credentials sourced from file, passed as args to ipmi-clush)
if ! ipmi-clush "$NODES" "$IPMI_USER" "$IPMI_PASSWORD" power cycle; then
    fail "ipmi-clush power cycle failed on $NODES"
fi
log "Power cycle sent to $NODES"

# 3. Active polling per node: ping + nvidia-smi responding, with timeout
node_list=$(scontrol show hostnames "$NODES")
for node in $node_list; do
    ok=0
    elapsed=0
    while [ "$elapsed" -lt "$POLL_TIMEOUT" ]; do
        if ping -c1 -W2 "$node" >/dev/null 2>&1 && \
           ssh "${SSH_OPTS[@]}" "$node" "nvidia-smi --query-gpu=count --format=csv,noheader" >/dev/null 2>&1; then
            ok=1
            break
        fi
        sleep "$POLL_INTERVAL"
        elapsed=$((elapsed + POLL_INTERVAL))
    done
    if [ "$ok" -ne 1 ]; then
        fail "$node did not respond healthy (ping + nvidia-smi) after ${POLL_TIMEOUT}s"
    fi
    log "$node OK: responding and nvidia-smi working correctly"
done

# 4. Check for recent Xid errors (informational, does not block the resume)
for node in $node_list; do
    xid_errors=$(ssh "${SSH_OPTS[@]}" "$node" \
        "dmesg --time-format iso 2>/dev/null | grep -i 'NVRM: Xid' | tail -5" || true)
    if [ -n "$xid_errors" ]; then
        log "WARNING: $node reports Xid errors after reboot"
        alert "$node has Xid errors after the scheduled reboot. Review before fully trusting the node:
${xid_errors}"
    fi
done

# 5. Clean up reservation and resume node
scontrol delete ReservationName="$RESNAME" 2>/dev/null \
    || log "Warning: no reservation $RESNAME to delete (did drain fail earlier?)"

scontrol update nodename="$NODES" state=resume \
    || fail "could not resume $NODES after reboot"

log "Reboot cycle completed successfully for $NODES"
