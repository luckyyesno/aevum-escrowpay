# EscrowPay — escrowed invoice payments in tUSD8

Built for **Aevum Builder Challenge #1** (QDay × DoraHacks): one complete stablecoin
payment flow on **QDay Aevum Testnet**, using the challenge stablecoin **tUSD8**.

## The problem

Paying a freelancer or supplier in stablecoins today is all-or-nothing: send the money
and hope the work arrives, or wait for delivery and hope the client pays. There is no
middle step a small business can actually use.

## The flow

`InvoiceEscrow` adds that middle step — escrow — with no admin keys and no custodian:

1. **Create.** The merchant (payee) creates an invoice naming the payer, the tUSD8
   amount and a deadline.
2. **Fund.** The payer approves and funds the invoice; the tUSD8 moves into the
   contract, not to the merchant. Both sides can see it locked on-chain.
3. **Release.** When the work arrives, the payer releases the funds to the merchant.
   Releasing *is* the confirmation of delivery — only the payer can do it.
4. **Safety valves.** The merchant can refund a funded invoice at any time, or cancel
   an unfunded one. If the payer never confirms, they can reclaim the funds after the
   deadline. No path lets either side take the money early, and there is no owner
   who can move funds at all.

```
merchant ──createInvoice(payer, amount, deadline)──▶ InvoiceEscrow
payer    ──approve + fundInvoice───────────────────▶ tUSD8 locked in escrow
payer    ──release─────────────────────────────────▶ tUSD8 to merchant
merchant ──refund (any time) ──▶ tUSD8 back to payer
payer    ──refund (after deadline, if never released) ──▶ tUSD8 back to payer
```

## Contract

- `src/InvoiceEscrow.sol` — the whole product. No external dependencies, status
  machine `Open → Funded → Released / Refunded`, `Open → Cancelled`, checks-effects-
  interactions plus a reentrancy lock on every fund-moving call, custom errors,
  one event per state change (the events are the audit trail).
- `test/InvoiceEscrow.t.sol` — 18 Foundry tests covering the happy path and every
  guard (wrong caller, wrong status, deadline rules, double-funding, two invoices
  staying independent). Local tests run against `test/mocks/MockERC20.sol`.

## Network (QDay Aevum Testnet)

| Item | Value |
| --- | --- |
| Chain ID | `44005` |
| RPC | `https://rpc-test.qday.info` |
| Explorer | https://explorer-test.qday.info |
| Token | tUSD8, `0x456569838f1d43009A91ebA4263147Afd7233483` (ERC-20, 6 decimals) |
| EVM version | Shanghai (compiled with `evm_version = "shanghai"`) |

### Deployment (live on Aevum Testnet)

- **InvoiceEscrow: [`0x779F4d7876dEC9eE161698281654bE0A5d3B9f81`](https://explorer-test.qday.info/address/0x779F4d7876dEC9eE161698281654bE0A5d3B9f81)**
- Deploy tx: [`0x2cfb1f3d9a00f2844044da452cfb23b106b51488ee36b2681e6753cf00893724`](https://explorer-test.qday.info/tx/0x2cfb1f3d9a00f2844044da452cfb23b106b51488ee36b2681e6753cf00893724)
- Deployer / merchant (test wallet): `0xA43Df07D3fCB244aB928834A365D89D27567F768`
- Payer (test wallet): `0xc4fd2b70D4dba9d239788b03da9132BF8ee3b52b`

End-to-end demo already executed on testnet via `script/demo.sh` — every path of the
contract, each step independently verifiable in the explorer:

| Step | Tx |
| --- | --- |
| Invoice 0 created (0.5 tUSD8) | [`0x48d54e…c0d3`](https://explorer-test.qday.info/tx/0x48d54e0654482d19900ba5d0a811a9514afc6170065a2e462408f5e10987c0d3) |
| Invoice 0 funded (tUSD8 → escrow) | [`0x99bc12…3424`](https://explorer-test.qday.info/tx/0x99bc128958caa0505f748e903e1f9c3fef13b0c41b8bb8f188488183b3213424) |
| Invoice 0 released (tUSD8 → merchant) | [`0x717091…5ff9`](https://explorer-test.qday.info/tx/0x7170916b1ea924d078ccba74e38f455be37f2f994fed1bb2ec1dad5f618d5ff9) |
| Invoice 1 created (0.3 tUSD8) | [`0x0f97d9…e807`](https://explorer-test.qday.info/tx/0x0f97d934789486b912ee8af86ec3c8d1ed22d982051bdf05232ac3e33b0fe807) |
| Invoice 1 funded | [`0x39a2c4…6e3e`](https://explorer-test.qday.info/tx/0x39a2c46bfe45badea2dabbc5e72138a1994d9bdf202c8bed51a147863a6d96e3) |
| Invoice 1 refunded by merchant (tUSD8 → payer) | [`0xb92bd2…be45`](https://explorer-test.qday.info/tx/0xb92bd2c3a629a6fb6c93077485587cf76c4ec4a57d39c1640bd90a8a5142be45) |
| Invoice 2 created (0.2 tUSD8) | [`0x9a9cc1…32e1`](https://explorer-test.qday.info/tx/0x9a9cc1bbafaede3e60341b64b84f9ec1f6d249b67838c40f1e24660a2bf432e1) |
| Invoice 2 cancelled while unfunded | [`0x19f2bd…d86b`](https://explorer-test.qday.info/tx/0x19f2bd9199954904b8dc80198f38761bfc8b12e03c5a4b5b93089d9be142d86b) |

Final on-chain state: invoice 0 `Released`, invoice 1 `Refunded`, invoice 2
`Cancelled`, escrow balance 0 tUSD8 — funds only ever moved along the intended paths.

> The Aevum explorer's contract-verification feature is not live yet (per the official
> starter-kit docs), so the source here is the canonical copy; the deployed bytecode is
> compiled from the commit tagged in the submission.

## Run it

You need [Foundry](https://getfoundry.sh) (`foundryup`).

```bash
# unit tests (local, no network, no funds)
forge test

# deploy to Aevum Testnet — the deployer needs a little testnet tQDAY from
# https://faucet.qday.info (or the QDay Discord /faucet)
DEPLOYER_PRIVATE_KEY=0x... ./script/deploy.sh

# full end-to-end demo on testnet: release + refund + cancel paths, with tx hashes
ESCROW=0x... DEPLOYER_PRIVATE_KEY=0x... PAYER_PRIVATE_KEY=0x... ./script/demo.sh
```

Use throwaway test wallets only. Never commit a private key — `deploy.sh` and
`demo.sh` read keys from the environment, and `.env` is git-ignored.

## Tech

Solidity 0.8.24 · Foundry (forge/cast) · tUSD8 (ERC-20) · QDay Aevum Testnet.
No libraries beyond forge-std for tests (MIT, © Foundry contributors).

## License

MIT — see `LICENSE`.
