#!/usr/bin/env python3
"""Export or check the token's build outputs using only files in this repository."""

import argparse
import hashlib
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
EXPECTED_METHODS = {
    "INITIAL_SUPPLY()",
    "name()",
    "symbol()",
    "decimals()",
    "totalSupply()",
    "balanceOf(address)",
    "transfer(address,uint256)",
    "allowance(address,address)",
    "approve(address,uint256)",
    "transferFrom(address,address,uint256)",
}


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def json_bytes(value):
    return (json.dumps(value, indent=2, sort_keys=True) + "\n").encode()


def checked(condition, message):
    if not condition:
        raise SystemExit(message)


def check_dependencies():
    lock = json.loads((ROOT / "dependencies.lock.json").read_text())
    count = 0
    for dependency in lock["dependencies"]:
        base = ROOT / "lib" / dependency["name"]
        checked(base.resolve().is_relative_to(ROOT / "lib"), "Dependency path escapes lib")
        for relative, expected in dependency["files"].items():
            path = base / relative
            checked(path.resolve().is_relative_to(base.resolve()), "Dependency file escapes its package")
            checked(path.is_file(), f"Missing dependency file: {relative}")
            checked(sha256(path.read_bytes()) == expected, f"Dependency checksum mismatch: {relative}")
            count += 1
    return count


def outputs():
    path = ROOT / "out/DoItForIMD.sol/DoItForIMD.json"
    checked(path.is_file(), "Run forge build first")
    artifact = json.loads(path.read_text())
    checked(set(artifact["methodIdentifiers"]) == EXPECTED_METHODS, "Unexpected external token function")
    constructors = [entry for entry in artifact["abi"] if entry["type"] == "constructor"]
    checked(len(constructors) == 1 and constructors[0]["inputs"] == [], "Constructor must take no arguments")
    checked(constructors[0]["stateMutability"] == "nonpayable", "Constructor must not receive ETH")
    checked(not any(item["type"] in ("fallback", "receive") for item in artifact["abi"]), "Unexpected fallback")

    metadata = artifact["metadata"]
    checked(metadata["compiler"]["version"] == "0.8.26+commit.8a97fa7a", "Unexpected compiler version")
    settings = metadata["settings"]
    checked(settings["metadata"]["bytecodeHash"] == "none", "Metadata hash must be disabled")
    checked(settings["evmVersion"] == "cancun", "Unexpected EVM target")
    checked(settings["optimizer"] == {"enabled": True, "runs": 200}, "Unexpected optimizer settings")
    checked(not settings.get("viaIR", False), "Unexpected via-IR setting")
    checked(not settings["libraries"], "External library linking is not supported")

    generated = {"DoItForIMD.abi.json": json_bytes(artifact["abi"])}
    bytecodes = {}
    for field, name in (("bytecode", "creation"), ("deployedBytecode", "runtime")):
        code = artifact[field]
        checked(not code.get("linkReferences"), f"Unresolved {name} library links")
        checked(not code.get("immutableReferences"), f"Unexpected {name} immutable references")
        raw_hex = code["object"].removeprefix("0x")
        raw = bytes.fromhex(raw_hex)
        checked(bool(raw) and raw.hex() == raw_hex.lower(), f"Invalid {name} bytecode")
        bytecodes[name] = {"bytes": len(raw), "sha256": sha256(raw)}
        generated[f"DoItForIMD.{name}.hex"] = ("0x" + raw.hex() + "\n").encode()
    checked(bytecodes["runtime"]["bytes"] <= 24_576, "Runtime exceeds EIP-170")

    source_files = ["src/DoItForIMD.sol", "foundry.toml", "remappings.txt", "dependencies.lock.json"]
    supply = 1_000_000_000 * 10**18
    checked(int(str(supply)) == supply, "Supply did not round-trip")
    generated["build-info.json"] = json_bytes(
        {
            "contract": "src/DoItForIMD.sol:DoItForIMD",
            "compiler": metadata["compiler"]["version"],
            "evmVersion": settings["evmVersion"],
            "optimizer": settings["optimizer"],
            "bytecodeHash": settings["metadata"]["bytecodeHash"],
            "viaIR": False,
            "constructorArguments": [],
            "token": {"name": "Do It For IMD", "symbol": "DOITFORIMD", "decimals": 18, "totalSupply": str(supply)},
            "targetChainId": 1,
            "deployedAddress": None,
            "deploymentTransaction": None,
            "status": "Build output only; deployment belongs to the IdentityMD launch process.",
            "bytecodes": bytecodes,
            "sourceSha256": {name: sha256((ROOT / name).read_bytes()) for name in source_files},
            "exportSha256": {name: sha256(content) for name, content in generated.items()},
        }
    )
    return generated


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="compare existing exports without writing")
    args = parser.parse_args()
    count = check_dependencies()
    generated = outputs()
    target = ROOT / "deployment"
    if not args.check:
        target.mkdir(exist_ok=True)
    for name, content in generated.items():
        path = target / name
        if args.check:
            checked(path.is_file() and path.read_bytes() == content, f"Stale or missing export: {name}")
        else:
            path.write_bytes(content)
            checked(path.read_bytes() == content, f"Export round-trip failed: {name}")
    print(f"Verified {count} dependency files; {'checked' if args.check else 'exported'} {len(generated)} build files.")


if __name__ == "__main__":
    main()
