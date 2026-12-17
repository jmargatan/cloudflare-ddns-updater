Cloudflare Dynamic DNS (DDNS) Updater
===

Keeps one Cloudflare DNS A record pointed at this host's public IPv4 address.

Every 2 to 5 minutes, at random, a systemd timer runs `cloudflare-ddns-update`, a plain bash and curl
script, once:

1. It asks `https://1.1.1.1/cdn-cgi/trace` for this host's public IPv4 address. Asking by address keeps the
   answer IPv4 even when the host has IPv6.
2. It reads the record from the Cloudflare API.
3. If the two differ, it updates the record's `content` with a `PATCH`.

Every request has a time limit, and systemd stops any run after 90 seconds, so one stuck connection can't stop
the updates. The script prints a line only when it changes the record. Errors make the run fail, and
`systemctl --failed` shows that until the next good run.

Needs `bash`, `curl` 7.76 or newer, and systemd.

# Install

```shell
git clone https://github.com/jmargatan/cloudflare-ddns-updater.git
cd cloudflare-ddns-updater
sudo ./install.sh
```

The first run creates `/etc/cloudflare-ddns.env` (root only, mode 600) and stops. Fill it in:

```shell
CF_API_TOKEN=...   # an API token that can edit DNS in the zone ("Edit zone DNS" template)
CF_ZONE_ID=...     # on the zone's Overview page in the Cloudflare dashboard
CF_RECORD_ID=...   # see below
```

To find the record ID:

```shell
curl -s -H "Authorization: Bearer $CF_API_TOKEN" \
  "https://api.cloudflare.com/client/v4/zones/$CF_ZONE_ID/dns_records?name=home.example.com"
```

Then run `sudo ./install.sh` again. It does one update straight away, so a wrong token or ID shows up there,
and then it enables the timer. Run the same command to install a newer version.

# Check on it

```shell
systemctl list-timers cloudflare-ddns.timer   # when it last ran and runs next
journalctl -u cloudflare-ddns                 # changes and errors
sudo systemctl start cloudflare-ddns          # run it now
```

# Upgrading from the Python version

The old version was one long-running Python process that slept 2 to 5 minutes between checks.
`cloudflare-ddns-updater.service` ran a wrapper script that passed the zone ID, record ID and token as
arguments. It had no request timeouts, so one stuck connection could stop its updates for days.

1. Copy the three arguments from the wrapper script, in that order, into `/etc/cloudflare-ddns.env`.
2. Stop the old service and remove it:

   ```shell
   sudo systemctl disable --now cloudflare-ddns-updater.service
   sudo rm /etc/systemd/system/cloudflare-ddns-updater.service
   ```

3. Run `sudo ./install.sh`.
4. Delete the wrapper script and the old `log/` directory. The wrapper holds the token.

# Tests

```shell
bash test/run.sh
```

The tests run the script against a fake `curl`, so they make no network calls.

by James Margatan
