#!/usr/bin/env bash
# Линтеры: eslint (склеенный app.js и hook.js) и stylelint (app.css). Нужен node; пакеты ставит npx.
#   bash tests/lint/run.sh
set -euo pipefail
cd "$(dirname "$0")"
trap 'rm -f app.bundle.js hook.js app.css' EXIT
sed -n 's|^@@include |../../src/app/|p' ../../src/app/app.js | xargs cat >app.bundle.js
cp ../../src/hook/hook.js hook.js
cp ../../src/app/app.css app.css
rc=0
echo "eslint:"
npx --yes eslint@10 -c eslint.config.mjs app.bundle.js hook.js || rc=1
echo "stylelint:"
npx --yes stylelint@16 --config stylelint.config.mjs app.css || rc=1
exit $rc
