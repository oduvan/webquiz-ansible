# Ansible Pull Project for Raspberry Pi

## Project Overview
- Ansible project configured for `ansible-pull` deployment
- Target: Raspberry Pi running Bookworm OS
- Manages basic system configuration, SSH, nginx web server, and webquiz environment

## Key Files
- `site.yml` - Main playbook for ansible-pull
- `playbooks/raspberry-pi.yml` - Pi-specific tasks (SSH, nginx, user setup)
- `files/nginx/default` - Default nginx site configuration
- `inventory/localhost` - Local inventory file
- `ansible.cfg` - Project configuration

## Usage
```bash
ansible-pull -U https://github.com/oduvan/webquiz-ansible.git site.yml
```

## Current Features
- System package updates
- Essential package installation
- SSH service enablement
- Nginx web server installation and configuration
- User 'oduvan' creation with sudo access
- WebQuiz, the Go version: one program file `/usr/local/bin/webquiz` from the webquiz-go releases, version set by `webquiz_version` in `site.yml`
- Wi-Fi settings in `/mnt/data/wifi.conf` and saved networks in `/mnt/data/wifi/*.conf`, changed by hand, on the setup page (`wifi-setup-server.py`) or in the Wi-Fi tab of the WebQuiz file manager (`start-hotspot.sh` passes the path in `WEBQUIZ_WIFI_CONF`; needs WebQuiz newer than 2.1.0). All three must keep the same keys, and the page and the tab the same rules for the names of saved networks
- Timezone configuration (default: UTC)
- Bluetooth name shows the IP address and Wi-Fi network for 10 minutes after boot (`bt-name.sh`)