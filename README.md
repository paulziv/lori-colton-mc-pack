# LoriColtonCraft modpack

NeoForge, Minecraft 1.21.1. Cobblemon, Create, flowers, animals, decor.

## For players (one-time setup)

You need Minecraft Java Edition (Microsoft account) and one launcher. The pack lives in its own
isolated instance, so it never touches your normal Minecraft install, profiles, or settings.

Get the files from the newest entry under **Releases** on this repo.

### Option 1: Prism Launcher (updates itself on every launch)
1. Install Prism Launcher from prismlauncher.org and sign in with your Microsoft account.
2. Drag `LoriColtonCraft-Prism.zip` into the Prism window (or Add Instance, Import from zip).
3. Launch it. The first launch downloads all mods, which takes a few minutes.
4. After that, every launch checks for new mods and updates them automatically.

### Option 2: Modrinth App (click Update when prompted)
1. Install the Modrinth App from modrinth.com/app and sign in.
2. Add instance, Import from file, choose `LoriColtonCraft.mrpack`.
3. Play. When the pack is updated, re-import the newest `.mrpack`.

## For the server admin

- Upload the contents of `LoriColtonCraft-server-mods.zip` (the `mods` and `config` folders) to the
  server after installing NeoForge 1.21.1 from the host's panel.
- Or let a script do the upload: `scripts/windows/Deploy-ServerMods.ps1` fetches the newest release and
  sends it over SFTP, keeping the old `mods` folder as a dated backup. Use `-DryRun` to preview.
- `scripts/godlike-console-presets.txt` holds optional gamerule commands to paste into the Godlike console
  (no leading slash).

## Windows one-step player install

`scripts/windows/Install-Client.ps1` installs Prism, imports the instance, and adds a desktop shortcut that
joins the server. Put the server address in a file named `server-address.txt` at the repo root and every
player's shortcut picks it up. Mac players: drag `LoriColtonCraft-Prism.zip` into Prism instead.
- Add or remove mods by editing `mods.txt` and running the **Build pack** workflow in the Actions tab.
- Tick "Update all existing mods" to refresh versions. Updating clients and server together matters.
