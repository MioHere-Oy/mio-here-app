#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../ios"
export COCOAPODS_DISABLE_STATS=true
# Scope Git's transport preference to dependency downloads in this process.
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0=http.version
export GIT_CONFIG_VALUE_0=HTTP/1.1
for pod_attempt in 1 2 3; do
  if pod install; then
    exit 0
  fi
  if [ "$pod_attempt" -eq 3 ]; then
    echo 'CocoaPods resolution failed after three bounded attempts.' >&2
    exit 1
  fi
  echo "CocoaPods attempt $pod_attempt failed; retrying with the existing cache." >&2
  sleep 5
done
