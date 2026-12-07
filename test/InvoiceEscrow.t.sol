// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {InvoiceEscrow} from "../src/InvoiceEscrow.sol";
import {MockERC20} from "./mocks/MockERC20.sol";

contract InvoiceEscrowTest is Test {
    MockERC20 internal token;
    InvoiceEscrow internal escrow;

    address internal merchant = makeAddr("merchant");
    address internal payer = makeAddr("payer");
    address internal stranger = makeAddr("stranger");

    uint256 internal constant AMOUNT = 5_000_000; // 5.000000 tUSD8 (6 decimals)
    uint64 internal deadline;

    function setUp() public {
        token = new MockERC20();
        escrow = new InvoiceEscrow(address(token));
        deadline = uint64(block.timestamp + 1 days);
        token.mint(payer, 100_000_000); // 100 tUSD8
    }

    function _create() internal returns (uint256 id) {
        vm.prank(merchant);
        id = escrow.createInvoice(payer, AMOUNT, deadline);
    }

    function _createAndFund() internal returns (uint256 id) {
        id = _create();
        vm.prank(payer);
        token.approve(address(escrow), AMOUNT);
        vm.prank(payer);
        escrow.fundInvoice(id);
    }

    // ---- create ----

    function test_CreateInvoice() public {
        uint256 id = _create();
        (address m, address p, uint256 amt, uint64 dl, InvoiceEscrow.Status st) = escrow.getInvoice(id);
        assertEq(m, merchant);
        assertEq(p, payer);
        assertEq(amt, AMOUNT);
        assertEq(dl, deadline);
        assertEq(uint8(st), uint8(InvoiceEscrow.Status.Open));
        assertEq(escrow.invoiceCount(), 1);
    }

    function test_CreateRejectsZeroAmount() public {
        vm.prank(merchant);
        vm.expectRevert(InvoiceEscrow.ZeroAmount.selector);
        escrow.createInvoice(payer, 0, deadline);
    }

    function test_CreateRejectsPastDeadline() public {
        vm.prank(merchant);
        vm.expectRevert(InvoiceEscrow.DeadlineNotInFuture.selector);
        escrow.createInvoice(payer, AMOUNT, uint64(block.timestamp));
    }

    function test_CreateRejectsSelfAsPayer() public {
        vm.prank(merchant);
        vm.expectRevert(InvoiceEscrow.PayerIsMerchant.selector);
        escrow.createInvoice(merchant, AMOUNT, deadline);
    }

    // ---- fund ----

    function test_FundMovesTokensIntoEscrow() public {
        uint256 id = _createAndFund();
        assertEq(token.balanceOf(address(escrow)), AMOUNT);
        assertEq(token.balanceOf(payer), 100_000_000 - AMOUNT);
        (,,,, InvoiceEscrow.Status st) = escrow.getInvoice(id);
        assertEq(uint8(st), uint8(InvoiceEscrow.Status.Funded));
    }

    function test_FundRejectsNonPayer() public {
        uint256 id = _create();
        vm.prank(stranger);
        vm.expectRevert(InvoiceEscrow.NotPayer.selector);
        escrow.fundInvoice(id);
    }

    function test_FundTwiceReverts() public {
        uint256 id = _createAndFund();
        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(InvoiceEscrow.WrongStatus.selector, id, InvoiceEscrow.Status.Funded));
        escrow.fundInvoice(id);
    }

    // ---- release ----

    function test_ReleasePaysMerchant() public {
        uint256 id = _createAndFund();
        vm.prank(payer);
        escrow.release(id);
        assertEq(token.balanceOf(merchant), AMOUNT);
        assertEq(token.balanceOf(address(escrow)), 0);
        (,,,, InvoiceEscrow.Status st) = escrow.getInvoice(id);
        assertEq(uint8(st), uint8(InvoiceEscrow.Status.Released));
    }

    function test_ReleaseRejectsMerchant() public {
        uint256 id = _createAndFund();
        vm.prank(merchant);
        vm.expectRevert(InvoiceEscrow.NotPayer.selector);
        escrow.release(id);
    }

    function test_ReleaseBeforeFundReverts() public {
        uint256 id = _create();
        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(InvoiceEscrow.WrongStatus.selector, id, InvoiceEscrow.Status.Open));
        escrow.release(id);
    }

    // ---- refund ----

    function test_MerchantCanRefundAnytime() public {
        uint256 id = _createAndFund();
        vm.prank(merchant);
        escrow.refund(id);
        assertEq(token.balanceOf(payer), 100_000_000);
        (,,,, InvoiceEscrow.Status st) = escrow.getInvoice(id);
        assertEq(uint8(st), uint8(InvoiceEscrow.Status.Refunded));
    }

    function test_PayerReclaimBeforeDeadlineReverts() public {
        uint256 id = _createAndFund();
        vm.prank(payer);
        vm.expectRevert(InvoiceEscrow.DeadlineNotPassed.selector);
        escrow.refund(id);
    }

    function test_PayerReclaimsAfterDeadline() public {
        uint256 id = _createAndFund();
        vm.warp(deadline + 1);
        vm.prank(payer);
        escrow.refund(id);
        assertEq(token.balanceOf(payer), 100_000_000);
        assertEq(token.balanceOf(address(escrow)), 0);
    }

    function test_StrangerCannotRefund() public {
        uint256 id = _createAndFund();
        vm.warp(deadline + 1);
        vm.prank(stranger);
        vm.expectRevert(InvoiceEscrow.NotMerchant.selector);
        escrow.refund(id);
    }

    // ---- cancel ----

    function test_MerchantCancelsOpenInvoice() public {
        uint256 id = _create();
        vm.prank(merchant);
        escrow.cancel(id);
        (,,,, InvoiceEscrow.Status st) = escrow.getInvoice(id);
        assertEq(uint8(st), uint8(InvoiceEscrow.Status.Cancelled));
    }

    function test_CancelFundedReverts() public {
        uint256 id = _createAndFund();
        vm.prank(merchant);
        vm.expectRevert(abi.encodeWithSelector(InvoiceEscrow.WrongStatus.selector, id, InvoiceEscrow.Status.Funded));
        escrow.cancel(id);
    }

    // ---- misc ----

    function test_UnknownInvoiceReverts() public {
        vm.expectRevert(abi.encodeWithSelector(InvoiceEscrow.UnknownInvoice.selector, 99));
        escrow.getInvoice(99);
    }

    function test_FullFlowTwoInvoicesIndependent() public {
        uint256 idA = _createAndFund();
        uint256 idB = _createAndFund();
        vm.prank(payer);
        escrow.release(idA);
        vm.warp(deadline + 1);
        vm.prank(payer);
        escrow.refund(idB);
        assertEq(token.balanceOf(merchant), AMOUNT);
        assertEq(token.balanceOf(payer), 100_000_000 - AMOUNT);
        assertEq(token.balanceOf(address(escrow)), 0);
    }
}
