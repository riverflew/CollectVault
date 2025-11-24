# CollectVault

A secure escrow smart contract for high-value collectibles on the Stacks blockchain, securing tokenized STX payments until complex physical verification is completed off-chain.

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Installation](#installation)
- [Usage](#usage)
- [Contract Functions](#contract-functions)
- [Deployment](#deployment)
- [Security Considerations](#security-considerations)
- [License](#license)

## Overview

CollectVault provides a trustless escrow mechanism for purchasing high-value physical collectibles. The contract holds buyer funds in escrow until an authorized verifier confirms the authenticity and condition of the physical item through off-chain verification processes. This bridges the gap between blockchain payments and real-world asset verification.

### Use Cases

- Rare collectibles trading (art, memorabilia, antiques)
- High-value item purchases requiring authentication
- Cross-border collectible transactions
- Any scenario requiring payment escrow with third-party verification

## Features

- **Three-Party Escrow**: Supports buyer, seller, and independent verifier roles
- **State Machine**: Clear escrow lifecycle with 7 distinct states (Created, Funded, Verified, Completed, Disputed, Refunded, Cancelled)
- **Expiration Protection**: Configurable expiry periods with automatic refund capability for expired escrows
- **Dispute Resolution**: Built-in dispute mechanism with verifier arbitration
- **STX Native Payments**: Direct STX token transfers without external dependencies
- **User Escrow Tracking**: Each user can track up to 50 escrows they participate in
- **Collectible Metadata**: Support for collectible IDs and descriptions for off-chain reference
- **Verification Notes**: Verifiers can attach notes documenting the verification outcome

## Technical Specifications

| Specification | Value |
|--------------|-------|
| Blockchain | Stacks |
| Language | Clarity |
| Version | 1.0.0 |
| Default Expiry | 4320 blocks (~30 days) |
| Max Escrows per User | 50 |
| Collectible ID Length | 64 characters (ASCII) |
| Description Length | 256 characters (ASCII) |

### Escrow States

| State | Value | Description |
|-------|-------|-------------|
| CREATED | 0 | Escrow created, awaiting funding |
| FUNDED | 1 | Buyer has deposited STX |
| VERIFIED | 2 | Verifier confirmed collectible authenticity |
| COMPLETED | 3 | Funds released to seller |
| DISPUTED | 4 | Dispute raised, awaiting resolution |
| REFUNDED | 5 | Funds returned to buyer |
| CANCELLED | 6 | Escrow cancelled before funding |

### Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | ERR-NOT-AUTHORIZED | Caller not authorized for this action |
| u101 | ERR-ESCROW-NOT-FOUND | Escrow ID does not exist |
| u102 | ERR-ESCROW-ALREADY-EXISTS | Escrow already exists (unused) |
| u103 | ERR-INVALID-AMOUNT | Amount must be greater than zero |
| u104 | ERR-INVALID-STATE | Escrow not in required state |
| u105 | ERR-TRANSFER-FAILED | STX transfer failed |
| u106 | ERR-NOT-BUYER | Caller is not the buyer |
| u107 | ERR-NOT-SELLER | Caller is not the seller |
| u108 | ERR-NOT-VERIFIER | Caller is not the verifier |
| u109 | ERR-ESCROW-EXPIRED | Escrow has expired |
| u110 | ERR-ESCROW-NOT-EXPIRED | Escrow has not yet expired |

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v1.0.0 or higher
- [Node.js](https://nodejs.org/) v16 or higher (for testing)

### Setup

1. Clone the repository:
```bash
git clone https://github.com/your-username/CollectVault.git
cd CollectVault
```

2. Install dependencies:
```bash
cd CollectVault_contract
npm install
```

3. Verify the installation:
```bash
clarinet check
```

### Running Tests

```bash
cd CollectVault_contract
npm test
```

Or run tests directly with Clarinet:
```bash
clarinet test
```

## Usage

### Workflow Overview

1. **Buyer creates escrow** - Specifies seller, verifier, amount, and collectible details
2. **Buyer funds escrow** - Deposits STX into the contract
3. **Physical verification** - Off-chain verification of the collectible occurs
4. **Verifier confirms** - Verifier calls `verify-collectible` with notes
5. **Funds released** - Buyer or verifier releases funds to seller

### Usage Examples

#### Creating an Escrow

```clarity
;; Buyer creates an escrow for a rare baseball card
(contract-call? .CollectVault create-escrow
    'ST1SELLER...        ;; seller address
    'ST1VERIFIER...      ;; verifier address
    u1000000000          ;; amount: 1000 STX (in microSTX)
    "CARD-1952-MANTLE"   ;; collectible ID
    "1952 Topps Mickey Mantle #311 PSA 9" ;; description
    u0                   ;; use default expiry (30 days)
)
;; Returns: (ok u0) - escrow ID
```

#### Funding an Escrow

```clarity
;; Buyer deposits the agreed STX amount
(contract-call? .CollectVault fund-escrow u0)
;; Returns: (ok true)
```

#### Verifying a Collectible

```clarity
;; Verifier confirms authenticity after physical inspection
(contract-call? .CollectVault verify-collectible
    u0  ;; escrow ID
    "Verified authentic. PSA grade confirmed. No visible damage."
)
;; Returns: (ok true)
```

#### Releasing Funds

```clarity
;; Buyer or verifier releases funds to seller
(contract-call? .CollectVault release-funds u0)
;; Returns: (ok true)
```

#### Handling Disputes

```clarity
;; Buyer or seller raises a dispute
(contract-call? .CollectVault raise-dispute u0)
;; Returns: (ok true)

;; Verifier resolves dispute (true = refund to buyer, false = pay seller)
(contract-call? .CollectVault resolve-dispute u0 true)
;; Returns: (ok true)
```

#### Refunding Expired Escrow

```clarity
;; Buyer reclaims funds after expiration (no verification occurred)
(contract-call? .CollectVault refund-expired u0)
;; Returns: (ok true)
```

#### Cancelling an Unfunded Escrow

```clarity
;; Buyer cancels before funding
(contract-call? .CollectVault cancel-escrow u0)
;; Returns: (ok true)
```

## Contract Functions

### Public Functions

#### `create-escrow`
Creates a new escrow for a collectible purchase.

**Parameters:**
- `seller` (principal): Address of the seller
- `verifier` (principal): Address of the trusted verifier
- `amount` (uint): Payment amount in microSTX
- `collectible-id` (string-ascii 64): Unique identifier for the collectible
- `description` (string-ascii 256): Description of the collectible
- `expiry-blocks` (uint): Custom expiry in blocks (0 for default)

**Returns:** `(ok uint)` - The new escrow ID

---

#### `fund-escrow`
Buyer deposits STX into the escrow.

**Parameters:**
- `escrow-id` (uint): The escrow to fund

**Returns:** `(ok bool)`

**Requirements:** Caller must be buyer, escrow must be in CREATED state

---

#### `verify-collectible`
Verifier confirms the collectible has passed physical verification.

**Parameters:**
- `escrow-id` (uint): The escrow to verify
- `notes` (string-ascii 256): Verification notes and observations

**Returns:** `(ok bool)`

**Requirements:** Caller must be verifier, escrow must be in FUNDED state

---

#### `release-funds`
Releases escrowed funds to the seller.

**Parameters:**
- `escrow-id` (uint): The escrow to complete

**Returns:** `(ok bool)`

**Requirements:** Caller must be buyer or verifier, escrow must be in VERIFIED state

---

#### `refund-expired`
Refunds buyer when escrow expires without verification.

**Parameters:**
- `escrow-id` (uint): The expired escrow

**Returns:** `(ok bool)`

**Requirements:** Caller must be buyer, escrow must be FUNDED and expired

---

#### `raise-dispute`
Raises a dispute on a funded escrow.

**Parameters:**
- `escrow-id` (uint): The escrow to dispute

**Returns:** `(ok bool)`

**Requirements:** Caller must be buyer or seller, escrow must be in FUNDED state

---

#### `resolve-dispute`
Verifier resolves a dispute by deciding fund allocation.

**Parameters:**
- `escrow-id` (uint): The disputed escrow
- `refund-buyer` (bool): True to refund buyer, false to pay seller

**Returns:** `(ok bool)`

**Requirements:** Caller must be verifier, escrow must be in DISPUTED state

---

#### `cancel-escrow`
Cancels an unfunded escrow.

**Parameters:**
- `escrow-id` (uint): The escrow to cancel

**Returns:** `(ok bool)`

**Requirements:** Caller must be buyer, escrow must be in CREATED state

---

#### `set-default-expiry`
Admin function to update the default expiry period.

**Parameters:**
- `blocks` (uint): New default expiry in blocks

**Returns:** `(ok bool)`

**Requirements:** Caller must be contract owner

### Read-Only Functions

#### `get-escrow`
Returns complete escrow details.

**Parameters:** `escrow-id` (uint)

**Returns:** Optional escrow tuple or none

---

#### `get-escrow-state`
Returns the current state of an escrow.

**Parameters:** `escrow-id` (uint)

**Returns:** `(ok uint)` or error

---

#### `get-user-escrows`
Returns list of escrow IDs for a user.

**Parameters:** `user` (principal)

**Returns:** List of up to 50 escrow IDs

---

#### `get-escrow-count`
Returns total number of escrows created.

**Returns:** uint

---

#### `get-default-expiry`
Returns current default expiry period in blocks.

**Returns:** uint

---

#### `is-expired`
Checks if an escrow has expired.

**Parameters:** `escrow-id` (uint)

**Returns:** `(ok bool)` or error

---

#### `get-state-name`
Converts state number to human-readable string.

**Parameters:** `state` (uint)

**Returns:** String name of state

## Deployment

### Local Development (Devnet)

1. Start the local Clarinet console:
```bash
cd CollectVault_contract
clarinet console
```

2. The contract is automatically deployed to devnet. Test functions interactively.

### Testnet Deployment

1. Configure your testnet account in `settings/Devnet.toml`

2. Generate deployment plan:
```bash
clarinet deployments generate --testnet
```

3. Deploy to testnet:
```bash
clarinet deployments apply --testnet
```

### Mainnet Deployment

1. Configure mainnet settings in `settings/Mainnet.toml`

2. Generate deployment plan:
```bash
clarinet deployments generate --mainnet
```

3. Review the deployment plan carefully

4. Deploy to mainnet:
```bash
clarinet deployments apply --mainnet
```

**Important:** Ensure you have sufficient STX for deployment fees on mainnet.

## Security Considerations

### Trust Model

- **Verifier Trust**: The verifier has significant power in this system. They can:
  - Approve verification (enabling fund release)
  - Resolve disputes in favor of either party
  - Choose to act or not act (potentially causing expiry)

  Select verifiers carefully - consider professional authentication services or established escrow providers.

### Best Practices

1. **Verifier Selection**: Use reputable, independent verification services with track records
2. **Amount Verification**: Always verify the escrow amount matches the agreed price before funding
3. **Expiry Configuration**: Set appropriate expiry periods based on verification complexity
4. **Off-Chain Documentation**: Maintain records of collectible details, images, and verification criteria
5. **Test Transactions**: Test the workflow with small amounts before high-value transactions

### Known Limitations

- **No Partial Releases**: Funds are released entirely to one party; no split payments
- **Single Verifier**: Each escrow has one verifier; no multi-sig verification support
- **Fixed Roles**: Buyer, seller, and verifier cannot be changed after escrow creation
- **List Limits**: Users are limited to 50 escrows in their tracking list
- **No Time Extensions**: Expiry cannot be extended after escrow creation

### Contract Ownership

The contract owner (deployer) can only modify the default expiry period. They cannot:
- Access or redirect escrowed funds
- Modify individual escrows
- Change participants in existing escrows

### Audit Status

This contract should undergo a professional security audit before mainnet deployment with significant value. Review the code thoroughly and test extensively on testnet.

## Project Structure

```
CollectVault/
├── README.md
├── .gitignore
└── CollectVault_contract/
    ├── Clarinet.toml
    ├── package.json
    ├── tsconfig.json
    ├── vitest.config.js
    ├── contracts/
    │   └── CollectVault.clar
    ├── settings/
    │   └── [network configurations]
    └── tests/
        └── [test files]
```

## Contributing

Contributions are welcome. Please ensure:

1. All tests pass before submitting
2. New features include appropriate tests
3. Code follows Clarity best practices
4. Documentation is updated for any changes

## License

This project is open source. Please check the repository for license details.

---

For questions or support, please open an issue in the repository.
