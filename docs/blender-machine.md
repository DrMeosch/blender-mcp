# Blender machine for blender-mcp

The [blender-mcp image](../README.md) contains only the MCP server. The tools it offers run Python inside a Blender that
you set up on a separate Linux or Windows machine. This guide takes you from nothing to a Blender that the MCP server
can use. Sources: the [upstream readme](https://projects.blender.org/lab/blender_mcp/raw/branch/main/readme.md), the
add-on's source at the pinned release, and the Blender download site.

```
MCP client -> your proxy (checks the token) -> blender-mcp container on the Docker host
                                                  |  TCP BLENDER_PORT (9876), no authentication
                                                  v
                            this machine: Blender + add-on listening on BLENDER_PORT
```

**Security model, read first.** The add-on socket has no authentication and everything sent to it runs as Python with
the rights of the Blender process. Anyone who can reach the port owns that account. So: run Blender as a dedicated
unprivileged account, and allow the port from the Docker host only (firewall steps below). Note that the container
reaches the machine through the Docker host's own address (Docker masquerades the container), so `SERVER_IP` in the
firewall rules is the address of the Docker host. That address is shared by every process and container on that host, so
all of them can reach the socket and run Python here without any token: the proxy's token check only protects the MCP
endpoint, the firewall only keeps out machines other than the Docker host.

## Values used below

| Name | Meaning | Example |
|---|---|---|
| `BLENDER_IP` | Address of this machine that the Docker host can reach; the socket binds to it. This is the container's `BLENDER_HOST` (a name works there too) | `192.0.2.50` |
| `SERVER_IP` | Address of the Docker host that runs the container | `192.0.2.10` |
| port | The container's `BLENDER_PORT` | `9876` |
| Blender | 5.1.2 (the add-on needs 5.1.0 or newer; 5.1.2 is the tested one) | |
| add-on | The same release as the image: its version label, `ARG BLENDER_MCP_VERSION` in the [Dockerfile](../Dockerfile) | `v1.0.3` |

Bind to `BLENDER_IP`, not to all addresses, so the port is not offered on other interfaces (VPN, Docker, Wi-Fi).

## Choose a mode

- **Headless** (recommended, runs as a service, no desktop or GPU needed): `blender --background ... --command blender_mcp`.
  Everything works except the screenshot and `jump_to_*` tools, which need a window.
- **Desktop**: a normal Blender with a window and the add-on's "Auto Start" option. All tools work, but a user session
  must be logged in and Blender running, and anyone using that Blender shares its scene with the model.

Rendering needs no GPU in either mode (EEVEE falls back to Mesa/llvmpipe on Linux, Cycles runs on the CPU), it is just
slow: about 1 minute for a 1080p EEVEE frame on 4 CPU threads.

## Linux (Debian/Ubuntu commands; other distributions need the equivalent packages)

### 1. Install Blender and the add-on

```sh
# Libraries Blender links even in background mode, and Mesa for CPU rendering over EGL. Without libegl1 Blender
# exits on the first render with "Couldn't open libEGL.so.1". git is for fetching the add-on.
sudo apt-get update && sudo apt-get install --no-install-recommends -y \
  ca-certificates curl git xz-utils \
  libegl1 libegl-mesa0 libgl1 libgl1-mesa-dri libgomp1 libsm6 libx11-6 libxfixes3 libxi6 libxkbcommon0 \
  libxrender1 libxxf86vm1

# Blender 5.1.2, verified against the published checksum
cd /tmp
curl -fLO https://download.blender.org/release/Blender5.1/blender-5.1.2-linux-x64.tar.xz
echo "aaccb355f50183979b698bcce7467103a76261b5fa59f4972295842662a285fb  blender-5.1.2-linux-x64.tar.xz" | sha256sum --check --strict
sudo mkdir /opt/blender && sudo tar -xJf blender-5.1.2-linux-x64.tar.xz -C /opt/blender --strip-components=1
sudo ln -s /opt/blender/blender /usr/local/bin/blender

# Dedicated account with its own home for Blender's files, and a directory for .blend files and renders
sudo useradd --system --create-home --home-dir /var/lib/blender-mcp --shell /usr/sbin/nologin blender-mcp
sudo -u blender-mcp mkdir /var/lib/blender-mcp/projects

# The add-on, from the release tag; the commit must be the one pinned in the Dockerfile (BLENDER_MCP_COMMIT)
sudo -u blender-mcp git clone --depth 1 --branch v1.0.3 https://projects.blender.org/lab/blender_mcp.git /var/lib/blender-mcp/src
sudo -u blender-mcp git -C /var/lib/blender-mcp/src rev-parse HEAD     # expect 2cea8d566dde07fbac28a61d698909d69724e853

# Build the extension and install and enable it for that account. BLENDER_USER_RESOURCES keeps all of Blender's
# per-user files in one known place; the service below sets the same variable.
export BLENDER_USER_RESOURCES=/var/lib/blender-mcp/blender
sudo -u blender-mcp --preserve-env=BLENDER_USER_RESOURCES blender --background --factory-startup --command extension build \
  --source-dir /var/lib/blender-mcp/src/addon/blender_mcp_addon --output-dir /var/lib/blender-mcp
sudo -u blender-mcp --preserve-env=BLENDER_USER_RESOURCES blender --online-mode --background --factory-startup --command extension install-file \
  /var/lib/blender-mcp/mcp-1.0.3.zip --repo user_default --enable
```

`--online-mode` is required: the add-on refuses to run while Blender's online access is off, and a headless Blender
starts with it off.

### 2. Firewall first: only the Docker host may connect

Do this before anything listens on the port: the add-on socket has no authentication, so from the moment Blender opens
it every machine that can reach it can run Python as `blender-mcp`. Nothing listens yet, so nothing is exposed while you
work through this step.

```sh
# What is in force now? Is ufw active, and does any rule already allow 9876 (or a range, or "Anywhere") ?
sudo ufw status verbose
sudo ufw status numbered
sudo nft list ruleset 2>/dev/null | grep -n -e 9876 -e 'policy accept'
sudo iptables -S 2>/dev/null | grep -e 9876 -e 'P INPUT ACCEPT'
```

Setting ufw's default to deny does not override an existing allow rule, and ufw applies the first rule that matches, so
remove any rule that allows 9876 or a range containing it (`sudo ufw delete <number>`), and pin the order: allow the
Docker host first, then an explicit deny for everybody else, ahead of any rule added later. Keep SSH reachable first, or
you lock yourself out:

```sh
sudo ufw allow OpenSSH
sudo ufw insert 1 allow from SERVER_IP to any port 9876 proto tcp
sudo ufw insert 2 deny 9876/tcp
sudo ufw default deny incoming
sudo ufw enable
sudo ufw status numbered          # the allow from SERVER_IP is rule 1, the deny of 9876 rule 2, no other rule for 9876
```

With nftables instead, in the `input` chain of your existing `inet filter` table, above any broader accept:

```nft
ip saddr SERVER_IP tcp dport 9876 accept
tcp dport 9876 drop
```

If the machine is a VM, also use the hypervisor's firewall or a security group where you have one. On a different
network (a VPN), use the address the Docker host has on that network for `SERVER_IP`. The socket is plain TCP: source
filtering does not protect it from someone who can watch or alter the traffic, so use it only on a network you trust or
over a VPN.

### 3. Run it as a systemd service

Replace `BLENDER_IP` and `SERVER_IP`, and `9876` if you changed the port. `/etc/systemd/system/blender-mcp.service`
(`IPAddressDeny`/`IPAddressAllow` make systemd itself refuse every peer but the Docker host for this service, a second
layer next to the firewall):

```ini
[Unit]
Description=Blender with the MCP add-on socket
After=network-online.target
Wants=network-online.target

[Service]
User=blender-mcp
Environment=BLENDER_USER_RESOURCES=/var/lib/blender-mcp/blender
WorkingDirectory=/var/lib/blender-mcp/projects
ExecStart=/opt/blender/blender --online-mode --background --command blender_mcp --host BLENDER_IP --port 9876
Restart=on-failure
RestartSec=5
IPAddressDeny=any
IPAddressAllow=SERVER_IP localhost
NoNewPrivileges=true
PrivateTmp=true
ProtectHome=true
ProtectSystem=strict
ReadWritePaths=/var/lib/blender-mcp

[Install]
WantedBy=multi-user.target
```

Enable it, but start it only after step 2 is confirmed, and verify from a second machine right after (see "Verify", step
1):

```sh
sudo systemctl daemon-reload
sudo systemctl enable blender-mcp
sudo systemctl start blender-mcp
systemctl status blender-mcp                 # active (running)
journalctl -u blender-mcp -n 20              # "MCP server started on BLENDER_IP:9876"
```

If the second machine can connect, stop at once (`sudo systemctl stop blender-mcp`) and fix the firewall before going
on.

To start with a scene, add the `.blend` path after `--background` in `ExecStart`. A restart drops anything the model did
not save, so tell it to save under `/var/lib/blender-mcp/projects`.

### Desktop Blender on Linux (optional, instead of the service)

Install Blender as above (or from your distribution), then in Blender: Preferences > System > Network > enable "Allow
Online Access"; Preferences > Get Extensions > the arrow menu > Install from Disk > `mcp-1.0.3.zip` (built as above),
enable it; open the add-on's preferences, set Host to `BLENDER_IP` and Port, tick Auto Start, press Start. Make Blender
start with your session (a `.desktop` file in `~/.config/autostart/`), keep the firewall rule from step 2.

## Windows

Run the commands in an elevated PowerShell where it says so, otherwise in a normal one. `SERVER_IP` and `BLENDER_IP`
are the same values as above.

### 1. Install Blender and the add-on

```powershell
# Blender 5.1.2, portable zip, verified against the published checksum
cd $env:TEMP
Invoke-WebRequest https://download.blender.org/release/Blender5.1/blender-5.1.2-windows-x64.zip -OutFile blender.zip
if ((Get-FileHash blender.zip -Algorithm SHA256).Hash -ne '345bedea7b0acf7cc9666423d8553f9129622aea34ded65c23e8cb70f83f14ff') { throw 'checksum mismatch' }
Expand-Archive blender.zip C:\blender-extract
Move-Item (Get-ChildItem C:\blender-extract).FullName C:\blender          # the single folder inside the zip

# The add-on, from the release tag (needs Git for Windows: winget install Git.Git); the commit must match the Dockerfile
git clone --depth 1 --branch v1.0.3 https://projects.blender.org/lab/blender_mcp.git C:\blender-mcp-src
git -C C:\blender-mcp-src rev-parse HEAD        # expect 2cea8d566dde07fbac28a61d698909d69724e853

& C:\blender\blender.exe --background --factory-startup --command extension build `
  --source-dir C:\blender-mcp-src\addon\blender_mcp_addon --output-dir C:\blender-mcp-src
```

Create a local account that runs Blender and nothing else (a normal user, not an administrator), then install the
add-on for it, so the add-on lands in that account's Blender settings. Replace the password (store it in your password
manager):

```powershell
# elevated
$pw = Read-Host -AsSecureString 'Password for blender-mcp'
New-LocalUser blender-mcp -Password $pw -PasswordNeverExpires -UserMayNotChangePassword -Description 'Runs Blender for blender-mcp'
New-Item -ItemType Directory C:\blender-projects
# Folders under C:\ let every local account write by inheritance: drop that and name who may do what
$me = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$full = '*S-1-5-32-544:(OI)(CI)F', '*S-1-5-18:(OI)(CI)F'          # Administrators, SYSTEM
icacls C:\blender-projects /inheritance:r /grant $full "${me}:(OI)(CI)M" 'blender-mcp:(OI)(CI)M'
icacls C:\blender /inheritance:r /grant $full "${me}:(OI)(CI)RX" 'blender-mcp:(OI)(CI)RX'
icacls C:\blender-mcp-src /inheritance:r /grant $full "${me}:(OI)(CI)M" 'blender-mcp:(OI)(CI)RX'
# install for that account, once: run it as that account
$cred = Get-Credential blender-mcp
Start-Process C:\blender\blender.exe -Credential $cred -WorkingDirectory C:\blender-projects -Wait `
  -ArgumentList '--online-mode','--background','--factory-startup','--command','extension','install-file','C:\blender-mcp-src\mcp-1.0.3.zip','--repo','user_default','--enable'
```

### 2. Firewall first: only the Docker host may connect

Do this before the task starts: the add-on socket has no authentication, so from the moment Blender opens it every
machine that can reach it can run Python as `blender-mcp`.

```powershell
# elevated
New-NetFirewallRule -DisplayName 'Blender MCP from server' -Direction Inbound -Action Allow -Protocol TCP `
  -LocalPort 9876 -RemoteAddress SERVER_IP -Program C:\blender\blender.exe -Profile Any
# Inbound traffic stays blocked for everything else only if the default is Block (it is on a stock Windows):
Get-NetFirewallProfile | Select-Object Name, DefaultInboundAction
# Every other enabled inbound allow rule that could cover TCP 9876 for Blender: any port, or a port or range that
# contains 9876, for any program or a blender.exe in any folder. Windows adds a broad one when you start Blender by
# hand and click "Allow access" in the Defender prompt. Disable or delete what this lists:
$covers9876 = { param($p) $p -eq 'Any' -or ($p -match '^\d+(-\d+)?$' -and [int]($p -split '-')[0] -le 9876 -and 9876 -le [int]($p -split '-')[-1]) }
Get-NetFirewallRule -Direction Inbound -Action Allow -Enabled True | Where-Object DisplayName -ne 'Blender MCP from server' | ForEach-Object {
  $port = $_ | Get-NetFirewallPortFilter; $app = $_ | Get-NetFirewallApplicationFilter; $addr = $_ | Get-NetFirewallAddressFilter
  if ($port.Protocol -in 'Any', 'TCP', '6' -and @($port.LocalPort | Where-Object { & $covers9876 $_ }).Count -gt 0 -and
      ($app.Program -eq 'Any' -or $app.Program -like '*\blender.exe')) {
    [pscustomobject]@{ Name = $_.DisplayName; LocalPort = ($port.LocalPort -join ','); Program = $app.Program; Remote = ($addr.RemoteAddress -join ',') }
  }
}
```

The socket is plain TCP: source filtering does not protect it from someone who can watch or alter the traffic, so use it
only on a network you trust or over a VPN.

### 3. Start it at boot (scheduled task, headless)

```powershell
# elevated; BLENDER_IP as above
$action   = New-ScheduledTaskAction -Execute C:\blender\blender.exe -WorkingDirectory C:\blender-projects `
  -Argument '--online-mode --background --command blender_mcp --host BLENDER_IP --port 9876'
$trigger  = New-ScheduledTaskTrigger -AtStartup
$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -StartWhenAvailable
Register-ScheduledTask -TaskName BlenderMCP -Action $action -Trigger $trigger -Settings $settings `
  -User blender-mcp -Password ([Net.NetworkCredential]::new('', $pw).Password) -RunLevel Limited
```

The account needs the "Log on as a batch job" right, and a new local user may not have it: by default Microsoft
[lists](https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/log-on-as-a-batch-job)
Administrators and, on servers, also Backup Operators and Performance Log Users as its holders. If the task fails to log
on (`LastTaskResult` 2147943785), add `blender-mcp` under Local Security Policy (`secpol.msc`) > Local Policies > User
Rights Assignment > "Log on as a batch job", then start the task again.

Registering the task does not start it. Start it only after step 2 is confirmed, and verify from a second machine right
after (see "Verify", step 1):

```powershell
Start-ScheduledTask BlenderMCP
Get-ScheduledTask BlenderMCP | Get-ScheduledTaskInfo       # LastTaskResult 267009 = running
# If the second machine can connect: Stop-ScheduledTask BlenderMCP, then fix the firewall before going on
```

### Desktop Blender on Windows (optional, instead of the task)

Install Blender (the `.msi` or the zip). Before its first start, do step 2 with `-Program` set to this `blender.exe`:
the rule allows only the program it names, so with the `.msi` (Blender under `C:\Program Files\Blender Foundation\`) use
that path instead of `C:\blender\blender.exe`, and run the conflict check of step 2. Then: Edit > Preferences > System >
Network > "Allow Online Access"; Preferences > Get Extensions > the arrow menu > Install from Disk > `mcp-1.0.3.zip`,
enable it; in the add-on's preferences set Host to `BLENDER_IP` and Port, tick Auto Start, press Start. To start Blender
at logon, put a shortcut to `blender.exe` in `shell:startup`. If a Defender prompt appears, the rule's path does not
match this `blender.exe`: decline the prompt, delete the block rules Windows then adds for it (they win over allow
rules), and fix the rule.

## Verify

1. **First, right after the socket is started: from a second machine that is neither the Docker host nor this one** (your laptop on
   the same network), the port must time out or be refused, and a connection that succeeds is a failure: stop the service
   or task and fix the firewall (Linux `nc -vz -w 5 BLENDER_IP 9876`, Windows `Test-NetConnection BLENDER_IP -Port 9876`).
2. On the Blender machine, the socket listens on `BLENDER_IP` only:
   Linux `ss -ltnp | grep 9876`, Windows `Get-NetTCPConnection -LocalPort 9876 -State Listen`.
3. From the Docker host, the container can reach it (this uses the same name and port the MCP server uses):
   ```sh
   docker exec blender-mcp python -c 'import os, socket; socket.create_connection((os.environ["BLENDER_HOST"], int(os.environ["BLENDER_PORT"])), 5); print("reachable")'
   ```
4. The add-on answers, protocol check by hand from the Docker host (one NUL-terminated JSON request, one reply; expect `"status": "ok"` and the result `{"sum": 2}`; `result` must be a dict):
   ```sh
   printf '{"type":"execute","code":"result = {\\"sum\\": 1 + 1}","strict_json":false}\0' | nc -w 10 BLENDER_IP 9876
   ```
5. End to end through the MCP server, with the Blender version check, from a checkout of this repository on a machine that
   can reach your proxy. The token is read from a file, so that it is in no command line:
   ```sh
   tests/smoke-test.sh https://blender-mcp.example.com ~/.blender-mcp-token 5.1.2
   ```

If a tool fails:

| Message from the tool | Meaning |
|---|---|
| `Name or service not known` | The name in `BLENDER_HOST` does not resolve from the container. Fix it and recreate the container. |
| `Cannot connect to Blender at ...` (refused) | The machine answers but nothing listens: the service or task is not running, or it is bound to another address or port. |
| `timed out` | A firewall drops the traffic: the rule uses the wrong `SERVER_IP`, or the machine is not reachable from the Docker host. |
| log line `Online access must be enabled` | Blender was started without `--online-mode` (or online access is off in the preferences). |
| log line `Address already in use` | Another Blender (for example a desktop one with Auto Start) already holds the port. |
| tools `get_screenshot_*`, `jump_to_*` fail | Expected in headless mode. |

## Upgrade

Keep the add-on and the image on the same release: upgrade the add-on as below, then deploy the new image. The source
folder of the first install is reused (it keeps its permissions), so fetch the new release tag instead of cloning.

Linux:

```sh
sudo systemctl stop blender-mcp
sudo -u blender-mcp git -C /var/lib/blender-mcp/src fetch --depth 1 origin tag v1.0.3
sudo -u blender-mcp git -C /var/lib/blender-mcp/src checkout v1.0.3
sudo -u blender-mcp git -C /var/lib/blender-mcp/src rev-parse HEAD     # expect the commit named in step 1
# Now run the commands of step 1 from "export BLENDER_USER_RESOURCES" to the end of that block, then:
sudo systemctl start blender-mcp
```

Windows:

```powershell
# elevated
Stop-ScheduledTask BlenderMCP
git -C C:\blender-mcp-src fetch --depth 1 origin tag v1.0.3
git -C C:\blender-mcp-src checkout v1.0.3
git -C C:\blender-mcp-src rev-parse HEAD        # expect the commit named in step 1
# Now run the "extension build" command of step 1, and its last two commands (Get-Credential and Start-Process), then:
Start-ScheduledTask BlenderMCP
```

With a desktop Blender, build the new zip the same way, install it from disk as before and restart Blender.

## What was tested and what was not

Tested while this setup was designed, on a Debian 12 x86-64 machine without a GPU or display: the Blender 5.1.2
tarball and its libraries, building and installing the add-on with the commands above (including `--online-mode
--enable` and `BLENDER_USER_RESOURCES`), starting the add-on socket headless with `--command blender_mcp`, and the MCP
server driving it (code execution, EEVEE and Cycles renders, the missing-`libegl1` failure). The
download URLs and checksums were checked against the Blender download site when this guide was written. The Linux upgrade
commands and the request of "Verify" step 4 (sent to `127.0.0.1` without `nc`) were run against a real Blender in a
Debian 12 container, without systemd.

Not tested: the systemd unit and its hardening lines, including `IPAddressDeny`/`IPAddressAllow` (if Blender fails to
start under `ProtectSystem=strict` or cannot be reached by the Docker host, relax those lines first), the firewall
inspection commands, the ufw and nftables rules, everything on Windows (install, the account and `icacls` steps, the
scheduled task, the firewall rule), the desktop modes on both systems, and a real MCP client. Treat the first
run on each system as a test and adjust. The `*_for_cli` tools are not served (the image's [`serve.py`](../serve.py)
leaves them out: they need a Blender next to the MCP server), so nothing on the Blender machine needs to support them.