# Gpu-batch reboot workaround (NVIDIA B200, 66-day uptime bug)

Replacement of crontab entries with systemd timers + scripts with error
handling, real node health polling, and alerts.

## What changes compared to the crontab version

- **No chained `&&`**: each step is checked; if `ipmi-clush` fails, the
  node is intentionally left in `drain` (never resumes "blindly") and an
  alert is triggered.
- **No fixed `sleep 300`**: polling (ping + `nvidia-smi`) is performed for
  up to 15 minutes, confirming the node is actually healthy before
  reintegrating it.
- **IPMI password out of the command line**: read from a file with 600
  permissions, not visible in `ps aux` or systemd/journald logs.
- **Xid error check** after reboot (does not block the resume, but warns
  if the node came back with the GPU in a bad state).
- **`Flags=MAINT,IGNORE_JOBS`** in the reservation instead of just
  `IGNORE_JOBS`, so it clearly shows as maintenance in
  `sinfo`/`scontrol show reservation`.
- **Centralized logging** in journald (`journalctl -u gpu-batch-*`) and
  `Persistent=true` on the timers, so if the control node was down at the
  exact moment, the timer fires as soon as it comes back instead of
  missing the cycle.

The dates (day 15 / day 1, odd/even months) are kept exactly the same as
in the original version, since the max QOS of 14 days makes that margin
more than sufficient.

## Installation

```bash
# 1. Scripts
sudo install -m 755 -o root -g root scripts/gpu-batch-drain.sh   /usr/local/sbin/
sudo install -m 755 -o root -g root scripts/gpu-batch-reboot.sh  /usr/local/sbin/
sudo install -m 755 -o root -g root scripts/gpu-batch-alert.sh   /usr/local/sbin/

# 2. Configuration
sudo mkdir -p /etc/gpu-batch
sudo install -m 644 -o root -g root etc/gpu-batch/batch1.conf /etc/gpu-batch/
sudo install -m 644 -o root -g root etc/gpu-batch/batch2.conf /etc/gpu-batch/

# Alerts (optional but recommended)
sudo install -m 600 -o root -g root etc/gpu-batch/alert.conf.example /etc/gpu-batch/alert.conf
sudo vi /etc/gpu-batch/alert.conf   # fill in WEBHOOK_URL and/or ALERT_MAIL

# IPMI credentials (REQUIRED before enabling reboot timers)
sudo install -m 600 -o root -g root etc/gpu-batch/ipmi-batch1.cred.example /etc/gpu-batch/ipmi-batch1.cred
sudo cp /etc/gpu-batch/ipmi-batch1.cred /etc/gpu-batch/ipmi-batch2.cred
sudo vi /etc/gpu-batch/ipmi-batch1.cred   # real credentials, adjust to your ipmi-clush format
sudo vi /etc/gpu-batch/ipmi-batch2.cred

# 3. Systemd units
sudo install -m 644 -o root -g root systemd/*.service systemd/*.timer /etc/systemd/system/
sudo systemctl daemon-reload

# 4. Enable timers (drain + reboot, both batches)
sudo systemctl enable --now gpu-batch-drain@batch1.timer
sudo systemctl enable --now gpu-batch-drain@batch2.timer
sudo systemctl enable --now gpu-batch-reboot@batch1.timer
sudo systemctl enable --now gpu-batch-reboot@batch2.timer
```

## Verification

```bash
# View next execution of each timer
systemctl list-timers 'gpu-batch-*'

# Test a service manually (recommended before trusting the timer)
sudo systemctl start gpu-batch-drain@batch1.service
sudo journalctl -u gpu-batch-drain@batch1.service -f

# Review history of a reboot cycle
sudo journalctl -u gpu-batch-reboot@batch1.service --since "-1 day"
```

## Pending adjustments for your environment

- `ssh` in `gpu-batch-reboot.sh` assumes root can connect by key to
  compute nodes without a password; adjust user/key if that is not the
  case.
- The IPMI credentials file format (`ipmi-batch*.cred`) depends on the
  specific version of `ipmi-clush`/`pdsh` you use; the `.example` file
  is just a starting point.
- `POLL_TIMEOUT` (15 min) and `POLL_INTERVAL` (30s) in
  `gpu-batch-reboot.sh` are adjustable if POST + init of the B200s takes
  longer or shorter on your hardware.
