# PayBits - Buy Now, Pay Later Smart Contract

A comprehensive Buy Now, Pay Later (BNPL) system built on the Stacks blockchain that allows users to split payments into installments with interest and late fee management.

## Overview

PayBits enables merchants to offer installment payment options to customers while managing credit profiles, payment schedules, and risk assessment through smart contract automation.

## Features

- **Installment Payments**: Split purchases into 2-12 monthly installments
- **Credit Management**: Dynamic credit scoring and limit management
- **Merchant Integration**: Register merchants with custom fee structures
- **Interest Calculation**: Configurable interest rates with compound calculation
- **Late Fee Management**: Automatic late fee calculation for overdue payments
- **Emergency Controls**: Admin functions for contract management and recovery

## Contract Configuration

### Key Constants

- **Minimum Loan Amount**: 1 STX (1,000,000 microSTX)
- **Maximum Loan Amount**: 100,000 STX (10,000,000,000 microSTX)
- **Installment Range**: 2-12 installments
- **Default Interest Rate**: 5% annually (500 basis points)
- **Late Fee Rate**: 2% (200 basis points)
- **Maximum Credit Limit**: 10,000 STX per user
- **Payment Due Period**: ~24 hours (144 blocks)

### Error Codes

- `u100`: Unauthorized access
- `u101`: Invalid amount
- `u102`: Invalid installment count
- `u103`: Loan not found
- `u104`: Payment already made
- `u105`: Insufficient balance
- `u106`: Loan already completed
- `u107`: Invalid merchant
- `u108`: Loan overdue
- `u109`: Invalid parameters
- `u110`: Credit limit exceeded
- `u111`: Invalid principal
- `u112`: Invalid loan ID

## Data Structures

### Loan Record

```clarity
{
    borrower: principal,
    merchant: principal,
    total-amount: uint,
    installment-amount: uint,
    installments-total: uint,
    installments-paid: uint,
    interest-rate: uint,
    created-at: uint,
    due-date: uint,
    status: string-ascii, // "active", "completed", "defaulted"
    late-fees: uint
}
```

### User Profile

```clarity
{
    credit-limit: uint,
    total-borrowed: uint,
    successful-loans: uint,
    defaulted-loans: uint,
    credit-score: uint
}
```

### Merchant Profile

```clarity
{
    name: string-ascii,
    fee-rate: uint,
    total-sales: uint,
    active: bool
}
```

### Payment Record

```clarity
{
    amount: uint,
    paid-at: uint,
    late-fee: uint,
    status: string-ascii // "paid", "pending", "overdue"
}
```

## Public Functions

### Admin Functions

#### `set-contract-paused(paused: bool)`
Pause or unpause the contract (owner only).

#### `set-interest-rate(new-rate: uint)`
Update the default interest rate (owner only, max 20%).

#### `register-merchant(merchant: principal, name: string-ascii, fee-rate: uint)`
Register a new merchant with custom fee rate (owner only).

#### `emergency-withdraw(amount: uint)`
Emergency fund withdrawal when contract is paused (owner only).

#### `mark-loan-default(loan-id: uint)`
Manually mark a loan as defaulted (owner only).

### Merchant Functions

#### `create-loan(borrower: principal, amount: uint, installments: uint)`
Create a new installment loan for a customer.

**Parameters:**
- `borrower`: Customer's wallet address
- `amount`: Total loan amount in microSTX
- `installments`: Number of payment installments (2-12)

**Returns:** Loan ID

**Validations:**
- Amount within min/max limits
- Valid installment count
- Merchant is registered and active
- Customer within credit limit
- Contract not paused

### User Functions

#### `make-payment(loan-id: uint)`
Make the next scheduled payment for a loan.

**Process:**
1. Validates loan exists and is active
2. Calculates late fees if overdue
3. Transfers payment from user to contract
4. Updates payment and loan records
5. Sets up next payment or completes loan
6. Updates user credit score

#### `get-user-credit-limit(user: principal)`
Retrieve the current credit limit for a user.

## Read-Only Functions

### `get-loan(loan-id: uint)`
Retrieve complete loan information.

### `get-payment(loan-id: uint, payment-number: uint)`
Get details of a specific payment.

### `get-user-profile(user: principal)`
Retrieve user's credit profile and statistics.

### `get-merchant(merchant: principal)`
Get merchant registration details.

### `get-user-loans(user: principal)`
List all loan IDs for a user (up to 10 loans).

### `calculate-next-payment(loan-id: uint)`
Calculate the next payment amount and due date.

### `get-contract-stats()`
Retrieve overall contract statistics and configuration.

## Usage Examples

### For Merchants

1. **Register as Merchant** (Admin required)
```clarity
(contract-call? .paybits register-merchant 'SP1MERCHANT "Online Store" u150)
```

2. **Create Customer Loan**
```clarity
(contract-call? .paybits create-loan 'SP1CUSTOMER u5000000 u6)
;; Creates 6-installment loan for 5 STX
```

### For Customers

1. **Make Payment**
```clarity
(contract-call? .paybits make-payment u1)
;; Pay next installment for loan #1
```

2. **Check Credit Profile**
```clarity
(contract-call? .paybits get-user-profile 'SP1CUSTOMER)
```

3. **View Loan Details**
```clarity
(contract-call? .paybits get-loan u1)
```

## Interest and Fee Calculation

### Interest Calculation
```
Interest = (Principal × Rate × Periods) / (Basis Points × 12)
```

### Installment Amount
```
Installment = (Principal + Total Interest) / Number of Installments
```

### Late Fee
```
Late Fee = Payment Amount × Late Fee Rate / Basis Points
```

## Credit Scoring

### Initial Credit Score
New users start with a credit score of 650 and credit limit of 100 STX.

### Score Updates
- **Successful Payment**: +5 points (max 850)
- **Late Payment**: -20 points (min 300)
- **Loan Default**: -20 points (min 300)

## Security Features

### Access Control
- Owner-only administrative functions
- Borrower-only payment functions
- Merchant validation for loan creation

### Input Validation
- Amount limits and ranges
- Principal address validation
- Installment count validation
- Parameter bounds checking

### Emergency Features
- Contract pause functionality
- Emergency withdrawal capability
- Manual default marking

## Integration Guidelines

### For E-commerce Platforms
1. Register as merchant through contract owner
2. Integrate loan creation in checkout flow
3. Handle payment status updates
4. Implement webhook for payment notifications

### For Wallet Applications
1. Implement payment scheduling interface
2. Display loan status and payment history
3. Send payment reminders based on due dates
4. Handle late fee calculations in UI

## Support and Maintenance

### Monitoring
- Track loan default rates
- Monitor payment patterns
- Analyze merchant performance
- Review credit score distributions