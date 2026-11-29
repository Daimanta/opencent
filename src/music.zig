//! Music: port of the AdLib driver (CENT/ADLIB.LZW) + a small OPL2 synthesiser.
//! The driver is ticked from the audio callback at TICK_HZ, like the original timer interrupt
//! (root 0x0000) which called the driver's tick every interrupt.
//! The synthesiser uses its own sine and exp2 and a fixed operation order (Zig does not fuse
//! multiply-adds), so every build and platform produces the same samples.

const std = @import("std");
const E = @import("engine.zig");
const T = @import("types.zig");
const sys = @import("sys.zig");
const data = @import("data.zig");

// ===================================================================== OPL2
// register bases: + operator offset (0x20-0x95, 0xE0) or + channel (0xA0-0xC8)
const OPL_TEST = 0x01; // bit 5: waveform select enable
const OPL_TIMER_CTRL = 0x04;
const OPL_AM_VIB = 0x20; // tremolo, vibrato, sustain, KSR, multiplier
const OPL_LEVEL = 0x40; // key scale level, total level
const OPL_ATT_DEC = 0x60;
const OPL_SUS_REL = 0x80;
const OPL_FNUM_LO = 0xA0;
const OPL_KEYON_BLOCK = 0xB0; // key on (bit 5), block, F-number bits 8-9
const OPL_DEPTH_RHYTHM = 0xBD;
const OPL_FEEDBACK = 0xC0; // feedback, connection
const OPL_WAVEFORM = 0xE0;
const OPL_KEY_ON = 0x20;
const N_VOICES = 9;
const N_OPERATORS = 18;
const OPL_CLOCK_HZ = 49716.0; // sample rate of the real chip
const ENV_SILENT = 96.0; // dB of attenuation = silent
const LOG2_10 = 3.32192809488736234787;
const LN_2 = 0.69314718055994530942;
const PI = 3.14159265358979323846;

/// Envelope stages of an operator.
const OFF = 0;
const ATTACK = 1;
const DECAY = 2;
const SUSTAIN = 3;
const RELEASE = 4;

const Op = struct { phase: f64 = 0, env: f64 = 0, out1: f64 = 0, out2: f64 = 0, stage: i32 = OFF };

var RATE: f64 = 44100.0;
var R: [256]u8 = @splat(0);
var op: [N_OPERATORS]Op = @splat(.{});
var keyon: [N_VOICES]i32 = @splat(0);
const MOD_SLOT = [N_VOICES]u8{ 0, 1, 2, 6, 7, 8, 12, 13, 14 };
const OFF_OF = [N_OPERATORS]u8{ 0, 1, 2, 3, 4, 5, 8, 9, 10, 11, 12, 13, 16, 17, 18, 19, 20, 21 };
const MULT = [16]f64{ 0.5, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 10, 12, 12, 15, 15 };
const KSLROM = [16]f64{ 0, 24, 32, 37, 40, 43, 45, 47, 48, 50, 51, 52, 53, 54, 55, 56 };
const KSLS = [4]f64{ 0, 0.5, 0.25, 1.0 };
var t_trem: f64 = 0;
var t_vib: f64 = 0;

// The synthesiser's own sin and exp2, from plain arithmetic, so every build produces the same
// samples (C libraries round these differently in the last bit).

/// sin(2 pi t): reduced to a quarter wave, then a Taylor series up to x^15 (error < 1e-11).
fn sinTurns(turns: f64) f64 {
    var t = turns - @floor(turns); // [0, 1)
    var sign: f64 = 1.0;
    if (t >= 0.5) { // [0, 0.5)
        t -= 0.5;
        sign = -1.0;
    }
    if (t > 0.25) t = 0.5 - t; // [0, 0.25]
    const x = 2.0 * PI * t;
    const x2 = x * x;
    var p = 1.0 - x2 / 210.0;
    for ([_]f64{ 156.0, 110.0, 72.0, 42.0, 20.0, 6.0 }) |d| p = 1.0 - x2 / d * p;
    return sign * x * p;
}

/// 2^x: 2^floor(x) exactly, times e^(f ln 2) for the fraction f by a Taylor series up to y^13.
fn exp2Of(x: f64) f64 {
    const n = @floor(x);
    const y = (x - n) * LN_2;
    var p = 1.0 + y / 13.0;
    var k: i32 = 12;
    while (k >= 1) : (k -= 1) p = 1.0 + y / @as(f64, @floatFromInt(k)) * p;
    return std.math.ldexp(p, @intFromFloat(n));
}

/// 2^n for an integer n (exact).
fn pow2(n: i32) f64 {
    return std.math.ldexp(@as(f64, 1.0), n);
}

/// Envelope time in seconds for an OPL attack/decay/release rate (OPL2 rate tables).
fn rateTime(r4: i32, attack: bool) f64 {
    if (r4 < 4) return 1e9;
    if (r4 >= 60) return if (attack) 0.0 else 0.0024;
    const base: f64 = if (attack) 2.826 else 39.28;
    return base / pow2(@divTrunc(r4, 4) - 1) * 4.0 / (4.0 + @as(f64, @floatFromInt(r4 & 3)));
}

/// Starts or releases both operators of an OPL channel (key on / key off).
fn oplKey(ch: usize, on: bool) void {
    for (0..2) |k| {
        const o = &op[MOD_SLOT[ch] + 3 * k];
        if (on and o.stage == OFF) {
            o.stage = ATTACK;
            o.phase = 0;
        } else if (on and o.stage == RELEASE) {
            o.stage = ATTACK;
        } else if (!on and o.stage != OFF and o.stage != RELEASE) {
            o.stage = RELEASE;
        }
    }
}

/// Writes an OPL2 register; key-on bit changes start or release the channel.
fn oplWrite(reg: i32, val: i32) void {
    R[@intCast(reg & 255)] = @truncate(@as(u32, @bitCast(val)));
    if (reg >= OPL_KEYON_BLOCK and reg < OPL_KEYON_BLOCK + N_VOICES) {
        const ch: usize = @intCast(reg - OPL_KEYON_BLOCK);
        const on = (val >> 5) & 1;
        if (on != keyon[ch]) oplKey(ch, on != 0);
        keyon[ch] = on;
    }
}

/// int -> f64
inline fn f(v: anytype) f64 {
    return @floatFromInt(v);
}

/// Synthesises one sample of all nine OPL2 channels (FM, envelopes, tremolo, vibrato).
fn oplSample() f64 {
    t_trem += 3.7 / RATE;
    t_vib += 6.1 / RATE;
    const trem = (1.0 + sinTurns(t_trem)) * 0.5 * @as(f64, if (R[OPL_DEPTH_RHYTHM] & 0x80 != 0) 4.8 else 1.0);
    const cents: f64 = if (R[OPL_DEPTH_RHYTHM] & 0x40 != 0) 14.0 else 7.0;
    const vib = exp2Of(cents / 1200.0 * sinTurns(t_vib));
    var sum: f64 = 0;
    for (0..N_VOICES) |ch| {
        const fnum_: i32 = @as(i32, R[OPL_FNUM_LO + ch]) | (@as(i32, R[OPL_KEYON_BLOCK + ch] & 3) << 8);
        const blk: i32 = (R[OPL_KEYON_BLOCK + ch] >> 2) & 7;
        const fb: i32 = (R[OPL_FEEDBACK + ch] >> 1) & 7;
        const add = R[OPL_FEEDBACK + ch] & 1 != 0;
        var o = [2]f64{ 0, 0 };
        for (0..2) |k| {
            const s = MOD_SLOT[ch] + 3 * k;
            const off = OFF_OF[s];
            const p = &op[s];
            const r20: i32 = R[OPL_AM_VIB + off];
            const r40: i32 = R[OPL_LEVEL + off];
            const r60: i32 = R[OPL_ATT_DEC + off];
            const r80: i32 = R[OPL_SUS_REL + off];
            const rof = (blk * 2 + ((fnum_ >> 9) & 1)) >> @intCast(if (r20 & 0x10 != 0) @as(i32, 0) else 2);
            const sl: f64 = if ((r80 >> 4) == 15) 93.0 else f(r80 >> 4) * 3.0;
            switch (p.stage) {
                ATTACK => {
                    const tm = if (r60 >> 4 != 0) rateTime((r60 >> 4) * 4 + rof, true) else 1e9;
                    if (tm <= 0) {
                        p.env = 0;
                        p.stage = DECAY;
                    } else {
                        p.env -= (p.env + 4.0) * (6.0 / (tm * RATE));
                        if (p.env <= 0) {
                            p.env = 0;
                            p.stage = DECAY;
                        }
                    }
                },
                DECAY => {
                    const tm = if (r60 & 15 != 0) rateTime((r60 & 15) * 4 + rof, false) else 1e9;
                    p.env += ENV_SILENT / (tm * RATE);
                    if (p.env >= sl) {
                        p.env = sl;
                        p.stage = if (r20 & 0x20 != 0) SUSTAIN else RELEASE;
                    }
                },
                SUSTAIN => {},
                RELEASE => {
                    const tm = if (r80 & 15 != 0) rateTime((r80 & 15) * 4 + rof, false) else 1e9;
                    p.env += ENV_SILENT / (tm * RATE);
                    if (p.env >= ENV_SILENT) {
                        p.env = ENV_SILENT;
                        p.stage = OFF;
                    }
                },
                else => p.env = ENV_SILENT,
            }
            var ksl = KSLROM[@intCast(fnum_ >> 6)] - 8.0 * f(7 - blk);
            if (ksl < 0) ksl = 0;
            var att = p.env + f(r40 & 63) * 0.75 + ksl * 0.75 * KSLS[@intCast(r40 >> 6)] + (if (r20 & 0x80 != 0) trem else 0);
            if (att > ENV_SILENT) att = ENV_SILENT;
            const amp = exp2Of(-att / 20.0 * LOG2_10); // 10^(-att/20)
            var freq = f(fnum_) * pow2(blk) * OPL_CLOCK_HZ / 1048576.0 * MULT[@intCast(r20 & 15)]; // 2^20
            if (r20 & 0x40 != 0) freq *= vib;
            p.phase += freq / RATE;
            p.phase -= @floor(p.phase);
            var ph = p.phase;
            if (k == 0) {
                if (fb != 0) ph += (p.out1 + p.out2) * 4095.0 / pow2(9 - fb) / 1024.0;
            } else if (!add) ph += o[0] * 4.0;
            ph -= @floor(ph);
            var sv = sinTurns(ph);
            const wf = if (R[OPL_TEST] & 0x20 != 0) R[OPL_WAVEFORM + off] & 3 else 0;
            if (wf == 1 and sv < 0) {
                sv = 0;
            } else if (wf == 2) {
                sv = @abs(sv);
            } else if (wf == 3) {
                sv = if (@rem(ph, 0.5) < 0.25) @abs(sv) else 0;
            }
            o[k] = sv * amp;
            if (k == 0) {
                p.out2 = p.out1;
                p.out1 = o[0];
            }
        }
        sum += if (add) o[0] + o[1] else o[1];
    }
    return sum;
}

// ============================================================ AdLib driver
// ADLIB.LZW driver image: tables at these offsets
const DRV_FNUM = 0x14; // u16 F-number + block per note
const DRV_RESET_REGS = 0xD6; // 0x65 registers cleared on reset
const DRV_N_RESET = 0x65;
const DRV_LEVEL_REGS = 0x13B; // 0x12 level registers set to 0x3F (silent)
const DRV_N_LEVEL = 0x12;
const DRV_PROG_MAP = 0x14F; // u8 patch number per MIDI program
const DRV_PATCHES = 0x167; // u16 pointers to 12-byte patches
const DRV_MOD_OFF = 0x34A; // u8 modulator operator offset per voice
const DRV_CAR_OFF = 0x353; // u8 carrier operator offset per voice
const DRV_DRUM_NOTE = 0x380; // u8 MIDI note of the drum on each voice
const DRV_DRUM_PITCH = 0x389; // u8 note played for that drum
const DRV_DRUM_PATCH = 0x392; // u8 patch of the drum voices

// songs: u16 start, ..., u8 MIDI channel per voice at +0x22; MIDI-like events
const SONG_VOICE_CH = 0x22;
const SONG_END = 0xFC; // followed by SONG_LOOP to restart
const SONG_LOOP = 0x80;
const DRUM_CH = 9;
const MIDI_NOTE_OFF = 0x80;
const MIDI_NOTE_ON = 0x90;
const MIDI_PROGRAM = 0xC0;
const MIDI_PITCH_BEND = 0xE0;
const BEND_CENTRE = 0x2000;

var drv: ?[]u8 = null;
var song: ?[]u8 = null;
var playing = false;
var pos: i32 = 0;
var start_pos: i32 = 0;
var wait_t: i32 = 0;
var rtype: i32 = 0;
var rch: i32 = 0;
var f_other = false; // the running status is an event the driver skips
var f_two = false; // ... and it has two data bytes
var vch: [N_VOICES]i32 = @splat(0); // MIDI channel of each voice
var active: [N_VOICES]bool = @splat(false);
var note_: [N_VOICES]i32 = @splat(0);
var age: [N_VOICES]i32 = @splat(0);
var carbase: [N_VOICES]i32 = @splat(0);
var transp: [N_VOICES]i32 = @splat(0);
var a0: [N_VOICES]i32 = @splat(0); // last F-number low byte written per voice
var b0: [N_VOICES]i32 = @splat(0); // ... and key-on/block byte
var bendval: u32 = BEND_CENTRE;

/// A byte of the AdLib driver image, 0 past the end.
fn D8(a: i32) i32 {
    const i: usize = @intCast(a);
    return if (i < drv.?.len) drv.?[i] else 0;
}
/// A u16 of the driver image.
fn D16(a: i32) i32 {
    return D8(a) | D8(a + 1) << 8;
}
/// A byte of the song, SONG_END past the end.
fn S8(a: i32) i32 {
    const i: usize = @intCast(a);
    return if (song != null and i < song.?.len) song.?[i] else SONG_END;
}
/// F-number and block for a note, from the driver's table.
fn fnum(n: i32) i32 {
    return D16(DRV_FNUM + ((2 * n) & 0xFF));
}

/// Driver reset: silences the chip and clears its registers.
fn drvReset() void { // 0x929
    oplWrite(OPL_TEST, 0x20);
    oplWrite(OPL_TIMER_CTRL, 0xE0);
    var si: i32 = DRV_N_RESET - 1;
    while (si >= 0) : (si -= 1) oplWrite(D8(DRV_RESET_REGS + si), 0);
    si = DRV_N_LEVEL - 1;
    while (si >= 0) : (si -= 1) oplWrite(D8(DRV_LEVEL_REGS + si), 0x3F);
}

/// Loads the instrument for a MIDI program into an OPL voice.
fn setPatch(v: usize, prog: i32) void { // 0x7FB
    const vi: i32 = @intCast(v);
    const p = D16(DRV_PATCHES + 2 * D8(DRV_PROG_MAP + (prog & 0xFF)));
    const mo = D8(DRV_MOD_OFF + vi);
    const co = D8(DRV_CAR_OFF + vi);
    oplWrite(OPL_AM_VIB + mo, D8(p));
    oplWrite(OPL_LEVEL + mo, D8(p + 1));
    oplWrite(OPL_ATT_DEC + mo, D8(p + 2));
    oplWrite(OPL_SUS_REL + mo, D8(p + 3));
    oplWrite(OPL_AM_VIB + co, D8(p + 4));
    carbase[v] = D8(p + 5);
    oplWrite(OPL_LEVEL + co, D8(p + 5));
    oplWrite(OPL_ATT_DEC + co, D8(p + 6));
    oplWrite(OPL_SUS_REL + co, D8(p + 7));
    oplWrite(OPL_FEEDBACK + vi, D8(p + 8));
    transp[v] = D8(p + 9);
    oplWrite(OPL_WAVEFORM + mo, D8(p + 10));
    oplWrite(OPL_WAVEFORM + co, D8(p + 11));
}

/// Sets a voice's pitch and volume and keys it on or off.
fn play(v: usize, fnum_: i32, vel: i32, kon: i32) void { // 0x73F
    const vi: i32 = @intCast(v);
    if (kon != 0) oplWrite(OPL_LEVEL + D8(DRV_CAR_OFF + vi), (carbase[v] - (vel >> 2)) & 0xFF);
    oplWrite(OPL_FNUM_LO + vi, fnum_ & 0xFF);
    a0[v] = fnum_ & 0xFF;
    b0[v] = ((fnum_ >> 8) | kon) & 0xFF;
    oplWrite(OPL_KEYON_BLOCK + vi, b0[v]);
}

/// Song event: starts a note on a free voice of the channel (drums on their fixed voices).
fn noteOn(ch: i32) void {
    const n = S8(pos);
    const vel = S8(pos + 1);
    pos += 2;
    if (ch == DRUM_CH) {
        for (0..N_VOICES) |v| {
            if (vch[v] == DRUM_CH and n == D8(DRV_DRUM_NOTE + @as(i32, @intCast(v)))) {
                active[v] = true;
                note_[v] = n;
                play(v, fnum(D8(DRV_DRUM_PITCH + @as(i32, @intCast(v)))), vel, OPL_KEY_ON);
                return;
            }
        }
        return;
    }
    for (0..N_VOICES) |v| {
        if (vch[v] == ch and !active[v]) {
            active[v] = true;
            note_[v] = n;
            play(v, fnum((n + transp[v]) & 0xFF), vel, OPL_KEY_ON);
            return;
        }
    }
    // all busy: take the voice of this channel that has been playing longest
    var best: ?usize = null;
    var dx: i32 = 0;
    for (0..N_VOICES) |v| {
        if (vch[v] == ch and dx < age[v]) {
            dx = age[v];
            best = v;
        }
    }
    const b = best orelse return;
    play(b, 0, vel, 0);
    age[b] = 0;
    active[b] = true;
    note_[b] = n;
    play(b, fnum((n + transp[b]) & 0xFF), vel, OPL_KEY_ON);
}

/// Song event: releases the voice playing that note.
fn noteOff(ch: i32) void {
    const n = S8(pos);
    pos += 2;
    for (0..N_VOICES) |v| {
        if (vch[v] == ch and note_[v] == n) {
            active[v] = false;
            const nn = if (ch == DRUM_CH) D8(DRV_DRUM_PITCH + @as(i32, @intCast(v))) else note_[v];
            note_[v] = 0;
            age[v] = 0;
            play(v, fnum((nn + transp[v]) & 0xFF), 0, 0);
            return;
        }
    }
}

/// Reads a song delay; false means another event follows at once.
fn delayByte() bool {
    const al = S8(pos);
    pos += 1;
    if (al == 0) return false;
    wait_t = al - 1;
    return true;
}

/// One driver tick: runs the song events that are due, loops at the end of the song.
fn drvTick() void { // 0x4A9
    if (!playing) return;
    for (0..N_VOICES) |v| {
        if (active[v]) age[v] = (age[v] + 1) & 0xFFFF;
    }
    if (wait_t != 0) {
        wait_t -= 1;
        return;
    }
    var guard: i32 = 0;
    while (guard < 100000) : (guard += 1) {
        const al = S8(pos);
        pos += 1;
        if (al & 0x80 != 0) { // a status byte
            if (al == SONG_END) {
                const next = S8(pos);
                pos += 1;
                if (next == SONG_LOOP) {
                    pos = start_pos;
                    continue;
                }
                playing = false;
                return;
            }
            rch = al & 15;
            rtype = al & 0xF0;
        } else { // running status
            pos -= 1;
            if (f_other) {
                pos += 1 + @as(i32, @intFromBool(f_two));
                if (delayByte()) return;
                continue;
            }
        }
        if (rtype == MIDI_PITCH_BEND) {
            f_two = true;
            bendval = @intCast(S8(pos + 1) << 7 | S8(pos));
            pos += 2;
            for (0..N_VOICES) |v| {
                if (vch[v] == rch and active[v]) { // 0x7A3
                    const fv: u32 = @intCast(((b0[v] & 3) << 8) | a0[v]);
                    const nf: i32 = @intCast((fv * bendval) >> 13 & 0xFFFF);
                    const vi: i32 = @intCast(v);
                    oplWrite(OPL_FNUM_LO + vi, nf & 0xFF);
                    oplWrite(OPL_KEYON_BLOCK + vi, ((nf >> 8) | (b0[v] & 0xFC)) & 0xFF);
                }
            }
        } else {
            f_other = false;
            f_two = true;
            if (rtype == MIDI_PROGRAM) {
                f_two = false;
                const prog = S8(pos);
                pos += 1;
                for (0..N_VOICES) |v| {
                    if (rch != DRUM_CH and vch[v] == rch) setPatch(v, prog);
                }
            } else if (rtype == MIDI_NOTE_ON and S8(pos + 1) != 0) {
                noteOn(rch);
            } else if (rtype == MIDI_NOTE_ON or rtype == MIDI_NOTE_OFF) {
                noteOff(rch);
            } else {
                pos += 2;
                f_two = true;
                f_other = true;
            }
        }
        if (delayByte()) return;
    }
    playing = false;
}

// ============================================================= public API
var tick_acc: f64 = 0;
var samples_per_tick: f64 = 0;

/// Loads the AdLib driver (ADLIB.LZW) and sets up the synthesiser; false if unavailable.
pub fn musicInit(sample_rate: i32) bool {
    RATE = f(sample_rate);
    samples_per_tick = f(sample_rate) / E.TICK_HZ;
    var a: T.Archive = undefined;
    if (!data.arcOpen(&a, "CENT")) return false;
    drv = data.arcLoad(&a, "ADLIB.LZW");
    data.arcClose(&a);
    for (&op) |*o| o.env = ENV_SILENT;
    return drv != null;
}

/// Archive number -> base name, MCGA variants (root 0x0F79, name table DS:0x29E).
const ARC_NAMES = [_][]const u8{ "MRACE", "BATLVGA", "BATL", "CENT", "MINIT", "MMAP", "MGLAD", "MNEGO", "MNAVAL", "NAVL" };

const SONGS = 0x3EF0; // {u16 name, u16 archive number} per song
const N_SONGS = 17;
const NO_SONG = 0xFF;
var s_current: i32 = NO_SONG; // DS:0x3EEE

/// Starts song id (0-16) unless it is already playing.
pub fn musicPlay(id: i32) void { // root 0x5D4D: no restart if already current
    if (id < 0 or id >= N_SONGS or drv == null or id == s_current) return;
    s_current = id;
    const uid: u32 = @intCast(id);
    const name = data.dsStr(data.dsU16(SONGS + 4 * uid));
    const arcno = data.dsU16(SONGS + 2 + 4 * uid);
    var member: [32]u8 = undefined;
    const m = data.join(&member, &.{ name, ".lzw" }); // + ".lzw" (DS:0x3F44)
    var a: T.Archive = undefined;
    if (arcno >= ARC_NAMES.len or !data.arcOpen(&a, ARC_NAMES[arcno])) return;
    const s = data.arcLoad(&a, m);
    data.arcClose(&a);
    const sp = s orelse return;
    E.platLockAudio(1);
    sys.free(song);
    song = sp;
    pos = @as(i32, sp[0]) | @as(i32, sp[1]) << 8;
    start_pos = pos;
    for (0..N_VOICES) |v| {
        vch[v] = sp[SONG_VOICE_CH + v];
        active[v] = false;
        note_[v] = 0;
        age[v] = 0;
        carbase[v] = 0;
        transp[v] = 0;
        a0[v] = 0;
        b0[v] = 0;
    }
    drvReset();
    for (0..N_VOICES) |v| {
        if (vch[v] == DRUM_CH) setPatch(v, D8(DRV_DRUM_PATCH + @as(i32, @intCast(v))));
    }
    wait_t = 0;
    rtype = 0;
    rch = 0;
    f_other = false;
    f_two = false;
    playing = true;
    E.platLockAudio(0);
}

/// Stops the music and silences all voices.
pub fn musicStop() void { // root 0x5D44 -> driver func 2
    s_current = NO_SONG;
    E.platLockAudio(1);
    playing = false;
    if (drv != null) drvReset();
    E.platLockAudio(0);
}

/// Audio callback: fills out with samples, running driver ticks at the original rate.
pub fn musicRender(out: []i16) void {
    for (out) |*o| {
        tick_acc += 1.0;
        if (tick_acc >= samples_per_tick) {
            tick_acc -= samples_per_tick;
            drvTick();
        }
        const s = oplSample() * 0.18 * 32767.0;
        o.* = if (s > 32767) 32767 else if (s < -32768) -32768 else @intFromFloat(s);
    }
}
