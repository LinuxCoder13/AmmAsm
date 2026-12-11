# Chess - AmmAsm (BMI / APX build)

Supports almost full FIDE rules.

## Features
* Castling `O-O` and `O-O-O` for both sides
* Move validation, full legal move generation, and check/checkmate detection
* Pawn promotion to Queen / Rook / Bishop / Knight upon reaching the opposite rank
* Stalemate (automatic draw detection when the side to move has no legal moves and is not in check)
* En passant

## Current Limitations (Draw Rules)
* Threefold repetition draw (same position repeated 3 times)
* Fifty-move rule draw (50 moves without a pawn move or capture)

## Help Message
```text
  e2e4  - move a piece
  e7e8q - promote (q r b n, queen if omitted)
  e1g1  - castle (move the king two squares)
  moves - list legal moves
  quit  - leave
```

## Benchmark

```
=== chess.mix ===
*mem-read              2285188
*mem-write             554033
*cond-branch-forward   1586132
*cond-branch-backward  1174558
*total                 13369826
=== chess_apx.mix ===
*mem-read              1852817
*mem-write             338041
*cond-branch-forward   893384
*cond-branch-backward  1174565
*total                 12221648
```
