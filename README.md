# ZeroTier for the Omarchy bar

![ZeroTier popup (mockup with sample data)](preview.png)

*Mockup with sample data; your own networks and addresses appear in the real popup.*

Bar widget that shows your ZeroTier node and networks, like the Windows tray client:

- Icon in the bar (dimmed when the node is offline or no network has managed IPs active), tooltip with a summary
- Popup: node ID and status, every joined network with its status and assigned IPs
- Click an IP, network ID or node ID to copy it (needs `wl-clipboard`)
- Join a network by ID or leave it. "Disable managed IPs" sets `allowManaged=0`: the network stays joined and its interface stays up, but the IPs and routes assigned by the network are no longer applied. It does **not** disconnect the interface or block traffic on addresses you configured manually; use "Leave" for that
- Auto-refresh (default 15 s, configurable) and on open; `r` refreshes. While the popup is closed it polls no faster than every 30 s, only to keep the bar icon current
- Leaving a network asks for a second click to confirm
- English and Spanish (`i18n/`); other languages fall back to English

## Install

```bash
# 1. Let zerotier-cli work without sudo (once; asks for your password)
./install-token.sh

# 2. Install the plugin
omarchy plugin add https://github.com/pipefunk/ZerotierOmarchyPlugin.git   # or symlink this folder:
ln -s "$PWD" ~/.config/omarchy/plugins/io.github.pipefunk.zerotier

omarchy-shell shell rescanPlugins
omarchy plugin enable io.github.pipefunk.zerotier
omarchy bar move io.github.pipefunk.zerotier --section right
```

The plugin folder name must match the id in `manifest.json` (`io.github.pipefunk.zerotier`).

If you use a custom bar plugin (e.g. `yourname.bar`), add `{ "id": "io.github.pipefunk.zerotier" }`
to its layout in `~/.config/omarchy/shell.json` if `omarchy bar move` doesn't apply.

## Security

- Everything shown comes from `zerotier-cli -j` and is validated and size-limited first (network IDs must be 16 hex digits, names are truncated, at most 32 networks); all text is rendered as plain text.
- Commands are run as argument lists, never through a shell string, except the fixed `zerotier-cli` queries.
- Every `zerotier-cli` call has a deadline (`timeout`: 5 s per query, 10 s per action) and capped output (`head -c`); a refresh is only used if both queries exit 0, and watchdog timers clear the busy state if a process hangs or fails to start.
- The only network access is the local ZeroTier service; the plugin makes no internet requests.

## Uninstall

```bash
omarchy plugin disable io.github.pipefunk.zerotier
omarchy plugin remove io.github.pipefunk.zerotier        # if installed with `omarchy plugin add`
rm ~/.config/omarchy/plugins/io.github.pipefunk.zerotier  # if you symlinked the folder

# Optional: remove the auth token copy created by install-token.sh
./install-token.sh --remove   # or: rm ~/.zeroTierOneAuthToken
```

This only removes the plugin. ZeroTier itself (`zerotier-one`) and the networks you joined are not touched;
leave a network with `zerotier-cli leave <network id>` or from the plugin's popup.

## Requirements and notes

- `zerotier-one` installed and running (`sudo systemctl enable --now zerotier-one`).
- `wl-clipboard` for the copy actions.
- `install-token.sh` asks for confirmation, then copies the ZeroTier auth token (root-owned) to `~/.zeroTierOneAuthToken`.
  Any process running as your user can then control the local ZeroTier node, so only do this on a machine you trust.
- To add a language, copy `i18n/en.json` to `i18n/<code>.json` and translate the values.

## License

MIT, see `LICENSE`.
