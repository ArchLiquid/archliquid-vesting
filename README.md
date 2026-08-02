# ArchLiquid Vesting

Immutable cliff and linear-release schedules for ERC-20 allocations.

> **Status:** Testnet preview. This contract has not been audited by an
> external security firm. Review the source and run the test suite before
> interacting with a deployment.

## Contract

[`ArchVesting`](src/ArchVesting.sol) holds tokens for one or more beneficiaries
under schedules fixed at creation. It has no owner and no administrative
functions: a funded schedule cannot be revoked, shortened, redirected, or
withdrawn by its creator.

Each schedule records:

| Field | Meaning |
|---|---|
| `token` | ERC-20 released by the schedule. |
| `beneficiary` | Fixed recipient of every claim. |
| `total` | Tokens deposited and promised. |
| `released` | Tokens already transferred to the beneficiary. |
| `cliff` | Earliest timestamp at which any amount can be released. |
| `start` | Start of the linear vesting calculation. |
| `end` | Timestamp at which the complete allocation is vested. |

## Release curve

```text
start ── linear vesting accrues but is locked ──> cliff ──> end
  0 claimable                                  unlock      100%
```

Nothing is claimable before both `start` and `cliff`. At the cliff, all vesting
that accumulated since `start` becomes claimable. From there through `end`, the
vested amount is `total * (now - start) / (end - start)`. At or after `end`, the
full allocation is vested.

## Install and build

```bash
git clone --recurse-submodules https://github.com/ArchLiquid/archliquid-vesting.git
cd archliquid-vesting
forge build
forge test
forge build --sizes
```

Compiler settings are fixed in [`foundry.toml`](foundry.toml): Solidity 0.8.30,
Paris EVM, optimizer enabled with 200 runs, and IR compilation.

## Create one schedule

The caller approves the complete allocation and sends exactly the immutable
creation fee.

```solidity
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ArchVesting} from "@archliquid/vesting/ArchVesting.sol";

uint64 start = uint64(block.timestamp + 1 days);
uint64 cliff = uint64(block.timestamp + 30 days);
uint64 end = uint64(block.timestamp + 365 days);
uint128 allocation = uint128(100_000 ether);

IERC20(token).approve(address(vesting), allocation);
uint256 scheduleId = vesting.createSchedule{value: vesting.FEE()}(
    IERC20(token),
    beneficiary,
    allocation,
    cliff,
    start,
    end
);
```

The contract requires a nonzero beneficiary and allocation, `end > start`,
`start <= cliff <= end`, and an end in the future.

## Create a batch

`createSchedules` creates one schedule per beneficiary while charging the flat
fee once for the call.

```solidity
address[] memory beneficiaries = new address[](2);
beneficiaries[0] = firstBeneficiary;
beneficiaries[1] = secondBeneficiary;

uint128[] memory totals = new uint128[](2);
totals[0] = uint128(60_000 ether);
totals[1] = uint128(40_000 ether);

IERC20(token).approve(address(vesting), 100_000 ether);
uint256 firstScheduleId = vesting.createSchedules{
    value: vesting.FEE()
}(IERC20(token), beneficiaries, totals, cliff, start, end);
```

The returned value is the first ID in the contiguous batch. Beneficiary and
amount arrays must be nonempty and have equal length.

## Inspect and claim

```solidity
ArchVesting.Schedule memory schedule = vesting.getSchedule(scheduleId);
uint256 available = vesting.releasable(scheduleId);

if (available > 0) {
    vesting.claim(scheduleId);
}
```

Anyone may call `claim`, but tokens always transfer to the schedule's immutable
beneficiary. Repeated claims release only the newly vested difference.

## Token accounting

The contract measures the transfer for each schedule and requires the received
amount to equal `total`. Fee-on-transfer tokens therefore revert at creation
instead of leaving an underfunded promise. Rebasing or otherwise nonstandard
tokens may still alter the contract's balance after funding and require
separate compatibility review.

## Dependency pins

| Dependency | Commit |
|---|---|
| Foundry standard library | `c179529c064588ede54a0661ec3cc98219460d07` |
| OpenZeppelin Contracts | `5fd1781b1454fd1ef8e722282f86f9293cacf256` |

## Tests

The suite covers creation fees, cliff behavior, linear release, full release,
invalid windows, batch fee handling, and rejection of underfunded
fee-on-transfer schedules.

```bash
forge fmt --check
forge test -vv
forge build --sizes
```

## Related repositories

- [Staking](https://github.com/ArchLiquid/archliquid-staking)
- [Token](https://github.com/ArchLiquid/archliquid-token)
- [Integration contracts](https://github.com/ArchLiquid/archliquid-contracts)

## Security

Read [SECURITY.md](SECURITY.md) before reporting a vulnerability. Use GitHub's
private vulnerability reporting flow; do not publish exploit details in an
issue.

## License

Copyright (c) 2026 ArchLiquid. This repository is public source, not open
source. No permission to use, copy, modify, compile, deploy, or distribute the
materials is granted without prior written approval. See [LICENSE](LICENSE).
Files marked `LicenseRef-ArchLiquid-Proprietary` are governed by that license.
