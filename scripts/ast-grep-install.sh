#!/bin/sh
set -e

VERSION="0.51.4"
ARCH=$(uname -m)

if [ "$ARCH" = "x86_64" ]; then
  TARGET="x86_64-unknown-linux-gnu"
elif [ "$ARCH" = "aarch64" ] || [ "$ARCH" = "arm64" ]; then
  TARGET="aarch64-unknown-linux-gnu"
else
  echo "Unsupported architecture: $ARCH"
  exit 1
fi

INSTALL_TEMP=$(mktemp -d)

curl -fL "https://github.com/ast-grep/ast-grep/releases/download/${VERSION}/app-${TARGET}.zip" -o "$INSTALL_TEMP/ast-grep.zip"

# The archive also has ast-grep under its short name, sg. It stays out: in /usr/local/bin it would
# hide /usr/bin/sg, the system command that runs a command with another group
unzip -q "$INSTALL_TEMP/ast-grep.zip" ast-grep -d /usr/local/bin
chmod +x /usr/local/bin/ast-grep

rm -rf "$INSTALL_TEMP"
