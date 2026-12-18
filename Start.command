#!/bin/zsh
set -e
cd "$(dirname "$0")"
export PATH="/usr/local/bin:/opt/homebrew/bin:$PATH"
if [[ ! -f content/routes.json ]]; then
  ruby scripts/import.rb
fi
[[ -x node_modules/.bin/astro ]] || npm install
npm run build
npm run preview -- --open
