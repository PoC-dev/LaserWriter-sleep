# LaserWriter-sleep

This project describes a fuser power saver for the original Apple LaserWriter (Plus) — Canon CX engine — and select PostScript enabled LaserWriter II series — Canon SX engine.

The LaserWriter's Canon engines can switch their fusers off purely by software, but not all firmware implements the functionality. Apparently, saving power wasn't interesting in the 1980s. But the later IIf and IIg models feature a fuser sleep mode by default.

Tested on a LaserWriter Plus (Canon CX engine), a LaserWriter II NTX and a LaserWriter IIf (both Canon SX engine).

## License
The code is licensed under the *BSD 2-Clause Plus Patent License*.

Copyright (c) 2026, Patrik Schindler (PoC is for German Patrik ohne C)

Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.

2. Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.

Subject to the terms and conditions of this license, each copyright holder and contributor hereby grants to those receiving rights under this license a perpetual, worldwide, non-exclusive, no-charge, royalty-free, irrevocable (except for failure to satisfy the conditions of this license) patent license to make, have made, use, offer to sell, sell, import, and otherwise transfer this software, where such license applies only to those patent claims, already acquired or hereafter acquired, licensable by such copyright holder or contributor that are necessarily infringed by:

(a) their Contribution(s) (the licensed copyrights of copyright holders and non-copyrightable additions of contributors, in source or binary form) alone; or

(b) combination of their Contribution(s) with the work of authorship to which such Contribution(s) was added by such copyright holder or contributor, if, at the time the Contribution is added, such addition causes such combination to be necessarily infringed. The patent license shall not apply to any other combinations which include the Contribution.

Except as expressly stated above, no rights or licenses from any copyright holder or contributor is granted under this license, whether expressly, by implication, estoppel or otherwise.

DISCLAIMER

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDERS OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

The content of this README and of [ROM-PATCHING.md](ROM-PATCHING.md) is subject to the [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) license, also known as *Attribution-ShareAlike 4.0 International*.

---

## Compatibility

| Model | Engine | ROM | PostScript | Sleep and wake commands | `sleephook.ps` | ROM patch |
|---|---|---|---|---|---|---|
| LaserWriter | CX | 1.0 | 23.0 | Unknown | Unknown | — |
| LaserWriter | CX | 2.0 | 38.0 | Expected (a) | Expected (a) | — |
| LaserWriter | CX | 3.0 | 47.0 | Expected (a) | Expected (b) | — |
| LaserWriter Plus | CX | 1.0, 2.0 | 38.0 | Expected (c) | Expected (c) | — |
| LaserWriter Plus | CX | 3.0 | 47.0, may report 42.2 | **Tested, works** (d) | Expected (b) | — |
| LaserWriter IISC | SX | — | None (QuickDraw) | No | No | — |
| LaserWriter II NT | SX | | 47.0 | Unknown | Unknown | — |
| LaserWriter II NTX | SX | Revision 1 | 47.0 | **Tested, works** | **Tested, works** | `ntx-sleep.pl` (e) |
| LaserWriter II NTX | SX | | 51.8 | Unknown | Unknown | — |
| LaserWriter II NTX-J | SX | | 50.5 | Unknown | Unknown | — |
| LaserWriter IIf, IIg | SX | 1.0 | 2010.113 | **Tested, works** (f) | No | `iif-iig-sleep.pl` (e) |
| LaserWriter IIf, IIg | SX | 2.0 | 2010.130 | Expected (g) | No | `iif-iig-sleep.pl` (e) |

- (a) The ROM contains all the names the commands and the hook need. Not tested.
- (b) As (a). The hook also ran on the PostScript 47.0 code of the LaserWriter ROM in an emulator, with a simulated engine.
- (c) I haven't seen a dump of these ROMs. They have the same PostScript version as the LaserWriter ROM 2.0.
- (d) The commands and the automatic wake-up are tested, the sleep timer is not. The ROM version of the tested printer is assumed, not yet verified.
- (e) Not yet tested on a real printer.
- (f) Different commands, see [IIf/IIg](#iifiig). Tested on a IIf. The IIg uses the same ROMs.
- (g) As (f), but not tested. The ROM contains the same operator.

To see which PostScript version and revision you have, send this to the printer:

```sh
echo "version print ( revision ) print statusdict /revision get == flush" |pap -p 'LaserWriter'
```

The ROM versions of the CX models are taken from [this list on 68kMLA](https://68kmla.org/bb/threads/do-you-have-a-laserwriter-or-laserwriter-plus-help-wanted-identifying-some-roms.48863). I'm interested in results from the untested models.

## How it works

In these examples, I'm using Netatalk on Linux to talk to the printer, but you can do this from a Mac, too. The *LaserWriter Printer Utility* allows you to directly send PostScript jobs to the printer selected in the Mac's Chooser.

> **Note:** When sending the pure PostScript job via a Mac, only use the text between the quotes. Everything else belongs to the Linux command.

### LaserWriter, LaserWriter Plus and II NTX

#### Enable sleep mode

```sh
echo "statusdict begin 16#45 sendpcmd = flush end" |pap -p 'LaserWriter'
```

> **Note:** Power cycle resets the engine state to no sleep mode.

#### End sleep mode

```sh
echo "statusdict begin 16#46 sendpcmd = flush end" |pap -p 'LaserWriter'
```

#### Check engine status

```sh
echo "statusdict begin printerstatus end dup 0 ge exch 16#04000000 and 0 ne and = flush" |pap -p 'LaserWriter'
```

Returns:

- `true`: Sleeps
- `false`: Doesn't sleep.

#### Caveats

- Opening and closing the cover ends sleep mode.
- Trying to print something while sleep mode is enabled will result in a printer error. See below for making this half-automatic.

### IIf/IIg

The IIf and IIg don't have the `sendpcmd` operator. `SendCommand` in the built-in `DiagnosticProcs` resource does the same job.

Unlike the older models, their firmware has a sleep timer: 4 hours in ROM 1.0, 2 hours in ROM 2.0. The commands below are for switching the fuser off earlier.

#### Enable sleep mode

```sh
echo '/DiagnosticProcs /ProcSet findresource /SendCommand get 16#45 exch exec = flush' |pap -p 'LaserWriter IIf'
```

#### End sleep mode

```sh
echo '/DiagnosticProcs /ProcSet findresource /SendCommand get 16#46 exch exec = flush' |pap -p 'LaserWriter IIf'
```

Both return the engine's reply as a number. It shows the state at the moment the command arrived:

- `0`: The engine was awake and ready. This is the normal reply to the sleep command.
- `4`: The engine was asleep. This is the normal reply to the wake command.
- `128`: The engine doesn't know the command.
- `255`: The engine didn't answer.

#### Check engine status

```sh
echo '/DiagnosticProcs /ProcSet findresource /SendCommand get 1 exch exec dup 255 ne exch 4 and 0 ne and = flush' |pap -p 'LaserWriter IIf'
```

Returns:

- `true`: Sleeps
- `false`: Doesn't sleep, or the engine didn't answer.

#### Caveats

- If you enable sleep mode with the command, end it with the command before you print. Otherwise the printer hangs with the status "waiting" and accepts no further jobs, not even the wake command.
- To get out of this, open and close the cover. This ends sleep mode, and the page is printed after a while. A power cycle also helps, but the page is lost.
- According to the ROM code, the firmware wakes the engine by itself when its own timer has put it to sleep. Not yet tested.
- `sleephook.ps` won't work here: No PostScript code runs while the printer waits for a job.

## Half-automatic power save and wake up

> **Note:** See compatibility table at top on which printers this will work.

Sending the following PostScript job installs a resident hook into the PostScript interpreter's `watchstreams` loop target.

While the printer waits for a job, the hook compares the elapsed time with a limit of 12 minutes. When it's reached, the hook sends the sleep command, and repeats it every 12 minutes. Every job restarts the timer.

When a job comes in which requires a page to be printed, the job triggers a wakeup of the engine, re-enabling the fuser. Since a cold fuser can happen due to an open lid, the firmware holds the printing until the fuser reaches nominal temperature. Status queries do not change the engine state.

You can send the `sleephook.ps` file to the printer to install the hook.

```sh
pap -p 'LaserWriter' < sleephook.ps
```

> **Note:** A power cycle deletes the routine: no automatic power saving afterwards. If you want to change the sleep time, you need to power cycle and send the amended `sleephook.ps` once more. Not extensively real-world tested, yet; works for me on a LaserWriter II NTX.

---

## ROM patching

> **Status: tested in a 68k emulator only, not yet on a real printer. See [ROM-PATCHING.md](ROM-PATCHING.md) for details.**

On the II NTX, automatic power save without sending a job after each power-on needs patched ROMs. On the IIf and IIg, a patch is only needed for a shorter time, because the firmware has no setting for it.

> **Note:** You need to be able to write your own ROMs!

The following scripts patch dumps of your own ROMs:

| Script | Printer | What it does |
|---|---|---|
| `ntx-sleep.pl` | II NTX | Adds a sleep timer and automatic wake-up |
| `iif-iig-sleep.pl` | IIf, IIg | Shortens the built-in sleep timer |

See [ROM-PATCHING.md](ROM-PATCHING.md) for how to use them, and for how to read and replace the ROM chips.

---

## ROM images

This repository contains no Apple firmware. Please don't ask for ROM images or
attach them to issues.

---

poc@pocnet.net, 2026-12-26
