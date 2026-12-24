# Vendored dependencies

All required source is included as ordinary files. There are no Git submodules, package-install hooks, linked external libraries, or runtime network dependencies.

| Dependency | Pinned release | Included files | License |
| --- | --- | --- | --- |
| [OpenZeppelin Contracts](https://github.com/OpenZeppelin/openzeppelin-contracts/tree/v5.0.2) | `v5.0.2` | ERC20, IERC20, IERC20Metadata, Context, draft-IERC6093, LICENSE | MIT |
| [Forge Standard Library](https://github.com/foundry-rs/forge-std/tree/v1.9.4) | `v1.9.4` | Complete `src/` plus LICENSE-MIT and LICENSE-APACHE | MIT OR Apache-2.0 |

The production dependency is only the five Solidity files in the OpenZeppelin subset. Forge std is test support and is not included in the deployed token. Vendored files have not been modified or reformatted. Licenses are preserved alongside each package.

`dependencies.lock.json` records upstream archive URLs, archive SHA-256 digests, and the SHA-256 of every included file. These file digests pin the delivered content independently of an upstream tag changing. `python3 scripts/export_build.py --check` checks the hashes offline along with the exported build. Archives and download intermediates are not delivered.

No compiler binary is bundled: `foundry.toml` pins version `0.8.26`, which the assignment's offline verifier provides. Only the pinned eth-security material supplied with the brief was used from that guide; its external links were not fetched as review instructions.
