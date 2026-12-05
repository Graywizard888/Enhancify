bundleParser() {
    local SOURCES_FILE="$HOME/Enhancify/bundle_patcher_sources.json"
    [ -f "$SOURCES_FILE" ] || echo '{}' > "$SOURCES_FILE"

    ASSETS_FETCHED=false
    unset PATCHES_PARSED_SOURCE PATCHES_PARSED_VERSION

    local BUNDLE_FILE=""
    local bundle_mode=""

    while true; do
        BUNDLE_FILE=""
        bundle_mode=""

        local choice
        choice=$("${DIALOG[@]}" \
            --begin 2 0 \
            --title '| Bundle Patcher |' \
            --ok-label "Select" \
            --cancel-label "Back" \
            --menu "\nSelect an option:" \
            -1 -1 3 \
            "1" "Import from URL" \
            "2" "Import from JSON File" \
            "3" "Sources" \
            2>&1 >/dev/tty)

        [ $? -ne 0 ] && return 1

        case "$choice" in
            1)
                local import_type
                import_type=$("${DIALOG[@]}" \
                    --begin 2 0 \
                    --title '| Import from URL |' \
                    --ok-label "Select" \
                    --cancel-label "Back" \
                    --menu "\nSelect URL type:" \
                    -1 -1 2 \
                    "1" "GitHub Raw URL (.json)" \
                    "2" "Brosssh API" \
                    2>&1 >/dev/tty)

                [ $? -ne 0 ] && continue

                case "$import_type" in
                    1)
                        local input_url
                        tput cnorm
                        input_url=$("${DIALOG[@]}" \
                            --begin 2 0 \
                            --title '| Import from URL |' \
                            --ok-label "Next" \
                            --cancel-label "Back" \
                            --inputbox "\nEnter Bundle JSON URL:\n(Must start with https://raw.githubusercontent.com/ and end with .json)" \
                            -1 -1 "" \
                            2>&1 >/dev/tty)
                        tput civis

                        [ $? -ne 0 ] && continue

                        input_url=$(echo "$input_url" | xargs)

                        if [[ ! "$input_url" =~ ^https://raw\.githubusercontent\.com/.+\.json$ ]]; then
                            notify msg "URL Validation Failed\nCheck Entered URL\n\nURL must start with:\nhttps://raw.githubusercontent.com/\nand end with .json"
                            continue
                        fi

                        local test_tmp="$HOME/Enhancify/.url_test_tmp.json"
                        if ! "${CURL[@]}" -sL -o "$test_tmp" "$input_url" 2>/dev/null; then
                            notify msg "URL Validation Failed\nCheck Entered URL\n\nFailed to download from URL."
                            rm -f "$test_tmp"
                            continue
                        fi

                        if [ ! -s "$test_tmp" ] || ! jq empty "$test_tmp" 2>/dev/null; then
                            notify msg "URL Validation Failed\nCheck Entered URL\n\nURL does not return valid JSON."
                            rm -f "$test_tmp"
                            continue
                        fi

                        local test_version test_download_url
                        test_version=$(jq -r '.version // empty' "$test_tmp" 2>/dev/null)
                        test_download_url=$(jq -r '.download_url // empty' "$test_tmp" 2>/dev/null)

                        if [ -z "$test_version" ] || [ -z "$test_download_url" ]; then
                            notify msg "URL Validation Failed\nCheck Entered URL\n\nJSON missing required fields (version or download_url)."
                            rm -f "$test_tmp"
                            continue
                        fi
                        rm -f "$test_tmp"

                        local url_filename
                        url_filename=$(basename "$input_url" .json)

                        local url_source_name="$url_filename"
                        url_source_name="${url_source_name%-morphed-latest-patches-bundle}"
                        url_source_name="${url_source_name%-morphed-stable-patches-bundle}"
                        url_source_name="${url_source_name%-morphed-dev-patches-bundle}"
                        url_source_name="${url_source_name%-latest-patches-bundle}"
                        url_source_name="${url_source_name%-stable-patches-bundle}"
                        url_source_name="${url_source_name%-dev-patches-bundle}"

                        if [ -z "$url_source_name" ] || [ "$url_source_name" == "$url_filename" ]; then
                            url_source_name="$url_filename"
                        fi

                        local tmp_sources
                        tmp_sources=$(jq --arg name "$url_source_name" --arg url "$input_url" \
                            '.[$name] = $url' "$SOURCES_FILE" 2>/dev/null)

                        if [ -n "$tmp_sources" ]; then
                            echo "$tmp_sources" > "$SOURCES_FILE"
                            notify msg "Source '$url_source_name' saved successfully!\n\nYou can now use it from 'Sources' menu."
                        else
                            notify msg "Failed to save source!"
                        fi
                        ;;

                    2)
                        local brosssh_input_url
                        tput cnorm
                        brosssh_input_url=$("${DIALOG[@]}" \
                            --begin 2 0 \
                            --title '| Brosssh API - Direct URL |' \
                            --ok-label "Next" \
                            --cancel-label "Back" \
                            --inputbox "\nEnter Brosssh API URL:\n(Must start with https://revanced-external-bundles.brosssh.com/)" \
                            -1 -1 "" \
                            2>&1 >/dev/tty)
                        tput civis

                        [ $? -ne 0 ] && continue

                        brosssh_input_url=$(echo "$brosssh_input_url" | xargs)

                        if [[ ! "$brosssh_input_url" =~ ^https://revanced-external-bundles\.brosssh\.com/ ]]; then
                            notify msg "URL Validation Failed\nCheck Entered URL\n\nURL must start with:\nhttps://revanced-external-bundles.brosssh.com/"
                            continue
                        fi

                        notify info "Validating Brosssh API URL..."

                        local brosssh_tmp="$HOME/Enhancify/.url_test_tmp.json"
                        if ! "${CURL[@]}" -sL -o "$brosssh_tmp" "$brosssh_input_url" 2>/dev/null; then
                            notify msg "Brosssh API Validation Failed\n\nFailed to connect.\nCheck URL and try again."
                            rm -f "$brosssh_tmp"
                            continue
                        fi

                        if [ ! -s "$brosssh_tmp" ] || ! jq empty "$brosssh_tmp" 2>/dev/null; then
                            notify msg "Brosssh API Validation Failed\n\nInvalid or empty response.\nCheck the URL."
                            rm -f "$brosssh_tmp"
                            continue
                        fi

                        local brosssh_version brosssh_dl_url
                        brosssh_version=$(jq -r '.version // empty' "$brosssh_tmp" 2>/dev/null)
                        brosssh_dl_url=$(jq -r '.download_url // empty' "$brosssh_tmp" 2>/dev/null)

                        if [ -z "$brosssh_version" ] || [ -z "$brosssh_dl_url" ]; then
                            notify msg "Brosssh API Validation Failed\n\nResponse missing required fields\n(version or download_url).\nCheck the URL."
                            rm -f "$brosssh_tmp"
                            continue
                        fi
                        rm -f "$brosssh_tmp"

                        local brosssh_source_name
                        brosssh_source_name=$(echo "$brosssh_input_url" | grep -oP 'bundle/[^/]+/\K[^/]+')
                        [ -z "$brosssh_source_name" ] && brosssh_source_name=$(echo "$brosssh_input_url" | grep -oP 'bundle/\K[^/]+')

                        local tmp_sources
                        tmp_sources=$(jq --arg name "$brosssh_source_name" --arg url "$brosssh_input_url" \
                            '.[$name] = $url' "$SOURCES_FILE" 2>/dev/null)

                        if [ -n "$tmp_sources" ]; then
                            echo "$tmp_sources" > "$SOURCES_FILE"
                            notify msg "Source '$brosssh_source_name' saved!\n\nVersion : $brosssh_version\n\nAvailable from 'Sources' menu."
                        else
                            notify msg "Failed to save source!"
                        fi
                        ;;
                esac
                continue
                ;;

            2)
                local internalStorage="$HOME/storage/shared"
                [ -d "$internalStorage" ] || internalStorage="$HOME"
                local currentPath="$internalStorage"
                local newPath=""
                local exitstatus=0

                while [ ! -f "$newPath" ]; do
                    currentPath=${currentPath:-$internalStorage}
                    local dirList=()
                    local files=()
                    local num=0

                    while read -r itemName; do
                        if [ -d "$currentPath/$itemName" ]; then
                            files+=("$itemName")
                            local itemNameDisplay="$itemName"
                            [ "${#itemName}" -gt $(("$(tput cols)" - 24)) ] &&
                                itemNameDisplay="${itemName:0:$(("$(tput cols)" - 34))}...${itemName: -10}"
                            dirList+=("$((++num))" "$itemNameDisplay/" "DIR: $itemName/")
                        elif [[ "${itemName,,}" =~ \.json$ ]]; then
                            files+=("$itemName")
                            local itemNameDisplay="$itemName"
                            [ "${#itemName}" -gt $(("$(tput cols)" - 24)) ] &&
                                itemNameDisplay="${itemName:0:$(("$(tput cols)" - 34))}...${itemName: -10}"
                            dirList+=("$((++num))" "$itemNameDisplay" "FILE: $itemName")
                        fi
                    done < <(LC_ALL=C ls -1 --group-directories-first "$currentPath" 2>/dev/null)

                    if [ ${#dirList[@]} -eq 0 ]; then
                        dirList+=("1" "Directory Empty" "No files or subdirectories")
                    fi

                    local pathIndex
                    pathIndex=$("${DIALOG[@]}" \
                        --begin 2 0 \
                        --title '| Import Bundle - Select JSON File |' \
                        --item-help \
                        --ok-label "Select" \
                        --cancel-label "Back" \
                        --menu "Use arrow keys to navigate\nCurrent Path: $currentPath/" \
                        $(( $(tput lines) - 3 )) -1 15 \
                        "${dirList[@]}" \
                        2>&1 >/dev/tty)

                    exitstatus=$?
                    [ "$exitstatus" -eq 1 ] && break

                    if [[ "${dirList[$(($pathIndex*3-1))]}" == "Directory Empty" ]]; then
                        continue
                    fi

                    newPath="${files[$pathIndex-1]}"
                    newPath="$currentPath/$newPath"

                    if [ -d "$newPath" ]; then
                        currentPath="$newPath"
                        newPath=""
                    fi
                done

                [ "$exitstatus" -eq 1 ] && continue

                BUNDLE_FILE="$newPath"
                bundle_mode="file"
                ;;

            3)
                local source_names=()
                local source_urls=()
                local sourceList=()
                local snum=0

                while IFS=$'\t' read -r sname surl; do
                    source_names+=("$sname")
                    source_urls+=("$surl")
                    sourceList+=("$((++snum))" "$sname")
                done < <(jq -r 'to_entries[] | [.key, .value] | @tsv' "$SOURCES_FILE" 2>/dev/null)

                if [ ${#sourceList[@]} -eq 0 ]; then
                    notify msg "No saved sources found!\nImport a URL first."
                    continue
                fi

                local sourceIndex
                sourceIndex=$("${DIALOG[@]}" \
                    --begin 2 0 \
                    --title '| Bundle Patcher - Sources |' \
                    --ok-label "Select" \
                    --cancel-label "Back" \
                    --menu "\nSaved Sources:" \
                    -1 -1 15 \
                    "${sourceList[@]}" \
                    2>&1 >/dev/tty)

                [ $? -ne 0 ] && continue

                local selected_source="${source_names[$sourceIndex-1]}"
                local selected_url="${source_urls[$sourceIndex-1]}"

                local source_action
                source_action=$("${DIALOG[@]}" \
                    --begin 2 0 \
                    --title "| $selected_source |" \
                    --ok-label "Select" \
                    --cancel-label "Back" \
                    --menu "\nChoose action:" \
                    -1 -1 3 \
                    "1" "Download" \
                    "2" "Rename" \
                    "3" "Remove" \
                    2>&1 >/dev/tty)

                [ $? -ne 0 ] && continue

                case "$source_action" in
                    1)
                        SOURCE="$selected_source"

                        notify info "Downloading bundle JSON for '$selected_source'..."
                        local temp_bundle="$HOME/Enhancify/${selected_source}-bundle.json"

                        if ! "${CURL[@]}" -sL -o "$temp_bundle" "$selected_url" 2>/dev/null; then
                            notify msg "Failed to download bundle JSON!\nCheck your network and URL."
                            continue
                        fi

                        if [ ! -s "$temp_bundle" ] || ! jq empty "$temp_bundle" 2>/dev/null; then
                            notify msg "Downloaded file is invalid or empty!\nCheck the URL."
                            rm -f "$temp_bundle"
                            continue
                        fi

                        BUNDLE_FILE="$temp_bundle"
                        bundle_mode="source"
                        ;;

                    2)
                        local new_source_name
                        tput cnorm
                        new_source_name=$("${DIALOG[@]}" \
                            --begin 2 0 \
                            --title '| Rename Source |' \
                            --ok-label "Rename" \
                            --cancel-label "Back" \
                            --inputbox "\nEnter new name for '$selected_source':" \
                            -1 -1 "$selected_source" \
                            2>&1 >/dev/tty)
                        tput civis

                        [ $? -ne 0 ] && continue

                        new_source_name=$(echo "$new_source_name" | xargs)

                        if [ -z "$new_source_name" ]; then
                            notify msg "Name cannot be empty!"
                            continue
                        fi

                        if [ "$new_source_name" = "$selected_source" ]; then
                            continue
                        fi

                        local renamed_sources
                        renamed_sources=$(jq --arg old "$selected_source" --arg new "$new_source_name" --arg url "$selected_url" \
                            'del(.[$old]) | .[$new] = $url' "$SOURCES_FILE" 2>/dev/null)

                        if [ -n "$renamed_sources" ]; then
                            echo "$renamed_sources" > "$SOURCES_FILE"
                            notify msg "Source renamed:\n'$selected_source' → '$new_source_name'"
                        else
                            notify msg "Failed to rename source!"
                        fi
                        continue
                        ;;

                    3)
                        "${DIALOG[@]}" \
                            --begin 2 0 \
                            --title '| Remove Source |' \
                            --yes-label "Remove" \
                            --yesno "\nAre you sure you want to remove:\n'$selected_source'?" \
                            -1 -1

                        if [ $? -eq 0 ]; then
                            local removed_sources
                            removed_sources=$(jq --arg name "$selected_source" 'del(.[$name])' "$SOURCES_FILE" 2>/dev/null)
                            if [ -n "$removed_sources" ]; then
                                echo "$removed_sources" > "$SOURCES_FILE"
                                notify msg "Source '$selected_source' removed."
                            else
                                notify msg "Failed to remove source!"
                            fi
                        fi
                        continue
                        ;;
                esac
                ;;
        esac

        [ -n "$BUNDLE_FILE" ] && break
    done

    [ -z "$BUNDLE_FILE" ] && return 1

    if [ "$bundle_mode" == "file" ]; then
        local bundle_basename
        bundle_basename=$(basename "$BUNDLE_FILE" .json)

        local source_name="$bundle_basename"
        source_name="${source_name%-morphed-latest-patches-bundle}"
        source_name="${source_name%-morphed-stable-patches-bundle}"
        source_name="${source_name%-morphed-dev-patches-bundle}"
        source_name="${source_name%-latest-patches-bundle}"
        source_name="${source_name%-stable-patches-bundle}"
        source_name="${source_name%-dev-patches-bundle}"

        if [ -z "$source_name" ] || [ "$source_name" == "$bundle_basename" ]; then
            source_name="$bundle_basename"
        fi

        SOURCE="$source_name"
    fi

    notify info "Processing Bundle MetaData"

    local bundle_version bundle_description bundle_created_at bundle_download_url bundle_sig_url
    bundle_version=$(jq -r '.version // empty' "$BUNDLE_FILE" 2>/dev/null)
    bundle_description=$(jq -r '.description // empty' "$BUNDLE_FILE" 2>/dev/null)
    bundle_created_at=$(jq -r '.created_at // empty' "$BUNDLE_FILE" 2>/dev/null)
    bundle_download_url=$(jq -r '.download_url // empty' "$BUNDLE_FILE" 2>/dev/null)
    bundle_sig_url=$(jq -r '.signature_download_url // empty' "$BUNDLE_FILE" 2>/dev/null)

    if [ -z "$bundle_version" ] || [ -z "$bundle_download_url" ]; then
        notify msg "Invalid bundle file!\nMissing required fields (version or download_url)."
        return 1
    fi

    bundle_description=$(printf '%b' "$bundle_description")

    bundle_description=$(echo "$bundle_description" | \
        sed -E 's/\[([^]]*)\]\(https?:\/\/[^)]*\)/\1/g' | \
        sed -E 's/https?:\/\/[^[:space:]]*//g' | \
        sed -E 's/\( *\)//g' | \
        sed -E 's/  +/ /g')

    bundle_description=$(printf '%s' "$bundle_description" | cat -s)

    bundle_description=$(printf '%s' "$bundle_description" | \
        sed '/./,$!d' | \
        sed -e :a -e '/^\s*$/{ $d; N; ba; }')

    bundle_description=$(printf '%s' "$bundle_description" | \
        sed -E 's/^#{1,6}\s*//g' | \
        sed -E 's/\*{1,2}([^*]+)\*{1,2}/\1/g')

    bundle_description=$(printf '%s' "$bundle_description" | \
        sed -E '/^={2,}$/d')

    "${DIALOG[@]}" \
        --title '| Bundle Details |' \
        --yes-label "Download" \
        --no-label "Back" \
        --yesno "\nSource     : $SOURCE\n\nVersion    : $bundle_version\n\nCreated At : ${bundle_created_at:-N/A}\n\nDescription:\n${bundle_description:-N/A}\n" -1 -1

    [ $? -ne 0 ] && return 1

    local PATCHES_EXT
    case "$bundle_download_url" in
        *.mpp) PATCHES_EXT="mpp" ;;
        *.rvp) PATCHES_EXT="rvp" ;;
        *)     PATCHES_EXT="mpp" ;;
    esac

    rm -f "$HOME/Enhancify/github_api_log.json"

    unset CLI_VERSION CLI_URL CLI_SIZE PATCHES_VERSION PATCHES_URL PATCHES_SIZE JSON_URL
    for var in $(compgen -v | grep "^ASSET_"); do
        unset "$var"
    done

    local GITHUB_TOKEN AUTH_HEADER AUTH_TEXT
    GITHUB_TOKEN=$(read_github_token)
    AUTH_HEADER=""
    AUTH_TEXT=""

    if [ -n "$GITHUB_TOKEN" ]; then
        AUTH_HEADER="Authorization: Bearer $GITHUB_TOKEN"
        AUTH_TEXT="[Authorised]"
    fi

    local CURL_CMD=("${CURL[@]}" \
        --compressed \
        --retry 3 \
        --retry-delay 1 \
        -A "$USER_AGENT_GITHUB" \
        -H "Accept: application/vnd.github+json" \
        -H "X-GitHub-Api-Version: 2022-11-28")

    if [ -n "$AUTH_HEADER" ]; then
        CURL_CMD+=(-H "$AUTH_HEADER")
    fi

    CURL_CMD+=(-D headers.tmp)

    internet || return 1

    if [ "$DISABLE_NETWORK_ACCELERATION" != "on" ]; then
        notify info "Initiating Network Acceleration ...\nFetching Bundle Assets for '$SOURCE'... $AUTH_TEXT"
    else
        notify info "Fetching Bundle Assets for '$SOURCE'... $AUTH_TEXT"
    fi

    "${CURL_CMD[@]}" "https://api.github.com/rate_limit" > response.tmp
    local response_headers=$(<headers.tmp)
    log_github_api_request "https://api.github.com/rate_limit" "$response_headers"
    local remaining
    remaining=$(jq -r '.resources.core.remaining' response.tmp 2>/dev/null)
    rm -f headers.tmp response.tmp

    if [ -z "$remaining" ] || [ "$remaining" -le 1 ]; then
        notify msg "Unable to proceed.\nYou are probably rate-limited at this moment.\nTry again later or use a GitHub token."
        return 1
    fi

    if [ "$bundle_mode" == "source" ] && [ -f "$BUNDLE_FILE" ]; then
        rm -f "$BUNDLE_FILE" 2>/dev/null
    fi

    rm -rf assets 2>/dev/null
    mkdir -p "assets/$SOURCE"
    rm -f "assets/$SOURCE/.data" "assets/.data" 2>/dev/null

    if [[ "$bundle_download_url" != https://github.com/* ]]; then
        notify msg "Invalid download URL format.\nExpected GitHub release URL.\n\nGot: $bundle_download_url"
        return 1
    fi

    local url_path="${bundle_download_url#https://github.com/}"
    local repo_owner repo_name release_tag
    repo_owner=$(echo "$url_path" | cut -d'/' -f1)
    repo_name=$(echo "$url_path" | cut -d'/' -f2)
    release_tag=$(echo "$url_path" | cut -d'/' -f5)

    if [ -z "$repo_owner" ] || [ -z "$repo_name" ] || [ -z "$release_tag" ]; then
        notify msg "Failed to parse download URL.\nExpected format:\nhttps://github.com/owner/repo/releases/download/tag/file"
        return 1
    fi

    local PATCHES_API_URL="https://api.github.com/repos/$repo_owner/$repo_name/releases/tags/$release_tag"
    local GITLAB_PROJECT_ID="$repo_owner%2F$repo_name"

    notify info "Fetching Patches Release Info for '$SOURCE'... $AUTH_TEXT"

    "${CURL_CMD[@]}" "$PATCHES_API_URL" > response.tmp
    response_headers=$(<headers.tmp)
    log_github_api_request "$PATCHES_API_URL" "$response_headers"
    local patches_http_status
    patches_http_status=$(grep -m1 "^HTTP/" headers.tmp | awk '{print $2}' | tr -d '\r')
    rm -f headers.tmp

    local use_gitlab_patches=false

    if [ "$patches_http_status" = "404" ]; then
        rm -f response.tmp
        notify info "Patches fetch error 404\nRetrying with gitlab.com..."
        use_gitlab_patches=true
    else
        local detected_ext
        detected_ext=$(get_patches_extension_from_api "response.tmp")
        [ -n "$detected_ext" ] && PATCHES_EXT="$detected_ext"

        if ! jq -r --arg ext "$PATCHES_EXT" '
            if type == "array" then .[0] else . end |
            "PATCHES_VERSION='\''\(.tag_name)'\''",
            "PATCHES_EXT='\''" + $ext + "'\''",
            (
                .assets[] |
                select(
                    (.name | endswith(".asc") | not) and
                    (.name | endswith(".json") | not)
                ) |
                if (.name | endswith("." + $ext)) then
                    "PATCHES_URL='\''\(.browser_download_url)'\''",
                    "PATCHES_SIZE='\''\(.size|tostring)'\''"
                else
                    "ASSET_URL_\(.name | gsub("[^a-zA-Z0-9_]"; "_"))='\''\(.browser_download_url)'\''",
                    "ASSET_SIZE_\(.name | gsub("[^a-zA-Z0-9_]"; "_"))='\''\(.size|tostring)'\''",
                    "ASSET_NAME_\(.name | gsub("[^a-zA-Z0-9_]"; "_"))='\''\(.name)'\''"
                end
            )
        ' response.tmp > "assets/$SOURCE/.data" 2>/dev/null; then
            rm -f response.tmp
            notify msg "Unable to fetch patches info from API!\nCheck the download URL and retry."
            return 1
        fi
        rm -f response.tmp
    fi

    if [ "$use_gitlab_patches" = true ]; then
        local gl_api_url="https://gitlab.com/api/v4/projects/$GITLAB_PROJECT_ID/releases/$release_tag"
        local gl_curl_args=("${CURL[@]}" --compressed --retry 3 --retry-delay 1 -A "$USER_AGENT_GITHUB" -H "Accept: application/json")

        "${gl_curl_args[@]}" "$gl_api_url" > response.tmp 2>/dev/null

        if ! jq -e '.tag_name' response.tmp &>/dev/null; then
            rm -f response.tmp
            notify msg "Patches fetch failed from both GitHub (404) and GitLab!\nRetry later."
            return 1
        fi

        local gl_body
        gl_body=$(jq -r '.description // empty' response.tmp)
        [ -n "$gl_body" ] && echo "$gl_body" > "$HOME/Enhancify/changelog.tmp"

        if jq -e '.assets.links[]? | select(.name | endswith(".mpp"))' response.tmp &>/dev/null; then
            PATCHES_EXT="mpp"
        elif jq -e '.assets.links[]? | select(.name | endswith(".rvp"))' response.tmp &>/dev/null; then
            PATCHES_EXT="rvp"
        fi

        if ! jq -r --arg ext "$PATCHES_EXT" '
            "PATCHES_VERSION='\''\(.tag_name)'\''",
            "PATCHES_EXT='\''" + $ext + "'\''",
            (
                .assets.links[]? |
                select(.name | endswith("." + $ext)) |
                "PATCHES_URL='\''\(.url)'\''",
                "PATCHES_SIZE='\''0'\''"
            )
        ' response.tmp > "assets/$SOURCE/.data" 2>/dev/null; then
            rm -f response.tmp
            notify msg "Patches fetch failed from both GitHub (404) and GitLab!\nRetry later."
            return 1
        fi
        rm -f response.tmp
    fi

    source "assets/$SOURCE/.data"

    if [ -z "$PATCHES_URL" ] || [ -z "$PATCHES_SIZE" ]; then
        notify msg "Unable to determine patches file info.\nCheck the download URL and retry."
        return 1
    fi

    local CLI_API_URL native_asset=""
    if [ "$PATCHES_EXT" == "reseam" ]; then
        # The same Reseam CLI release every time, whether or not pre-releases are enabled.
        CLI_API_URL="https://api.github.com/repos/$RESEAM_CLI_REPO/releases/tags/$RESEAM_CLI_TAG"
        native_asset="$RESEAM_CLI_ASSET"
    elif [ "$PATCHES_EXT" == "mpp" ]; then
        if [ "$USE_PRE_RELEASE" == "on" ]; then
            CLI_API_URL="https://api.github.com/repos/MorpheApp/morphe-desktop/releases"
        else
            CLI_API_URL="https://api.github.com/repos/MorpheApp/morphe-desktop/releases/latest"
        fi
    else
        if [ "$USE_PRE_RELEASE" == "on" ]; then
            CLI_API_URL="https://api.github.com/repos/inotia00/revanced-cli/releases"
        else
            CLI_API_URL="https://api.github.com/repos/inotia00/revanced-cli/releases/latest"
        fi
    fi

    notify info "Fetching CLI Info... $AUTH_TEXT"

    "${CURL_CMD[@]}" "$CLI_API_URL" > response.tmp
    response_headers=$(<headers.tmp)
    log_github_api_request "$CLI_API_URL" "$response_headers"

    if ! jq -r --arg asset "$native_asset" "$(cli_release_jq)" response.tmp > assets/.data 2> /dev/null; then
        rm -f headers.tmp response.tmp
        notify msg "Unable to fetch CLI info from API!\nRetry later."
        return 1
    fi
    rm -f headers.tmp response.tmp

    source "assets/.data"

    if [ -z "$CLI_VERSION" ] || [ -z "$CLI_URL" ] || [ -z "$CLI_SIZE" ]; then
        notify msg "Failed to parse CLI release info!\nRetry later."
        return 1
    fi

    PATCHES_FILE="assets/$SOURCE/Patches-$PATCHES_VERSION.$PATCHES_EXT"
    CLI_FILE=$(cli_file_path "$PATCHES_EXT" "$CLI_VERSION")
    local PATCHES_JSON_FILE="assets/$SOURCE/Patches-$PATCHES_VERSION.json"

    for f in assets/"$SOURCE"/Patches-*; do
        [ "$f" = "$PATCHES_FILE" ] && continue
        [ "$f" = "$PATCHES_JSON_FILE" ] && continue
        [ -f "$f" ] && rm -f "$f"
    done

    for f in assets/CLI-*.jar assets/reseam-*; do
        [ "$f" = "$CLI_FILE" ] && continue
        [ -f "$f" ] && rm -f "$f"
    done

    local -a dl_urls dl_dirs dl_files dl_sizes dl_labels
    collectPendingDownloads

    if [ ${#dl_urls[@]} -gt 0 ]; then
        if [ "$DISABLE_NETWORK_ACCELERATION" != "on" ]; then
            downloadBatchAria2c dl_urls dl_dirs dl_files dl_sizes dl_labels || return 1
        else
            downloadSequentialWget dl_urls dl_dirs dl_files dl_sizes dl_labels || return 1
        fi
    fi

    if [ "$CACHE_CLI" = "on" ]; then
        local cli_actual_size
        cli_actual_size=$(stat -c %s "$CLI_FILE" 2>/dev/null)
        local cli_size_ok=false
        if [ "$CLI_SIZE" = "0" ]; then
            [ -f "$CLI_FILE" ] && [ -s "$CLI_FILE" ] && cli_size_ok=true
        else
            [ "$CLI_SIZE" = "$cli_actual_size" ] && cli_size_ok=true
        fi
        [ "$cli_size_ok" = true ] && save_cli_to_cache "$SOURCE" "$CLI_VERSION" "$CLI_FILE"
    fi

    ensureCliExecutable

    if [ "$PATCHES_EXT" = "reseam" ]; then
        notify msg "Reseam patches (.reseam) and the Reseam CLI ($CLI_VERSION) were downloaded.\n\nApplying .reseam patches from Enhancify is not supported yet."
        return 1
    fi

    parsePatchesJson || return 1

    ASSETS_FETCHED=true
    ASSETS_FETCHED_SOURCE="$SOURCE"

    TASK="CHOOSE_APP"
    while true; do
        case "$TASK" in
            "CHOOSE_APP")
                chooseApp || break
                ;;
            "DOWNLOAD_APP")
                downloadApp || continue
                TASK="MANAGE_PATCHES"
                ;;
            "IMPORT_APP")
                importApp || continue
                TASK="MANAGE_PATCHES"
                ;;
            "MANAGE_PATCHES")
                managePatches || continue
                TASK="EDIT_OPTIONS"
                ;;
            "EDIT_OPTIONS")
                editOptions || continue
                TASK="PATCH_APP"
                ;;
            "PATCH_APP")
                patchApp || break
                TASK="INSTALL_APP"
                ;;
            "INSTALL_APP")
                installApp
                break
                ;;
        esac
    done
}
