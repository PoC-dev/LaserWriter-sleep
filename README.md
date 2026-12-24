# LaserWriter-sleep

This project describes a fuser power saver for the original Apple LaserWriter (Plus) — Canon CX engine — and select PostScript enabled LaserWriter II series — Canon SX engine.

The LaserWriter's Canon engines can switch their fusers off purely by software, but the original firmware does not implement the functionality. Apparently, saving power wasn't interesting in the 1980s.

Tested on a LaserWriter Plus (Canon CX engine) and a LaserWriter II NTX (Canon SX engine). It needs the `sendpcmd` operator, which I found in PostScript 38 and 47.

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

This README's content is subject to the [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) license, also known as *Attribution-ShareAlike 4.0 International*.

---

## How it works

In these examples, I'm using Netatalk on Linux to talk to the printer, but you can do this from a Mac, too. The *LaserWriter Printer Utility* allows you to directly send PostScript jobs to the printer selected in the Mac's Chooser.

> **Note:** When sending the pure PostScript job, only use the text between the quotes. Everything else belongs to the Linux command.

### Enable sleep mode

```sh
echo "statusdict begin 16#45 sendpcmd = flush end" |pap -p 'LaserWriter'
```

> **Note:** Power cycle resets the engine state to no sleep mode.

### End sleep mode

```sh
echo "statusdict begin 16#46 sendpcmd = flush end" |pap -p 'LaserWriter'
```

### Check engine status

```sh
echo "statusdict begin printerstatus end dup 0 ge exch 16#04000000 and 0 ne and = flush" |pap -p 'LaserWriter'
```

Returns:

- `true`: Sleeps
- `false`: Doesn't sleep.

### Caveats

- Opening and closing the cover ends sleep mode.
- Trying to print something while sleep mode is enabled will result in a printer error. See below for making this Half-automatic.

## Half-automatic power save and wake up

Sending the following PostScript job installs a resident hook into the PostScript interpreter's `watchstreams` loop target.

While the printer waits for a job, the hook compares the elapsed time with a limit of 12 minutes. When it's reached, the hook sends the sleep command, and repeats it every 12 minutes. Every job restarts the timer.

When a job comes in which requires a page to be printed, the job triggers a wakeup of the engine, re-enabling the fuser. Since a cold fuser can happen due to an open lid, the firmware holds the printing until the fuser reaches nominal temperature. Status queries do not change the engine state.

You can send the `sleephook.ps` file to the printer to install the hook.

```sh
pap -p 'LaserWriter' < sleephook.ps
```

> **Note:** A power cycle deletes the routine: no power saving. If you want to change the sleep time, you need to power cycle and send the amended `sleephook.ps` once more. Not extensively real-world tested, yet; works for me on a LaserWriter II NTX.

---

## `ntx-sleep.pl` — patch ROM dumps for the LaserWriter II NTX

> **Status: tested in a 68k emulator with a simulated engine. Not yet tested on a real printer.**

This perl script patches dumps of your own ROMs, amending the behavior:

- Switches the fuser off after a set time without a page (engine command 0x45).
- Changes the Ready LED every 2 seconds while the fuser is off (slow blink).
- Wakes the engine before the next page (0x46). The original firmware then handles the warm-up, reporting "PrinterError: warming up" until it's ready.
- Blinks the Ready LED twice a second while the fuser warms up.

> **Note:** You need to be able to write your own ROMs!

| Firmware | Chips to patch |
|---|---|
| NTX revision 1, PostScript 47.0 | 342-0562, 342-0563, 342-0566, 342-0567 |

To see which revision you have, send this to the printer:

```sh
echo "(revision: ) print statusdict /revision get == flush" |pap -p 'LaserWriter'
```

Any other version is currently refused, because the patch's addresses only fit this one.

### Usage

You need Perl 5 (core modules only) and an EPROM programmer.

1. Read the four chips listed above.
2. Check the dumps:

   ```sh
   perl ntx-sleep.pl -n *.bin
   ```

3. Write the patched files, here with a 20 minute timer (default: 12):

   ```sh
   mkdir patched
   perl ntx-sleep.pl -m 20 -o patched *.bin
   ```

4. Burn the four files and replace the chips with the matching part numbers. Always replace all four together. Keep the originals: putting them back undoes the patch.

Chips are recognised by content, so file names and order don't matter. The other four chips (342-0560, -0561, -0564, -0565) stay as they are.

> **Note:** The II NTX uses mask programmed ROMs, so 1:1 replacement with standard EPROMs or flash ROMs needs adapters because of different pinouts. Once I have tested this, I'll update this document accordingly.

### Safeguards

Nothing is written to the files unless all four chips match a known SHA-256, the ROM's own checksums are correct and the area for the new code is empty. The ROM checksums are recalculated, so the power-on self-test accepts the patched chips.

### ROM images

This repository contains no Apple firmware. Please don't ask for ROM images or
attach them to issues.

---

poc@pocnet.net, 2026-12-24
