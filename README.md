# GPU Batch Reboot (NVIDIA B200, 66-day uptime bug)

Systemd timers + scripts to schedule periodic reboots of GPU compute nodes,
with error handling, active health polling, and alerting.

## Prerequisites

- **ipmi-clush**: used for IPMI power cycle commands. Install it from
  https://github.com/SergioZ3R0/ipmi-clush
- **Slurm** (`scontrol`): for node drain/resume and reservations.
- **ssh** + **nvidia-smi**: for active health polling after reboot.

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

## Author

**SergioZ3R0** · [@SergioZ3R0](https://github.com/SergioZ3R0)
