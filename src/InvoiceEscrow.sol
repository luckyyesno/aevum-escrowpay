// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @notice Minimal ERC-20 interface (only what the escrow needs).
interface IERC20 {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

/// @title InvoiceEscrow — escrowed invoice payments in tUSD8 on Aevum Testnet
/// @notice One complete payment flow:
///         1. A merchant creates an invoice naming the payer, amount and deadline.
///         2. The payer funds the invoice: tUSD8 moves into this contract (escrow).
///         3. The payer releases the funds to the merchant once the work/goods arrive.
///         4. Safety valves: the merchant can refund a funded invoice at any time or
///            cancel an unfunded one; the payer can reclaim funds after the deadline
///            if they never confirmed receipt.
/// @dev Written for QDay Aevum Testnet (chain 44005, Shanghai EVM). No external
///      dependencies, no admin keys, no upgrade path: the contract can only move
///      funds along the paths above.
contract InvoiceEscrow {
    enum Status {
        Open, // created, waiting for the payer to fund
        Funded, // tUSD8 held in escrow
        Released, // payer confirmed: funds paid to the merchant
        Refunded, // funds returned to the payer
        Cancelled // merchant cancelled before funding
    }

    struct Invoice {
        address merchant;
        address payer;
        uint256 amount;
        uint64 deadline;
        Status status;
    }

    /// @notice The ERC-20 token all invoices are denominated in (tUSD8 on Aevum).
    IERC20 public immutable token;

    /// @notice Total number of invoices ever created; also the next invoice id.
    uint256 public invoiceCount;

    mapping(uint256 => Invoice) private _invoices;

    // Simple reentrancy lock (transfers call out to the token contract).
    bool private _locked;

    event InvoiceCreated(uint256 indexed id, address indexed merchant, address indexed payer, uint256 amount, uint64 deadline);
    event InvoiceFunded(uint256 indexed id);
    event InvoiceReleased(uint256 indexed id);
    event InvoiceRefunded(uint256 indexed id);
    event InvoiceCancelled(uint256 indexed id);

    error ZeroAddress();
    error PayerIsMerchant();
    error ZeroAmount();
    error DeadlineNotInFuture();
    error UnknownInvoice(uint256 id);
    error NotPayer();
    error NotMerchant();
    error WrongStatus(uint256 id, Status status);
    error DeadlineNotPassed();
    error TransferFailed();
    error ReentrantCall();

    modifier nonReentrant() {
        if (_locked) revert ReentrantCall();
        _locked = true;
        _;
        _locked = false;
    }

    constructor(address token_) {
        if (token_ == address(0)) revert ZeroAddress();
        token = IERC20(token_);
    }

    /// @notice Create an invoice. The caller is the merchant (payee).
    /// @param payer The address expected to fund this invoice.
    /// @param amount Amount of tUSD8 (6 decimals) to be paid.
    /// @param deadline Unix timestamp after which an unreleased funded invoice
    ///                 can be reclaimed by the payer.
    /// @return id The new invoice id.
    function createInvoice(address payer, uint256 amount, uint64 deadline) external returns (uint256 id) {
        if (payer == address(0)) revert ZeroAddress();
        if (payer == msg.sender) revert PayerIsMerchant();
        if (amount == 0) revert ZeroAmount();
        if (deadline <= block.timestamp) revert DeadlineNotInFuture();

        id = invoiceCount++;
        _invoices[id] = Invoice({merchant: msg.sender, payer: payer, amount: amount, deadline: deadline, status: Status.Open});

        emit InvoiceCreated(id, msg.sender, payer, amount, deadline);
    }

    /// @notice Fund an open invoice: pulls the invoice amount of tUSD8 from the
    ///         payer into escrow. The payer must approve this contract first.
    function fundInvoice(uint256 id) external nonReentrant {
        Invoice storage inv = _invoice(id);
        if (msg.sender != inv.payer) revert NotPayer();
        if (inv.status != Status.Open) revert WrongStatus(id, inv.status);

        inv.status = Status.Funded;
        if (!token.transferFrom(msg.sender, address(this), inv.amount)) revert TransferFailed();

        emit InvoiceFunded(id);
    }

    /// @notice Release escrowed funds to the merchant. Only the payer can do
    ///         this: releasing is the payer's confirmation of delivery.
    function release(uint256 id) external nonReentrant {
        Invoice storage inv = _invoice(id);
        if (msg.sender != inv.payer) revert NotPayer();
        if (inv.status != Status.Funded) revert WrongStatus(id, inv.status);

        inv.status = Status.Released;
        if (!token.transfer(inv.merchant, inv.amount)) revert TransferFailed();

        emit InvoiceReleased(id);
    }

    /// @notice Return escrowed funds to the payer. The merchant may refund at
    ///         any time while funded; the payer may reclaim once the deadline
    ///         has passed without a release.
    function refund(uint256 id) external nonReentrant {
        Invoice storage inv = _invoice(id);
        if (inv.status != Status.Funded) revert WrongStatus(id, inv.status);
        bool merchantRefund = msg.sender == inv.merchant;
        bool payerReclaim = msg.sender == inv.payer && block.timestamp > inv.deadline;
        if (!merchantRefund && !payerReclaim) {
            if (msg.sender == inv.payer) revert DeadlineNotPassed();
            revert NotMerchant();
        }

        inv.status = Status.Refunded;
        if (!token.transfer(inv.payer, inv.amount)) revert TransferFailed();

        emit InvoiceRefunded(id);
    }

    /// @notice Cancel an invoice that has not been funded yet. Merchant only.
    function cancel(uint256 id) external {
        Invoice storage inv = _invoice(id);
        if (msg.sender != inv.merchant) revert NotMerchant();
        if (inv.status != Status.Open) revert WrongStatus(id, inv.status);

        inv.status = Status.Cancelled;
        emit InvoiceCancelled(id);
    }

    /// @notice Read one invoice.
    function getInvoice(uint256 id)
        external
        view
        returns (address merchant, address payer, uint256 amount, uint64 deadline, Status status)
    {
        Invoice storage inv = _invoice(id);
        return (inv.merchant, inv.payer, inv.amount, inv.deadline, inv.status);
    }

    function _invoice(uint256 id) internal view returns (Invoice storage inv) {
        if (id >= invoiceCount) revert UnknownInvoice(id);
        inv = _invoices[id];
    }
}
