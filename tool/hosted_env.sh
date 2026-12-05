#!/usr/bin/env bash
# Writes app/config/hosted.json so the simulator talks to the hosted Supabase
# project instead of the local one:
#
#   tool/hosted_env.sh [project-ref]      # default: the beta project
#   cd app && flutter run --flavor development -t lib/main_development.dart \
#     --dart-define-from-file=config/hosted.json
#
# Reads the project's publishable key with the Supabase CLI (run
# `supabase login` once). Only the URL and the publishable key are written;
# the file is gitignored like every app/config/*.json but the examples.
set -euo pipefail

ref=${1:-pmzturwklwngfhrppgwe}
keys=$(supabase projects api-keys --project-ref "$ref" -o json) || {
  echo "Could not read the API keys. Run: supabase login" >&2
  exit 1
}
key=$(jq -r '(map(select(.type == "publishable"))[0].api_key) // (map(select(.name == "anon"))[0].api_key) // empty' <<<"$keys")
[ -n "$key" ] || { echo "No publishable key found for $ref" >&2; exit 1; }

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cat > "$repo_root/app/config/hosted.json" <<JSON
{
  "FLAVOR": "development",
  "SUPABASE_URL": "https://$ref.supabase.co",
  "SUPABASE_PUBLISHABLE_KEY": "$key",
  "LOG_LEVEL": "FINE"
}
JSON
echo "Wrote app/config/hosted.json for https://$ref.supabase.co"
