# Bitcoin Yield Vault - sBTC Staking Protocol

[![Stacks](https://img.shields.io/badge/Stacks-Blockchain-purple)](https://stacks.co)
[![Clarity](https://img.shields.io/badge/Language-Clarity-blue)](https://clarity-lang.org)

## Overview

The Bitcoin Yield Vault is a sophisticated DeFi protocol that enables Bitcoin holders to earn yield on their synthetic Bitcoin (sBTC) holdings through secure, time-locked staking mechanisms. Built on the Stacks blockchain using Clarity smart contracts, it provides automated reward distribution with comprehensive security safeguards.

### Key Features

- 🔒 **Secure Staking**: Time-locked administrative controls with emergency safeguards
- 💰 **Automated Yield**: Real-time reward calculation and distribution
- 🛡️ **Emergency Protection**: Crisis management with emergency withdrawal system
- 📊 **Transparent Operations**: Comprehensive event logging and statistics
- ⚡ **Efficient Design**: Gas-optimized with overflow protection
- 🔧 **Admin Controls**: Multi-signature compatible governance functions

## Contract Architecture

### Core Components

#### 1. State Management

- **User Deposits**: Track individual sBTC deposits and balances
- **Reward System**: Calculate and distribute yield based on time and rate
- **Admin Controls**: Time-locked governance with emergency overrides
- **Protocol Stats**: Daily statistics and performance metrics

#### 2. Security Features

- **Time-locked Admin Actions**: 24-hour delay for critical parameter changes
- **Emergency Mode**: Immediate protocol shutdown capability
- **Deposit Limits**: Configurable per-user and global limits
- **Overflow Protection**: Mathematical safeguards against arithmetic overflow

#### 3. Yield Calculation Engine

```clarity
;; Enhanced precision yield calculation
(define-read-only (calculate-pending-rewards (user principal))
  (let (
      (user-deposit (get-user-deposit user))
      (blocks-elapsed (- current-block last-deposit))
      (rate-factor (/ (* yield-rate PRECISION_FACTOR) 
                     (* u100 yield-period)))
    )
    ;; Precise calculation with overflow protection
    (/ (* user-deposit rate-factor blocks-elapsed) PRECISION_FACTOR)
  )
)
```

## Data Flow

```mermaid
sequenceDiagram
    participant User
    participant Vault
    participant sBTC Token
    participant Admin
    
    Note over User,Admin: Deposit Flow
    User->>Vault: deposit-sbtc(amount)
    Vault->>sBTC Token: transfer(amount, user, vault)
    Vault->>Vault: update-user-deposits
    Vault->>Vault: calculate-pending-rewards
    Vault->>User: ok(amount)
    
    Note over User,Admin: Reward Claim Flow
    User->>Vault: claim-rewards()
    Vault->>Vault: calculate-total-rewards
    Vault->>sBTC Token: transfer(rewards, vault, user)
    Vault->>Vault: update-reward-tracking
    Vault->>User: ok(reward-amount)
    
    Note over User,Admin: Admin Flow
    Admin->>Vault: schedule-yield-rate-change(new-rate)
    Vault->>Vault: map-set pending-admin-actions
    Note over Vault: Wait for timelock period
    Admin->>Vault: execute-yield-rate-change(new-rate)
    Vault->>Vault: update-yield-rate
```

## Installation & Deployment

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) for local development
- [Stacks CLI](https://docs.stacks.co/write-smart-contracts/cli-wallet-quickstart) for deployment
- Node.js and npm for frontend integration

### Local Development

```bash
# Clone the repository
git clone https://github.com/senga-alt/bitcoin-yield-vault.git
cd bitcoin-yield-vault

# Initialize Clarinet project
clarinet new bitcoin-yield-vault
cd bitcoin-yield-vault

# Add the contract
cp path/to/bitcoin-yield-vault.clar contracts/

# Run tests
clarinet test

# Check contract
clarinet check
```

### Deployment

```bash
# Deploy to testnet
clarinet deploy --testnet

# Deploy to mainnet (ensure proper configuration)
clarinet deploy --mainnet
```

## Usage Examples

### For Users

#### Deposit sBTC

```javascript
// Using @stacks/transactions
const depositTx = await makeContractCall({
  contractAddress: 'SP...', // Contract address
  contractName: 'bitcoin-yield-vault',
  functionName: 'deposit-sbtc',
  functionArgs: [uintCV(1000000)], // 0.01 sBTC
  senderKey: privateKey,
  network: new StacksTestnet()
});
```

#### Claim Rewards

```javascript
const claimTx = await makeContractCall({
  contractAddress: 'SP...',
  contractName: 'bitcoin-yield-vault',
  functionName: 'claim-rewards',
  functionArgs: [],
  senderKey: privateKey,
  network: new StacksTestnet()
});
```

#### Check Position

```javascript
const userPosition = await callReadOnlyFunction({
  contractAddress: 'SP...',
  contractName: 'bitcoin-yield-vault',
  functionName: 'get-user-position',
  functionArgs: [principalCV('SP1...')],
  network: new StacksTestnet()
});
```

### For Administrators

#### Update Yield Rate (Time-locked)

```javascript
// Step 1: Schedule the change
const scheduleTx = await makeContractCall({
  contractAddress: 'SP...',
  contractName: 'bitcoin-yield-vault',
  functionName: 'schedule-yield-rate-change',
  functionArgs: [uintCV(75)], // 0.75% yield rate
  senderKey: adminPrivateKey,
  network: new StacksTestnet()
});

// Step 2: Execute after timelock (24 hours later)
const executeTx = await makeContractCall({
  contractAddress: 'SP...',
  contractName: 'bitcoin-yield-vault',
  functionName: 'execute-yield-rate-change',
  functionArgs: [uintCV(75)],
  senderKey: adminPrivateKey,
  network: new StacksTestnet()
});
```

## API Reference

### Read-Only Functions

| Function | Parameters | Returns | Description |
|----------|------------|---------|-------------|
| `get-user-deposit` | `user: principal` | `uint` | Get user's current deposit balance |
| `get-user-rewards` | `user: principal` | `uint` | Get user's accumulated rewards |
| `get-user-position` | `user: principal` | `{deposit: uint, rewards: uint, ...}` | Complete user position info |
| `calculate-pending-rewards` | `user: principal` | `uint` | Calculate current pending rewards |
| `get-vault-balance` | - | `uint` | Get vault's total sBTC balance |
| `get-protocol-info` | - | `{yield-rate: uint, ...}` | Protocol configuration |

### Public Functions

| Function | Parameters | Access | Description |
|----------|------------|--------|-------------|
| `deposit-sbtc` | `amount: uint` | User | Deposit sBTC into vault |
| `withdraw-sbtc` | `amount: uint` | User | Withdraw sBTC from vault |
| `claim-rewards` | - | User | Claim accumulated rewards |
| `emergency-withdraw` | - | User | Emergency withdrawal (emergency mode only) |
| `enable-emergency-mode` | - | Admin | Enable emergency mode |
| `schedule-yield-rate-change` | `new-rate: uint` | Admin | Schedule yield rate change |
| `fund-vault` | `amount: uint` | Anyone | Add sBTC to vault for rewards |

## Security Considerations

### Smart Contract Security

- **Reentrancy Protection**: Uses CEI (Checks-Effects-Interactions) pattern
- **Overflow Protection**: Mathematical safeguards with precision factors
- **Access Control**: Role-based permissions with timelock mechanisms
- **Emergency Safeguards**: Circuit breakers and emergency withdrawal

### Economic Security

- **Yield Rate Limits**: Maximum 10% yield rate to prevent economic attacks
- **Deposit Limits**: Configurable limits to prevent concentration risk
- **Time-locked Admin Actions**: 24-hour delay for critical changes
- **Reward Calculation Caps**: Prevents excessive reward claims

### Operational Security

- **Multi-signature Compatible**: Admin functions support multi-sig wallets
- **Event Logging**: Comprehensive audit trail for all operations
- **Protocol Pause**: Ability to pause operations during issues
- **Emergency Mode**: Complete protocol shutdown capability

## Configuration

### Protocol Parameters

| Parameter | Default Value | Range | Description |
|-----------|---------------|-------|-------------|
| `yield-rate` | 50 (0.5%) | 0-1000 (0-10%) | Annual yield rate in basis points |
| `max-deposit-limit` | 10 sBTC | 0.01-1000 sBTC | Maximum deposit per user |
| `admin-actions-timelock` | 144 blocks (~24h) | 1-1008 blocks | Admin action delay |
| `yield-period` | 144 blocks (~24h) | 1-1008 blocks | Reward calculation period |

### Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| 100 | `ERR_NOT_OWNER` | Not contract owner |
| 101 | `ERR_INSUFFICIENT_BALANCE` | Insufficient balance |
| 102 | `ERR_INSUFFICIENT_VAULT_FUNDS` | Vault has insufficient funds |
| 103 | `ERR_UNAUTHORIZED` | Unauthorized access |
| 104 | `ERR_DEPOSIT_FAILED` | Deposit transaction failed |
| 105 | `ERR_WITHDRAW_FAILED` | Withdrawal transaction failed |
| 106 | `ERR_DEPOSIT_LIMIT_REACHED` | User deposit limit exceeded |
| 107 | `ERR_INVALID_YIELD_RATE` | Invalid yield rate parameter |
| 110 | `ERR_EMERGENCY_MODE_ACTIVE` | Emergency mode is active |
| 111 | `ERR_TIMELOCK_NOT_EXPIRED` | Admin timelock not expired |

## Testing

### Unit Tests

```bash
# Run all tests
clarinet test

# Run specific test file
clarinet test tests/bitcoin-yield-vault_test.ts

# Test with coverage
clarinet test --coverage
```

### Integration Tests

```bash
# Test deposit flow
clarinet console
> (contract-call? .bitcoin-yield-vault deposit-sbtc u1000000)

# Test reward calculation
> (contract-call? .bitcoin-yield-vault get-user-position 'ST1....address)
```

## Contributing

1. **Fork the repository**
2. **Create a feature branch**: `git checkout -b feature/amazing-feature`
3. **Write tests** for your changes
4. **Run the test suite**: `clarinet test`
5. **Commit your changes**: `git commit -m 'Add amazing feature'`
6. **Push to the branch**: `git push origin feature/amazing-feature`
7. **Open a Pull Request**

### Development Guidelines

- Follow Clarity best practices
- Write comprehensive tests
- Document all public functions
- Use descriptive variable names
- Add comments for complex logic
