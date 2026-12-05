#!/usr/bin/bash

# Reseam (.reseam) bundles: when the repo has no patches.json, the patch list comes straight from the bundle's signed
# metadata through the Reseam CLI (`reseam bundle list --json`), no Java or APK needed. The result has the same shape as
# the other sources ([{pkgName, versions, patches, options, descriptions}]).

# The signer key the bundle declares. Used as --trust when patching, so a bundle is only ever trusted for its own signer.
reseamSignerKey() {
    "$1" bundle list "$2" --json 2> /dev/null | jq -r '.bundles[0].public_key // empty' 2> /dev/null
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

    if "$CLI_FILE" bundle list "$PATCHES_FILE" --json 2> /dev/null | reseamListToPatchesJson > "$_tmp" && [[ -s "$_tmp" ]]; then
        mv "$_tmp" "$_output_file"
        AVAILABLE_PATCHES=$(cat "$_output_file")
        echo 100
    else
        rm -f "$_tmp"
        notify msg "Failed to read the patches from the Reseam bundle."
        return 1
    fi
}
