#!/usr/bin/env bash
set -euo pipefail

# Use the same project across web and mobile. Only public client settings belong
# in artifacts. Unconfigured phones show a setup error rather than saving locally.
if [[ -z ${SUPABASE_URL:-} && -z ${SUPABASE_PUBLISHABLE_KEY:-} ]]; then
  if [[ ${1:-} =~ ^(apk|appbundle|ios|ipa)$ && "$*" != *--dart-define* ]]; then
    echo 'Warning: mobile sign-in requires SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY. This build will show a setup error.' >&2
  fi
  exec flutter build "$@"
fi
if [[ ${SUPABASE_URL:-} != https://* || ${SUPABASE_PUBLISHABLE_KEY:-} != sb_publishable_* ]]; then
  echo 'Set both SUPABASE_URL (HTTPS) and SUPABASE_PUBLISHABLE_KEY (sb_publishable_...) for a connected build.' >&2
  exit 2
fi
exec flutter build "$@" \
  "--dart-define=SUPABASE_URL=$SUPABASE_URL" \
  "--dart-define=SUPABASE_PUBLISHABLE_KEY=$SUPABASE_PUBLISHABLE_KEY"
