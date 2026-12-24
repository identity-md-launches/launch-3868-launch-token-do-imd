# Launch handoff

Deploy exactly `src/DoItForIMD.sol:DoItForIMD` through the IdentityMD custom-token factory on Ethereum mainnet (chain ID 1). The contract takes **zero arguments** and zero native-ETH value. The creation bytecode already includes its fixed name, symbol, and supply. No initializer, linking, library deployment, proxy, application contract, or owner is needed.

The full supply is minted to the immediate caller of contract creation. Deploying directly from a wallet would allocate all tokens to that wallet; do not substitute a direct deployment for the factory launch. The factory has no special rights after receiving the supply. Test fixture addresses are local test actors, never deployment parameters.

## Build outputs

| File | Purpose |
| --- | --- |
| `deployment/DoItForIMD.abi.json` | Compiler-generated public interface |
| `deployment/DoItForIMD.creation.hex` | Complete creation bytecode, with no constructor arguments to append |
| `deployment/DoItForIMD.runtime.hex` | Expected deployed code for this build; no immutable patching or library linking |
| `deployment/build-info.json` | Compiler settings, source and bytecode SHA-256 digests, sizes, supply, and explicit undeployed status |

Regenerate with `forge build` followed by `python3 scripts/export_build.py`. Verify with `python3 scripts/export_build.py --check`. At this revision, creation code is 2,648 bytes and runtime is 1,752 bytes. SHA-256 digests are for file integrity, not a CREATE2 address prediction. Runtime bytes have no IPFS metadata hash; Solidity's compiler-version trailer remains.

The launch manifest is intentionally absent: the separate manifest step writes `launch.json` after acceptance. `deployment/build-info.json` is a build record, not a launch manifest or a transaction request.

## Parameters supplied by the assignment

These are launch-policy inputs, not an assertion that a live pool or deployment exists. The token contract does not read or hardcode the paired currency, pool, distributor, factory address, or any opening-price calculation.

| Parameter | Value for the later manifest/deployer |
| --- | --- |
| Kind | `custom_token` |
| Token contract identifier | `DoItForIMD` |
| Token name | `Do It For IMD` |
| Token symbol | `DOITFORIMD` |
| Decimals | `18` |
| Constructor arguments | Empty list |
| Total supply, minor units | `1000000000000000000000000000` |
| Additional application contracts | None |
| Paired currency | Task-supplied imdUSD at `0x61aaf8a992a3143e2b0c9cb0030b9fe702854a25`, specified as 18 decimals |
| Pool fee | `12500` (1.25%, a pool trading fee; token transfer fee is zero) |
| Tick spacing | `60` |
| Pool initialPrice provenance field | `79228162514264337593543950336` |
| Economics | `{"poolBps":9000,"initialMarketCapWei":"20000000000000000000000"}` |

The deployer derives the actual opening price using the supplied 20,000 imdUSD market cap, supply, and token currency ordering. The one-to-one provenance field is not an instruction to open the pool at a one-to-one token price.

The factory allocates 10% (100,000,000 tokens) to its MerkleDistributor and 90% (900,000,000 tokens) to pool seeding under the launch policy. There is no separate token allocation for an application or builder and no requester remainder under these economics. The launch system handles liquidity rounding and any resulting dust under its own policy; the token does not perform that accounting. The task describes the swarm share as 2% for accepted contributors and 8% for admitted paired seats; the factory/distributor machinery is responsible for those allocations and claims.

## Operational responsibilities

1. **Manifest step:** resolve the real factory/distributor/pool details, preserve the specified economics, and reference this contract's creation code with an empty argument list. No key or owner address is needed from the builder.
2. **Independent reviewer/verifier:** review the delivered source and dependencies; run the protected owner/token floors against the resolved launch manifest, including actual Uniswap v4 seeding and swaps. The builder's local role-transfer test is not a DEX integration test.
3. **IdentityMD deployer:** verify chain ID and pair-token identity/decimals on chain, attest the accepted build, and invoke the authorized factory launch. No pair-contract RPC validation was needed or performed by this token implementation.
4. **Deployer after launch:** record the actual address and transaction; verify source using the exact compiler/settings; compare deployed runtime to the exported bytes; confirm metadata, supply, constructor mint event, and factory distribution. The factory's initial balance is a constructor-time fact; by transaction completion it will already have distributed the tokens.
5. **Arcade/wallet integrators:** use the verified mainnet address and 18-decimal units; monitor standard `Transfer`/`Approval` events and query allowances. Arcade association adds no powers over holders and no gameplay, redemption, rewards, or price promise to the token.

## After launch

There are no setters or required maintenance transactions. No administrator can pause, mint, burn holders' tokens, recover mistaken transfers, change metadata, or upgrade this contract. The launch service owns pool/distribution operations; holders own their balances and approvals.

Mainnet deployment, address publication, explorer verification, and the independent review are pending the authorized launch workflow. This assignment deliberately did not sign or broadcast. The pending fields are documented as `null` in the build record; nothing is filled with a dummy address, test key, fabricated transaction, or claimed audit.
