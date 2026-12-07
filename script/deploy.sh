#!/usr/bin/env bash
# Deploy InvoiceEscrow to QDay Aevum Testnet (chain 44005).
# Usage:  DEPLOYER_PRIVATE_KEY=0x... ./script/deploy.sh
# The deployer needs a little tQDAY for gas (deploy costs well under 0.01 tQDAY).
set -euo pipefail

RPC="${AEVUM_RPC:-https://rpc-test.qday.info}"
TUSD8="${TUSD8:-0x456569838f1d43009A91ebA4263147Afd7233483}"
: "${DEPLOYER_PRIVATE_KEY:?set DEPLOYER_PRIVATE_KEY (test wallet only)}"

forge create src/InvoiceEscrow.sol:InvoiceEscrow \
  --broadcast \
  --rpc-url "$RPC" \
  --private-key "$DEPLOYER_PRIVATE_KEY" \
  --legacy \
  --constructor-args "$TUSD8"
