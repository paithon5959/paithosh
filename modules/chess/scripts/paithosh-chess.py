#!/usr/bin/env python3
"""Paithosh Chess Engine & Simulator backend (pure stdlib + optional Stockfish UCI)."""

import ctypes
import datetime
import gzip
import http.server
import json
import math
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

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
        cleaned = (fen or "").strip().strip('"').strip("'")
        parts = cleaned.split()
        if len(parts) < 1:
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
        self.turn = parts[1] if len(parts) > 1 and parts[1] in ("w", "b") else "w"
        self.castling = "" if (len(parts) <= 2 or parts[2] == "-") else parts[2]
        self.ep = -1 if (len(parts) <= 3 or parts[3] == "-") else name_to_sq(parts[3])
        try:
            self.halfmove = int(parts[4]) if len(parts) > 4 else 0
        except ValueError:
            self.halfmove = 0
        try:
            self.fullmove = int(parts[5]) if len(parts) > 5 else 1
        except ValueError:
            self.fullmove = 1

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

    def attackers_of(self, sq, by_color):
        r, c = sq_to_rc(sq)
        out = []
        pawn = "P" if by_color == "w" else "p"
        pr = r + 1 if by_color == "w" else r - 1
        if 0 <= pr < 8:
            for dc in (-1, 1):
                pc = c + dc
                if 0 <= pc < 8 and self.board[pr * 8 + pc] == pawn:
                    out.append(pr * 8 + pc)
        knight = "N" if by_color == "w" else "n"
        for dr, dc in KNIGHT_OFFS:
            nr, nc = r + dr, c + dc
            if 0 <= nr < 8 and 0 <= nc < 8 and self.board[nr * 8 + nc] == knight:
                out.append(nr * 8 + nc)
        king = "K" if by_color == "w" else "k"
        for dr, dc in KING_OFFS:
            nr, nc = r + dr, c + dc
            if 0 <= nr < 8 and 0 <= nc < 8 and self.board[nr * 8 + nc] == king:
                out.append(nr * 8 + nc)
        diag_pieces = ("B", "Q") if by_color == "w" else ("b", "q")
        for dr, dc in BISHOP_DIRS:
            nr, nc = r + dr, c + dc
            while 0 <= nr < 8 and 0 <= nc < 8:
                p = self.board[nr * 8 + nc]
                if p:
                    if p in diag_pieces:
                        out.append(nr * 8 + nc)
                    break
                nr += dr
                nc += dc
        orth_pieces = ("R", "Q") if by_color == "w" else ("r", "q")
        for dr, dc in ROOK_DIRS:
            nr, nc = r + dr, c + dc
            while 0 <= nr < 8 and 0 <= nc < 8:
                p = self.board[nr * 8 + nc]
                if p:
                    if p in orth_pieces:
                        out.append(nr * 8 + nc)
                    break
                nr += dr
                nc += dc
        return out

    def attacked_squares_from(self, sq):
        p = self.board[sq]
        if not p:
            return []
        r, c = sq_to_rc(sq)
        pt = p.lower()
        out = []
        if pt == "p":
            dr = -1 if p.isupper() else 1
            nr = r + dr
            if 0 <= nr < 8:
                for dc in (-1, 1):
                    nc = c + dc
                    if 0 <= nc < 8:
                        out.append(nr * 8 + nc)
        elif pt == "n":
            for dr, dc in KNIGHT_OFFS:
                nr, nc = r + dr, c + dc
                if 0 <= nr < 8 and 0 <= nc < 8:
                    out.append(nr * 8 + nc)
        elif pt == "k":
            for dr, dc in KING_OFFS:
                nr, nc = r + dr, c + dc
                if 0 <= nr < 8 and 0 <= nc < 8:
                    out.append(nr * 8 + nc)
        else:
            dirs = []
            if pt in ("b", "q"):
                dirs.extend(BISHOP_DIRS)
            if pt in ("r", "q"):
                dirs.extend(ROOK_DIRS)
            for dr, dc in dirs:
                nr, nc = r + dr, c + dc
                while 0 <= nr < 8 and 0 <= nc < 8:
                    out.append(nr * 8 + nc)
                    if self.board[nr * 8 + nc]:
                        break
                    nr += dr
                    nc += dc
        return out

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


def _set_parent_death_sig():
    """Ensure child engine dies immediately if Python parent exits or is killed."""
    try:
        libc = ctypes.CDLL("libc.so.6", use_errno=False)
        libc.prctl(1, signal.SIGKILL)  # PR_SET_PDEATHSIG = 1
    except Exception:
        pass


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
                preexec_fn=_set_parent_death_sig,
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

    def search(self, fen, movetime_ms=350, skill=20, multipv=1, max_pv=6):
        if not self.ensure():
            return None
        skill = max(0, min(20, int(skill)))
        multipv = max(1, min(5, int(multipv)))
        max_pv = max(1, int(max_pv))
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
                    l_pv = toks[i + 1 : i + 1 + max_pv]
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


PIECE_EN = {
    "p": "Pawn", "n": "Knight", "b": "Bishop", "r": "Rook", "q": "Queen", "k": "King",
}
PIECE_VAL = {"p": 1, "n": 3, "b": 3, "r": 5, "q": 9, "k": 100}
CENTER_SQS = {name_to_sq(s) for s in ("d4", "e4", "d5", "e5")}


def static_exchange_gain(board, from_sq, to_sq):
    """Static Exchange Evaluation (SEE): net material gain for side moving from_sq -> to_sq."""
    attacker = board.board[from_sq]
    target = board.board[to_sq]
    if not attacker or not target:
        return 0
    b = board.clone()
    side = "b" if attacker.isupper() else "w"
    gains = [PIECE_VAL.get(target.lower(), 1)]
    b.board[to_sq] = attacker
    b.board[from_sq] = ""
    for _ in range(16):
        atks = b.attackers_of(to_sq, side)
        if not atks:
            break
        atks.sort(key=lambda s: PIECE_VAL.get(b.board[s].lower(), 1))
        a_sq = atks[0]
        recap_p = b.board[a_sq]
        victim_p = b.board[to_sq]
        # King cannot capture into a defended square
        opp = "b" if side == "w" else "w"
        if recap_p.lower() == "k" and b.is_attacked(to_sq, opp):
            break
        gains.append(PIECE_VAL.get(victim_p.lower(), 1) - gains[-1])
        b.board[to_sq] = recap_p
        b.board[a_sq] = ""
        side = opp
    for i in range(len(gains) - 1, 0, -1):
        gains[i - 1] = -max(-gains[i - 1], gains[i])
    return gains[0]


def explain_move(prev_board, move_uci, after_board, san="", perspective="w", mode="pruned"):
    if not move_uci or len(move_uci) < 4:
        return None
    fr = name_to_sq(move_uci[:2])
    to = name_to_sq(move_uci[2:4])
    if fr < 0 or to < 0:
        return None

    me = perspective if perspective in ("w", "b") else "w"
    opp = "b" if me == "w" else "w"
    mover = prev_board.turn
    moved_piece = after_board.board[to]
    if not moved_piece:
        return None
    captured_piece = prev_board.board[to]
    fr_name, to_name = sq_name(fr), sq_name(to)
    piece_label = PIECE_EN.get(moved_piece.lower(), "Piece")

    arrows = []
    reticles = []
    tags = []
    seen_pairs = set()

    def add_arrow(f_sq, t_sq, kind, badge):
        # Prevent overlapping arrows on the same square pair (in either direction)
        pair = tuple(sorted((f_sq, t_sq)))
        if pair in seen_pairs or f_sq == t_sq:
            return
        seen_pairs.add(pair)
        arrows.append({"from": f_sq, "to": t_sq, "kind": kind, "badge": badge})

    def is_me(p):
        return bool(p) and (p.isupper() if me == "w" else p.islower())

    def is_opp(p):
        return bool(p) and (p.islower() if me == "w" else p.isupper())

    if mover == me:
        # Perspective side just moved: show OUR attacks, defenses, and center control
        is_castle = moved_piece.lower() == "k" and abs((to % 8) - (fr % 8)) == 2
        if is_castle:
            tags.append({"kind": "defend", "text": f"Castled King safely to {to_name} & activated Rook"})
            reticles.append({"sq": to_name, "kind": "defend"})
        elif captured_piece:
            cap_name = PIECE_EN.get(captured_piece.lower(), "piece")
            tags.append({"kind": "attack", "text": f"Captured enemy {cap_name} on {to_name}"})

        attacked_from_to = after_board.attacked_squares_from(to)
        direct_enemies = []
        defended_attacked_friends = []
        defended_friends = []

        for sq in attacked_from_to:
            p = after_board.board[sq]
            if is_opp(p):
                direct_enemies.append((PIECE_VAL.get(p.lower(), 1), sq, p))
            elif is_me(p) and p.lower() != "k":
                if after_board.is_attacked(sq, opp):
                    defended_attacked_friends.append((PIECE_VAL.get(p.lower(), 1), sq, p))
                else:
                    defended_friends.append((PIECE_VAL.get(p.lower(), 1), sq, p))

        direct_enemies.sort(key=lambda x: -x[0])
        real_enemies = []
        for val, sq, p in direct_enemies:
            if p.lower() == "k" or mode == "all":
                real_enemies.append((val, sq, p))
            else:
                see = static_exchange_gain(after_board, to, sq)
                if see >= 0:
                    real_enemies.append((val, sq, p))

        if len(real_enemies) >= 2:
            names = ", ".join(f"{PIECE_EN[p.lower()]} {sq_name(s)}" for _, s, p in real_enemies[:2])
            tags.append({"kind": "attack", "text": f"Fork / Double attack on {names}"})

        for val, sq, p in real_enemies[:3]:
            t_name = sq_name(sq)
            if p.lower() == "k":
                add_arrow(to_name, t_name, "attack", "Check")
                reticles.append({"sq": t_name, "kind": "attack"})
                if len(real_enemies) < 2:
                    tags.append({"kind": "attack", "text": f"Checks King on {t_name}"})
            else:
                undef = not after_board.is_attacked(sq, opp)
                badge = "Hang!" if undef else "Atk"
                add_arrow(to_name, t_name, "attack", badge)
                if undef or val >= 5:
                    reticles.append({"sq": t_name, "kind": "attack"})
                if len(real_enemies) < 2:
                    extra = " (undefended)" if undef else ""
                    tags.append({"kind": "attack", "text": f"Attacks {PIECE_EN[p.lower()]} on {t_name}{extra}"})

        # Discovered attacks by our sliders
        for sq_i, p in enumerate(after_board.board):
            if sq_i == to or not is_me(p) or p.lower() not in ("b", "r", "q"):
                continue
            prev_hits = set(prev_board.attacked_squares_from(sq_i)) if prev_board.board[sq_i] == p else set()
            now_hits = set(after_board.attacked_squares_from(sq_i))
            for hit_sq in (now_hits - prev_hits):
                ep = after_board.board[hit_sq]
                if is_opp(ep) and PIECE_VAL.get(ep.lower(), 1) >= 3:
                    if mode != "all" and ep.lower() != "k" and static_exchange_gain(after_board, sq_i, hit_sq) < 0:
                        continue
                    f_n, t_n = sq_name(sq_i), sq_name(hit_sq)
                    badge = "Disc.+" if ep.lower() == "k" else "Disc."
                    add_arrow(f_n, t_n, "attack", badge)
                    reticles.append({"sq": t_n, "kind": "attack"})
                    tags.append({"kind": "attack", "text": f"Discovered attack: {PIECE_EN[p.lower()]} {f_n} hits {PIECE_EN[ep.lower()]} {t_n}"})
                    break

        # Our defenses created by `to`
        defended_attacked_friends.sort(key=lambda x: -x[0])
        for _, sq, p in defended_attacked_friends[:2]:
            t_name = sq_name(sq)
            add_arrow(to_name, t_name, "defend", "Save")
            reticles.append({"sq": t_name, "kind": "defend"})
            tags.append({"kind": "defend", "text": f"Defends threatened {PIECE_EN[p.lower()]} on {t_name}"})

        if not defended_attacked_friends and defended_friends:
            defended_friends.sort(key=lambda x: -x[0])
            _, sq, p = defended_friends[0]
            t_name = sq_name(sq)
            add_arrow(to_name, t_name, "defend", "Def")
            tags.append({"kind": "defend", "text": f"Protects {PIECE_EN[p.lower()]} on {t_name}"})

        # Friendly guards protecting `to` if opponent can attack `to`
        enemy_attackers = after_board.attackers_of(to, opp)
        friendly_protectors = [s for s in after_board.attackers_of(to, me) if s != to]
        if enemy_attackers:
            if friendly_protectors:
                prot_sq = friendly_protectors[0]
                prot_p = after_board.board[prot_sq]
                add_arrow(sq_name(prot_sq), to_name, "defend", "Guard")
                tags.append({"kind": "defend", "text": f"{piece_label} on {to_name} is guarded by {PIECE_EN[prot_p.lower()]} {sq_name(prot_sq)}"})
            else:
                reticles.append({"sq": to_name, "kind": "threat"})
                atk_p = after_board.board[enemy_attackers[0]]
                tags.append({"kind": "threat", "text": f"Warning: {piece_label} on {to_name} is undefended (hit by {PIECE_EN[atk_p.lower()]} {sq_name(enemy_attackers[0])})"})

        # Center control
        center_hits = [sq for sq in attacked_from_to if sq in CENTER_SQS and not after_board.board[sq]]
        if len(arrows) < 3 and center_hits:
            for csq in center_hits[:2]:
                add_arrow(to_name, sq_name(csq), "control", "Center")
            c_names = ", ".join(sq_name(s) for s in center_hits[:2])
            tags.append({"kind": "control", "text": f"Controls center squares ({c_names})"})
        elif not arrows and to in CENTER_SQS:
            reticles.append({"sq": to_name, "kind": "control"})
            tags.append({"kind": "control", "text": f"Occupies central square {to_name}"})

        if not tags:
            tags.append({"kind": "control", "text": f"Develops / repositions {piece_label} to {to_name}"})
    else:
        # Opponent just moved: show threats against OUR side, our defenders, and our counter-attacks
        attacked_from_to = after_board.attacked_squares_from(to)
        our_targets = []
        for sq in attacked_from_to:
            p = after_board.board[sq]
            if is_me(p):
                our_targets.append((PIECE_VAL.get(p.lower(), 1), sq, p))
        our_targets.sort(key=lambda x: -x[0])

        for val, sq, p in our_targets[:2]:
            t_name = sq_name(sq)
            badge = "Check" if p.lower() == "k" else "Threat"
            add_arrow(to_name, t_name, "threat", badge)
            reticles.append({"sq": t_name, "kind": "threat"})
            our_guards = [g for g in after_board.attackers_of(sq, me) if g != sq]
            if our_guards and p.lower() != "k":
                g_sq = our_guards[0]
                g_p = after_board.board[g_sq]
                add_arrow(sq_name(g_sq), t_name, "defend", "Guard")
                tags.append({"kind": "defend", "text": f"Our {PIECE_EN[p.lower()]} {t_name} is threatened, guarded by {PIECE_EN[g_p.lower()]} {sq_name(g_sq)}"})
            else:
                tags.append({"kind": "threat", "text": f"Opponent threatens our {PIECE_EN[p.lower()]} on {t_name}"})

        # Can our pieces attack the opponent's moved piece at `to`?
        our_attackers = after_board.attackers_of(to, me)
        if our_attackers:
            our_attackers.sort(key=lambda s: PIECE_VAL.get(after_board.board[s].lower(), 1))
            a_sq = our_attackers[0]
            a_p = after_board.board[a_sq]
            undef = not after_board.is_attacked(to, opp)
            add_arrow(sq_name(a_sq), to_name, "attack", "Hang!" if undef else "Atk")
            tags.append({"kind": "attack", "text": f"Our {PIECE_EN[a_p.lower()]} {sq_name(a_sq)} attacks {piece_label} on {to_name}" + (" (undefended)" if undef else "")})

        if not tags:
            tags.append({"kind": "control", "text": f"Opponent played {san or move_uci} — no direct threats to our pieces"})

    return {
        "san": san or move_uci,
        "uci": move_uci,
        "perspective": me,
        "arrows": arrows[:6],
        "reticles": reticles[:4],
        "tags": tags[:4],
    }


# ponytail: lightweight classic PST + rule-based positional heuristics instead of parsing Stockfish internal eval trace; upgrade if NNUE term decomposition is needed.
PST_TABLES = {
    "p": [
        [0, 0, 0, 0, 0, 0, 0, 0],
        [35, 35, 35, 40, 40, 35, 35, 35],
        [10, 10, 18, 25, 25, 18, 10, 10],
        [4, 4, 10, 22, 22, 10, 4, 4],
        [0, 0, 4, 18, 18, 4, 0, 0],
        [4, -4, -8, 0, 0, -8, -4, 4],
        [5, 10, 10, -18, -18, 10, 10, 5],
        [0, 0, 0, 0, 0, 0, 0, 0],
    ],
    "n": [
        [-35, -25, -18, -15, -15, -18, -25, -35],
        [-25, -12, 0, 5, 5, 0, -12, -25],
        [-18, 5, 14, 18, 18, 14, 5, -18],
        [-15, 8, 18, 24, 24, 18, 8, -15],
        [-15, 5, 18, 24, 24, 18, 5, -15],
        [-18, 8, 14, 16, 16, 14, 8, -18],
        [-25, -12, 2, 6, 6, 2, -12, -25],
        [-35, -25, -18, -15, -15, -18, -25, -35],
    ],
    "b": [
        [-18, -10, -10, -10, -10, -10, -10, -18],
        [-10, 4, 0, 4, 4, 0, 4, -10],
        [-10, 8, 10, 14, 14, 10, 8, -10],
        [-10, 4, 14, 16, 16, 14, 4, -10],
        [-10, 10, 12, 16, 16, 12, 10, -10],
        [-10, 10, 12, 10, 10, 12, 10, -10],
        [-10, 12, 2, 4, 4, 2, 12, -10],
        [-18, -10, -10, -10, -10, -10, -10, -18],
    ],
    "r": [
        [6, 10, 12, 14, 14, 12, 10, 6],
        [14, 20, 20, 22, 22, 20, 20, 14],
        [-4, 0, 4, 6, 6, 4, 0, -4],
        [-4, 0, 4, 6, 6, 4, 0, -4],
        [-4, 0, 4, 6, 6, 4, 0, -4],
        [-4, 0, 4, 6, 6, 4, 0, -4],
        [-6, 0, 2, 4, 4, 2, 0, -6],
        [0, 0, 4, 10, 10, 4, 0, 0],
    ],
    "q": [
        [-16, -8, -6, -4, -4, -6, -8, -16],
        [-8, 2, 4, 4, 4, 4, 2, -8],
        [-6, 4, 8, 10, 10, 8, 4, -6],
        [-4, 2, 8, 10, 10, 8, 2, -4],
        [0, 2, 8, 10, 10, 8, 2, 0],
        [-6, 6, 8, 8, 8, 8, 6, -6],
        [-8, 2, 4, 6, 6, 4, 2, -8],
        [-16, -8, -6, -4, -4, -6, -8, -16],
    ],
    "k": [
        [-30, -35, -35, -40, -40, -35, -35, -30],
        [-30, -35, -35, -40, -40, -35, -35, -30],
        [-25, -30, -30, -35, -35, -30, -30, -25],
        [-20, -25, -25, -30, -30, -25, -25, -20],
        [-14, -20, -20, -24, -24, -20, -20, -14],
        [-6, -12, -14, -16, -16, -14, -12, -6],
        [10, 12, 0, -6, -6, 0, 12, 10],
        [14, 24, 10, -4, 0, -2, 24, 14],
    ],
}

BASE_VAL_PAWNS = {"p": 1.0, "n": 3.0, "b": 3.2, "r": 5.0, "q": 9.0, "k": 0.0}


def evaluate_position_breakdown(board):
    mat_w = mat_b = 0.0
    act_w = act_b = 0.0
    center_w = center_b = 0.0
    piece_scores = []
    weaknesses = []
    coordination = []
    defense_candidates = []

    pawns_by_file = {"w": [[] for _ in range(8)], "b": [[] for _ in range(8)]}

    for sq, p in enumerate(board.board):
        if not p:
            continue
        is_w = p.isupper()
        side = "w" if is_w else "b"
        opp = "b" if is_w else "w"
        pt = p.lower()
        r, c = sq_to_rc(sq)
        r_pst = r if is_w else (7 - r)
        sign = 1.0 if is_w else -1.0

        base_v = BASE_VAL_PAWNS.get(pt, 0.0)
        if is_w:
            mat_w += base_v
        else:
            mat_b += base_v

        if pt == "p":
            pawns_by_file[side][c].append(r)

        pst_cp = PST_TABLES[pt][r_pst][c]
        hits = board.attacked_squares_from(sq)
        mob = len(hits)
        mob_cp = mob * (2.5 if pt in ("n", "b") else (2.0 if pt == "r" else (1.0 if pt == "q" else 0.0)))
        pos_bonus = round((pst_cp + mob_cp) / 100.0, 2)
        if pt != "k":
            if is_w:
                act_w += pos_bonus
            else:
                act_b += pos_bonus

        for hsq in hits:
            if hsq in CENTER_SQS:
                if is_w:
                    center_w += 0.25
                else:
                    center_b += 0.25
        if sq in CENTER_SQS:
            if is_w:
                center_w += 0.35
            else:
                center_b += 0.35

        # Attacker/defender tracking for defenseMap and hanging detection
        atks = board.attackers_of(sq, opp)
        defs = [d for d in board.attackers_of(sq, side) if d != sq]
        is_hanging = False
        if pt != "k" and atks:
            atks_sorted = sorted(atks, key=lambda s: PIECE_VAL.get(board.board[s].lower(), 1))
            if static_exchange_gain(board, atks_sorted[0], sq) > 0:
                is_hanging = True
                weaknesses.append({
                    "side": side,
                    "sq": sq_name(sq),
                    "kind": "hanging",
                    "text": f"{'White' if is_w else 'Black'} {PIECE_EN[pt]} on {sq_name(sq)} is hanging / losing trade",
                })

        if pt != "k":
            note = "Balanced placement"
            if is_hanging:
                note = "Hanging / tactical target"
            elif pos_bonus >= 0.35:
                note = "High activity / outpost"
            elif pos_bonus <= -0.15:
                note = "Passive / cramped square"
            elif sq in CENTER_SQS:
                note = "Central presence"
            piece_scores.append({
                "sq": sq_name(sq),
                "piece": PIECE_EN[pt],
                "code": p,
                "side": side,
                "baseVal": round(base_v, 1),
                "posBonus": pos_bonus,
                "total": round(base_v + pos_bonus, 2),
                "note": note,
            })

        if atks or PIECE_VAL.get(pt, 0) >= 3:
            status = "danger" if is_hanging else ("contested" if atks else "safe")
            prio = (100 if is_hanging else (50 if atks else 0)) + PIECE_VAL.get(pt, 1)
            defense_candidates.append((prio, {
                "sq": sq_name(sq),
                "piece": PIECE_EN[pt],
                "side": side,
                "defenders": [f"{PIECE_EN[board.board[d].lower()]} {sq_name(d)}" for d in defs[:4]],
                "attackers": [f"{PIECE_EN[board.board[a].lower()]} {sq_name(a)}" for a in atks[:4]],
                "status": status,
            }))

        # Suppress unused var warning
        _ = sign

    # Pawn structure (doubled, isolated, passed)
    struct_w = struct_b = 0.0
    for side in ("w", "b"):
        opp = "b" if side == "w" else "w"
        iso_list = []
        dbl_list = []
        for f_idx in range(8):
            ranks = pawns_by_file[side][f_idx]
            if not ranks:
                continue
            if len(ranks) > 1:
                dbl_list.append(FILES[f_idx])
                if side == "w":
                    struct_w -= 0.35 * (len(ranks) - 1)
                else:
                    struct_b -= 0.35 * (len(ranks) - 1)
            has_left = f_idx > 0 and len(pawns_by_file[side][f_idx - 1]) > 0
            has_right = f_idx < 7 and len(pawns_by_file[side][f_idx + 1]) > 0
            if not has_left and not has_right:
                iso_list.append(f"{FILES[f_idx]}{RANKS[ranks[0]]}")
                if side == "w":
                    struct_w -= 0.30
                else:
                    struct_b -= 0.30
            # Passed pawn check
            for r_p in ranks:
                is_passed = True
                for adj in range(max(0, f_idx - 1), min(8, f_idx + 2)):
                    for r_opp in pawns_by_file[opp][adj]:
                        if (side == "w" and r_opp < r_p) or (side == "b" and r_opp > r_p):
                            is_passed = False
                            break
                    if not is_passed:
                        break
                if is_passed:
                    if side == "w":
                        struct_w += 0.45
                    else:
                        struct_b += 0.45
        label_side = "White" if side == "w" else "Black"
        if iso_list:
            weaknesses.append({"side": side, "sq": iso_list[0], "kind": "pawn", "text": f"{label_side} isolated pawn(s): {', '.join(iso_list[:3])}"})
        if dbl_list:
            weaknesses.append({"side": side, "sq": f"{dbl_list[0]}2", "kind": "pawn", "text": f"{label_side} doubled pawns on {', '.join(dbl_list[:2])}-file"})

    # King safety
    king_w = king_b = 0.0
    for side in ("w", "b"):
        ksq = board.king_sq(side)
        if ksq < 0:
            continue
        opp = "b" if side == "w" else "w"
        kr, kc = sq_to_rc(ksq)
        shield_r = kr - 1 if side == "w" else kr + 1
        shield_cnt = 0
        pawn_ch = "P" if side == "w" else "p"
        if 0 <= shield_r < 8:
            for dc in (-1, 0, 1):
                nc = kc + dc
                if 0 <= nc < 8 and board.board[shield_r * 8 + nc] == pawn_ch:
                    shield_cnt += 1
        ring_threats = 0
        for dr, dc in KING_OFFS:
            nr, nc = kr + dr, kc + dc
            if 0 <= nr < 8 and 0 <= nc < 8 and board.is_attacked(nr * 8 + nc, opp):
                ring_threats += 1
        safety = shield_cnt * 0.25 - ring_threats * 0.22
        if side == "w":
            king_w += safety
        else:
            king_b += safety
        if ring_threats >= 3 or (shield_cnt == 0 and ring_threats >= 1):
            weaknesses.append({
                "side": side,
                "sq": sq_name(ksq),
                "kind": "king",
                "text": f"{'White' if side == 'w' else 'Black'} King ({sq_name(ksq)}) lacks pawn shelter ({ring_threats} zone threats)",
            })

    # Piece coordination (batteries & mutual protection)
    seen_coord = set()
    for sq_i, p in enumerate(board.board):
        if not p or p.lower() not in ("b", "r", "q", "n"):
            continue
        is_w = p.isupper()
        side = "w" if is_w else "b"
        side_lbl = "White" if is_w else "Black"
        hits = board.attacked_squares_from(sq_i)
        for hsq in hits:
            hp = board.board[hsq]
            if not hp or (hp.isupper() != is_w) or hp.lower() == "k" or hsq <= sq_i:
                continue
            key = (sq_i, hsq)
            if key in seen_coord:
                continue
            # Battery check (aligned sliders)
            r1, c1 = sq_to_rc(sq_i)
            r2, c2 = sq_to_rc(hsq)
            same_line = (r1 == r2 or c1 == c2) and p.lower() in ("r", "q") and hp.lower() in ("r", "q")
            same_diag = (abs(r1 - r2) == abs(c1 - c2)) and p.lower() in ("b", "q") and hp.lower() in ("b", "q")
            if same_line or same_diag:
                seen_coord.add(key)
                coordination.append({
                    "side": side,
                    "squares": [sq_name(sq_i), sq_name(hsq)],
                    "text": f"{side_lbl} battery: {PIECE_EN[p.lower()]} {sq_name(sq_i)} + {PIECE_EN[hp.lower()]} {sq_name(hsq)}",
                })
            elif sq_i in board.attacked_squares_from(hsq):
                seen_coord.add(key)
                coordination.append({
                    "side": side,
                    "squares": [sq_name(sq_i), sq_name(hsq)],
                    "text": f"{side_lbl} mutual guard: {PIECE_EN[p.lower()]} {sq_name(sq_i)} ↔ {PIECE_EN[hp.lower()]} {sq_name(hsq)}",
                })

    # Pick top 3 strongest & bottom 3 weakest piece evaluations
    piece_scores_sorted = sorted(piece_scores, key=lambda x: x["posBonus"], reverse=True)
    notable_pieces = piece_scores_sorted[:3]
    for item in reversed(piece_scores_sorted[-3:]):
        if item not in notable_pieces:
            notable_pieces.append(item)

    defense_candidates.sort(key=lambda x: -x[0])

    return {
        "breakdown": {
            "material": round(mat_w - mat_b, 1),
            "activity": round(act_w - act_b, 1),
            "kingSafety": round(king_w - king_b, 1),
            "structure": round(struct_w - struct_b, 1),
            "center": round(center_w - center_b, 1),
        },
        "pieceScores": notable_pieces[:6],
        "weaknesses": weaknesses[:6],
        "coordination": coordination[:4],
        "defenseMap": [d for _, d in defense_candidates[:8]],
    }


def build_deep_scenarios(board, engine, deep_think_ms=5000, max_scenarios=4, horizon_ply=60, rollout_ms=280, progress_cb=None):
    if not engine.ensure():
        return None
    max_scenarios = max(2, min(5, int(max_scenarios)))
    max_ply = max(8, min(80, int(horizon_ply)))

    if progress_cb:
        progress_cb("Searching top strategic branches...", 0, max_scenarios + 1)

    root_res = engine.search(board.to_fen(), movetime_ms=deep_think_ms, skill=20, multipv=max_scenarios, max_pv=24)
    if not root_res or not root_res.get("lines"):
        return None

    sorted_lines = sorted(root_res["lines"].items(), key=lambda kv: kv[0])[:max_scenarios]
    # Softmax likelihood probabilities from side-to-move centipawn scores
    raw_scores = []
    for _, ln in sorted_lines:
        if ln["mate"] is not None:
            sc = 1200 if ln["mate"] > 0 else -1200
        else:
            sc = max(-1000, min(1000, ln["cp"] or 0))
        raw_scores.append(sc)
    best_sc = max(raw_scores)
    weights = [math.exp((sc - best_sc) / 110.0) for sc in raw_scores]
    w_sum = sum(weights) or 1.0
    probs = [max(1, int(round(100.0 * w / w_sum))) for w in weights]
    if probs:
        probs[0] += 100 - sum(probs)

    root_wp, root_lbl, _ = format_eval(root_res["cp"], root_res["mate"], board.turn)
    mover_side = board.turn
    scenarios = []

    for idx, (rank, ln) in enumerate(sorted_lines):
        if progress_cb:
            progress_cb(f"Simulating scenario {idx + 1}/{len(sorted_lines)} to horizon...", idx + 1, len(sorted_lines) + 1)

        b = board.clone()
        pos_counts = {b.pos_key(): 1}
        pv_moves = []
        captured_by_us = []
        captured_by_them = []
        turning_points = []
        last_uci = ""
        last_san = ""
        prev_b_for_last = b.clone()

        def apply_pv_chunk(chunk):
            nonlocal last_uci, last_san, prev_b_for_last
            added = 0
            for u in chunk:
                if len(pv_moves) >= max_ply:
                    break
                fr = name_to_sq(u[:2]) if len(u) >= 4 else -1
                to = name_to_sq(u[2:4]) if len(u) >= 4 else -1
                cap_p = b.board[to] if 0 <= to < 64 else ""
                if not cap_p and fr >= 0 and to == b.ep and b.board[fr].upper() == "P":
                    cap_p = "p" if b.turn == "w" else "P"
                side_before = b.turn
                snap_prev = b.clone()
                mv = b.push_uci(u)
                if not mv:
                    break
                added += 1
                prev_b_for_last = snap_prev
                last_uci = mv["uci"]
                last_san = mv["san"]
                pv_moves.append({"uci": mv["uci"], "san": mv["san"], "side": side_before})
                k = b.pos_key()
                pos_counts[k] = pos_counts.get(k, 0) + 1
                ply_num = len(pv_moves)
                if cap_p:
                    if side_before == mover_side:
                        captured_by_us.append(cap_p.lower())
                    else:
                        captured_by_them.append(cap_p.lower())
                if "#" in mv["san"] and len(turning_points) < 4:
                    turning_points.append(f"Ply {ply_num}: {mv['san']} (Checkmate)")
                elif "=" in mv["san"] and len(turning_points) < 4:
                    turning_points.append(f"Ply {ply_num}: {mv['san']} (Promotion)")
                elif "+" in mv["san"] and len(turning_points) < 4:
                    turning_points.append(f"Ply {ply_num}: {mv['san']} (Check)")
                elif cap_p and PIECE_VAL.get(cap_p.lower(), 1) >= 3 and len(turning_points) < 4:
                    turning_points.append(f"Ply {ply_num}: {mv['san']} (Captures {PIECE_EN[cap_p.lower()]})")
                if not b.legal_moves() or b.halfmove >= 100 or b.is_insufficient_material() or pos_counts[k] >= 3:
                    break
            return added

        apply_pv_chunk(ln.get("pv", []))
        end_cp, end_mate, end_depth, end_turn = ln["cp"], ln["mate"], ln["depth"], b.turn
        _, start_lbl, _ = format_eval(ln["cp"], ln["mate"], board.turn)

        # ponytail: extend in multi-ply PV chunks (~8-16 ply per call) instead of 1 call per ply so full-game rollout finishes cleanly.
        chunks = 0
        while len(pv_moves) < max_ply and chunks < 10:
            if not b.legal_moves() or b.halfmove >= 100 or b.is_insufficient_material():
                break
            if pos_counts.get(b.pos_key(), 0) >= 3:
                break
            ext = engine.search(b.to_fen(), movetime_ms=rollout_ms, skill=20, multipv=1, max_pv=16)
            if not ext or not ext.get("pv"):
                break
            end_cp, end_mate, end_depth, end_turn = ext["cp"], ext["mate"], max(end_depth, ext["depth"]), b.turn
            if apply_pv_chunk(ext["pv"]) == 0:
                break
            chunks += 1

        legal_end = b.legal_moves()
        if not legal_end:
            if b.in_check():
                w_won = (b.turn == "b")
                end_wp = 100.0 if w_won else 0.0
                end_lbl = "+M0" if w_won else "-M0"
                outcome = "Checkmate (White wins)" if w_won else "Checkmate (Black wins)"
            else:
                end_wp, end_lbl, outcome = 50.0, "0.0", "Stalemate (Draw)"
        elif b.halfmove >= 100 or b.is_insufficient_material() or pos_counts.get(b.pos_key(), 0) >= 3:
            end_wp, end_lbl, outcome = 50.0, "0.0", "Drawn Endgame"
        else:
            end_wp, end_lbl, outcome = format_eval(end_cp, end_mate, end_turn)

        end_analysis = evaluate_position_breakdown(b)
        mat_delta = sum(PIECE_VAL.get(p, 1) for p in captured_by_us) - sum(PIECE_VAL.get(p, 1) for p in captured_by_them)

        gains = []
        losses = []
        if "Checkmate" in outcome:
            winner_is_us = ("White" in outcome and mover_side == "w") or ("Black" in outcome and mover_side == "b")
            if winner_is_us:
                gains.append(f"Forces {outcome} in {len(pv_moves)} ply")
            else:
                losses.append(f"Allows {outcome} in {len(pv_moves)} ply")
        if mat_delta > 0:
            gains.append(f"Gains +{mat_delta} material value ({', '.join(PIECE_EN[p] for p in captured_by_us[:3])})")
        elif mat_delta < 0:
            losses.append(f"Concedes {mat_delta} material value ({', '.join(PIECE_EN[p] for p in captured_by_them[:3])})")
        elif captured_by_us:
            gains.append(f"Even trade ({len(captured_by_us)} captures)")

        us_before = root_wp if mover_side == "w" else (100.0 - root_wp)
        us_after = end_wp if mover_side == "w" else (100.0 - end_wp)
        if us_after - us_before >= 6.0:
            gains.append(f"Improves winning odds ({round(us_before)}% → {round(us_after)}%)")
        elif us_before - us_after >= 6.0:
            losses.append(f"Drops winning odds ({round(us_before)}% → {round(us_after)}%)")

        opp_side = "b" if mover_side == "w" else "w"
        for wk in end_analysis["weaknesses"]:
            if wk["side"] == opp_side and len(gains) < 3:
                gains.append(f"Targets weakness: {wk['text']}")
            elif wk["side"] == mover_side and len(losses) < 3:
                losses.append(f"Risk: {wk['text']}")

        if not gains:
            gains.append(f"Reaches {outcome.lower()} ({end_lbl})")
        if not losses:
            losses.append("No major structural concession detected")

        # Build compact SAN text string with move numbers
        san_parts = []
        start_num = board.fullmove
        cur_side = board.turn
        for i_m, m_obj in enumerate(pv_moves):
            if cur_side == "w":
                san_parts.append(f"{start_num}.{m_obj['san']}")
                cur_side = "b"
            else:
                if i_m == 0:
                    san_parts.append(f"{start_num}...{m_obj['san']}")
                else:
                    san_parts.append(m_obj["san"])
                cur_side = "w"
                start_num += 1

        # Build up to 3 preview arrows for the MiniBoard thumbnail
        preview_arrows = []
        if pv_moves:
            u0 = pv_moves[0]["uci"]
            preview_arrows.append({"from": u0[:2], "to": u0[2:4], "kind": "move"})
        if last_uci:
            ex_last = explain_move(prev_b_for_last, last_uci, b, last_san, perspective=prev_b_for_last.turn, mode="pruned")
            if ex_last:
                for ea in ex_last.get("arrows", [])[:2]:
                    preview_arrows.append({"from": ea["from"], "to": ea["to"], "kind": ea["kind"]})

        if "Checkmate" in outcome:
            title = "Forcing Checkmate"
        elif rank == 1:
            title = "Main Line"
        elif abs(mat_delta) >= 2 or len(captured_by_us) >= 3:
            title = "Sharp Tactical"
        elif 42.0 <= end_wp <= 58.0:
            title = "Solid Positional"
        else:
            title = "Alternative Plan"

        scenarios.append({
            "rank": rank,
            "title": title,
            "likelihoodPct": probs[idx] if idx < len(probs) else 10,
            "evalLabel": start_lbl,
            "endEvalLabel": end_lbl,
            "winPct": end_wp,
            "verdict": outcome,
            "outcome": outcome,
            "depth": end_depth,
            "totalPlies": len(pv_moves),
            "pvMoves": pv_moves,
            "pvSanText": " ".join(san_parts),
            "materialDelta": mat_delta,
            "gains": gains[:3],
            "losses": losses[:3],
            "turningPoints": turning_points[:4],
            "endBoard": b.board[:],
            "endFen": b.to_fen(),
            "previewArrows": preview_arrows[:3],
            "breakdown": end_analysis["breakdown"],
            "pieceScores": end_analysis["pieceScores"],
            "weaknesses": end_analysis["weaknesses"],
            "coordination": end_analysis["coordination"],
            "defenseMap": end_analysis["defenseMap"],
        })

    if progress_cb:
        progress_cb("Finalizing positional breakdown...", len(sorted_lines) + 1, len(sorted_lines) + 1)

    return {
        "sourceFen": board.to_fen(),
        "turn": board.turn,
        "depth": root_res["depth"],
        "thinkMs": deep_think_ms,
        "horizonPly": max_ply,
        "overview": evaluate_position_breakdown(board),
        "scenarios": scenarios,
    }


class ChessSession:
    def __init__(self, state_path=None):
        cfg_dir = os.path.join(os.path.expanduser("~"), ".config", "paithosh", "appconfig", "chess")
        os.makedirs(cfg_dir, exist_ok=True)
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
            "explainMode": "pruned",
            "deepThinkMs": 5000,
            "deepScenarios": 4,
            "deepHorizonPly": 60,
            "deepRolloutMs": 280,
            "chessComUsername": "",
            "chessComAutoImport": False,
            "chessComOpenBoard": True,
            "chessComLastUrl": "",
        }
        self._chesscom_etag = ""
        self._stream_progress = False
        self._lock = threading.Lock()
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
        self.start_fen = START_FEN
        self.view_ply = -1
        self.mainline_backup = None
        self.deep_checkpoint = None

    def _emit_progress(self, phase, done, total):
        if not self._stream_progress:
            return
        payload = {
            "ok": True,
            "deepProgress": {
                "phase": phase,
                "done": done,
                "total": total,
                "pct": int(round(100.0 * done / max(1, total))),
            },
        }
        sys.stdout.write(json.dumps(payload) + "\n")
        sys.stdout.flush()

    def _active_board(self):
        cur_ply = len(self.history) if self.view_ply < 0 else max(0, min(len(self.history), self.view_ply))
        if cur_ply < len(self.history):
            return ChessBoard(self.start_fen if cur_ply == 0 else self.history[cur_ply - 1]["fen"])
        return self.board

    def _pv_to_san(self, pv_uci, board=None):
        b = (board or self.board).clone()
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
        cur_ply = len(self.history) if self.view_ply < 0 else max(0, min(len(self.history), self.view_ply))
        reviewing = (cur_ply < len(self.history))
        view_board = self._active_board()
        legal = view_board.legal_moves()
        legal_map = {}
        for fr, to, promo in legal:
            f_name = sq_name(fr)
            t_name = sq_name(to) + promo
            legal_map.setdefault(f_name, [])
            if t_name not in legal_map[f_name]:
                legal_map[f_name].append(t_name)

        if reviewing:
            game_over, winner = "", ""
            last_mv = self.history[cur_ply - 1]["uci"] if cur_ply > 0 else ""
        else:
            game_over, winner = self._game_status()
            last_mv = self.history[-1]["uci"] if self.history else ""

        move_explain = None
        if cur_ply > 0 and cur_ply <= len(self.history):
            prev_fen = self.start_fen if cur_ply == 1 else self.history[cur_ply - 2]["fen"]
            try:
                prev_b = ChessBoard(prev_fen)
                move_explain = explain_move(
                    prev_b,
                    self.history[cur_ply - 1]["uci"],
                    view_board,
                    self.history[cur_ply - 1].get("san", ""),
                    perspective=prev_b.turn,
                    mode=self.prefs.get("explainMode", "pruned"),
                )
                # If the move is Average / Mistake / Blunder, show opponent's top punishment moves
                mv_tier = self.history[cur_ply - 1].get("tier", "")
                cands = self.last_eval.get("candidates") or []
                if move_explain and mv_tier in ("Average", "Mistake", "Blunder") and cands:
                    punish_sans = []
                    for c in cands[:2]:
                        u = c.get("uci") or ""
                        if len(u) < 4:
                            continue
                        f_sq = name_to_sq(u[:2])
                        p_at = view_board.board[f_sq] if f_sq >= 0 else ""
                        if not p_at:
                            continue
                        is_turn_piece = p_at.isupper() if view_board.turn == "w" else p_at.islower()
                        if not is_turn_piece:
                            continue
                        move_explain["arrows"].append({
                            "from": u[:2],
                            "to": u[2:4],
                            "kind": "threat",
                            "badge": "Punish",
                        })
                        if len(punish_sans) == 0:
                            move_explain["reticles"].append({"sq": u[2:4], "kind": "threat"})
                        punish_sans.append(f"{c.get('san', u)} ({c.get('evalLabel', '')})")
                    if punish_sans:
                        move_explain["tags"].insert(0, {
                            "kind": "threat",
                            "text": f"{mv_tier} punishment: opponent can play {', '.join(punish_sans)}",
                        })
            except Exception:
                move_explain = None

        return {
            "fen": view_board.to_fen(),
            "board": view_board.board,
            "turn": view_board.turn,
            "inCheck": view_board.in_check(),
            "kingSq": sq_name(view_board.king_sq(view_board.turn)) if view_board.king_sq(view_board.turn) >= 0 else "",
            "gameOver": game_over,
            "winner": winner,
            "legalMoves": legal_map,
            "history": self.history,
            "viewPly": cur_ply,
            "hasMainlineBackup": bool(self.mainline_backup),
            "moveExplain": move_explain,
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
            "startFen": self.start_fen,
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
            if isinstance(data.get("startFen"), str):
                self.start_fen = data["startFen"]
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
            self.start_fen = self.board.to_fen()
            self.view_ply = -1
            self.mainline_backup = None
            self.deep_checkpoint = None
            self.history = []
            self.pos_counts = {self.board.pos_key(): 1}
            self.last_eval = {
                "cp": 0, "mate": None, "winPct": 50.0,
                "evalLabel": "0.0", "verdict": "Balanced position",
                "bestMove": "", "pvSan": "", "depth": 0,
            }
            self.save_disk()
            return {"ok": True, **self.snapshot()}

        elif cmd == "load_pgn":
            raw_pgn = (req.get("pgn") or "").strip()
            if not raw_pgn:
                return {"ok": False, "error": "Empty PGN"}
            headers = {}
            for m in re.finditer(r'\[(\w+)\s+"([^"]*)"\]', raw_pgn):
                headers[m.group(1)] = m.group(2)
            body = re.sub(r'\[[^\]]*\]', ' ', raw_pgn)
            body = re.sub(r'\{[^}]*\}', ' ', body)
            body = re.sub(r';[^\n]*', ' ', body)
            # Strip nested variations (...)
            while "(" in body:
                new_body = re.sub(r'\([^()]*\)', ' ', body)
                if new_body == body:
                    break
                body = new_body
            body = re.sub(r'\$\d+', ' ', body)
            init_fen = headers.get("FEN", START_FEN)
            try:
                b = ChessBoard(init_fen)
            except ValueError as e:
                return {"ok": False, "error": f"Invalid PGN FEN: {e}"}
            tokens = body.split()
            history = []
            pos_counts = {b.pos_key(): 1}
            for tok in tokens:
                if tok in ("1-0", "0-1", "1/2-1/2", "*"):
                    break
                if re.match(r'^\d+\.+$', tok):
                    continue
                # Handle attached move number like "1.d4" or "1...d5"
                tok = re.sub(r'^\d+\.+', '', tok)
                if not tok:
                    continue
                clean_tok = tok.replace("0-0-0", "O-O-O").replace("0-0", "O-O").rstrip("+#!?")
                legal = b.legal_moves()
                matched_uci = None
                for fr, to, promo in legal:
                    san = b.move_to_san(fr, to, promo, legal)
                    if san.rstrip("+#") == clean_tok:
                        matched_uci = sq_name(fr) + sq_name(to) + promo
                        break
                if not matched_uci:
                    return {"ok": False, "error": f"Illegal or unrecognized PGN move: {tok}"}
                mv = b.push_uci(matched_uci)
                if not mv:
                    return {"ok": False, "error": f"Failed to apply PGN move: {tok}"}
                k = b.pos_key()
                pos_counts[k] = pos_counts.get(k, 0) + 1
                history.append({
                    "uci": mv["uci"],
                    "san": mv["san"],
                    "fen": b.to_fen(),
                    "winPct": 50.0,
                    "evalLabel": "0.0",
                    "tier": "",
                })
            if not history:
                return {"ok": False, "error": "No moves found in PGN"}
            self.board = b
            self.start_fen = init_fen
            self.history = history
            self.pos_counts = pos_counts
            self.view_ply = 0
            self.mainline_backup = None
            self.deep_checkpoint = None
            self.last_eval = {
                "cp": 0, "mate": None, "winPct": 50.0,
                "evalLabel": "0.0", "verdict": "Balanced position",
                "bestMove": "", "pvSan": "", "depth": 0,
            }
            self.save_disk()
            return {"ok": True, **self.snapshot()}

        elif cmd == "jump_ply":
            ply = int(req.get("ply", len(self.history)))
            ply = max(0, min(len(self.history), ply))
            self.view_ply = -1 if ply >= len(self.history) else ply
            return {"ok": True, **self.snapshot()}

        elif cmd == "restore_mainline":
            if not self.mainline_backup:
                return {"ok": False, "error": "No mainline backup"}
            bk = self.mainline_backup
            self.start_fen = bk["start_fen"]
            self.history = bk["history"]
            self.board = ChessBoard(bk["end_fen"])
            self.pos_counts = {self.board.pos_key(): 1}
            self.view_ply = bk["branch_ply"]
            self.mainline_backup = None
            self.save_disk()
            return {"ok": True, **self.snapshot()}

        elif cmd == "make_move":
            if 0 <= self.view_ply < len(self.history):
                if not self.mainline_backup:
                    self.mainline_backup = {
                        "start_fen": self.start_fen,
                        "history": list(self.history),
                        "end_fen": self.board.to_fen(),
                        "branch_ply": self.view_ply,
                    }
                self.board = self._active_board()
                self.history = self.history[:self.view_ply]
                self.pos_counts = {self.board.pos_key(): 1}
            self.view_ply = -1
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
            target_board = self._active_board()
            cur_ply = len(self.history) if self.view_ply < 0 else max(0, min(len(self.history), self.view_ply))
            legal_now = target_board.legal_moves()
            if not legal_now:
                if target_board.in_check():
                    w_won = (target_board.turn == "b")
                    win_pct = 100.0 if w_won else 0.0
                    label = "+M0" if w_won else "-M0"
                    verdict = "White checkmated" if w_won else "Black checkmated"
                else:
                    win_pct, label, verdict = 50.0, "0.0", "Stalemate"
                res = {"cp": 0, "mate": None, "bestmove": "", "pv": [], "depth": 0, "lines": {}}
            else:
                res = self.engine.search(target_board.to_fen(), movetime_ms=ms, skill=20, multipv=3)
                if not res:
                    return {"ok": False, "error": "Stockfish unavailable", **self.snapshot()}
                win_pct, label, verdict = format_eval(res["cp"], res["mate"], target_board.turn)
            cands = []
            for rank in sorted(res.get("lines", {}).keys()):
                ln = res["lines"][rank]
                if ln["pv"]:
                    u = ln["pv"][0]
                    b_tmp = target_board.clone()
                    m_tmp = b_tmp.push_uci(u)
                    _, c_lbl, _ = format_eval(ln["cp"], ln["mate"], target_board.turn)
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
                "pvSan": self._pv_to_san(res["pv"], target_board),
                "depth": res["depth"],
                "candidates": cands,
            }
            if self.history and cur_ply > 0:
                self.history[cur_ply - 1]["winPct"] = win_pct
                self.history[cur_ply - 1]["evalLabel"] = label
                if cur_ply == len(self.history) and self._pending_grade:
                    pg = self._pending_grade
                    self.history[-1]["tier"] = classify_move(
                        pg["prev_wp"], win_pct, pg["mover"], pg["legal_cnt"], pg["uci"], pg["prev_best"]
                    )
                    self._pending_grade = None
                elif not self.history[cur_ply - 1].get("tier"):
                    prev_fen = self.start_fen if cur_ply == 1 else self.history[cur_ply - 2]["fen"]
                    prev_b = ChessBoard(prev_fen)
                    legal_cnt = len(prev_b.legal_moves())
                    played_uci = self.history[cur_ply - 1]["uci"]
                    if legal_cnt <= 1:
                        self.history[cur_ply - 1]["tier"] = "Force"
                    else:
                        prev_res = self.engine.search(prev_fen, movetime_ms=min(ms, 200), skill=20, multipv=1)
                        if prev_res:
                            prev_wp, _, _ = format_eval(prev_res["cp"], prev_res["mate"], prev_b.turn)
                            self.history[cur_ply - 1]["tier"] = classify_move(
                                prev_wp, win_pct, prev_b.turn, legal_cnt, played_uci, prev_res.get("bestmove", "")
                            )
                self.save_disk()
            return {"ok": True, **self.snapshot()}

        elif cmd == "grade_game":
            if not self.engine.bin:
                return {"ok": False, "error": "Stockfish unavailable", **self.snapshot()}
            ms = int(req.get("movetime", 120))
            if not self.history:
                return {"ok": True, **self.snapshot()}
            prev_b = ChessBoard(self.start_fen)
            prev_res = self.engine.search(self.start_fen, movetime_ms=ms, skill=20, multipv=1)
            prev_wp = 50.0
            prev_best = ""
            if prev_res:
                prev_wp, _, _ = format_eval(prev_res["cp"], prev_res["mate"], prev_b.turn)
                prev_best = prev_res.get("bestmove", "")
            for i, item in enumerate(self.history):
                legal_cnt = len(prev_b.legal_moves())
                cur_b = ChessBoard(item["fen"])
                if not cur_b.legal_moves():
                    if cur_b.in_check():
                        w_won = (cur_b.turn == "b")
                        cur_wp = 100.0 if w_won else 0.0
                        cur_lbl = "+M0" if w_won else "-M0"
                    else:
                        cur_wp, cur_lbl = 50.0, "0.0"
                    cur_best = ""
                else:
                    cur_res = self.engine.search(item["fen"], movetime_ms=ms, skill=20, multipv=1)
                    if cur_res:
                        cur_wp, cur_lbl, _ = format_eval(cur_res["cp"], cur_res["mate"], cur_b.turn)
                        cur_best = cur_res.get("bestmove", "")
                    else:
                        cur_wp, cur_lbl, cur_best = prev_wp, item.get("evalLabel", "0.0"), ""
                item["winPct"] = cur_wp
                item["evalLabel"] = cur_lbl
                item["tier"] = classify_move(prev_wp, cur_wp, prev_b.turn, legal_cnt, item["uci"], prev_best)
                prev_b = cur_b
                prev_wp = cur_wp
                prev_best = cur_best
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

        elif cmd == "deep_analyze":
            if not self.engine.bin:
                return {"ok": False, "error": "Chess engine unavailable"}
            cur_ply = len(self.history) if self.view_ply < 0 else max(0, min(len(self.history), self.view_ply))
            target_board = self._active_board()
            self.deep_checkpoint = {
                "start_fen": self.start_fen,
                "history": list(self.history[:cur_ply]),
                "fen": target_board.to_fen(),
                "ply": cur_ply,
            }
            deep_ms = int(req.get("thinkMs", self.prefs.get("deepThinkMs", 5000)))
            scenarios_n = int(req.get("scenarios", self.prefs.get("deepScenarios", 4)))
            horizon_ply = int(req.get("horizonPly", self.prefs.get("deepHorizonPly", 60)))
            rollout_ms = int(req.get("rolloutMs", self.prefs.get("deepRolloutMs", 280)))
            res = build_deep_scenarios(
                target_board,
                self.engine,
                deep_think_ms=deep_ms,
                max_scenarios=scenarios_n,
                horizon_ply=horizon_ply,
                rollout_ms=rollout_ms,
                progress_cb=self._emit_progress,
            )
            if not res:
                return {"ok": False, "error": "Deep analysis failed to produce scenarios"}
            return {"ok": True, "deepAnalysis": res}

        elif cmd == "apply_scenario":
            moves = req.get("moves") or []
            if not isinstance(moves, list) or not moves:
                return {"ok": False, "error": "No scenario moves provided"}
            cur_ply = len(self.history) if self.view_ply < 0 else max(0, min(len(self.history), self.view_ply))
            if not self.mainline_backup:
                self.mainline_backup = {
                    "start_fen": self.start_fen,
                    "history": list(self.history),
                    "end_fen": self.board.to_fen(),
                    "branch_ply": self.deep_checkpoint["ply"] if self.deep_checkpoint else cur_ply,
                }
            if self.deep_checkpoint:
                cp = self.deep_checkpoint
                self.start_fen = cp["start_fen"]
                self.history = list(cp["history"])
                self.board = ChessBoard(cp["fen"])
                base_ply = cp["ply"]
            else:
                self.board = self._active_board()
                self.history = self.history[:cur_ply]
                base_ply = cur_ply
            self.pos_counts = {self.board.pos_key(): 1}
            for u in moves:
                mv = self.board.push_uci(u)
                if not mv:
                    break
                k = self.board.pos_key()
                self.pos_counts[k] = self.pos_counts.get(k, 0) + 1
                self.history.append({
                    "uci": mv["uci"],
                    "san": mv["san"],
                    "fen": self.board.to_fen(),
                    "winPct": 50.0,
                    "evalLabel": "0.0",
                    "tier": "",
                })
            self.view_ply = min(len(self.history), base_ply + 1)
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
                if "chessComUsername" in prefs and prefs["chessComUsername"] != self.prefs.get("chessComUsername"):
                    self._chesscom_etag = ""
                    self.prefs["chessComLastUrl"] = ""
                self.prefs.update(prefs)
                self.save_disk()
            return {"ok": True, **self.snapshot()}

        elif cmd == "chesscom_poll":
            username = (req.get("username") or self.prefs.get("chessComUsername") or "").strip().lower()
            manual = bool(req.get("manual", False))
            if not username:
                return {"ok": True, "chessComPoll": {"status": "idle", "message": "Enter a Chess.com username"}}
            return {"ok": True, "chessComPoll": self._poll_chesscom(username, manual)}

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

    def _poll_chesscom(self, username, manual=False):
        now = datetime.datetime.now(datetime.timezone.utc)
        months = [(now.year, now.month)]
        if manual:
            prev_y, prev_m = (now.year - 1, 12) if now.month == 1 else (now.year, now.month - 1)
            months.append((prev_y, prev_m))

        games = []
        safe_user = urllib.parse.quote(username, safe="")
        for idx, (yr, mo) in enumerate(months):
            url = f"https://api.chess.com/pub/player/{safe_user}/games/{yr:04d}/{mo:02d}"
            headers = {
                "User-Agent": "PaithoshChess/1.1 (https://github.com/paithosh)",
                "Accept-Encoding": "gzip",
            }
            if idx == 0 and not manual and self._chesscom_etag:
                headers["If-None-Match"] = self._chesscom_etag
            req = urllib.request.Request(url, headers=headers)
            try:
                with urllib.request.urlopen(req, timeout=8) as resp:
                    if idx == 0:
                        etag = resp.headers.get("ETag")
                        if etag:
                            self._chesscom_etag = etag
                    raw_bytes = resp.read()
                    if resp.headers.get("Content-Encoding", "").lower() == "gzip":
                        raw_bytes = gzip.decompress(raw_bytes)
                    data = json.loads(raw_bytes.decode("utf-8", errors="replace"))
                    games = [g for g in (data.get("games") or []) if g.get("pgn")]
                    if games:
                        break
            except urllib.error.HTTPError as e:
                if e.code == 304:
                    return {"status": "unchanged"}
                if e.code == 404:
                    return {"status": "error", "message": "Chess.com user not found"}
                return {"status": "error", "message": f"Chess.com HTTP {e.code}"}
            except Exception:
                return {"status": "error", "message": "Unable to reach Chess.com"}

        if not games:
            return {"status": "empty", "message": "No recent Chess.com games found"}

        latest = max(games, key=lambda g: int(g.get("end_time") or 0))
        latest_url = str(latest.get("url") or "")
        last_url = str(self.prefs.get("chessComLastUrl") or "")

        if not manual and not last_url:
            self.prefs["chessComLastUrl"] = latest_url
            self.save_disk()
            return {"status": "seeded", "url": latest_url}

        if manual or (latest_url and latest_url != last_url):
            self.prefs["chessComLastUrl"] = latest_url
            self.save_disk()
            return {"status": "imported", "game": parse_chesscom_game(latest, username)}

        return {"status": "unchanged"}


def parse_chesscom_game(game_obj, username):
    u = str(username or "").strip().lower()
    white = game_obj.get("white") or {}
    black = game_obj.get("black") or {}
    w_name = str(white.get("username") or "White")
    b_name = str(black.get("username") or "Black")
    is_black = (b_name.lower() == u and w_name.lower() != u)
    me = black if is_black else white
    opp_name = w_name if is_black else b_name
    raw_res = str(me.get("result") or "").lower()
    if raw_res == "win":
        result = "Win"
    elif raw_res in ("agreed", "repetition", "stalemate", "insufficient", "50move", "timevsinsufficient"):
        result = "Draw"
    else:
        result = "Loss"
    return {
        "url": str(game_obj.get("url") or ""),
        "pgn": str(game_obj.get("pgn") or ""),
        "opponent": opp_name,
        "playerColor": "b" if is_black else "w",
        "result": result,
        "timeClass": str(game_obj.get("time_class") or ""),
        "endTime": int(game_obj.get("end_time") or 0),
    }


TCN_CHARS = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!?{~}(^)[_]@#$,./&-*++="


def decode_tcn(move_list):
    s = str(move_list or "")
    ucis = []
    for k in range(0, len(s) - 1, 2):
        try:
            i = TCN_CHARS.index(s[k])
            j = TCN_CHARS.index(s[k + 1])
        except ValueError:
            return []
        promo = ""
        if j > 63:
            promo = "qnrbkp"[(j - 64) // 3]
            j = i + (-8 if i < 16 else 8) + ((j - 64) % 3) - 1
        if not (0 <= i < 64 and 0 <= j < 64):
            return []
        fr = FILES[i % 8] + str(i // 8 + 1)
        to = FILES[j % 8] + str(j // 8 + 1)
        ucis.append(fr + to + promo)
    return ucis


def fetch_chesscom_callback_game(game_id, game_type, username):
    gid = re.sub(r"[^0-9]", "", str(game_id or ""))
    if not gid:
        return None
    gtype = "daily" if str(game_type or "").lower() == "daily" else "live"
    url = f"https://www.chess.com/callback/{gtype}/game/{gid}"
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0", "Accept-Encoding": "gzip"})
    try:
        with urllib.request.urlopen(req, timeout=8) as resp:
            raw = resp.read()
            if resp.headers.get("Content-Encoding", "").lower() == "gzip":
                raw = gzip.decompress(raw)
            data = json.loads(raw.decode("utf-8", errors="replace"))
    except Exception:
        return None

    g = data.get("game") or {}
    if not g.get("isFinished"):
        return None
    ucis = decode_tcn(g.get("moveList") or "")
    if not ucis:
        return None

    headers = g.get("pgnHeaders") or {}
    init_fen = str(headers.get("FEN") or START_FEN)
    try:
        b = ChessBoard(init_fen)
    except ValueError:
        b = ChessBoard(START_FEN)
        init_fen = START_FEN

    sans = []
    for u in ucis:
        mv = b.push_uci(u)
        if not mv:
            return None
        sans.append(mv["san"])

    pgn_parts = []
    if init_fen != START_FEN:
        pgn_parts.append(f'[FEN "{init_fen}"]')
    for idx in range(0, len(sans), 2):
        num = idx // 2 + 1
        if idx + 1 < len(sans):
            pgn_parts.append(f"{num}. {sans[idx]} {sans[idx + 1]}")
        else:
            pgn_parts.append(f"{num}. {sans[idx]}")
    pgn_text = " ".join(pgn_parts)

    u = str(username or "").strip().lower()
    w_name = str(headers.get("White") or "White")
    b_name = str(headers.get("Black") or "Black")
    is_black = (b_name.lower() == u and w_name.lower() != u)
    opp_name = w_name if is_black else b_name
    res_code = str(headers.get("Result") or "")
    if res_code == "1/2-1/2":
        result = "Draw"
    elif (res_code == "1-0" and not is_black) or (res_code == "0-1" and is_black):
        result = "Win"
    elif res_code in ("1-0", "0-1"):
        result = "Loss"
    else:
        result = "Finished"

    return {
        "url": f"https://www.chess.com/game/{gtype}/{gid}",
        "pgn": pgn_text,
        "opponent": opp_name,
        "playerColor": "b" if is_black else "w",
        "result": result,
        "timeClass": str(headers.get("TimeControl") or ""),
        "endTime": int(time.time()),
    }


_STDOUT_LOCK = threading.Lock()


def emit_stdout(obj):
    with _STDOUT_LOCK:
        sys.stdout.write(json.dumps(obj) + "\n")
        sys.stdout.flush()


def start_extension_bridge(session, port=47821):
    class BridgeHandler(http.server.BaseHTTPRequestHandler):
        def log_message(self, format, *args):
            pass

        def do_POST(self):
            if self.path != "/game-over":
                self.send_response(404)
                self.end_headers()
                return
            origin = self.headers.get("Origin")
            if origin is not None:
                origin_l = origin.strip().lower()
                if not (
                    origin_l.startswith("chrome-extension://")
                    or origin_l.startswith("moz-extension://")
                ):
                    self.send_response(403)
                    self.end_headers()
                    return
            content_type = (self.headers.get("Content-Type") or "").strip().lower()
            if content_type.split(";", 1)[0].strip() != "application/json":
                self.send_response(415)
                self.end_headers()
                return
            cl_header = self.headers.get("Content-Length")
            if cl_header is None:
                self.send_response(400)
                self.end_headers()
                return
            try:
                length = int(cl_header.strip())
            except ValueError:
                self.send_response(400)
                self.end_headers()
                return
            if length < 0:
                self.send_response(400)
                self.end_headers()
                return
            if length > 262144:
                self.send_response(413)
                self.end_headers()
                return
            raw = self.rfile.read(length)
            try:
                payload = json.loads(raw.decode("utf-8", errors="replace"))
            except Exception:
                self.send_response(400)
                self.end_headers()
                return
            if not isinstance(payload, dict):
                self.send_response(400)
                self.end_headers()
                return
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(b'{"ok":true}')

            threading.Thread(
                target=_handle_extension_event,
                args=(session, payload),
                daemon=True,
            ).start()

    try:
        server = http.server.ThreadingHTTPServer(("127.0.0.1", port), BridgeHandler)
        server.daemon_threads = True
        threading.Thread(target=server.serve_forever, daemon=True).start()
        return server
    except OSError:
        return None


def _handle_extension_event(session, payload):
    with session._lock:
        if not session.prefs.get("chessComAutoImport"):
            return
        username = (session.prefs.get("chessComUsername") or "").strip().lower()
        last_url = str(session.prefs.get("chessComLastUrl") or "")

    game_id = str(payload.get("gameId") or "").strip()
    game_type = str(payload.get("gameType") or "live").strip().lower()
    url = str(payload.get("url") or (f"https://www.chess.com/game/{game_type}/{game_id}" if game_id else ""))
    if url and url == last_url:
        return

    # Fast path: fetch directly from Chess.com callback endpoint (<300ms, zero archive cache)
    if game_id:
        for attempt in range(4):
            if attempt > 0:
                time.sleep(0.5)
            game_data = fetch_chesscom_callback_game(game_id, game_type, username)
            if game_data:
                with session._lock:
                    if game_data["url"] == str(session.prefs.get("chessComLastUrl") or ""):
                        return
                    session.prefs["chessComLastUrl"] = game_data["url"]
                    session.save_disk()
                emit_stdout({
                    "ok": True,
                    "chessComPoll": {
                        "status": "imported",
                        "source": "extension",
                        "game": game_data,
                    },
                })
                return

    if not username:
        return
    emit_stdout({"ok": True, "chessComPoll": {"status": "syncing", "message": "Game finished — syncing from Chess.com..."}})
    for _ in range(8):
        time.sleep(1.5)
        with session._lock:
            res = session._poll_chesscom(username, manual=False)
        if res.get("status") == "imported":
            emit_stdout({"ok": True, "chessComPoll": res})
            return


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

    # 5. Positional breakdown & Deep Scenario apply/restore
    ov = evaluate_position_breakdown(ChessBoard())
    assert set(ov["breakdown"].keys()) == {"material", "activity", "kingSafety", "structure", "center"}
    assert isinstance(ov["defenseMap"], list) and len(ov["pieceScores"]) > 0
    with tempfile.TemporaryDirectory() as td:
        s = ChessSession(os.path.join(td, "deep_state.json"))
        s.handle({"cmd": "load_pgn", "pgn": "1. d4 d5 2. c4 e6"})
        s.handle({"cmd": "jump_ply", "ply": 2})
        # Save checkpoint as deep_analyze does, then switch between two different scenarios
        s.deep_checkpoint = {
            "start_fen": s.start_fen,
            "history": list(s.history[:2]),
            "fen": s._active_board().to_fen(),
            "ply": 2,
        }
        r_app1 = s.handle({"cmd": "apply_scenario", "moves": ["e2e4", "d5e4", "b1c3"]})
        assert r_app1["ok"] and r_app1["hasMainlineBackup"] and r_app1["viewPly"] == 3 and len(r_app1["history"]) == 5
        s.handle({"cmd": "jump_ply", "ply": 5})
        r_app2 = s.handle({"cmd": "apply_scenario", "moves": ["g1f3", "g8f6", "e2e3"]})
        assert r_app2["ok"] and r_app2["viewPly"] == 3 and len(r_app2["history"]) == 5 and r_app2["history"][2]["san"] == "Nf3"
        r_res = s.handle({"cmd": "restore_mainline"})
        assert r_res["ok"] and not r_res["hasMainlineBackup"] and len(r_res["history"]) == 4 and r_res["viewPly"] == 2

    # 6. Chess.com game metadata parser & TCN decoder
    parsed = parse_chesscom_game({
        "url": "https://www.chess.com/game/live/12345",
        "pgn": "1. e4 e5 2. Nf3 Nc6",
        "white": {"username": "OpponentOne", "result": "checkmated"},
        "black": {"username": "PaithonUser", "result": "win"},
        "time_class": "blitz",
        "end_time": 1700000000,
    }, "paithonuser")
    assert parsed["playerColor"] == "b" and parsed["opponent"] == "OpponentOne" and parsed["result"] == "Win"
    assert decode_tcn("mC0K") == ["e2e4", "e7e5"]

    print("paithosh-chess.py self-test PASSED")


def main():
    if "--self-test" in sys.argv:
        run_self_test()
        return

    session = ChessSession()
    session._stream_progress = True
    bridge = start_extension_bridge(session)

    def _shutdown_signal(_signum, _frame):
        session.engine.close()
        sys.exit(0)

    signal.signal(signal.SIGTERM, _shutdown_signal)
    signal.signal(signal.SIGINT, _shutdown_signal)

    try:
        for raw in sys.stdin:
            raw = raw.strip()
            if not raw:
                continue
            try:
                req = json.loads(raw)
                with session._lock:
                    resp = session.handle(req)
            except Exception as e:
                resp = {"ok": False, "error": str(e)}
            emit_stdout(resp)
    finally:
        if bridge:
            bridge.shutdown()
        session.engine.close()


if __name__ == "__main__":
    main()
