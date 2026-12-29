#!/bin/bash
# Fails when an app has an ad-hoc signature, whose identity changes on every build.
set -euo pipefail
app="${1:?usage: check_signing.sh path/to/Panto.app}"
requirement=$(codesign -d -r- "$app" 2>/dev/null)
echo "$requirement"
if [[ "$requirement" != *"certificate"* ]]; then
    echo "Panto has no stable signature. Run ./scripts/setup_signing.sh once, then build again."
    exit 1
fi
