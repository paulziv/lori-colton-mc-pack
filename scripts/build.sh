#!/usr/bin/env bash
# Builds or updates the packwiz pack from mods.txt, then exports the
# Modrinth app pack, the Prism auto-update instance, and the server mods zip.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
REPO="${GITHUB_REPOSITORY:-OWNER/REPO}"
BRANCH="${GITHUB_REF_NAME:-main}"
PACK_URL="https://raw.githubusercontent.com/$REPO/$BRANCH/pack/pack.toml"
MC_VERSION="1.21.1"
PACK_NAME="LoriColtonCraft"
REPORT="$DIST/build-report.txt"
LOG="$DIST/packwiz.log"
BOOTSTRAP_URL="https://github.com/packwiz/packwiz-installer-bootstrap/releases/latest/download/packwiz-installer-bootstrap.jar"

mkdir -p "$DIST"
: > "$REPORT"
: > "$LOG"

# Resolve the newest stable NeoForge 21.1.x unless one is pinned
if [ -z "${NEOFORGE_VERSION:-}" ]; then
  NEOFORGE_VERSION="$(curl -fsSL https://maven.neoforged.net/releases/net/neoforged/neoforge/maven-metadata.xml | grep -oE '<version>21\.1\.[0-9]+</version>' | sed -E 's/<[^>]+>//g' | sort -V | tail -n 1)"
fi
if [ -z "$NEOFORGE_VERSION" ]; then
  echo "Could not resolve a NeoForge 21.1.x version" >&2
  exit 1
fi
echo "NeoForge $NEOFORGE_VERSION, Minecraft $MC_VERSION" | tee -a "$REPORT"

mkdir -p "$ROOT/pack"
cd "$ROOT/pack" || exit 1

if [ ! -f pack.toml ]; then
  packwiz init --name "$PACK_NAME" --author "Paul" --version "1.0.0" \
    --mc-version "$MC_VERSION" --modloader neoforge \
    --neoforge-version "$NEOFORGE_VERSION" < /dev/null >> "$LOG" 2>&1 || {
    echo "packwiz init failed" >&2
    cat "$LOG"
    exit 1
  }
fi

# Add every mod listed in mods.txt that is not already in the pack
while IFS= read -r line || [ -n "$line" ]; do
  slug="${line%%#*}"
  slug="$(echo "$slug" | xargs)"
  if [ -z "$slug" ]; then
    continue
  fi
  # A line like id:AbCd1234 adds by Modrinth project ID (for mods whose slug is awkward)
  if [ "${slug#id:}" != "$slug" ]; then
    pid="${slug#id:}"
    if grep -rqs "mod-id = \"$pid\"" mods; then
      echo "KEEP  $slug" >> "$REPORT"
      continue
    fi
    if packwiz modrinth add --project-id "$pid" -y < /dev/null >> "$LOG" 2>&1; then
      echo "ADDED $slug" >> "$REPORT"
    else
      echo "FAIL  $slug  (project ID not found or no compatible NeoForge 1.21.1 build)" >> "$REPORT"
    fi
    continue
  fi
  if [ -f "mods/$slug.pw.toml" ]; then
    echo "KEEP  $slug" >> "$REPORT"
    continue
  fi
  if packwiz modrinth add "$slug" -y < /dev/null >> "$LOG" 2>&1; then
    echo "ADDED $slug" >> "$REPORT"
  else
    echo "FAIL  $slug  (no compatible NeoForge 1.21.1 build, or wrong slug)" >> "$REPORT"
  fi
done < "$ROOT/mods.txt"

# Update everything already in the pack when asked
if [ "${UPDATE_MODS:-false}" = "true" ]; then
  packwiz update --all -y < /dev/null >> "$LOG" 2>&1
fi

packwiz refresh >> "$LOG" 2>&1

# 1) Modrinth app / any .mrpack-capable launcher
packwiz modrinth export -o "$DIST/$PACK_NAME.mrpack" >> "$LOG" 2>&1 || echo "mrpack export FAILED" >> "$REPORT"

# 2) Server mods: let packwiz-installer pull server-side mods from a local copy of the pack
SERVER_DIR="$DIST/server-build"
mkdir -p "$SERVER_DIR"
curl -fsSL -o "$SERVER_DIR/packwiz-installer-bootstrap.jar" "$BOOTSTRAP_URL"
(packwiz serve > /dev/null 2>&1 &)
for i in $(seq 1 30); do
  if curl -fsS "http://localhost:8080/pack.toml" > /dev/null 2>&1; then
    break
  fi
  sleep 1
done
(cd "$SERVER_DIR" && java -jar packwiz-installer-bootstrap.jar -g -s server "http://localhost:8080/pack.toml" >> "$LOG" 2>&1) || echo "server install FAILED" >> "$REPORT"
pkill -f "packwiz serve" || true
rm -f "$SERVER_DIR/packwiz-installer-bootstrap.jar" "$SERVER_DIR/packwiz.json"
(cd "$SERVER_DIR" && zip -qr "$DIST/$PACK_NAME-server-mods.zip" .)
rm -rf "$SERVER_DIR"

# 3) Prism Launcher instance that updates itself on every launch
INST="$DIST/prism-instance"
mkdir -p "$INST/minecraft"
curl -fsSL -o "$INST/minecraft/packwiz-installer-bootstrap.jar" "$BOOTSTRAP_URL"
printf '%s\n' \
  'InstanceType=OneSix' \
  "name=$PACK_NAME" \
  'OverrideCommands=true' \
  "PreLaunchCommand=\"\$INST_JAVA\" -jar packwiz-installer-bootstrap.jar $PACK_URL" \
  'OverrideMemory=true' \
  'MinMemAlloc=2048' \
  'MaxMemAlloc=6144' > "$INST/instance.cfg"
printf '%s\n' \
  '{' \
  '  "components": [' \
  '    { "important": true, "uid": "net.minecraft", "version": "'"$MC_VERSION"'" },' \
  '    { "uid": "net.neoforged", "version": "'"$NEOFORGE_VERSION"'" }' \
  '  ],' \
  '  "formatVersion": 1' \
  '}' > "$INST/mmc-pack.json"
(cd "$INST" && zip -qr "$DIST/$PACK_NAME-Prism.zip" .)
rm -rf "$INST"

echo "---- build report ----"
cat "$REPORT"
