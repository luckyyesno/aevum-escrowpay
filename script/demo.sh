#!/usr/bin/env bash
# End-to-end demo of the escrow flow on QDay Aevum Testnet.
#
# Roles: the deployer wallet plays the MERCHANT, a second test wallet plays the PAYER.
# The merchant first sends the payer a little tQDAY (gas) and, per part, the invoice
# amount in tUSD8, so the payer can act. Three parts cover every path of the contract:
#   Part 1 (release): merchant creates invoice 0 (0.5 tUSD8, deadline +1 day)
#                     -> payer approves -> payer funds (tUSD8 into escrow)
#                     -> payer releases (tUSD8 to the merchant)
#   Part 2 (refund):  merchant creates invoice 1 (0.3 tUSD8)
#                     -> payer approves -> payer funds -> merchant refunds (tUSD8 back to payer)
#   Part 3 (cancel):  merchant creates invoice 2 (0.2 tUSD8) and cancels it while unfunded
# Every step prints its transaction hash for the explorer.
#
# Amounts are kept small on purpose: the whole demo runs on a single 1 tUSD8
# faucet drip (the release in part 1 returns the funds for reuse in part 2).
#
# Usage:
#   ESCROW=0xDeployedAddress DEPLOYER_PRIVATE_KEY=0x... PAYER_PRIVATE_KEY=0x... ./script/demo.sh
set -euo pipefail

RPC="${AEVUM_RPC:-https://rpc-test.qday.info}"
TUSD8="${TUSD8:-0x456569838f1d43009A91ebA4263147Afd7233483}"
: "${ESCROW:?set ESCROW to the deployed InvoiceEscrow address}"
: "${DEPLOYER_PRIVATE_KEY:?set DEPLOYER_PRIVATE_KEY (merchant, test wallet only)}"
: "${PAYER_PRIVATE_KEY:?set PAYER_PRIVATE_KEY (test wallet only)}"

AMOUNT_RELEASE=500000   # 0.500000 tUSD8
AMOUNT_REFUND=300000    # 0.300000 tUSD8
AMOUNT_CANCEL=200000    # 0.200000 tUSD8 (never funded)
GAS_TOPUP=50000000000000000  # 0.05 tQDAY for the payer's gas

MERCHANT=$(cast wallet address --private-key "$DEPLOYER_PRIVATE_KEY")
PAYER=$(cast wallet address --private-key "$PAYER_PRIVATE_KEY")
DEADLINE=$(( $(date +%s) + 86400 ))

bal() { cast call "$TUSD8" "balanceOf(address)(uint256)" "$1" --rpc-url "$RPC"; }
state() { cast call "$ESCROW" "getInvoice(uint256)(address,address,uint256,uint64,uint8)" "$1" --rpc-url "$RPC"; }

echo "Merchant (deployer): $MERCHANT"
echo "Payer:               $PAYER"
echo "Escrow:              $ESCROW"
echo

echo "== Setup: merchant sends payer 0.05 tQDAY gas =="
cast send "$PAYER" --value $GAS_TOPUP --rpc-url "$RPC" --private-key "$DEPLOYER_PRIVATE_KEY" --legacy
echo

echo "== Part 1 (release): merchant sends payer 0.5 tUSD8 =="
cast send "$TUSD8" "transfer(address,uint256)" "$PAYER" $AMOUNT_RELEASE --rpc-url "$RPC" --private-key "$DEPLOYER_PRIVATE_KEY" --legacy
echo "--- merchant creates invoice 0 (0.5 tUSD8) ---"
cast send "$ESCROW" "createInvoice(address,uint256,uint64)" "$PAYER" $AMOUNT_RELEASE $DEADLINE \
  --rpc-url "$RPC" --private-key "$DEPLOYER_PRIVATE_KEY" --legacy
echo "--- payer approves escrow ---"
cast send "$TUSD8" "approve(address,uint256)" "$ESCROW" $AMOUNT_RELEASE \
  --rpc-url "$RPC" --private-key "$PAYER_PRIVATE_KEY" --legacy
echo "--- payer funds invoice 0 (tUSD8 -> escrow) ---"
cast send "$ESCROW" "fundInvoice(uint256)" 0 \
  --rpc-url "$RPC" --private-key "$PAYER_PRIVATE_KEY" --legacy
echo "Escrow tUSD8 balance: $(bal "$ESCROW")"
echo "--- payer releases invoice 0 (tUSD8 -> merchant) ---"
cast send "$ESCROW" "release(uint256)" 0 \
  --rpc-url "$RPC" --private-key "$PAYER_PRIVATE_KEY" --legacy
echo "Invoice 0 final state: $(state 0)"
echo

echo "== Part 2 (refund): merchant sends payer 0.3 tUSD8 =="
cast send "$TUSD8" "transfer(address,uint256)" "$PAYER" $AMOUNT_REFUND --rpc-url "$RPC" --private-key "$DEPLOYER_PRIVATE_KEY" --legacy
echo "--- merchant creates invoice 1 (0.3 tUSD8) ---"
cast send "$ESCROW" "createInvoice(address,uint256,uint64)" "$PAYER" $AMOUNT_REFUND $DEADLINE \
  --rpc-url "$RPC" --private-key "$DEPLOYER_PRIVATE_KEY" --legacy
echo "--- payer approves escrow ---"
cast send "$TUSD8" "approve(address,uint256)" "$ESCROW" $AMOUNT_REFUND \
  --rpc-url "$RPC" --private-key "$PAYER_PRIVATE_KEY" --legacy
echo "--- payer funds invoice 1 (tUSD8 -> escrow) ---"
cast send "$ESCROW" "fundInvoice(uint256)" 1 \
  --rpc-url "$RPC" --private-key "$PAYER_PRIVATE_KEY" --legacy
echo "Escrow tUSD8 balance: $(bal "$ESCROW")"
echo "--- merchant refunds invoice 1 (tUSD8 -> payer) ---"
cast send "$ESCROW" "refund(uint256)" 1 \
  --rpc-url "$RPC" --private-key "$DEPLOYER_PRIVATE_KEY" --legacy
echo "Invoice 1 final state: $(state 1)"
echo

echo "== Part 3 (cancel): merchant creates invoice 2 (0.2 tUSD8) and cancels it unfunded =="
cast send "$ESCROW" "createInvoice(address,uint256,uint64)" "$PAYER" $AMOUNT_CANCEL $DEADLINE \
  --rpc-url "$RPC" --private-key "$DEPLOYER_PRIVATE_KEY" --legacy
echo "--- merchant cancels invoice 2 ---"
cast send "$ESCROW" "cancel(uint256)" 2 \
  --rpc-url "$RPC" --private-key "$DEPLOYER_PRIVATE_KEY" --legacy
echo "Invoice 2 final state: $(state 2)"
echo

echo "== Final balances =="
echo "Merchant tUSD8: $(bal "$MERCHANT")"
echo "Payer tUSD8:    $(bal "$PAYER")"
echo "Escrow tUSD8:   $(bal "$ESCROW")"
echo "Explorer: https://explorer-test.qday.info/address/$ESCROW"
