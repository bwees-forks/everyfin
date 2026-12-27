# Everyfin on your Jellyfin server

This plugin puts Everyfin on your own server. Everybody who has an account there can then watch in a browser, with nothing to install: they open the address of the server with `/everyfin` at its end, such as `http://192.168.1.10:8096/everyfin`.

**It is not out yet.** It comes with one of the next versions of Everyfin. Until then the address in step 2 leads nowhere.

It needs Jellyfin 10.11 or newer, and somebody who may change the settings of the server.

## Installing it

1. Open Jellyfin in a browser, then the Dashboard, and there Plugins and Manage Repositories.
2. Press New Repository. The name can be Everyfin, and this is the URL:

   ```
   https://github.com/zackpollard/everyfin/releases/latest/download/manifest.json
   ```

3. Press Add, and go back to Plugins. Choose Available at the top, then Everyfin, then Install. Jellyfin warns of every plugin that does not come from its own people, so of this one as well.
4. Go to Dashboard and press Restart. Whoever is watching something is interrupted.

Everyfin is there once the server is back. The menu of the Dashboard has it under Plugins, with a button that opens it.

If you use a proxy for your server, there is nothing to change: Everyfin has the same address as Jellyfin itself, also when that ends in a folder.

## New versions

Jellyfin looks for one when it starts and once a day, and installs it by itself. It counts from the next restart on. Whoever has Everyfin open at that moment has to load the page again.

For this, your server asks GitHub for the address from step 2. GitHub sees the internet address of your server, as with every download. The plugin itself asks nobody for anything, and has nothing to do with your films or your accounts.

## Taking it off

Open Plugins, Everyfin, and press Uninstall. After the next restart nothing of it is left. If you do not want it back, also remove it under Manage Repositories.

## Licence

The files in this folder are under the [Mozilla Public License 2.0](../LICENSE), like the rest of Everyfin. The finished package is under the [GNU General Public License, version 3](package/LICENSE), because it is linked against parts of Jellyfin that are. The Mozilla licence allows that. Everyfin is not made by the Jellyfin project.

## Working on it

| Task | Command |
| --- | --- |
| Make the container that it is built and tested in | `tool/setup.sh plugin` |
| Build the package and the catalogue, with the web app in it | `tool/build_plugin.sh` |
| Test its rules | `tool/test_plugin.sh` |
| Have new servers with Jellyfin 10.11 and 12.4 install it, update it and take it off | `tool/test_plugin_in_jellyfin.py` |

After a change to its packages in a `.csproj`, write the lock files anew: `docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -e NUGET_PACKAGES=/tmp/packages -v "$PWD/plugin:/plugin" everyfin-plugin-build dotnet restore /plugin/Everyfin.Tests --force-evaluate -p:ArtifactsPath=/tmp/build`, then make the container again. How it works is in [docs/design.md](../docs/design.md#the-plugin-that-hands-out-the-web-app).
