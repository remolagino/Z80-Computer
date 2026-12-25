#!/usr/bin/env python3
"""
gen_smb2_music.py - Convert Super Mario Bros. 2 Overworld MIDI into a compact
50 Hz Yamaha YM3812 (OPL2) 3-channel + swing-drum event stream for Z80.

Stream opcodes (processed at 50 Hz by smb2_music.asm):
  0x00           : Loop back to SMB2_SONG_LOOP
  0x01..0x3F (N) : Wait N frames (1..63 @ 50 Hz) before next event
  0x40..0x42     : Note OFF on OPL2 channel 0..2
  0x80..0x82, NN : Note ON on OPL2 channel 0..2 with NN = (block << 4) | note_idx (0..11)
  0xC1..0xC3     : Swing drum hit on OPL2 channel 3 (1=kick, 2=snare, 3=brush hat)
"""

import os
import struct

MIDI_PATH = r"C:\Users\remol\.gemini\antigravity\brain\54100999-c4bb-48d7-831d-4297b3081550\scratch\smb2_overworld.mid"
INC_OUT = os.path.join(os.path.dirname(__file__), "..", "asm", "video", "smb2", "smb2_song.inc")

# Tempo: 180 BPM -> 1 beat = 1024 MIDI ticks = 1/3 sec = 16.6667 frames @ 50 Hz
TICKS_PER_BEAT = 1024.0
FRAMES_PER_BEAT = 50.0 * (60.0 / 180.0)  # 16.66667 frames/beat
LOOP_START_BEAT = 8
LOOP_END_BEAT = 136  # Full 32-bar A+B+Bridge loop (exact seamless repeat!)


def midi_to_opl2_byte(midi_note):
    """Convert MIDI note number to OPL2 (block << 4) | note_idx (C=0..B=11).
    MIDI 60 = C4 -> OPL2 block 4, note 0 (0x40).
    Clamp safely into OPL2 blocks 1..6 (MIDI 24..95).
    """
    n = max(24, min(95, midi_note))
    octave = (n // 12) - 1  # C4 (60) -> 4, C2 (36) -> 2, C5 (72) -> 5
    block = max(1, min(6, octave))
    semi = n % 12
    return (block << 4) | semi


def parse_midi_notes(path):
    data = open(path, "rb").read()
    assert data[:4] == b"MThd"
    _, ntrks, div = struct.unpack(">HHH", data[8:14])
    pos = 14
    notes = []  # list of (start_tick, end_tick, midi_key)

    for ti in range(ntrks):
        assert data[pos:pos + 4] == b"MTrk"
        tlen = struct.unpack(">I", data[pos + 4:pos + 8])[0]
        p, end = pos + 8, pos + 8 + tlen
        tick = 0
        running = 0
        active = {}
        while p < end:
            d = 0
            while True:
                b = data[p]; p += 1
                d = (d << 7) | (b & 0x7F)
                if not (b & 0x80):
                    break
            tick += d
            st = data[p]
            if st & 0x80:
                p += 1
                if st < 0xF0:
                    running = st
            else:
                st = running
            if st == 0xFF:
                p += 1
                ml = 0
                while True:
                    b = data[p]; p += 1
                    ml = (ml << 7) | (b & 0x7F)
                    if not (b & 0x80):
                        break
                p += ml
            elif st in (0xF0, 0xF7):
                ml = 0
                while True:
                    b = data[p]; p += 1
                    ml = (ml << 7) | (b & 0x7F)
                    if not (b & 0x80):
                        break
                p += ml
            else:
                hi = st & 0xF0
                if hi in (0xC0, 0xD0):
                    p += 1
                else:
                    k, v = data[p], data[p + 1]; p += 2
                    if hi == 0x90 and v > 0:
                        if k in active:
                            notes.append((active.pop(k), tick, k))
                        active[k] = tick
                    elif hi == 0x80 or (hi == 0x90 and v == 0):
                        if k in active:
                            notes.append((active.pop(k), tick, k))
        pos = end
    notes.sort()
    return notes


def build_frame_events(notes, start_beat, end_beat, add_drums=True):
    """Map MIDI notes in [start_beat, end_beat) onto 3 OPL2 melodic channels + swing drums."""
    start_f = int(round(start_beat * FRAMES_PER_BEAT))
    end_f = int(round(end_beat * FRAMES_PER_BEAT))
    total_f = end_f - start_f

    # Group note-ons and note-offs by frame relative to start_f
    ons = [[] for _ in range(total_f)]
    offs = [[] for _ in range(total_f)]
    for st_t, en_t, key in notes:
        sf = int(round((st_t / TICKS_PER_BEAT) * FRAMES_PER_BEAT)) - start_f
        ef = int(round((en_t / TICKS_PER_BEAT) * FRAMES_PER_BEAT)) - start_f
        if 0 <= sf < total_f:
            ef = max(sf + 1, min(total_f - 1, ef))
            ons[sf].append((key, ef))

    # Channel state: ch 0 = Lead (highest), ch 1 = Harmony (mid), ch 2 = Bass (lowest)
    ch_end = [-1, -1, -1]
    stream = bytearray()
    wait_acc = 0

    def flush_wait():
        nonlocal wait_acc
        while wait_acc > 0:
            chunk = min(63, wait_acc)
            stream.append(chunk)
            wait_acc -= chunk

    # Precompute light jazz swing drums (on beats 0,1,2,3 + swung off-beat at 2/3 of beats 1 & 3)
    drum_frames = {}
    if add_drums:
        for b in range(start_beat, end_beat):
            f_beat = int(round(b * FRAMES_PER_BEAT)) - start_f
            bar_beat = (b - LOOP_START_BEAT) % 4
            if 0 <= f_beat < total_f:
                if bar_beat == 0 or bar_beat == 2:
                    drum_frames[f_beat] = 1  # Soft kick
                else:
                    drum_frames[f_beat] = 2  # Crisp snare/brush
            # Swung hi-hat on 2/3 of beats 1 and 3
            if bar_beat in (1, 3):
                f_sw = int(round((b + 0.667) * FRAMES_PER_BEAT)) - start_f
                if 0 <= f_sw < total_f and f_sw not in drum_frames:
                    drum_frames[f_sw] = 3  # Light swing hi-hat

    for f in range(total_f):
        frame_cmds = []

        # 1. Process Note OFFs expiring at this frame (only if no new note on same ch)
        new_notes = sorted(ons[f], key=lambda x: x[0])  # ascending pitch
        assign = {}  # ch -> (key, ef)

        if len(new_notes) == 1:
            k, ef = new_notes[0]
            if k < 58:
                assign[2] = (k, ef)       # Bass
            else:
                assign[0] = (k, ef)       # Lead
        elif len(new_notes) == 2:
            (k0, ef0), (k1, ef1) = new_notes
            if k0 < 58 and k1 >= 58:
                assign[2] = (k0, ef0)     # Bass
                assign[0] = (k1, ef1)     # Lead
            elif k1 < 58:
                assign[2] = (k0, ef0)
                assign[1] = (k1, ef1)
            else:
                assign[1] = (k0, ef0)     # Harmony
                assign[0] = (k1, ef1)     # Lead
        elif len(new_notes) >= 3:
            assign[2] = new_notes[0]      # Lowest -> Bass
            assign[0] = new_notes[-1]     # Highest -> Lead
            assign[1] = new_notes[-2]     # Second highest -> Harmony

        # Emit Note OFFs for expiring channels not immediately re-triggered
        for ch in range(3):
            if ch_end[ch] == f and ch not in assign:
                frame_cmds.append(0x40 | ch)
                ch_end[ch] = -1

        # Emit Note ONs
        for ch, (k, ef) in sorted(assign.items()):
            # Transpose down 1 octave for super-high lead (MIDI >= 84) if needed; OPL2 block 6 handles up to B6!
            # Actually MIDI 60=C4 -> block 4, MIDI 84=C6 -> block 6 (sounds great on OPL2!)
            opl_b = midi_to_opl2_byte(k)
            frame_cmds.append(0x80 | ch)
            frame_cmds.append(opl_b)
            ch_end[ch] = ef

        # Emit light swing drum hit
        if f in drum_frames:
            frame_cmds.append(0xC0 | drum_frames[f])

        if frame_cmds:
            flush_wait()
            stream.extend(frame_cmds)
        wait_acc += 1

    flush_wait()
    return stream


def format_db(label, data, cols=16):
    lines = [f"{label}:"]
    for i in range(0, len(data), cols):
        chunk = data[i:i + cols]
        lines.append("    DB " + ", ".join(f"0x{b:02X}" for b in chunk))
    return "\n".join(lines)


def main():
    notes = parse_midi_notes(MIDI_PATH)
    intro_stream = build_frame_events(notes, 0, LOOP_START_BEAT, add_drums=False)
    loop_stream = build_frame_events(notes, LOOP_START_BEAT, LOOP_END_BEAT, add_drums=True)
    loop_stream.append(0x00)  # Loop back to SMB2_SONG_LOOP

    os.makedirs(os.path.dirname(INC_OUT), exist_ok=True)
    with open(INC_OUT, "w", encoding="ascii") as f:
        f.write("; ==============================================================================\n")
        f.write("; smb2_song.inc - Auto-generated SMB2 Overworld 50 Hz YM3812 OPL2 Stream\n")
        f.write(f"; Intro: {len(intro_stream)} B (beats 0..7) | Loop: {len(loop_stream)} B (beats 8..135, 42.7s)\n")
        f.write("; ==============================================================================\n\n")
        f.write(format_db("SMB2_SONG_INTRO", intro_stream) + "\n\n")
        f.write(format_db("SMB2_SONG_LOOP", loop_stream) + "\n")

    print(f"Generated {INC_OUT}")
    print(f"  Intro: {len(intro_stream)} bytes")
    print(f"  Loop : {len(loop_stream)} bytes")
    print(f"  Total: {len(intro_stream) + len(loop_stream)} bytes")


if __name__ == "__main__":
    main()
