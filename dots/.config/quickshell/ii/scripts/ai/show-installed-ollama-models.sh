#!/usr/bin/env bash
# caelestia4: the installed Ollama models as one JSON array on one line. From the server's HTTP API, each model is
# {"name": ..., "capabilities": [...], "cloud": ...} (what Ai.qml needs to know whether the model can call tools, and
# whether the server passes it on to another machine: remote_host or remote_model is set then); a server that doesn't
# list capabilities is asked per model. Without an answer from the server, the `ollama` command's names (end-4's way):
# plain names, so what a model can do stays unknown.

api="http://localhost:11434"
caps='if (.capabilities | type) == "array" then .capabilities else null end'

if command -v curl > /dev/null && command -v jq > /dev/null \
    && tags=$(curl -sf --max-time 3 "$api/api/tags") \
    && list=$(jq -c "[.models[]? | select(.name | type == \"string\") | {name: .name, capabilities: ($caps), cloud: ([.remote_host, .remote_model] | any(. != null and . != \"\"))}]" <<< "$tags" 2> /dev/null); then
    jq -c '.[]' <<< "$list" | while IFS= read -r item; do
        if [ "$(jq -r '.capabilities == null' <<< "$item")" = true ]; then
            body=$(jq -nc --arg m "$(jq -r .name <<< "$item")" '{model: $m}')
            found=$(curl -sf --max-time 3 "$api/api/show" -H 'Content-Type: application/json' --data "$body" | jq -c "$caps" 2> /dev/null)
            item=$(jq -c --argjson c "${found:-null}" '.capabilities = $c' <<< "$item")
        fi
        printf '%s\n' "$item"
    done | jq -sc .
    exit 0
fi

command -v ollama > /dev/null || { echo "[]"; exit 0; }
# Get the list, skip the header, and extract the first column (model names)
model_names=$(ollama list 2> /dev/null | tail -n +2 | awk '{print $1}')

# Build a JSON array
json_array="["
for name in $model_names; do
    json_array+="\"$name\","
done

# Remove trailing comma and close the array
json_array="${json_array%,}]"

# Output the JSON array
echo "$json_array"
