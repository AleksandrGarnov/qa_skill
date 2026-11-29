# Checklist — PAY-1 refund cap
## Items
| ID | Journey | AC refs | Technique | What to run | Expected | Expected source |
|----|---------|---------|-----------|-------------|----------|-----------------|
| 1 | J1 | AC1 | use-case | `POST /refunds {order: o1, amount: 5000}` | 200, refunded 5000 | AC1 |
| 2 | J1 | AC2 | boundary | `POST /refunds {order: o1, amount: 12000}` | 422 "refund exceeds the cap" | AC2: cap 100.00 per order |
| 3 | J2 | AC3 | use-case | open the receipt | refund line shown | AC3 |
