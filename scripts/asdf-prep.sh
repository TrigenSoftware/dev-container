#!/bin/sh

export ASDF_DATA_DIR="$CACHE_DIR/asdf"
export PNPM_HOME="$CACHE_DIR/pnpm"
export PATH="$ASDF_DATA_DIR/shims:$PNPM_HOME:$PATH"

if [ ! -d "$ASDF_DATA_DIR" ]; then
  mkdir -p "$ASDF_DATA_DIR"
  asdf plugin add nodejs https://github.com/asdf-vm/asdf-nodejs.git
  asdf plugin add pnpm https://github.com/jonathanmorley/asdf-pnpm.git
fi

# Unless a store is set, pnpm keeps one on the disk of the project it installs: in the root of
# /workspace, a mount of its own. pnpm 10 and older read the store from rc, pnpm 11 and newer from
# config.yaml only
if [ ! -f "$HOME/.config/pnpm/rc" ]; then
  mkdir -p "$HOME/.config/pnpm"
  echo "store-dir=$PNPM_STORE_PATH" > "$HOME/.config/pnpm/rc"
fi

if [ ! -f "$HOME/.config/pnpm/config.yaml" ]; then
  mkdir -p "$HOME/.config/pnpm"
  echo "storeDir: $PNPM_STORE_PATH" > "$HOME/.config/pnpm/config.yaml"
fi
