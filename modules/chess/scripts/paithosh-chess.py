#!/usr/bin/env python3
"""Paithosh Chess Engine & Simulator backend (pure stdlib + optional Stockfish UCI)."""

import json
import math
import os
import shutil
import subprocess
import sys
import tempfile
import time

START_FEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
FILES = "abcdefgh"
RANKS = "87654321"

KNIGHT_OFFS = [(-2, -1), (-2, 1), (-1, -2), (-1, 2), (1, -2), (1, 2), (2, -1), (2, 1)]
KING_OFFS = [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)]
BISHOP_DIRS = [(-1, -1), (-1, 1), (1, -1), (1, 1)]
ROOK_DIRS = [(-1, 0), (1, 0), (0, -1), (0, 1)]


def sq_to_rc(sq):
    return sq // 8, sq % 8


def rc_to_sq(r, c):
    return r * 8 + c


def sq_name(sq):
    return FILES[sq % 8] + RANKS[sq // 8]


def name_to_sq(name):
    if len(name) != 2 or name[0] not in FILES or name[1] not in RANKS:
        return -1
    return rc_to_sq(RANKS.index(name[1]), FILES.index(name[0]))


def piece_color(p):
    if not p:
        return ""
    return "w" if p.isupper() else "b"


class ChessBoard:
    def __init__(self, fen=START_FEN):
        self.board = [""] * 64
        self.turn = "w"
        self.castling = "KQkq"
        self.ep = -1
        self.halfmove = 0
        self.fullmove = 1
        self.load_fen(fen)

    def clone(self):
        b = ChessBoard.__new__(ChessBoard)
        b.board = self.board[:]
        b.turn = self.turn
        b.castling = self.castling
        b.ep = self.ep
        b.halfmove = self.halfmove
        b.fullmove = self.fullmove
        return b

    def load_fen(self, fen):
        parts = fen.strip().split()
        if len(parts) < 4:
            raise ValueError("Invalid FEN")
        rows = parts[0].split("/")
        if len(rows) != 8:
            raise ValueError("Invalid FEN ranks")
        board = [""] * 64
        for r, row in enumerate(rows):
            c = 0
            for ch in row:
                if ch.isdigit():
                    c += int(ch)
                elif ch in "PNBRQKpnbrqk":
                    if c >= 8:
                        raise ValueError("Invalid FEN row width")
                    board[r * 8 + c] = ch
                    c += 1
                else:
                    raise ValueError(f"Invalid FEN char: {ch}")
            if c != 8:
                raise ValueError("Invalid FEN row length")
        self.board = board
        self.turn = parts[1] if parts[1] in ("w", "b") else "w"
        self.castling = "" if parts[2] == "-" else parts[2]
        self.ep = -1 if parts[3] == "-" else name_to_sq(parts[3])
        self.halfmove = int(parts[4]) if len(parts) > 4 else 0
        self.fullmove = int(parts[5]) if len(parts) > 5 else 1

    def to_fen(self):
        rows = []
        for r in range(8):
            empty = 0
            s = []
            for c in range(8):
                p = self.board[r * 8 + c]
                if not p:
                    empty += 1
                else:
                    if empty:
                        s.append(str(empty))
                        empty = 0
                    s.append(p)
            if empty:
                s.append(str(empty))
            rows.append("".join(s))
        c_str = self.castling if self.castling else "-"
        ep_str = sq_name(self.ep) if self.ep >= 0 else "-"
        return f"{'/'.join(rows)} {self.turn} {c_str} {ep_str} {self.halfmove} {self.fullmove}"

    def pos_key(self):
        return f"{''.join(p or '.' for p in self.board)} {self.turn} {self.castling} {self.ep}"

    def is_attacked(self, sq, by_color):
        r, c = sq_to_rc(sq)
        # Pawns
        pawn = "P" if by_color == "w" else "p"
        pr = r + 1 if by_color == "w" else r - 1
        if 0 <= pr < 8:
            for dc in (-1, 1):
                pc = c + dc
                if 0 <= pc < 8 and self.board[pr * 8 + pc] == pawn:
                    return True
        # Knights
        knight = "N" if by_color == "w" else "n"
        for dr, dc in KNIGHT_OFFS:
            nr, nc = r + dr, c + dc
            if 0 <= nr < 8 and 0 <= nc < 8 and self.board[nr * 8 + nc] == knight:
                return True
        # King
        king = "K" if by_color == "w" else "k"
        for dr, dc in KING_OFFS:
            nr, nc = r + dr, c + dc
            if 0 <= nr < 8 and 0 <= nc < 8 and self.board[nr * 8 + nc] == king:
                return True
        # Bishops / Queens
        diag_pieces = ("B", "Q") if by_color == "w" else ("b", "q")
        for dr, dc in BISHOP_DIRS:
            nr, nc = r + dr, c + dc
            while 0 <= nr < 8 and 0 <= nc < 8:
                p = self.board[nr * 8 + nc]
                if p:
                    if p in diag_pieces:
                        return True
                    break
                nr += dr
                nc += dc
        # Rooks / Queens
        orth_pieces = ("R", "Q") if by_color == "w" else ("r", "q")
        for dr, dc in ROOK_DIRS:
            nr, nc = r + dr, c + dc
            while 0 <= nr < 8 and 0 <= nc < 8:
                p = self.board[nr * 8 + nc]
                if p:
                    if p in orth_pieces:
                        return True
                    break
                nr += dr
                nc += dc
        return False

    def king_sq(self, color):
        target = "K" if color == "w" else "k"
        for i, p in enumerate(self.board):
            if p == target:
                return i
        return -1

    def in_check(self, color=None):
        c = color or self.turn
        ksq = self.king_sq(c)
        if ksq < 0:
            return False
        return self.is_attacked(ksq, "b" if c == "w" else "w")

    def _pseudo_moves(self):
        moves = []
        us = self.turn
        them = "b" if us == "w" else "w"
        for sq, p in enumerate(self.board):
            if not p or piece_color(p) != us:
                continue
            r, c = sq_to_rc(sq)
            pt = p.upper()
            if pt == "P":
                step = -1 if us == "w" else 1
                start_row = 6 if us == "w" else 1
                promo_row = 0 if us == "w" else 7
                nr = r + step
                if 0 <= nr < 8 and not self.board[nr * 8 + c]:
                    to = nr * 8 + c
                    if nr == promo_row:
                        for pr in ("q", "r", "b", "n"):
                            moves.append((sq, to, pr))
                    else:
                        moves.append((sq, to, ""))
                        nr2 = r + 2 * step
                        if r == start_row and not self.board[nr2 * 8 + c]:
                            moves.append((sq, nr2 * 8 + c, ""))
                for dc in (-1, 1):
                    nc = c + dc
                    if 0 <= nr < 8 and 0 <= nc < 8:
                        to = nr * 8 + nc
                        tp = self.board[to]
                        if (tp and piece_color(tp) == them) or to == self.ep:
                            if nr == promo_row:
                                for pr in ("q", "r", "b", "n"):
                                    moves.append((sq, to, pr))
                            else:
                                moves.append((sq, to, ""))
            elif pt == "N":
                for dr, dc in KNIGHT_OFFS:
                    nr, nc = r + dr, c + dc
                    if 0 <= nr < 8 and 0 <= nc < 8:
                        tp = self.board[nr * 8 + nc]
                        if not tp or piece_color(tp) == them:
                            moves.append((sq, nr * 8 + nc, ""))
            elif pt in ("B", "R", "Q"):
                dirs = BISHOP_DIRS if pt == "B" else (ROOK_DIRS if pt == "R" else BISHOP_DIRS + ROOK_DIRS)
                for dr, dc in dirs:
                    nr, nc = r + dr, c + dc
                    while 0 <= nr < 8 and 0 <= nc < 8:
                        to = nr * 8 + nc
                        tp = self.board[to]
                        if not tp:
                            moves.append((sq, to, ""))
                        else:
                            if piece_color(tp) == them:
                                moves.append((sq, to, ""))
                            break
                        nr += dr
                        nc += dc
            elif pt == "K":
                for dr, dc in KING_OFFS:
                    nr, nc = r + dr, c + dc
                    if 0 <= nr < 8 and 0 <= nc < 8:
                        tp = self.board[nr * 8 + nc]
                        if not tp or piece_color(tp) == them:
                            moves.append((sq, nr * 8 + nc, ""))
                # Castling
                if not self.in_check(us):
                    if us == "w" and sq == 60:
                        if "K" in self.castling and not self.board[61] and not self.board[62]:
                            if not self.is_attacked(61, "b") and not self.is_attacked(62, "b"):
                                moves.append((60, 62, ""))
                        if "Q" in self.castling and not self.board[59] and not self.board[58] and not self.board[57]:
                            if not self.is_attacked(59, "b") and not self.is_attacked(58, "b"):
                                moves.append((60, 58, ""))
                    elif us == "b" and sq == 4:
                        if "k" in self.castling and not self.board[5] and not self.board[6]:
                            if not self.is_attacked(5, "w") and not self.is_attacked(6, "w"):
                                moves.append((4, 6, ""))
                        if "q" in self.castling and not self.board[3] and not self.board[2] and not self.board[1]:
                            if not self.is_attacked(3, "w") and not self.is_attacked(2, "w"):
                                moves.append((4, 2, ""))
        return moves

    def _apply_raw(self, fr, to, promo=""):
        p = self.board[fr]
        pt = p.upper()
        us = self.turn
        captured = self.board[to]
        is_ep = pt == "P" and to == self.ep and not captured

        self.board[to] = (promo.upper() if us == "w" else promo.lower()) if promo else p
        self.board[fr] = ""

        if is_ep:
            cap_sq = to + 8 if us == "w" else to - 8
            captured = self.board[cap_sq]
            self.board[cap_sq] = ""

        # Castling rook move
        if pt == "K" and abs(to - fr) == 2:
            if to == 62:
                self.board[61], self.board[63] = self.board[63], ""
            elif to == 58:
                self.board[59], self.board[56] = self.board[56], ""
            elif to == 6:
                self.board[5], self.board[7] = self.board[7], ""
            elif to == 2:
                self.board[3], self.board[0] = self.board[0], ""

        # Update castling rights
        if pt == "K":
            self.castling = self.castling.replace("K", "").replace("Q", "") if us == "w" else self.castling.replace("k", "").replace("q", "")
        for sq_idx, right in ((63, "K"), (56, "Q"), (7, "k"), (0, "q")):
            if fr == sq_idx or to == sq_idx:
                self.castling = self.castling.replace(right, "")

        # En passant target
        if pt == "P" and abs(to - fr) == 16:
            self.ep = (fr + to) // 2
        else:
            self.ep = -1

        self.halfmove = 0 if (pt == "P" or captured) else self.halfmove + 1
        if us == "b":
            self.fullmove += 1
        self.turn = "b" if us == "w" else "w"

    def legal_moves(self):
        us = self.turn
        res = []
        for fr, to, promo in self._pseudo_moves():
            nb = self.clone()
            nb._apply_raw(fr, to, promo)
            if not nb.in_check(us):
                res.append((fr, to, promo))
        return res

    def move_to_san(self, fr, to, promo, all_legal):
        p = self.board[fr]
        pt = p.upper()
        if pt == "K" and abs(to - fr) == 2:
            san = "O-O" if to % 8 == 6 else "O-O-O"
        else:
            is_cap = bool(self.board[to]) or (pt == "P" and to == self.ep)
            if pt == "P":
                san = f"{FILES[fr % 8]}x" if is_cap else ""
                san += sq_name(to)
                if promo:
                    san += "=" + promo.upper()
            else:
                same_dest = [m for m in all_legal if m[1] == to and m[0] != fr and self.board[m[0]].upper() == pt]
                disamb = ""
                if same_dest:
                    same_file = any((m[0] % 8) == (fr % 8) for m in same_dest)
                    same_rank = any((m[0] // 8) == (fr // 8) for m in same_dest)
                    if not same_file:
                        disamb = FILES[fr % 8]
                    elif not same_rank:
                        disamb = RANKS[fr // 8]
                    else:
                        disamb = sq_name(fr)
                san = pt + disamb + ("x" if is_cap else "") + sq_name(to)
        nb = self.clone()
        nb._apply_raw(fr, to, promo)
        if nb.in_check(nb.turn):
            san += "#" if not nb.legal_moves() else "+"
        return san

    def push_uci(self, uci):
        uci = uci.strip().lower()
        if len(uci) < 4:
            return None
        fr = name_to_sq(uci[:2])
        to = name_to_sq(uci[2:4])
        promo = uci[4] if len(uci) > 4 else ""
        legal = self.legal_moves()
        match = None
        for m in legal:
            if m[0] == fr and m[1] == to and (m[2] == promo or (m[2] == "q" and not promo)):
                match = m
                break
        if not match:
            return None
        san = self.move_to_san(match[0], match[1], match[2], legal)
        self._apply_raw(match[0], match[1], match[2])
        return {"uci": sq_name(match[0]) + sq_name(match[1]) + match[2], "san": san}

    def is_insufficient_material(self):
        pieces = [p for p in self.board if p and p.upper() != "K"]
        if not pieces:
            return True
        if len(pieces) == 1 and pieces[0].upper() in ("N", "B"):
            return True
        return False


def format_eval(cp, mate, turn):
    # Normalize to White's perspective
    sign = 1 if turn == "w" else -1
    if mate is not None:
        m = mate * sign
        if m > 0:
            return 100.0, f"M{m}", f"Mate in {m} (White)"
        elif m < 0:
            return 0.0, f"-M{abs(m)}", f"Mate in {abs(m)} (Black)"
        return 50.0, "M0", "Checkmate"

    w_cp = (cp or 0) * sign
    win_pct = round(50.0 + 50.0 * (2.0 / (1.0 + math.exp(-0.00368208 * w_cp)) - 1.0), 1)
    pawns = w_cp / 100.0
    if abs(pawns) < 0.05:
        label = "0.0"
    elif pawns > 0:
        label = f"+{pawns:.1f}"
    else:
        label = f"{pawns:.1f}"

    if w_cp >= 300:
        verdict = "Winning for White"
    elif w_cp >= 120:
        verdict = "Clear White advantage"
    elif w_cp >= 40:
        verdict = "Slight White edge"
    elif w_cp > -40:
        verdict = "Balanced position"
    elif w_cp > -120:
        verdict = "Slight Black edge"
    elif w_cp > -300:
        verdict = "Clear Black advantage"
    else:
        verdict = "Winning for Black"

    return win_pct, label, verdict


def classify_move(prev_win_pct, curr_win_pct, mover_color, legal_count, played_uci, best_uci):
    if legal_count <= 1:
        return "Force"
    # Win% from mover's perspective
    before = prev_win_pct if mover_color == "w" else (100.0 - prev_win_pct)
    after = curr_win_pct if mover_color == "w" else (100.0 - curr_win_pct)
    loss = max(0.0, before - after)
    if (best_uci and played_uci == best_uci) or loss <= 1.5:
        return "Best"
    if loss <= 5.0:
        return "Good"
    if loss <= 12.0:
        return "Average"
    if loss <= 22.0:
        return "Mistake"
    return "Blunder"


OPENINGS = [
    {
        "id": "italian",
        "name": "Italian Game",
        "side": "w",
        "style": "Classical",
        "summary": "Fast development targeting Black's weak f7 square.",
        "steps": [
            {"uci": "e2e4", "san": "e4", "title": "Claim the Center", "tip": "Control d5 and f5 while opening lines for your Queen and Bishop."},
            {"uci": "e7e5", "san": "e5", "title": "Black Mirrors", "tip": "Black stakes an equal claim in the center."},
            {"uci": "g1f3", "san": "Nf3", "title": "Develop & Attack", "tip": "Develop the knight toward the center and immediately attack e5."},
            {"uci": "b8c6", "san": "Nc6", "title": "Black Defends", "tip": "Black protects the e5 pawn with natural development."},
            {"uci": "f1c4", "san": "Bc4", "title": "The Italian Bishop", "tip": "Aim directly at f7 — the weakest point in Black's camp — and prepare to castle."},
        ],
    },
    {
        "id": "ruy_lopez",
        "name": "Ruy Lopez",
        "side": "w",
        "style": "Positional",
        "summary": "Put long-term pressure on the knight defending e5.",
        "steps": [
            {"uci": "e2e4", "san": "e4", "title": "King's Pawn", "tip": "Open the center and free your light-squared bishop."},
            {"uci": "e7e5", "san": "e5", "title": "Black Responds", "tip": "Black contests the center symmetrically."},
            {"uci": "g1f3", "san": "Nf3", "title": "Attack e5", "tip": "Develop with tempo against Black's center pawn."},
            {"uci": "b8c6", "san": "Nc6", "title": "Defend e5", "tip": "Black defends e5 with the queenside knight."},
            {"uci": "f1b5", "san": "Bb5", "title": "Spanish Bishop", "tip": "Pressure the c6 defender to build lasting central initiative."},
        ],
    },
    {
        "id": "sicilian",
        "name": "Sicilian Defense",
        "side": "b",
        "style": "Aggressive",
        "summary": "Asymmetrical counterattack fighting for the d4 square.",
        "steps": [
            {"uci": "e2e4", "san": "e4", "title": "White Opens", "tip": "White claims the center with the king's pawn."},
            {"uci": "c7c5", "san": "c5", "title": "The Sicilian Strike", "tip": "Control d4 with a flank pawn so you can trade it for White's center pawn."},
            {"uci": "g1f3", "san": "Nf3", "title": "White Develops", "tip": "White prepares d4 to open the center."},
            {"uci": "d7d6", "san": "d6", "title": "Solid Support", "tip": "Control e5 and prepare Nf6 without allowing e5 kicks."},
            {"uci": "d2d4", "san": "d4", "title": "Open Sicilian", "tip": "White challenges your c5 pawn."},
            {"uci": "c5d4", "san": "cxd4", "title": "Win the Center Trade", "tip": "Trade your flank c-pawn for White's central d-pawn for a 2-to-1 center majority."},
        ],
    },
    {
        "id": "queens_gambit",
        "name": "Queen's Gambit",
        "side": "w",
        "style": "Positional",
        "summary": "Offer the c4 flank pawn to dominate the center.",
        "steps": [
            {"uci": "d2d4", "san": "d4", "title": "Queen's Pawn", "tip": "Establish a protected central pawn on d4."},
            {"uci": "d7d5", "san": "d5", "title": "Black Anchors", "tip": "Black blocks e4 and claims central space."},
            {"uci": "c2c4", "san": "c4", "title": "The Gambit", "tip": "Challenge Black's d5 pawn from the side. If dxc4, you easily win it back with a huge center."},
            {"uci": "e7e6", "san": "e6", "title": "Declined", "tip": "Black reinforces d5 solidly."},
            {"uci": "b1c3", "san": "Nc3", "title": "Add Pressure", "tip": "Increase pressure on d5 and prepare e4 or Bg5."},
        ],
    },
    {
        "id": "london",
        "name": "London System",
        "side": "w",
        "style": "Solid",
        "summary": "Easy-to-learn pyramid setup that works against almost anything.",
        "steps": [
            {"uci": "d2d4", "san": "d4", "title": "Stake the Center", "tip": "Start with d4 to build a rock-solid pawn structure."},
            {"uci": "d7d5", "san": "d5", "title": "Black Mirrors", "tip": "Black contests the center."},
            {"uci": "c1f4", "san": "Bf4", "title": "The London Bishop", "tip": "Bring the dark-squared bishop outside the pawn chain BEFORE playing e3."},
            {"uci": "g8f6", "san": "Nf6", "title": "Black Develops", "tip": "Black develops naturally."},
            {"uci": "e2e3", "san": "e3", "title": "Build the Pyramid", "tip": "Support d4 and open the diagonal for your light-squared bishop."},
        ],
    },
    {
        "id": "caro_kann",
        "name": "Caro-Kann Defense",
        "side": "b",
        "style": "Solid",
        "summary": "Prepare d5 cleanly while keeping your light-squared bishop free.",
        "steps": [
            {"uci": "e2e4", "san": "e4", "title": "White Opens", "tip": "White takes central space."},
            {"uci": "c7c6", "san": "c6", "title": "Prepare d5", "tip": "Support d5 without blocking your c8 bishop."},
            {"uci": "d2d4", "san": "d4", "title": "Full Center", "tip": "White builds a two-pawn center."},
            {"uci": "d7d5", "san": "d5", "title": "Strike Back", "tip": "Immediately challenge e4 with full support from c6."},
        ],
    },
]


def describe_move_tip(uci, san):
    to_sq = uci[2:4] if len(uci) >= 4 else ""
    if san in ("O-O", "O-O+"):
        return "Castle Kingside", "Tuck your King safely behind pawns and activate the Rook."
    if san in ("O-O-O", "O-O-O+"):
        return "Castle Queenside", "Connect your Rooks and centralize the d-file Rook."
    if "x" in san:
        return f"Capture on {to_sq}", f"Win material or open lines by capturing on {to_sq}."
    if san.startswith("N"):
        return f"Develop Knight to {to_sq}", f"Bring the Knight into active central play on {to_sq}."
    if san.startswith("B"):
        if to_sq in ("g2", "b2", "g7", "b7"):
            return f"Fianchetto Bishop to {to_sq}", f"Control the long diagonal from {to_sq}."
        return f"Develop Bishop to {to_sq}", f"Claim an active diagonal and prepare to castle."
    if san.startswith("Q"):
        return f"Activate Queen to {to_sq}", f"Coordinate the Queen with your minor pieces on {to_sq}."
    if san.startswith("R"):
        return f"Centralize Rook to {to_sq}", f"Contest the open or half-open file on {to_sq}."
    if to_sq in ("e4", "d4", "e5", "d5"):
        return f"Claim Center ({to_sq})", f"Stake a strong central pawn on {to_sq} and open piece lines."
    if to_sq in ("c4", "c5", "f4", "f5"):
        return f"Flank Strike ({to_sq})", f"Challenge the opponent's center from the flank with {san}."
    return f"Play {san}", f"Advance to {to_sq} to support your pawn structure and piece development."


# Real-world opening popularity weights (based on Lichess / Masters frequency)
POPULARITY_WEIGHTS = [
    ("Sicilian Defense", 100),
    ("Italian Game", 98),
    ("French Defense", 96),
    ("Queen's Gambit", 95),
    ("Ruy Lopez", 94),
    ("Caro-Kann Defense", 92),
    ("London System", 91),
    ("Queen's Pawn Game", 90),
    ("Scandinavian Defense", 89),
    ("King's Pawn Game", 88),
    ("Scotch Game", 87),
    ("Four Knights Game", 86),
    ("King's Indian Defense", 85),
    ("Slav Defense", 84),
    ("English Opening", 83),
    ("Petrov's Defense", 82),
    ("Russian Game", 82),
    ("Vienna Game", 81),
    ("Philidor Defense", 80),
    ("Pirc Defense", 79),
    ("Bishop's Opening", 78),
    ("King's Gambit", 77),
    ("Nimzo-Indian Defense", 76),
    ("Modern Defense", 75),
    ("Queen's Indian Defense", 74),
    ("Catalan Opening", 73),
    ("Grünfeld Defense", 72),
    ("Réti Opening", 71),
    ("Alekhine Defense", 70),
    ("Dutch Defense", 69),
    ("Benoni Defense", 68),
    ("King's Indian Attack", 67),
    ("Two Knights Defense", 88),
    ("Giuco Piano", 93),
    ("Giuoco Piano", 93),
]


def opening_popularity(entry):
    name = entry.get("name", "")
    ply = entry.get("ply", 6)
    base = 40
    for prefix, weight in POPULARITY_WEIGHTS:
        if name.startswith(prefix) or prefix in name:
            base = max(base, weight)
            break
    # Mainlines (fewer plies, no obscure comma sub-variations) are played far more often
    penalty = max(0, ply - 4) * 3
    if ":" in name:
        penalty += 4
    if "," in name:
        penalty += 10
    return max(1, min(100, base - penalty))


def load_opening_dict():
    data_path = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "data", "openings.json")
    if os.path.exists(data_path):
        try:
            with open(data_path, "r") as f:
                data = json.load(f)
            families = {}
            lvl_rank = {"beginner": 0, "ordinary": 1, "advanced": 2}
            for e in data.get("openings", []):
                e["popularity"] = opening_popularity(e)
                fam = e["name"].split(":")[0].strip()
                e["family"] = fam
                if fam not in families:
                    families[fam] = {
                        "family": fam,
                        "eco": e["eco"],
                        "side": e["side"],
                        "level": e["level"],
                        "popularity": e["popularity"],
                        "pgn": e["pgn"],
                        "ply": e["ply"],
                        "entries": [],
                    }
                fg = families[fam]
                fg["entries"].append(e)
                if e["popularity"] > fg["popularity"]:
                    fg["popularity"] = e["popularity"]
                if lvl_rank.get(e["level"], 2) < lvl_rank.get(fg["level"], 2):
                    fg["level"] = e["level"]
                if e["ply"] < fg["ply"]:
                    fg["ply"] = e["ply"]
                    fg["pgn"] = e["pgn"]
                    fg["eco"] = e["eco"]
            data["families"] = list(families.values())
            data["familyMap"] = families
            return data
        except Exception:
            pass
    return {
        "source": "Built-in fallback",
        "sourceUrl": "",
        "count": 0,
        "openings": [],
        "families": [],
        "familyMap": {},
    }


OPENING_DICT = load_opening_dict()


class StockfishEngine:
    def __init__(self):
        self.bin = shutil.which("stockfish")
        self.proc = None
        self.version = ""

    def ensure(self):
        if not self.bin:
            return False
        if self.proc and self.proc.poll() is None:
            return True
        try:
            self.proc = subprocess.Popen(
                [self.bin],
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
                bufsize=1,
            )
            self._send("uci")
            while True:
                line = self.proc.stdout.readline()
                if not line:
                    return False
                line = line.strip()
                if line.startswith("id name "):
                    self.version = line[8:].strip()
                elif line == "uciok":
                    break
            self._send("isready")
            while True:
                line = self.proc.stdout.readline()
                if not line or line.strip() == "readyok":
                    break
            return True
        except Exception:
            self.proc = None
            return False

    def _send(self, cmd):
        if self.proc and self.proc.stdin:
            self.proc.stdin.write(cmd + "\n")
            self.proc.stdin.flush()

    def search(self, fen, movetime_ms=350, skill=20, multipv=1):
        if not self.ensure():
            return None
        skill = max(0, min(20, int(skill)))
        multipv = max(1, min(3, int(multipv)))
        self._send(f"setoption name Skill Level value {skill}")
        self._send(f"setoption name MultiPV value {multipv}")
        self._send(f"position fen {fen}")
        self._send(f"go movetime {max(50, int(movetime_ms))}")
        cp = 0
        mate = None
        depth = 0
        pv = []
        bestmove = ""
        lines = {}
        while True:
            line = self.proc.stdout.readline()
            if not line:
                break
            line = line.strip()
            if line.startswith("info ") and " score " in line:
                toks = line.split()
                mpv = 1
                if "multipv" in toks:
                    i = toks.index("multipv")
                    if i + 1 < len(toks) and toks[i + 1].isdigit():
                        mpv = int(toks[i + 1])
                d = depth
                if "depth" in toks:
                    i = toks.index("depth")
                    if i + 1 < len(toks) and toks[i + 1].isdigit():
                        d = int(toks[i + 1])
                l_cp, l_mate = 0, None
                if "score" in toks:
                    i = toks.index("score")
                    if i + 2 < len(toks):
                        kind, val = toks[i + 1], toks[i + 2]
                        try:
                            if kind == "cp":
                                l_cp = int(val)
                                l_mate = None
                            elif kind == "mate":
                                l_mate = int(val)
                        except ValueError:
                            pass
                l_pv = []
                if "pv" in toks:
                    i = toks.index("pv")
                    l_pv = toks[i + 1 : i + 7]
                lines[mpv] = {"cp": l_cp, "mate": l_mate, "depth": d, "pv": l_pv}
                if mpv == 1:
                    cp, mate, depth, pv = l_cp, l_mate, d, l_pv
            elif line.startswith("bestmove "):
                parts = line.split()
                if len(parts) >= 2 and parts[1] != "(none)":
                    bestmove = parts[1]
                break
        return {"cp": cp, "mate": mate, "depth": depth, "pv": pv, "bestmove": bestmove, "lines": lines}

    def close(self):
        if self.proc and self.proc.poll() is None:
            try:
                self._send("quit")
                self.proc.wait(timeout=1.0)
            except Exception:
                self.proc.kill()
        self.proc = None


class ChessSession:
    def __init__(self, state_path=None):
        cfg_dir = os.path.join(os.path.expanduser("~"), ".config", "paithosh")
        self.state_path = state_path or os.path.join(cfg_dir, "chess-state.json")
        self.engine = StockfishEngine()
        self.board = ChessBoard()
        self.history = []  # list of {uci, san, fen, evalLabel, winPct}
        self.pos_counts = {self.board.pos_key(): 1}
        self.saved_slots = []
        self.prefs = {
            "playMode": "ai",
            "playerColor": "w",
            "skillLevel": 10,
            "thinkTimeMs": 500,
            "boardFlipped": False,
            "autoAnalyze": True,
        }
        self.last_eval = {
            "cp": 0,
            "mate": None,
            "winPct": 50.0,
            "evalLabel": "0.0",
            "verdict": "Balanced position",
            "bestMove": "",
            "pvSan": "",
            "depth": 0,
            "candidates": [],
        }
        self._pending_grade = None

    def _pv_to_san(self, pv_uci):
        b = self.board.clone()
        out = []
        for u in pv_uci[:5]:
            mv = b.push_uci(u)
            if not mv:
                break
            out.append(mv["san"])
        return " ".join(out)

    def _game_status(self):
        legal = self.board.legal_moves()
        in_chk = self.board.in_check()
        if not legal:
            if in_chk:
                winner = "b" if self.board.turn == "w" else "w"
                return "checkmate", winner
            return "stalemate", ""
        if self.board.halfmove >= 100 or self.board.is_insufficient_material():
            return "draw", ""
        if self.pos_counts.get(self.board.pos_key(), 0) >= 3:
            return "draw", ""
        return "", ""

    def snapshot(self):
        legal = self.board.legal_moves()
        legal_map = {}
        for fr, to, promo in legal:
            f_name = sq_name(fr)
            t_name = sq_name(to) + promo
            legal_map.setdefault(f_name, [])
            if t_name not in legal_map[f_name]:
                legal_map[f_name].append(t_name)

        game_over, winner = self._game_status()
        last_mv = self.history[-1]["uci"] if self.history else ""
        return {
            "fen": self.board.to_fen(),
            "board": self.board.board,
            "turn": self.board.turn,
            "inCheck": self.board.in_check(),
            "kingSq": sq_name(self.board.king_sq(self.board.turn)) if self.board.king_sq(self.board.turn) >= 0 else "",
            "gameOver": game_over,
            "winner": winner,
            "legalMoves": legal_map,
            "history": self.history,
            "lastMove": last_mv,
            "eval": self.last_eval,
            "hasStockfish": bool(self.engine.bin),
            "engineName": self.engine.version or ("Stockfish" if self.engine.bin else ""),
            "savedSlots": self.saved_slots,
            "prefs": self.prefs,
            "openingMeta": {
                "source": OPENING_DICT.get("source", ""),
                "sourceUrl": OPENING_DICT.get("sourceUrl", ""),
                "count": OPENING_DICT.get("count", 0),
            },
        }

    def save_disk(self):
        os.makedirs(os.path.dirname(self.state_path), exist_ok=True)
        payload = {
            "fen": self.board.to_fen(),
            "history": self.history,
            "prefs": self.prefs,
            "savedSlots": self.saved_slots,
        }
        fd, tmp = tempfile.mkstemp(dir=os.path.dirname(self.state_path), suffix=".tmp")
        try:
            with os.fdopen(fd, "w") as f:
                json.dump(payload, f, indent=2)
            os.replace(tmp, self.state_path)
        except Exception:
            if os.path.exists(tmp):
                os.unlink(tmp)
            raise

    def load_disk(self):
        if not os.path.exists(self.state_path):
            return
        try:
            with open(self.state_path, "r") as f:
                data = json.load(f)
            if isinstance(data.get("prefs"), dict):
                self.prefs.update(data["prefs"])
            if isinstance(data.get("savedSlots"), list):
                self.saved_slots = data["savedSlots"]
            if isinstance(data.get("fen"), str):
                self.board.load_fen(data["fen"])
            if isinstance(data.get("history"), list):
                self.history = data["history"]
            self.pos_counts = {self.board.pos_key(): 1}
        except Exception:
            pass

    def handle(self, req):
        cmd = req.get("cmd", "")
        if cmd == "init":
            self.load_disk()
            self.engine.ensure()
            return {"ok": True, **self.snapshot()}

        elif cmd == "new_game":
            fen = req.get("fen") or START_FEN
            try:
                self.board.load_fen(fen)
            except ValueError as e:
                return {"ok": False, "error": str(e)}
            self.history = []
            self.pos_counts = {self.board.pos_key(): 1}
            self.last_eval = {
                "cp": 0, "mate": None, "winPct": 50.0,
                "evalLabel": "0.0", "verdict": "Balanced position",
                "bestMove": "", "pvSan": "", "depth": 0,
            }
            self.save_disk()
            return {"ok": True, **self.snapshot()}

        elif cmd == "make_move":
            uci = req.get("uci", "")
            legal_cnt = len(self.board.legal_moves())
            mover = self.board.turn
            prev_wp = self.last_eval.get("winPct", 50.0)
            prev_best = self.last_eval.get("bestMove", "")
            mv = self.board.push_uci(uci)
            if not mv:
                return {"ok": False, "error": "Illegal move"}
            k = self.board.pos_key()
            self.pos_counts[k] = self.pos_counts.get(k, 0) + 1
            tier = "Force" if legal_cnt <= 1 else ""
            self._pending_grade = {
                "prev_wp": prev_wp,
                "mover": mover,
                "legal_cnt": legal_cnt,
                "uci": mv["uci"],
                "prev_best": prev_best,
            }
            self.history.append({
                "uci": mv["uci"],
                "san": mv["san"],
                "fen": self.board.to_fen(),
                "winPct": prev_wp,
                "evalLabel": self.last_eval["evalLabel"],
                "tier": tier,
            })
            self.save_disk()
            return {"ok": True, **self.snapshot()}

        elif cmd == "undo":
            steps = int(req.get("steps", 1))
            if not self.history:
                return {"ok": True, **self.snapshot()}
            target_len = max(0, len(self.history) - steps)
            self.history = self.history[:target_len]
            fen = self.history[-1]["fen"] if self.history else START_FEN
            self.board.load_fen(fen)
            self.pos_counts = {self.board.pos_key(): 1}
            self.save_disk()
            return {"ok": True, **self.snapshot()}

        elif cmd == "analyze":
            ms = int(req.get("movetime", 350))
            res = self.engine.search(self.board.to_fen(), movetime_ms=ms, skill=20, multipv=3)
            if not res:
                return {"ok": False, "error": "Stockfish unavailable", **self.snapshot()}
            win_pct, label, verdict = format_eval(res["cp"], res["mate"], self.board.turn)
            cands = []
            for rank in sorted(res.get("lines", {}).keys()):
                ln = res["lines"][rank]
                if ln["pv"]:
                    u = ln["pv"][0]
                    b_tmp = self.board.clone()
                    m_tmp = b_tmp.push_uci(u)
                    _, c_lbl, _ = format_eval(ln["cp"], ln["mate"], self.board.turn)
                    cands.append({
                        "rank": rank,
                        "uci": u,
                        "san": m_tmp["san"] if m_tmp else u,
                        "evalLabel": c_lbl,
                    })
            self.last_eval = {
                "cp": res["cp"],
                "mate": res["mate"],
                "winPct": win_pct,
                "evalLabel": label,
                "verdict": verdict,
                "bestMove": res["bestmove"],
                "pvSan": self._pv_to_san(res["pv"]),
                "depth": res["depth"],
                "candidates": cands,
            }
            if self.history:
                self.history[-1]["winPct"] = win_pct
                self.history[-1]["evalLabel"] = label
                if self._pending_grade:
                    pg = self._pending_grade
                    self.history[-1]["tier"] = classify_move(
                        pg["prev_wp"], win_pct, pg["mover"], pg["legal_cnt"], pg["uci"], pg["prev_best"]
                    )
                    self._pending_grade = None
                self.save_disk()
            return {"ok": True, **self.snapshot()}

        elif cmd == "ai_move":
            skill = int(req.get("skill", self.prefs.get("skillLevel", 10)))
            ms = int(req.get("movetime", self.prefs.get("thinkTimeMs", 500)))
            res = self.engine.search(self.board.to_fen(), movetime_ms=ms, skill=skill, multipv=1)
            if not res or not res["bestmove"]:
                return {"ok": False, "error": "Stockfish unavailable", **self.snapshot()}
            win_pct, label, verdict = format_eval(res["cp"], res["mate"], self.board.turn)
            # Grade the human's previous move using Stockfish's fresh pre-AI eval
            if self.history and self._pending_grade:
                pg = self._pending_grade
                self.history[-1]["winPct"] = win_pct
                self.history[-1]["evalLabel"] = label
                self.history[-1]["tier"] = classify_move(
                    pg["prev_wp"], win_pct, pg["mover"], pg["legal_cnt"], pg["uci"], pg["prev_best"]
                )
                self._pending_grade = None
            ai_legal_cnt = len(self.board.legal_moves())
            mv = self.board.push_uci(res["bestmove"])
            if not mv:
                return {"ok": False, "error": "Engine returned illegal move"}
            k = self.board.pos_key()
            self.pos_counts[k] = self.pos_counts.get(k, 0) + 1
            self.last_eval = {
                "cp": res["cp"],
                "mate": res["mate"],
                "winPct": win_pct,
                "evalLabel": label,
                "verdict": verdict,
                "bestMove": "",
                "pvSan": self._pv_to_san(res["pv"]),
                "depth": res["depth"],
                "candidates": [],
            }
            self.history.append({
                "uci": mv["uci"],
                "san": mv["san"],
                "fen": self.board.to_fen(),
                "winPct": win_pct,
                "evalLabel": label,
                "tier": "Force" if ai_legal_cnt <= 1 else "Best",
            })
            self.save_disk()
            return {"ok": True, **self.snapshot()}

        elif cmd == "save_slot":
            name = (req.get("name") or "").strip() or f"Position #{len(self.saved_slots) + 1}"
            slot = {
                "id": str(int(time.time() * 1000)),
                "name": name[:64],
                "fen": self.board.to_fen(),
                "history": self.history[:],
                "turn": self.board.turn,
                "moveCount": len(self.history),
                "evalLabel": self.last_eval["evalLabel"],
                "verdict": self.last_eval["verdict"],
                "savedAt": time.strftime("%Y-%m-%d %H:%M"),
            }
            self.saved_slots.insert(0, slot)
            self.saved_slots = self.saved_slots[:50]
            self.save_disk()
            return {"ok": True, **self.snapshot()}

        elif cmd == "load_slot":
            sid = str(req.get("id", ""))
            slot = next((s for s in self.saved_slots if str(s.get("id")) == sid), None)
            if not slot:
                return {"ok": False, "error": "Saved state not found"}
            self.board.load_fen(slot["fen"])
            self.history = slot.get("history", [])[:]
            self.pos_counts = {self.board.pos_key(): 1}
            self.save_disk()
            return {"ok": True, **self.snapshot()}

        elif cmd == "delete_slot":
            sid = str(req.get("id", ""))
            self.saved_slots = [s for s in self.saved_slots if str(s.get("id")) != sid]
            self.save_disk()
            return {"ok": True, **self.snapshot()}

        elif cmd == "update_prefs":
            prefs = req.get("prefs") or {}
            if isinstance(prefs, dict):
                self.prefs.update(prefs)
                self.save_disk()
            return {"ok": True, **self.snapshot()}

        elif cmd == "search_openings":
            q = (req.get("query") or "").strip().lower()
            lvl = (req.get("level") or "all").strip().lower()
            sort_by = (req.get("sort") or "popular").strip().lower()
            limit = max(1, min(120, int(req.get("limit", 60))))
            families = OPENING_DICT.get("families") or []
            filtered = []
            for fg in families:
                entries = fg["entries"]
                if lvl != "all":
                    entries = [e for e in entries if e.get("level") == lvl]
                    if not entries:
                        continue
                if q:
                    q_entries = [e for e in entries if q in e["name"].lower() or q in e["eco"].lower() or q in e["pgn"].lower()]
                    if not q_entries:
                        continue
                    entries = q_entries
                best_e = max(entries, key=lambda e: (e["popularity"], -e["ply"]))
                filtered.append({
                    "id": fg["family"],
                    "eco": best_e["eco"],
                    "name": fg["family"],
                    "pgn": best_e["pgn"],
                    "side": fg["side"],
                    "level": fg["level"] if lvl == "all" else lvl,
                    "ply": best_e["ply"],
                    "popularity": fg["popularity"],
                    "varCount": len(entries),
                })
            if sort_by == "popular":
                filtered.sort(key=lambda f: (-f["popularity"], -f["varCount"], f["eco"]))
            elif sort_by == "level":
                ord_lvl = {"beginner": 0, "ordinary": 1, "advanced": 2}
                filtered.sort(key=lambda f: (ord_lvl.get(f["level"], 2), -f["varCount"], f["name"]))
            elif sort_by == "eco":
                filtered.sort(key=lambda f: (f["eco"], f["name"]))
            total = len(filtered)
            return {
                "ok": True,
                "openingResults": filtered[:limit],
                "openingTotal": total,
                "openingMeta": {
                    "source": OPENING_DICT.get("source", ""),
                    "sourceUrl": OPENING_DICT.get("sourceUrl", ""),
                    "count": OPENING_DICT.get("count", 0),
                    "familyCount": len(families),
                },
            }

        elif cmd == "tree_state":
            fam = str(req.get("family") or req.get("id") or "")
            path = req.get("path") or []
            fg = (OPENING_DICT.get("familyMap") or {}).get(fam)
            if not fg:
                return {"ok": False, "error": "Opening family not found"}
            entries = fg["entries"]
            n = len(path)

            # Find exact or prefix-matching variation name at current path
            current_name = fam
            current_eco = fg["eco"]
            for e in entries:
                if e["uci"] == path:
                    current_name = e["name"]
                    current_eco = e["eco"]
                    break

            # Collect all child branches at depth n
            children = {}
            for e in entries:
                u_list = e["uci"]
                if len(u_list) > n and u_list[:n] == path:
                    next_u = u_list[n]
                    next_s = e["san"][n]
                    if next_u not in children:
                        title, tip = describe_move_tip(next_u, next_s)
                        children[next_u] = {
                            "uci": next_u,
                            "san": next_s,
                            "title": title,
                            "tip": tip,
                            "name": e["name"],
                            "eco": e["eco"],
                            "count": 0,
                            "pop": e["popularity"],
                        }
                    children[next_u]["count"] += 1
                    if e["popularity"] > children[next_u]["pop"]:
                        children[next_u]["pop"] = e["popularity"]
                        children[next_u]["name"] = e["name"]

            branches = sorted(children.values(), key=lambda b: (-b["count"], -b["pop"], b["san"]))
            for idx, b in enumerate(branches):
                b["isMain"] = (idx == 0)

            return {
                "ok": True,
                "openingTree": {
                    "family": fam,
                    "currentName": current_name,
                    "currentEco": current_eco,
                    "side": fg["side"],
                    "path": path,
                    "branches": branches[:12],
                    "totalBranches": len(branches),
                },
            }

        return {"ok": False, "error": f"Unknown cmd: {cmd}"}


def run_self_test():
    # 1. Scholar's Mate
    b = ChessBoard()
    for uci in ["e2e4", "e7e5", "f1c4", "b8c6", "d1h5", "g8f6", "h5f7"]:
        mv = b.push_uci(uci)
        assert mv is not None, f"Failed move {uci}"
    assert b.in_check("b") and not b.legal_moves(), "Expected Scholar's Mate"

    # 2. Castling + En Passant + Promotion + FEN roundtrip
    b2 = ChessBoard("r3k2r/pPppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")
    assert b2.push_uci("e1g1")["san"] == "O-O"
    assert b2.to_fen().split()[1] == "b"

    b3 = ChessBoard("rnbqkbnr/ppp1p1pp/8/3pPp2/8/8/PPPP1PPP/RNBQKBNR w KQkq f6 0 3")
    ep_mv = b3.push_uci("e5f6")
    assert ep_mv and ep_mv["san"] == "exf6" and b3.board[name_to_sq("f5")] == ""

    b4 = ChessBoard("8/P7/8/8/8/8/8/4K2k w - - 0 1")
    pr_mv = b4.push_uci("a7a8q")
    assert pr_mv and pr_mv["san"].startswith("a8=Q")

    # 3. Eval formatting
    wp, lbl, verd = format_eval(150, None, "w")
    assert 60 < wp < 70 and lbl == "+1.5" and verd == "Clear White advantage"
    wp_m, lbl_m, verd_m = format_eval(0, 2, "b")
    assert wp_m == 0.0 and lbl_m == "-M2" and "Black" in verd_m

    # 4. State save/load roundtrip
    with tempfile.TemporaryDirectory() as td:
        s = ChessSession(os.path.join(td, "state.json"))
        s.handle({"cmd": "make_move", "uci": "e2e4"})
        s.handle({"cmd": "save_slot", "name": "King Pawn"})
        s2 = ChessSession(os.path.join(td, "state.json"))
        res = s2.handle({"cmd": "init"})
        assert res["ok"] and len(res["savedSlots"]) == 1 and res["history"][0]["san"] == "e4"

    print("paithosh-chess.py self-test PASSED")


def main():
    if "--self-test" in sys.argv:
        run_self_test()
        return

    session = ChessSession()
    try:
        for raw in sys.stdin:
            raw = raw.strip()
            if not raw:
                continue
            try:
                req = json.loads(raw)
                resp = session.handle(req)
            except Exception as e:
                resp = {"ok": False, "error": str(e)}
            sys.stdout.write(json.dumps(resp) + "\n")
            sys.stdout.flush()
    finally:
        session.engine.close()


if __name__ == "__main__":
    main()
