#!/usr/bin/env bash
# يقارن «تصحيح الأفق» بقيم معروفة لأماكن حقيقية، من خادم الخرائط الحقيقي (~50 م.ب).
set -euo pipefail
cd "$(dirname "$0")/.."
LIVE_TERRAIN=1 flutter test test/live/horizon_live_test.dart "$@"
