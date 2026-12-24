# Do It For IMD

An immutable ERC-20 for the [Do It For IMD arcade](https://do-it-for-imd.swarmderby.workers.dev), whose games are built by the IMD swarm. This repository provides the token for the IdentityMD Ethereum launch process. It does not modify the arcade or deploy a game contract.

| Property | Implementation |
| --- | --- |
| Solidity contract | `src/DoItForIMD.sol:DoItForIMD` |
| Name / symbol | `Do It For IMD` / `DOITFORIMD` |
| Decimals | 18 |
| Fixed supply | 1,000,000,000 tokens = `1000000000000000000000000000` minor units |
| Constructor arguments | None; nonpayable |
| Initial recipient | Immediate deployer (`msg.sender`), which must be the launch factory |
| Administrative powers | None: no owner, roles, mint entry point, pause, freeze, blacklist, seizure, or upgrade |
| Transfers | Exact amounts; no fee, burn, rebasing, limits, exemptions, or receiver callbacks |
| Target chain | Ethereum mainnet, chain ID 1 |

The constructor calls `_mint` once. The entire supply initially belongs to the factory; the token itself does not distribute it. There are no additional application contracts and no post-deployment configuration.

## Build and check

Use Foundry with Solidity **0.8.26** installed. The verifier supplies this compiler. All Solidity dependencies are ordinary files in `lib/`; no install command, submodule, network, environment variables, RPC, FFI, or filesystem cheatcode permissions are needed by the tests.

```sh
forge build
forge test
forge fmt --check
python3 scripts/export_build.py --check
```

`foundry.toml` pins Solidity 0.8.26, the Cancun EVM, optimizer runs 200, and `bytecode_hash = "none"`. It also pins the assignment's fuzz seed, `0x750ed31cc9c6cb87dc51887d20a865c4c30a8ec3dbceeabbd68746088ef033a6`. Five fuzz tests each run 1,024 cases; the invariant suite runs 128 sequences of 64 operations. Tests use independent local deployments and do not read or change environment variables.

To regenerate the ABI and bytecode after an intentional source change:

```sh
forge build
python3 scripts/export_build.py
```

The exporter requires Python 3.9 or newer, checks dependency hashes and the exact external API, and writes four small files in [deployment/](deployment/). Its `--check` mode compares those files to the current build without changing them. Build caches are disposable and excluded from delivery.

## ERC-20 behavior

The implementation inherits the vendored [OpenZeppelin ERC20 at v5.0.2](https://github.com/OpenZeppelin/openzeppelin-contracts/blob/v5.0.2/contracts/token/ERC20/ERC20.sol) without modifying its transfer or allowance logic. Successful operations return `true`; failures revert with ERC-6093 custom errors. Zero-value transfers between nonzero addresses succeed and emit `Transfer`; transferring to the zero address is rejected, including a zero amount. Self-transfers preserve balances.

`approve` replaces the caller's allowance for a spender and supports revocation with zero. `transferFrom` requires allowance even if the caller is the holder, consumes finite allowance, and leaves a `uint256` maximum allowance unchanged. A failed transfer rolls back allowance changes. In this vendored implementation, `transferFrom` emits `Transfer` but does not emit an additional `Approval`; integrations should read `allowance` for its current value. The word “owner” in the standard allowance interface means a token holder, not an administrative role.

There is no burn or recovery entry point. Tokens sent to this contract, or to an address that cannot transfer them, remain in total supply and cannot be recovered by an administrator. Ordinary native-ETH payments revert; there is no native-ETH withdrawal facility. Prefer limited allowances; when replacing an existing nonzero approval, applications should handle the standard approval transaction-ordering risk, for example by confirming a zero approval before granting the replacement.

## Project files and handoff

- [Token source](src/DoItForIMD.sol): the only production contract.
- [ERC-20 tests](test/DoItForIMD.t.sol): metadata, mint event, transfer and approval behavior, errors, atomicity, and fuzz cases.
- [Launch compatibility tests](test/LaunchCompatibility.t.sol): factory deployment, exact role-to-role token movements, absent privileges, and runtime checks.
- [Stateful tests](test/DoItForIMD.invariant.t.sol): supply, balances, and allowances compared with an independent ledger.
- [Deployment handoff](docs/DEPLOYMENT.md): fixed parameters, exported files, and launch responsibilities.
- [Security review and validation](docs/SECURITY.md): review findings, checks performed, and coverage limits.
- [Dependencies](docs/DEPENDENCIES.md) and [checksum lock](dependencies.lock.json): vendored versions, licenses, and source integrity.

All local checks passed; detailed counts and limitations are in the security document. **No mainnet transaction was signed or broadcast.** The token address, transaction hash, final launch manifest, full factory/Uniswap integration run, and independent release review belong to the subsequent IdentityMD launch steps. The build metadata records the undeployed address and transaction as `null`. No address, deployment, audit, or test result was fabricated.
