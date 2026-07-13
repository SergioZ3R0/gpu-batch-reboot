#!/usr/bin/env bash
# fatbatch-alert.sh <batch> <message...>
#
# Sends an alert via Slack/webhook and/or email, and also leaves a trace in
# journald via logger. Configuration in /etc/fatbatch/alert.conf (optional).

BATCH="${1:-unknown}"
shift || true
MSG="$*"
CONF="/etc/fatbatch/alert.conf"

# shellcheck disable=SC1090
[ -f "$CONF" ] && source "$CONF"

logger -t "fatbatch-alert[$BATCH]" "$MSG"

if [ -n "${WEBHOOK_URL:-}" ]; then
    curl -s -X POST -H 'Content-Type: application/json' \
        -d "{\"text\":\"[fatbatch ${BATCH}] ${MSG}\"}" \
        "$WEBHOOK_URL" >/dev/null || true
fi

if [ -n "${ALERT_MAIL:-}" ] && command -v mail >/dev/null 2>&1; then
    echo "$MSG" | mail -s "[fatbatch ${BATCH}] Scheduled B200 reboot alert" "$ALERT_MAIL" || true
fi
