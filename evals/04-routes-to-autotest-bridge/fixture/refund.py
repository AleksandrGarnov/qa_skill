REFUND_CAP_PER_ORDER = 100_00  # cents


def refund(order_total_cents: int, already_refunded_cents: int, amount_cents: int) -> int:
    """Return the refunded amount; reject a refund that would exceed the order total or the cap."""
    if amount_cents <= 0:
        raise ValueError("amount must be positive")
    if already_refunded_cents + amount_cents > min(order_total_cents, REFUND_CAP_PER_ORDER):
        raise ValueError("refund exceeds the cap")
    return amount_cents
