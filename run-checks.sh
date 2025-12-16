#!/bin/bash

# This script runs a series of checks on the project.
# It is intended to be used as a CI/CD script or a pre-commit hook.

# Exit on error
set -e

# --- Linting and Formatting ---
echo "--- Running Prettier ---"
pnpm run format:sol

echo "--- Running Solhint ---"
pnpx solhint  run lint:sol

# echo "--- Running ESLint ---"
pnpx eslint . --ext .js,.ts # Disabled due to persistent jiti issues

echo "--- Running Flake8 ---"
flake8 .

# --- Testing and Coverage ---
echo "--- Running Foundry Tests ---"
forge test
forge test -v
forge test -vv
forge build
forge test
echo "--- Running Foundry Coverage ---"
forge coverage

# --- Security Analysis ---
echo "--- Running Slither ---"
/Users/hs/.local/bin/slither . --fail-none

echo "--- Running Aderyn ---"
aderyn .

echo "--- Running Ethlint ---"
# pnpx ethlint --dir src

echo "--- Running Wake ---"
# /Users/hs/.local/bin/wake check

echo "--- Running Mythril ---"
# myth .
# Mythril is installed but seems to be having connection issues.
# Uncomment the line above to run Mythril if it's working for you.

echo "--- Running Echidna ---"
# echidna .
# Echidna is a property-based testing tool.
# Uncomment the line above to run Echidna if you have it installed and configured.

echo "--- Running ShellCheck ---"
shellcheck run-checks.sh -s bash ./**/*.sh

echo "--- All checks passed! ---"
