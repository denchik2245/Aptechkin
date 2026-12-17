#!/bin/sh
# A separate static site. Serve build/preview as the document root.
set -eu
cd "$(dirname "$0")/.."
flutter=${FLUTTER:-.tooling/flutter/bin/flutter}
"$flutter" build web --release --no-web-resources-cdn --base-href /demo/ \
  --target lib/main_demo.dart --output build/preview/demo "$@"
