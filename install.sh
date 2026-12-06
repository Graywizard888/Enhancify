#!/data/data/com.termux/files/usr/bin/bash
# Termux (com.termux) or Shellterm (com.gwterm) are supported.
case "$PREFIX:$TERMUX_APP__PACKAGE_NAME:$SHELLTERM_APP_DIR" in
    *com.termux*|*com.gwterm*) ;;
    *) [ -n "$TERMUX_VERSION" ] || { echo -e "Termux/Shellterm not detected !!"; exit 1; } ;;
esac
BIN="$PREFIX/bin/enhancify"
curl -sL "https://github.com/Graywizard888/Enhancify/raw/refs/heads/main/enhancify" -o "$BIN"
# Shellterm exports com.termux paths that only exist inside its translated processes; the shebang needs the real app path.
BASH_PREFIX="$PREFIX"
if [ -n "$SHELLTERM_APP_DIR" ]; then
    REAL_PREFIX="${PREFIX//\/data\/data\/com.termux/${SHELLTERM_APP_DIR%%:*}}"
    [ -x "$REAL_PREFIX/bin/bash" ] && BASH_PREFIX="$REAL_PREFIX"
fi
[ -e "$BIN" ] && sed -i "1s|.*|#!$BASH_PREFIX/bin/bash|" "$BIN" && chmod +x "$BIN" && "$BIN"
