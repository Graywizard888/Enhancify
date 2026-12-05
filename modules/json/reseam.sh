#!/usr/bin/bash

# Reseam (.reseam) bundles: when the repo has no patches.json, the patch list comes straight from the bundle's signed
# metadata through the Reseam CLI (`reseam bundle list --json`), no Java or APK needed. The result has the same shape as
# the other sources ([{pkgName, versions, patches, options, descriptions}]).

# The Reseam CLI as an absolute path. A relative path is not enough everywhere: Shellterm only starts a program of the app
# folder through the system linker when it is given by its full path, and a relative one fails with "Permission denied".
reseamCli() {
    case "$CLI_FILE" in
        /*) printf '%s' "$CLI_FILE" ;;
        *) printf '%s/%s' "$PWD" "${CLI_FILE#./}" ;;
    esac
}

# What the last failed Reseam CLI call printed (ANSI codes removed, last lines), for the error messages.
RESEAM_LAST_ERROR=""
# JDK root for the Reseam CLI's in-process JVM (it loads lib/server/libjvm.so from JAVA_HOME).
reseamJavaHome() {
    local JAVA_BIN
    if [ -n "${JAVA_HOME:-}" ] && [ -e "$JAVA_HOME/lib/server/libjvm.so" ]; then
        printf '%s' "$JAVA_HOME"
        return 0
    fi
    JAVA_BIN="$(readlink -f "$(command -v java)" 2>/dev/null)" || return 1
    JAVA_BIN="${JAVA_BIN%/bin/java}"
    [ -e "$JAVA_BIN/lib/server/libjvm.so" ] && printf '%s' "$JAVA_BIN"
}

# Tidies the Reseam CLI output before it is shown and logged: drops colour codes and leading timestamps, trims the repeated
# "patch{patch=...}:" prefixes and folds the per-patch "patch skipped" warnings into one summary line each.
reseamLogFilter() {
    awk '
        { gsub(/\033\[[0-9;?]*[A-Za-z]/, "") }
        /patch skipped patch=/ && match($0, /reason="[^"]*"/) {
            reason = substr($0, RSTART + 8, RLENGTH - 9)
            if (!(reason in n)) order[++k] = reason
            n[reason]++
            next
        }
        {
            sub(/^[0-9]+-[0-9]+-[0-9]+T[0-9:.]+Z +/, "")
            sub(/patch\{patch=[^}]*\}: /, "")
            gsub(/rvx-patches\/app\.morphe\.patches\./, "")
            print
            fflush()
        }
        END {
            for (j = 1; j <= k; j++) {
                r = order[j]
                printf "WARN skipped %d patch%s: %s\n", n[r], (n[r] == 1 ? "" : "es"), r
            }
            fflush()
        }
    '
}

reseamLastError() {
    RESEAM_LAST_ERROR=$(sed 's/\x1b\[[0-9;]*m//g' "$1" 2> /dev/null | tail -n 6)
}

# The signer key the bundle declares. Used as --trust when patching, so a bundle is only ever trusted for its own signer.
reseamSignerKey() {
    local err key
    err=$(mktemp) || return 1
    key=$("$(reseamCli)" bundle list "$PATCHES_FILE" --json 2> "$err" | jq -r '.bundles[0].public_key // empty' 2> /dev/null)
    [[ -n "$key" ]] || reseamLastError "$err"
    rm -f "$err"
    printf '%s' "$key"
}

# stdin: `bundle list --json` output. stdout: the Enhancify patches JSON, or with `true` as the argument only the
# per-app patch name -> id maps (used at patch time, since several patches share a display name across apps).
reseamListToPatchesJson() {
    jq -c --argjson IDS_ONLY "${1:-false}" --arg STRING "${STRING:-String}" --arg BOOLEAN "${BOOLEAN:-Boolean}" '
        def opt($pname):
            {
                "patchName":   $pname,
                "key":         .key,
                "title":       (.title // .key),
                "description": (.description // ""),
                "required":    (.required // false),
                "type":        (if .option_type == "bool" then $BOOLEAN else $STRING end),
                "default":     (.default_value.value // null),
                "values":      (
                    if ((.presets // []) | length) > 0 then
                        (.presets | map("\(.value.value) (\(.label))"))
                    else
                        (.valid_values // [])
                    end
                )
            };

        [.patches[] | select(.hidden | not)] as $P |

        ( $P | map(.compatibility.packages // [] | .[].package) | unique ) as $PKGS |

        def entry($pkg):
            [ $P[] | select(
                if $pkg == null then .compatibility.kind == "universal"
                else any(.compatibility.packages // [] | .[]; .package == $pkg) end
            ) ] as $M |
            {
                "pkgName": $pkg,
                "versions": (
                    if $pkg == null then []
                    else [ $M[] | .compatibility.packages[] | select(.package == $pkg) | .versions // [] | .[] ] | unique | sort
                    end
                ),
                "patches": {
                    "recommended": [ $M[] | select(.enabled_by_default) | .name ],
                    "optional":    [ $M[] | select(.enabled_by_default | not) | .name ]
                },
                "options": [ $M[] | .name as $n | (.options // [])[] | opt($n) ],
                "descriptions": ( $M | map({(.name): (.description // "")}) | add // {} )
            };

        def ids($pkg):
            { "pkgName": $pkg, "ids": ( [ $P[] | select(
                if $pkg == null then .compatibility.kind == "universal"
                else any(.compatibility.packages // [] | .[]; .package == $pkg) end
            ) | {(.name): .id} ] | add // {} ) };

        if $IDS_ONLY then [ $PKGS[] | ids(.) ] + [ ids(null) ]
        else [ $PKGS[] | entry(.) ] + [ entry(null) ] end
    '
}

parseJsonFromReseam() {
    local _output_file="assets/${SOURCE}/Patches-${PATCHES_VERSION}.json" _tmp

    if [[ ! -x "$CLI_FILE" ]]; then
        chmod +x "$CLI_FILE" 2> /dev/null
    fi
    if [[ ! -f "$CLI_FILE" || ! -f "$PATCHES_FILE" ]]; then
        notify msg "Reseam CLI or patches file not found."
        return 1
    fi

    mkdir -p "assets/$SOURCE"
    echo 10
    _tmp=$(mktemp) || return 1

    local _err
    _err=$(mktemp) || return 1
    if "$(reseamCli)" bundle list "$PATCHES_FILE" --json 2> "$_err" | reseamListToPatchesJson > "$_tmp" && [[ -s "$_tmp" ]]; then
        mv "$_tmp" "$_output_file"
        : > "$_output_file.cli"
        AVAILABLE_PATCHES=$(cat "$_output_file")
        rm -f "$_err"
        echo 100
    else
        reseamLastError "$_err"
        rm -f "$_tmp" "$_err"
        notify msg "Failed to read the patches from the Reseam bundle.\n\n$RESEAM_LAST_ERROR"
        return 1
    fi
}
