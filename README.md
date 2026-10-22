# ZeroTier for the Omarchy bar

Bar widget that shows your ZeroTier node and networks, like the Windows tray client:

- Icon in the bar (dimmed when offline / no network connected), tooltip with a summary
- Popup: node ID and status, every joined network with its status and assigned IPs
- Click an IP, network ID or node ID to copy it (needs `wl-clipboard`)
- Join a network by ID, leave a network, or disconnect without leaving (`allowManaged=0`: keeps the network joined but stops applying its IPs and routes)
- Auto-refresh (default 15 s, configurable) and on open; `r` refreshes

## Install

```bash
# 1. Let zerotier-cli work without sudo (once; asks for your password)
./install-token.sh

# 2. Install the plugin
omarchy plugin add https://github.com/<you>/ZerotierOmarchyPlugin.git   # or symlink this folder:
ln -s "$PWD" ~/.config/omarchy/plugins/felipe.zerotier

omarchy-shell shell rescanPlugins
omarchy plugin enable felipe.zerotier
omarchy bar move felipe.zerotier --section right
```

The plugin folder name must match the id in `manifest.json` (`felipe.zerotier`).

If you use a custom bar plugin (e.g. `felipe.bar`), add `{ "id": "felipe.zerotier" }`
to its layout in `~/.config/omarchy/shell.json` if `omarchy bar move` doesn't apply.
