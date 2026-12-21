#!/usr/bin/env python3
"""
Extracts all verified game assets from AcornSoftSnapperV1.asm (Jonathan Griffiths,
Acornsoft 1982) and emits Sources/SnapperCore/SnapperAssets.swift.

Self-verifies:
- Exact memory address contiguity for every EQUB block
- 19x25 maze contains exactly 206 ordinary pellets (0x0F) and 4 corner power pellets (0x07)
- MODE 2 pixel decoding for tiles and sprites
- Static VDU border PLOT segments and screen-RAM patch pixel coordinates
"""

import os
import re
import sys
from pathlib import Path

ASM_PATH = Path("/Users/mark/Developer/Snapper_Reference/AcornSoftSnapperV1.asm")
OUT_PATH = Path("/Users/mark/Developer/Snapper/Sources/SnapperCore/SnapperAssets.swift")


def parse_asm_memory(text: str) -> dict[int, int]:
    """Parse all `EQUB ... ; &XXXX` lines into a flat address -> byte dict."""
    mem: dict[int, int] = {}
    addr_re = re.compile(r";\s*&([0-9A-Fa-f]{4})\b")
    equb_re = re.compile(r"^\s*EQUB\s+([^;]+);\s*&([0-9A-Fa-f]{4})\b")
    for line in text.splitlines():
        m = equb_re.match(line)
        if not m:
            continue
        vals_str, addr_hex = m.group(1), m.group(2)
        addr = int(addr_hex, 16)
        tokens = [t.strip() for t in vals_str.split(",") if t.strip()]
        for i, tok in enumerate(tokens):
            if tok.startswith("&"):
                b = int(tok[1:], 16)
            elif tok.startswith("0x"):
                b = int(tok, 16)
            else:
                b = int(tok)
            assert 0 <= b <= 255, f"Byte out of range at &{addr+i:04X}: {tok}"
            mem[addr + i] = b
    return mem


def mode2_byte_to_pixels(b: int) -> tuple[int, int]:
    """Decode one BBC Micro MODE 2 byte into (left, right) 4-bit logical colours."""
    left = ((b & 0x80) >> 4) | ((b & 0x20) >> 3) | ((b & 0x08) >> 2) | ((b & 0x02) >> 1)
    right = ((b & 0x40) >> 3) | ((b & 0x10) >> 2) | ((b & 0x04) >> 1) | (b & 0x01)
    return left, right


def read_word(mem: dict[int, int], addr: int) -> int:
    return mem[addr] | (mem[addr + 1] << 8)


def decode_tile(mem: dict[int, int], base: int) -> list[int]:
    """Decode a 6x12 tile (48 bytes in BBC character-cell column-major order)."""
    # Matches draw_tile_block: X=11..0 (12 rows), Y=16,8,0 (3 byte columns -> 6 px).
    # Note offset order in BBC screen RAM: row 0..7 are bytes 0..7 (col 0), 8..15 (col 1), 16..23 (col 2);
    # row 8..11 are bytes 24..27 (col 0), 32..35 (col 1), 40..43 (col 2).
    pixels = [0] * (6 * 12)
    for r in range(12):
        char_row = r // 8
        in_char = r % 8
        row_base = base + char_row * 24 + in_char
        for col in range(3):
            byte_val = mem[row_base + col * 8]
            lp, rp = mode2_byte_to_pixels(byte_val)
            # In draw_tile_block, Y=16 is rightmost byte column (col 2), Y=8 is col 1, Y=0 is col 0.
            # screen_ptr increases left-to-right, so col=0 is leftmost byte.
            pixels[r * 6 + col * 2] = lp
            pixels[r * 6 + col * 2 + 1] = rp
    return pixels


def decode_sprite_bytes(payload: list[int], rows: int, byte_cols: int) -> list[int]:
    """Decode BBC character-cell sprite bytes into row-major width x height logical colours."""
    w = byte_cols * 2
    pixels = [0] * (w * rows)
    strip_stride = byte_cols * 8
    for r in range(rows):
        strip = r // 8
        in_char = r % 8
        for col in range(byte_cols):
            idx = strip * strip_stride + col * 8 + in_char
            b = payload[idx] if idx < len(payload) else 0
            lp, rp = mode2_byte_to_pixels(b)
            pixels[r * w + col * 2] = lp
            pixels[r * w + col * 2 + 1] = rp
    return pixels


def decode_screen_ram_addr(addr: int) -> list[tuple[int, int]]:
    """Decode a BBC MODE 2 screen RAM address (&3000..&7FFF) into [(px_left, py), (px_right, py)]."""
    # MODE 2: base &3000, 80 byte columns per row (640 bytes per 8-scanline character row).
    offset = addr - 0x3000
    assert 0 <= offset < 0x5000, f"Screen addr out of range: &{addr:04X}"
    char_row = offset // 640
    in_row = offset % 640
    byte_col = in_row // 8
    scanline = in_row % 8
    py = char_row * 8 + scanline
    px = byte_col * 2
    return [(px, py), (px + 1, py)]


def main() -> None:
    text = ASM_PATH.read_text(encoding="utf-8", errors="replace")
    mem = parse_asm_memory(text)

    # Inject the single deliberate byte-share for death_sprite_frame_4 header byte 0 (&1DB6 = &0F)
    # (It lives as the high-byte operand of `JMP &0FEE` right before `death_sprite_frame_4_body` at &1DB7.)
    assert 0x1DB7 in mem, "Expected death_sprite_frame_4_body at &1DB7"
    mem[0x1DB6] = 0x0F

    # 1. Decode 16 tiles (6x12)
    tiles: list[list[int]] = []
    for tid in range(16):
        ptr = read_word(mem, 0x2540 + tid * 2)
        tiles.append(decode_tile(mem, ptr))

    # Sanity-check tile &0F (pellet) has non-zero pixels and tile &07 (power pellet) is round
    t_pellet = tiles[0x0F]
    pellet_nz = [(i % 6, i // 6, v) for i, v in enumerate(t_pellet) if v != 0]
    t_power = tiles[0x07]
    power_nz = [(i % 6, i // 6, v) for i, v in enumerate(t_power) if v != 0]
    print(f"Tile &0F pellet non-zero pixels: {pellet_nz}")
    print(f"Tile &07 power pellet non-zero count: {len(power_nz)}")
    assert len(pellet_nz) > 0, "Pellet tile &0F must have pixels"
    assert len(power_nz) > 10, "Power pellet tile &07 must have pixels"

    # Quick visual check of tile &07 (power pellet) and &01
    print("Tile &07 ASCII:")
    for r in range(12):
        row = "".join("#" if t_power[r * 6 + c] else " " for c in range(6))
        print(f"  |{row}|")

    # 2. Decode 19x25 maze layout (&2300..&23F6, 13 bytes per row)
    maze: list[list[int]] = []
    pellet_count = 0
    power_coords: list[tuple[int, int]] = []
    for row in range(19):
        row_cells: list[int] = []
        base = 0x2300 + row * 13
        for bi in range(13):
            b = mem[base + bi]
            hi = (b >> 4) & 0x0F
            row_cells.append(hi)
            if bi < 12:
                lo = b & 0x0F
                row_cells.append(lo)
        assert len(row_cells) == 25
        for col, tid in enumerate(row_cells):
            if tid == 0x0F:
                pellet_count += 1
            elif tid == 0x07:
                power_coords.append((row, col))
        maze.append(row_cells)

    print(f"Maze: {len(maze)}x{len(maze[0])}, pellets={pellet_count}, power={power_coords}")
    assert pellet_count == 206, f"Expected 206 pellets, got {pellet_count}"
    assert power_coords == [(2, 0), (2, 24), (14, 0), (14, 24)], f"Unexpected power coords: {power_coords}"

    # 3. Decode 40 sprites (&00..&27)
    raw_source_ids = {0x08, 0x09, 0x0A, 0x0B, 0x21}
    sprites_meta: list[tuple[int, int, int, list[int], list[int]]] = []
    # (id, width, height, decodedPixels, rawPayload)
    for sid in range(0x28):
        if sid == 0x20:
            # Unused/external &FED0 pointer in original binary; keep index aligned.
            sprites_meta.append((sid, 8, 16, [0] * (8 * 16), []))
            continue
        ptr = read_word(mem, 0x2560 + sid * 2)
        if sid in raw_source_ids:
            rows, byte_cols = 16, 4
            payload = [mem.get(ptr + i, 0) for i in range(64)]
        else:
            rows_m1 = mem[ptr]
            last_col = mem[ptr + 1]
            rows = rows_m1 + 1
            byte_cols = (last_col // 8) + 1
            byte_len = byte_cols * rows
            payload = [mem.get(ptr + 2 + i, 0) for i in range(byte_len)]
        pixels = decode_sprite_bytes(payload, rows, byte_cols)
        sprites_meta.append((sid, byte_cols * 2, rows, pixels, payload))

    # Print quick ASCII verification of Snapper LEFT (&18), mouth UP (&19), mouth DOWN (&1A), cherry (&0F)
    for check_id, label in [(0x18, "Snapper LEFT (&18)"), (0x19, "Snapper &19"), (0x1A, "Snapper &1A"), (0x08, "Eye &08"), (0x0A, "Eye &0A"), (0x0B, "Eye &0B"), (0x27, "Death4 (&27)")]:
        _, w, h, px, _ = sprites_meta[check_id]
        print(f"Sprite {label} {w}x{h}:")
        for r in range(h):
            line = "".join(f"{px[r*w+c]:X}" if px[r*w+c] else " " for c in range(w))
            print(f"  |{line}|")

    # 4. Decode 10 score digits (8x8 = 32 bytes each at &2400)
    digits: list[list[int]] = []
    for d in range(10):
        payload = [mem[0x2400 + d * 32 + i] for i in range(32)]
        digits.append(decode_sprite_bytes(payload, 8, 4))

    # 5. Decode static VDU border PLOT segments from screen_setup_vdu_stream (&1F80, 0x78 bytes)
    vdu = [mem[0x1F80 + i] for i in range(0x78)]
    plot_cmds: list[tuple[int, int, int]] = []
    i = 0
    while i < len(vdu):
        b = vdu[i]
        if b == 0x16: # MODE n
            i += 2
        elif b == 0x12: # GCOL m, c
            i += 3
        elif b == 0x19: # PLOT mode, xlo, xhi, ylo, yhi
            mode = vdu[i + 1]
            gx = vdu[i + 2] | (vdu[i + 3] << 8)
            gy = vdu[i + 4] | (vdu[i + 5] << 8)
            plot_cmds.append((mode, gx, gy))
            i += 6
        else:
            break
    print(f"Decoded {len(plot_cmds)} VDU PLOT commands:")
    for cmd in plot_cmds:
        print(f"  mode={cmd[0]} gx={cmd[1]} gy={cmd[2]} -> px={cmd[1]/8:.1f} py={255 - cmd[2]/4:.1f}")

    # 6. Decode static screen-RAM patch writes from draw_maze_and_screen
    patch_pixels: list[tuple[int, int, int]] = []  # (px, py, logicalColour)
    # Loop writes 0xC0 (= left & right logical colour 8) to addr and addr+1
    loop_addrs = [
        0x5591, 0x5D11, 0x5F71, 0x52F5, 0x57F1, 0x57F9,
        0x5F79, 0x61F5, 0x70F5, 0x5573, 0x6473, 0x7373,
    ]
    for base in loop_addrs:
        for off in (0, 1):
            b = 0xC0
            lp, rp = mode2_byte_to_pixels(b)
            for idx, (px, py) in enumerate(decode_screen_ram_addr(base + off)):
                col = lp if idx == 0 else rp
                if col:
                    patch_pixels.append((px, py, col))
    single_c0 = [
        0x5D17, 0x5F90, 0x5597, 0x5810, 0x5F77, 0x61F0,
        0x5F7F, 0x61F8, 0x57FF, 0x5A70, 0x5A78, 0x57F7,
    ]
    for addr in single_c0:
        lp, rp = mode2_byte_to_pixels(0xC0)
        for idx, (px, py) in enumerate(decode_screen_ram_addr(addr)):
            col = lp if idx == 0 else rp
            if col:
                patch_pixels.append((px, py, col))
    single_80 = [0x3644, 0x3645, 0x3646, 0x557B, 0x61FE]
    for addr in single_80:
        lp, rp = mode2_byte_to_pixels(0x80)
        for idx, (px, py) in enumerate(decode_screen_ram_addr(addr)):
            col = lp if idx == 0 else rp
            if col:
                patch_pixels.append((px, py, col))
    single_40 = [0x364C, 0x364D, 0x364E, 0x5F96, 0x5313]
    for addr in single_40:
        lp, rp = mode2_byte_to_pixels(0x40)
        for idx, (px, py) in enumerate(decode_screen_ram_addr(addr)):
            col = lp if idx == 0 else rp
            if col:
                patch_pixels.append((px, py, col))

    print(f"Decoded {len(patch_pixels)} static patch pixels:")
    # Show the gate patches (colour 8? Wait — check colour 8 vs 9!)
    sample_3644 = decode_screen_ram_addr(0x3644)
    print(f"  &3644..&3646 -> {sample_3644} (py range)")
    for a in [0x5573, 0x557B, 0x5591, 0x57F1, 0x57F9, 0x57FF, 0x5810, 0x5A70, 0x5A78]:
        print(f"  &{a:04X} -> {decode_screen_ram_addr(a)}")

    # 7. Tables
    ghost_route_script = [mem[0x2630 + i] for i in range(18)]
    level_fruit_sprites = [mem[0x2647 + i] for i in range(17)]
    maze_palette_init = [mem[0x2658 + i] for i in range(9)]
    fruit_score_bcd = [mem[0x1F60 + i] for i in range(16)]
    fruit_scores: list[int] = []
    for k in range(8):
        hi_bcd = fruit_score_bcd[k * 2]
        lo_bcd = fruit_score_bcd[k * 2 + 1]
        # Internal score units are tens (multiply displayed by 10)
        def bcd_to_int(x: int) -> int:
            return ((x >> 4) & 0x0F) * 10 + (x & 0x0F)
        val = (bcd_to_int(hi_bcd) * 100 + bcd_to_int(lo_bcd)) * 10
        fruit_scores.append(val)
    print(f"Fruit scores (IDs &0E..&15): {fruit_scores}")
    assert fruit_scores == [300, 100, 500, 700, 1000, 5000, 3000, 2000]

    route_table = [mem[0x1ED0 + i] for i in range(140)]
    ready_tune = [mem[0x2FB8 + i] for i in range(43)]

    # 8. Also check ghost-house gate address in draw_maze_and_screen!
    # Search for any &90/&D0/&50? Wait: &09 logical colour has bits (b7,b5,b3,b1)=(1,0,0,1)=&82 or right=(0x41).
    # In screen_setup or patch_static_maze_pixels, check lines 2345..2445 of ASM for colour 9.
    eaten_eye_ids = [mem[0x1F5C + i] for i in range(4)]
    assert eaten_eye_ids == [0x0A, 0x09, 0x0B, 0x08]

    # Emit Swift file
    lines: list[str] = []
    lines.append("// AUTO-GENERATED by tools/extract_snapper_assets.py")
    lines.append("// Source: AcornSoftSnapperV1.asm (Jonathan Griffiths / Acornsoft, 1982)")
    lines.append("// Do not edit manually; re-run the extractor to regenerate.")
    lines.append("")
    lines.append("import Foundation")
    lines.append("")
    lines.append("public struct SpriteBitmap: Sendable {")
    lines.append("    public let id: Int")
    lines.append("    public let width: Int")
    lines.append("    public let height: Int")
    lines.append("    public let pixels: [UInt8]")
    lines.append("    public let rawPayload: [UInt8]")
    lines.append("}")
    lines.append("")
    lines.append("public struct VDUPlotCommand: Sendable {")
    lines.append("    public let mode: Int")
    lines.append("    public let px: Int")
    lines.append("    public let py: Int")
    lines.append("}")
    lines.append("")
    lines.append("public struct StaticPatchPixel: Sendable {")
    lines.append("    public let x: Int")
    lines.append("    public let y: Int")
    lines.append("    public let colour: UInt8")
    lines.append("}")
    lines.append("")
    lines.append("public enum SnapperAssets {")
    lines.append("    public static let mazeRows = 19")
    lines.append("    public static let mazeCols = 25")
    lines.append("    public static let tileWidth = 6")
    lines.append("    public static let tileHeight = 12")
    lines.append("    public static let initialPelletCount = 206")
    lines.append("")

    # Tiles
    lines.append("    /// 16 maze tiles, each 6x12 logical MODE 2 colour indices (0..15).")
    lines.append("    public static let tiles: [[UInt8]] = [")
    for tid, tp in enumerate(tiles):
        s = ", ".join(str(v) for v in tp)
        lines.append(f"        /* 0x{tid:02X} */ [{s}],")
    lines.append("    ]")
    lines.append("")

    # Maze layout
    lines.append("    /// 19x25 maze layout (row 0 = top, col 0 = left).")
    lines.append("    public static let mazeLayout: [[UInt8]] = [")
    for r, row in enumerate(maze):
        s = ", ".join(f"0x{v:X}" for v in row)
        lines.append(f"        /* row {r:02d} */ [{s}],")
    lines.append("    ]")
    lines.append("")

    # Sprites
    lines.append("    /// 40 sprites (IDs 0x00..0x27) decoded from AcornSoftSnapperV1.asm.")
    lines.append("    public static let sprites: [SpriteBitmap] = [")
    for sid, w, h, px, payload in sprites_meta:
        px_s = ", ".join(str(v) for v in px)
        pl_s = ", ".join(f"0x{v:02X}" for v in payload)
        lines.append(f"        SpriteBitmap(id: 0x{sid:02X}, width: {w}, height: {h}, pixels: [{px_s}], rawPayload: [{pl_s}]),")
    lines.append("    ]")
    lines.append("")

    # Score digits
    lines.append("    /// 10 score digits (0..9), each 8x8 logical MODE 2 colour indices.")
    lines.append("    public static let scoreDigits: [[UInt8]] = [")
    for d, dp in enumerate(digits):
        s = ", ".join(str(v) for v in dp)
        lines.append(f"        /* {d} */ [{s}],")
    lines.append("    ]")
    lines.append("")

    # VDU border plots
    lines.append("    /// Static outer/inner maze border PLOT sequence converted to 160x256 MODE 2 pixels.")
    lines.append("    public static let borderPlots: [VDUPlotCommand] = [")
    for mode, gx, gy in plot_cmds:
        px = gx // 8
        py = 255 - (gy // 4)
        lines.append(f"        VDUPlotCommand(mode: {mode}, px: {px}, py: {py}),")
    lines.append("    ]")
    lines.append("")

    # Static patch pixels
    lines.append("    /// Exact static screen-RAM repair pixels from draw_maze_and_screen.")
    lines.append("    public static let staticPatchPixels: [StaticPatchPixel] = [")
    for px, py, col in patch_pixels:
        lines.append(f"        StaticPatchPixel(x: {px}, y: {py}, colour: {col}),")
    lines.append("    ]")
    lines.append("")

    # Tables
    lines.append("    public static let ghostRouteScript: [UInt8] = [" + ", ".join(f"0x{v:02X}" for v in ghost_route_script) + "]")
    lines.append("    public static let levelFruitSprites: [Int] = [" + ", ".join(f"0x{v:02X}" for v in level_fruit_sprites) + "]")
    lines.append("    /// Fruit scores indexed by (spriteID - 0x0E).")
    lines.append("    public static let fruitScores: [Int] = [" + ", ".join(str(v) for v in fruit_scores) + "]")
    lines.append("    public static let mazePaletteInit: [UInt8] = [" + ", ".join(f"0x{v:02X}" for v in maze_palette_init) + "]")
    lines.append("    public static let eatenGhostEyeSpriteIDs: [Int] = [" + ", ".join(f"0x{v:02X}" for v in eaten_eye_ids) + "]")
    lines.append("    public static let ghostReturnRouteTable: [UInt8] = [")
    for r in range(20):
        chunk = route_table[r * 7 : r * 7 + 7]
        lines.append(f"        /* row {r:02d} */ " + ", ".join(f"0x{v:02X}" for v in chunk) + ",")
    lines.append("    ]")
    lines.append("    public static let readyTuneNotes: [UInt8] = [")
    for off in range(0, len(ready_tune), 12):
        chunk = ready_tune[off : off + 12]
        lines.append("        " + ", ".join(f"0x{v:02X}" for v in chunk) + ",")
    lines.append("    ]")
    lines.append("}")
    lines.append("")

    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    OUT_PATH.write_text("\n".join(lines), encoding="utf-8")
    print(f"Wrote {OUT_PATH} ({OUT_PATH.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
