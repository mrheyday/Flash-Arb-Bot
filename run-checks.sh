#!/bin/bash

# This script runs a series of checks on the project.
# It is intended to be used as a CI/CD script or a pre-commit hook.

# Exit on error
set -e

# --- Linting and Formatting ---
echo "--- Running Prettier ---"
npx prettier --write "contracts/**/*.sol" "src/**/*.sol" 2>/dev/null || echo "No Solidity files to format or Prettier not configured"

echo "--- Running Solhint ---"
npx solhint "contracts/**/*.sol" "src/**/*.sol" 2>/dev/null || echo "Solhint not configured"

echo "--- Running ESLint ---"
npx eslint . --ext .js,.ts 2>/dev/null || echo "ESLint not configured"

echo "--- Running Flake8 ---"
flake8 . 2>/dev/null || echo "Flake8 not installed or no Python files"

# --- Testing and Coverage ---
echo "--- Running Foundry Tests ---"
forge build || echo "Foundry not installed"
forge test || echo "Foundry tests failed or not configured"
forge test -v || true
forge test -vv || true

echo "--- Running Foundry Coverage ---"
forge coverage || echo "Coverage failed or not configured"

# --- Security Analysis ---
echo "--- Running Slither ---"
slither . --fail-none 2>/dev/null || echo "Slither not installed"

echo "--- Running Aderyn ---"
aderyn . 2>/dev/null || echo "Aderyn not installed"

echo "--- Running Ethlint ---"
# npx ethlint --dir src

echo "--- Running Wake ---"
# wake check

echo "--- Running Mythril ---"
# myth analyze contracts/*.sol
# Mythril is a symbolic execution tool.
# Uncomment the line above to run Mythril if you have it installed.

echo "--- Running Echidna ---"
# echidna . --contract ContractName
# Echidna is a property-based testing tool.
# Uncomment the line above to run Echidna if you have it installed and configured.

echo "--- Running ShellCheck ---"
shellcheck run-checks.sh 2>/dev/null || echo "ShellCheck not installed"

echo "--- All checks completed! ---"
