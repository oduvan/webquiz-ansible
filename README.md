# Ansible Pull Configuration for Raspberry Pi

This Ansible project is designed to be used with `ansible-pull` to configure Raspberry Pi devices running Bookworm OS with automatic webquiz hotspot functionality.

## Performance Features

This configuration includes several optimizations for faster execution:
- **Smart caching**: Fact caching and conditional operations reduce repeat work
- **Parallel execution**: Increased forks for faster task completion  
- **Conditional upgrades**: Only upgrade packages when needed
- **Idempotent tasks**: Skip unnecessary operations on subsequent runs
- **Optimized networking**: SSH pipelining and connection reuse

**Performance Impact**: Initial runs ~50% faster, subsequent runs ~90% faster (seconds instead of minutes).

See [PERFORMANCE.md](PERFORMANCE.md) for detailed optimization information.

## Quick Start

For a fresh Raspberry Pi, run this one-liner to bootstrap the entire system:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/oduvan/webquiz-ansible/master/bootstrap.sh)"
```

To use a specific branch:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/oduvan/webquiz-ansible/master/bootstrap.sh)" -- develop
```

## Manual Usage

If you prefer to install prerequisites manually, first install Ansible:

```bash
sudo apt update && sudo apt install ansible git
```

Then run ansible-pull:

```bash
ansible-pull -U https://github.com/oduvan/webquiz-ansible.git site.yml
```

## What it does

- Updates the package cache and upgrades all system packages
- Installs essential packages (git, curl, vim, htop, unzip, python3-aiohttp)
- Enables SSH service
- Installs and configures nginx web server
- Creates user 'oduvan' with sudo access
- Installs WebQuiz (the Go version) as one program file, `/usr/local/bin/webquiz`
- Configures exfat partition mounting at /mnt/data
- Installs hotspot management scripts and services
- Serves a Wi-Fi setup page when the device has no network (see below)
- Lets you change the Wi-Fi settings in the WebQuiz file manager (see below)
- Shows its IP address and Wi-Fi network as its Bluetooth name for 10 minutes
  after boot (see below)
- **Configures an ansible-pull service that runs once at every boot**, logging
  to `/mnt/data/ansible-pull.log`

## Automatic Updates

`ansible-pull.service` runs **once per boot**. It pulls this repository and
applies any changes, so a device picks up new configuration when it is next
restarted.

> **It does not run on a schedule.** There is no timer and no cron entry, so a
> running device will not notice a new commit until it reboots. To apply a
> change to a device that is already up, either reboot it or run the pull by
> hand:
>
> ```bash
> sudo systemctl start ansible-pull
> ```
>
> That is a `Type=oneshot` service, so the command blocks for the few minutes
> the run takes. Add `--no-block` to return immediately.

### Reading the log

`/mnt/data/ansible-pull.log` holds **one run**: the wrapper empties it as each
run starts and copies the previous one to `ansible-pull.log.prev`. The run is
bracketed by its own markers, so you can see at a glance when it ran, against
which branch, and how it ended:

```
=== ansible-pull run started 2026-10-28 09:55:02Z ===
=== branch: master ===
...
=== ansible-pull finished successfully 2026-10-28 09:57:31Z ===
```

The systemd journal is still the authority on when the service actually ran
(`journalctl -b -u ansible-pull`); the log file is the output of the run.

## Branch Configuration

The system supports configurable Git branches for ansible-pull:

- **Bootstrap with specific branch**: Pass the branch name as an argument to the bootstrap script
- **Branch persistence**: The selected branch is stored in `/mnt/data/ansible-branch`
- **Automatic updates**: The ansible-pull service reads the branch from the stored file
- **Default behavior**: Uses 'master' branch if no branch file exists

### Examples

```bash
# Bootstrap with master branch (default)
bootstrap.sh

# Bootstrap with develop branch
bootstrap.sh develop

# Bootstrap with feature branch
bootstrap.sh feature/my-feature

# Show help
bootstrap.sh --help
```

### Manual Branch Change

To change the branch on an existing system:

```bash
echo "new-branch-name" | sudo tee /mnt/data/ansible-branch
```

The next ansible-pull run will use the new branch.

## WebQuiz Version

The device runs the Go version of WebQuiz from the
[webquiz-go releases](https://github.com/oduvan/webquiz-go/releases). The
version is one line in `site.yml`:

```yaml
webquiz_version: "2.1.0"
```

To test another version, change that line on a branch and point one device at
the branch (see "Manual Branch Change" above). The other devices stay on
`master`.

A new version is installed during the ansible-pull run, but the quiz that is
already running is not stopped. The new version starts at the next boot.

The files on the data partition (quizzes, results, `server.conf`) are the same
for the Go version and the older Python version. The old Python version in
`/home/oduvan/venv_webquiz` is no longer used, but it is not deleted.

## Wi-Fi Setup Page

A device with no `wifi.conf`, or one whose configured network does not answer,
starts its own hotspot and serves a page for entering Wi-Fi details. This is the
normal path for a freshly flashed card: it has no network configuration at all.

**How to use it**

1. Power the device on and wait about a minute.
2. Join the Wi-Fi network it creates. With no configuration at all this is
   **`webquiz-setup`**, open, no password. If the device already had a
   `HOTSPOT_SSID` in its config, it keeps that name and password instead.
3. A setup page should open by itself. If it does not, go to
   **http://10.42.0.1/wifi/**.
4. Pick a network you saved earlier, or press **Scan for networks** and enter
   the password. Naming it keeps it in the list for next time.
5. Choose how the device gets its address:
   - **Automatic** (the default). The network name and password are all you
     need: the router gives the address. To find that address after the
     reboot, scan for Bluetooth devices from a phone or laptop: for 10 minutes
     after each boot, the device's Bluetooth name shows its address and network
     (see [Finding the Device with Bluetooth](#finding-the-device-with-bluetooth)).
     The router may give a different address after a later reboot.
   - **Fixed address**. You type the address, and it never changes. Use this
     when people need to reach the device at the same address every time.

   For a fixed address, all four boxes come prefilled so you edit rather than
   type. The values are taken from the first of these that has an address,
   and the form says which one it used:

   | Source | When |
   |--------|------|
   | This device's own active config | It has been on a network before |
   | The most recently saved network | Nothing active, but something saved |
   | `192.168.1.50` / `192.168.1.1` | A device with no history at all |

   The last row is only a shape to edit - replace it with addresses from your
   own network.
6. Press **Test and save**.

**Editing quizzes from the setup page**

The quiz server starts whether or not the device found a network, so the admin
panel works on the setup hotspot too. The setup page carries an **Edit quizzes**
link for it, and the address is **http://10.42.0.1/admin/** if you would rather
type it. It asks for the master key from `/mnt/data/webquiz/server.conf`.

The link opens a new tab on purpose. Testing Wi-Fi details takes the radio down
for up to a minute, and the setup page has to stay open to show you the result.

**Fixing a network that did not connect**

A network you submit is saved even when the test fails, so one wrong word does
not cost you the address fields as well. Press **Edit** on it in the saved list:
the form reloads with its name, network name and address already filled in, and
an empty password box. Type the password again and press **Test and update** -
saving under the same name replaces the old entry rather than adding a second
one. Passwords are never sent back to the browser, which is why that box starts
empty.

**What happens during a test**

The device has one radio, and the hotspot is using it. Testing credentials
means dropping that hotspot, so the page stops responding for up to a minute.
Stay joined to the hotspot; it comes back on its own, whether the test passed or
failed, and the page then shows the result.

- **Connected** - the network is written to `/mnt/data/wifi.conf` and a
  **Reboot** button appears. After the reboot the device joins the network on
  its own and the hotspot disappears.
- **Failed** - `wifi.conf` is left alone and the page explains why: the network
  was not found, or the password was refused. Try again.

**Where things are kept**

| Path | What it is |
|------|------------|
| `/mnt/data/wifi.conf` | The active network, read at boot. Only written after a successful test. |
| `/mnt/data/wifi/` | Networks you saved, one file per network, same format. |
| `/run/wifi-setup-status.json` | The result of the last test. Cleared on reboot. |

Both config formats match [`files/wifi.conf.example`](files/wifi.conf.example),
so you can also write them by hand from any computer that can read the card.
A file without the `IPADDR`, `GATEWAY` and `DNS` lines uses an automatic
address (DHCP). This is what the setup page writes when you pick
**Automatic**.

> **For a fixed address, pick one your router will not hand out.** A static address inside the
> router's DHCP pool can be leased to another device while this one is off, and
> then two machines answer on it. That shows up as changing SSH host keys and
> both devices becoming intermittently unreachable. Either choose an address
> outside the pool, or reserve it for this device in the router.

**Note on access.** The setup page has no password: anyone who can join the
hotspot can change the device's network settings. It therefore runs *only* while
the recovery hotspot is up. It is not started when the device is on a normal
network, and not started when you asked for hotspot-only mode by setting
`HOTSPOT_SSID` without an `SSID` - in that case students are on the network and
the captive portal keeps showing the quiz.

## Wi-Fi Tab in the File Manager

The setup page above works only while the device has no network. To change the
settings of a device that is already on a network, open the WebQuiz file manager
(`http://<address of the device>/files/`), enter the master key and choose the
**Wi-Fi** tab. It works with the same files as the setup page: the active
network in `/mnt/data/wifi.conf` and the saved networks in `/mnt/data/wifi/`.

- Every network can be changed in a form or as text: the name, the password, an
  automatic or fixed address, and, for the active settings, the hotspot.
- **Use** puts a saved network into `wifi.conf` and keeps the hotspot. If the
  network that was there is not saved yet, it is saved first.
- The tab only writes the files. It does not test the network. The new settings
  work after the next reboot. If the device cannot join the network then, it
  starts its hotspot with the setup page, as described above.
- The form never shows the saved passwords. The text does, because it is the
  whole file.
- The text may have only notes and the settings of `wifi.conf.example`, because
  `start-hotspot.sh` runs the file as root. Commands are refused.
- `start-hotspot.sh` turns the tab on: it gives WebQuiz the path of the file in
  the variable `WEBQUIZ_WIFI_CONF`. WebQuiz runs on any computer, so without the
  variable it does not know that this is a Raspberry Pi. It finds the folder
  `wifi/` next to that file.
- It needs a WebQuiz version newer than 2.1.0. An older version ignores the
  variable and has no such tab.

## Finding the Device with Bluetooth

After the device joins a network, it is hard to tell which network it picked
and what address it got. To answer that, the device puts both into its
Bluetooth name:

```
192.168.1.100 SchoolWiFi   on a Wi-Fi network
10.42.0.1 webquiz-setup    running a hotspot: join it and open the address
webquiz no network         not connected, or no address yet
```

Scan for Bluetooth devices from a phone or laptop to see it. Android phones and
laptops show it in their normal Bluetooth settings. iPhones do not list it in
Settings, but scanner apps such as nRF Connect or LightBlue show it.

- The name follows the network: a NetworkManager hook
  (`/etc/NetworkManager/dispatcher.d/90-bt-name`) reruns `bt-name.service` on
  every Wi-Fi change.
- Pairing is off, so nobody can pair with the device.
- To save power, `bt-name-off.timer` switches Bluetooth off 10 minutes after
  boot. Change `OnBootSec=` in `files/systemd/bt-name-off.timer` to make that
  time longer or shorter. The next boot shows the name again.

The script is `files/scripts/bt-name.sh`.

## Image Pre-configuration

For automated deployment at scale, you can pre-configure Raspberry Pi OS images before flashing to SD cards using the `inject-ansible-pull.sh` script:

```bash
# Download and modify a Raspberry Pi OS image
sudo ./inject-ansible-pull.sh 2023-12-05-raspios-bookworm-arm64.img

# Use a specific branch for development
sudo ./inject-ansible-pull.sh --branch develop my-pi-image.img

# Show help
./inject-ansible-pull.sh --help
```

The script will:
1. Mount the provided Raspberry Pi OS image file
2. Inject the bootstrap script and existing ansible-pull services
3. Configure a first-boot systemd service using the existing infrastructure
4. Enable automatic ansible-pull timer for ongoing updates

**Requirements for image injection:**
- Must run as root (uses loop devices and mounting)
- Requires `losetup`, `kpartx`, `mount`, and `umount` utilities
- Image must be a valid Raspberry Pi OS Bookworm image file

After flashing the modified image to an SD card, the Raspberry Pi will automatically configure itself on first boot using ansible-pull.

## Customization

You can override variables by creating `group_vars/all.yml` or `host_vars/localhost.yml`:

```yaml
timezone: "America/New_York"
```

## Project Structure

```
├── ansible.cfg                    # Ansible configuration
├── site.yml                      # Main playbook
├── bootstrap.sh                   # Bootstrap script for fresh systems
├── inject-ansible-pull.sh         # Image injection script
├── inventory/
│   └── localhost                 # Local inventory
├── playbooks/
│   └── raspberry-pi.yml          # Pi-specific tasks
├── files/
│   ├── systemd/                  # Systemd service files
│   ├── scripts/                  # Helper scripts
│   ├── nginx/                    # Nginx configuration
│   └── webquiz/                  # Webquiz configuration
├── group_vars/                   # Group variables
├── host_vars/                    # Host variables
└── roles/                        # Custom roles
```