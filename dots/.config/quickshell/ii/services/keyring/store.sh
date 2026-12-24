#!/usr/bin/env bash
# caelestia4: saves the shell's one keyring entry (KeyringStorage.qml). The JSON comes on stdin, never in an argument.
#   store.sh LABEL APPLICATION EXPLANATION
# The entry's "explanation" attribute used to be a translated text, and the keyring replaces an entry only when its
# attributes match: after a change of language a save made a second entry beside the first, and a lookup by
# application alone could give the older one, as if the new key were lost. Now the attribute is always the English
# text. An entry with a translated text is still found by the lookup (scripts/keyring/try_lookup.sh asks by
# application alone); it goes here, and only once the entry that replaces it was read back whole and holds all its keys.
# On stdout: the JSON as saved, when an old entry had keys the new one did not (the caller must take them, or its next
# save would drop them); else nothing.
set -u
label=$1 app=$2 explanation=$3

# Every translation of the text that a version of this shell shipped
old_explanations=(
  "Để lưu trữ API key và các thông tin nhạy cảm khác"
  "APIキーや機密情報の保存用"
  "用于存储 API 密钥和其他敏感信息"
  "Zum Speichern von API-Schlüsseln und anderen sensiblen Informationen"
  "Para almacenar claves API y otra información sensible"
  "Pour stocker les clés API et autres informations sensibles"
  "לשמירת מפתחות API ומידע רגיש"
  "Gestione credenziali e informazioni sensibili"
  "Untuk menyimpan kunci API dan informasi sensitif lainnya"
  "API anahtarlarını ve diğer hassas bilgileri saklamak için"
  "Para armazenar chaves API e outras informações sensíveis"
  "Для хранения API-ключей и конфид. данных"
  "Для зберігання API ключів та іншої конфіденційної інформація"
)

lookup() { secret-tool lookup application "$app" explanation "$1" 2>/dev/null; }
save() { # save JSON: true only when the keyring gives the same text back
  printf '%s' "$1" | secret-tool store --label="$label" application "$app" explanation "$explanation" || return 1
  [[ $(lookup "$explanation") == "$1" ]]
}

# merge OLD: sets merged to the data and the keys that only OLD has; for a key in both, the data's value counts. False
# when OLD is no object
merge() {
  merged=$(printf '%s\n%s\n' "$1" "$data" | jq -cse 'if all(type == "object") then .[0] * .[1] else empty end' 2>/dev/null) && [[ -n $merged ]]
}
same() { printf '%s\n%s\n' "$1" "$2" | jq -se '.[0] == .[1]' >/dev/null; }

data=$(cat)
[[ -n $data ]] || exit 1
found=0
# The entry this one replaces: with two entries the shell may have read the other one, and never seen this one's keys
if merge "$(lookup "$explanation")" && ! same "$merged" "$data"; then
  data=$merged found=1
fi
save "$data" || exit 1

for text in "${old_explanations[@]}"; do
  old=$(lookup "$text")
  # An old entry that can't be read as an object is left where it is
  if [[ -z $old ]] || ! merge "$old"; then continue; fi
  if ! same "$merged" "$data"; then
    save "$merged" || break
    data=$merged found=1
  fi
  secret-tool clear application "$app" explanation "$text"
done
[[ $found == 0 ]] || printf '%s\n' "$data"
exit 0
