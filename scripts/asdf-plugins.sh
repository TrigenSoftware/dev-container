#!/bin/sh
# Adds the asdf plugins to a cache that has none. Several shells can come here at once: on the first
# start VS Code opens one to read the environment and runs postCreateCommand beside it. So the plugins
# are cloned aside and put in place by one rename: the folder is either missing or whole, and whoever
# comes second drops its own copy.
set -e

mkdir -p "$ASDF_DATA_DIR"

PLUGINS_TEMP=$(mktemp -d "$ASDF_DATA_DIR/.plugins.XXXXXX")

trap 'rm -rf "$PLUGINS_TEMP"' EXIT
trap 'exit 1' HUP INT TERM

ASDF_DATA_DIR="$PLUGINS_TEMP" asdf plugin add nodejs https://github.com/asdf-vm/asdf-nodejs.git
ASDF_DATA_DIR="$PLUGINS_TEMP" asdf plugin add pnpm https://github.com/jonathanmorley/asdf-pnpm.git

# -T: into the place of the folder, never inside it. It fails when another shell was first
mv -T "$PLUGINS_TEMP/plugins" "$ASDF_DATA_DIR/plugins" 2> /dev/null || [ -d "$ASDF_DATA_DIR/plugins" ]
