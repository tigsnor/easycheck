#!/usr/bin/env bash
set -euo pipefail

# An unconfigured build keeps its local notebook. Account builds use the same
# project across web and mobile; only public client settings belong in artifacts.
if [[ -z ${SUPABASE_URL:-} && -z ${SUPABASE_PUBLISHABLE_KEY:-} ]]; then
  exec flutter build "$@"
fi
if [[ ${SUPABASE_URL:-} != https://* || ${SUPABASE_PUBLISHABLE_KEY:-} != sb_publishable_* ]]; then
  echo 'Set both SUPABASE_URL (HTTPS) and SUPABASE_PUBLISHABLE_KEY (sb_publishable_...) for a connected build.' >&2
  exit 2
fi
exec flutter build "$@" \
  "--dart-define=SUPABASE_URL=$SUPABASE_URL" \
  "--dart-define=SUPABASE_PUBLISHABLE_KEY=$SUPABASE_PUBLISHABLE_KEY"
