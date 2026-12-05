#!/usr/bin/bash

CLI_DIR="$HOME/Enhancify/assets"
CLI_DETECTION_FILE="$HOME/Enhancify/cli_detection.json"

cli_arg_detector() {
    local jar
    if [[ "${CLI_FILE:-}" == *.jar && -f "$CLI_FILE" ]]; then
        jar="$CLI_FILE"
    else
        jar=$(find "$CLI_DIR" -maxdepth 1 -name "*.jar" 2>/dev/null | head -1)
    fi

    # The Reseam CLI is no jar and turns split input into an .apks set, so it never does Morphe-style CLI antisplit:
    # report nothing supported (callers then merge splits with APKEditor instead of probing a stale jar in assets/).
    if [[ "${PATCHES_FILE:-}" == *.reseam ]]; then
        jq -n '{unsigned: false, riplib: false, striplibs: false, bytecodemode: false, continueonerror: false}' > "$CLI_DETECTION_FILE"
        export SUPPORTS_UNSIGNED="false" SUPPORTS_RIP_LIB="false" SUPPORTS_STRIP_LIBS="false"
        export SUPPORTS_BYTECODE_MODE="false" SUPPORTS_CONTINUE_ON_ERROR="false"
        return 0
    fi

    local unsigned="false"
    local riplib="false"
    local striplibs="false"
    local bytecodemode="false"
    local continueonerror="false"

    if [[ ! -f "$jar" ]]; then
        jq -n '{unsigned: false, riplib: false, striplibs: false, bytecodemode: false, continueonerror: false}' > "$CLI_DETECTION_FILE"
        export SUPPORTS_UNSIGNED="false"
        export SUPPORTS_RIP_LIB="false"
        export SUPPORTS_STRIP_LIBS="false"
        export SUPPORTS_BYTECODE_MODE="false"
        export SUPPORTS_CONTINUE_ON_ERROR="false"
        return 1
    fi

    local output
    output=$(java -jar "$jar" patch --help 2>&1 || java -jar "$jar" patch 2>&1)

    echo "$output" | grep -qi "\-\-unsigned" && unsigned="true"
    echo "$output" | grep -qi "\-\-rip-lib" && riplib="true"
    echo "$output" | grep -qi "\-\-striplibs" && striplibs="true"
    # Morphe CLI 2.5.0-dev.3 and newer dropped --bytecode-mode (STRIP_FAST is the only mode), and reject it as unknown.
    echo "$output" | grep -qi "\-\-bytecode-mode" && bytecodemode="true"
    echo "$output" | grep -qi "\-\-continue-on-error" && continueonerror="true"

    jq -n \
        --argjson unsigned "$unsigned" \
        --argjson riplib "$riplib" \
        --argjson striplibs "$striplibs" \
        --argjson bytecodemode "$bytecodemode" \
        --argjson continueonerror "$continueonerror" \
        '{unsigned: $unsigned, riplib: $riplib, striplibs: $striplibs, bytecodemode: $bytecodemode, continueonerror: $continueonerror}' > "$CLI_DETECTION_FILE"

    export SUPPORTS_UNSIGNED="$unsigned"
    export SUPPORTS_RIP_LIB="$riplib"
    export SUPPORTS_STRIP_LIBS="$striplibs"
    export SUPPORTS_BYTECODE_MODE="$bytecodemode"
    export SUPPORTS_CONTINUE_ON_ERROR="$continueonerror"

    return 0
}
