# Chess - AmmAsm (BMI build)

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

*AND HE SACRIFICES... THE ROOOOOOOOOOOOOK!*
