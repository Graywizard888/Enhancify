#!/data/data/com.termux/files/usr/bin/bash
# Termux (com.termux) or Shellterm (com.gwterm) are supported.
case "$PREFIX:$TERMUX_APP__PACKAGE_NAME:$SHELLTERM_APP_DIR" in
    *com.termux*|*com.gwterm*) ;;
    *) [ -n "$TERMUX_VERSION" ] || { echo -e "Termux/Shellterm not detected !!"; exit 1; } ;;
esac
BIN="$PREFIX/bin/enhancify"
curl -sL "https://github.com/Graywizard888/Enhancify/raw/refs/heads/main/enhancify" -o "$BIN"
[ -e "$BIN" ] && sed -i "1s|.*|#!$PREFIX/bin/bash|" "$BIN" && chmod +x "$BIN" && "$BIN"
