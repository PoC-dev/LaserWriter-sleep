# Patching and replacing the ROMs

Part of [LaserWriter-sleep](README.md). The [licenses](README.md#license) for the scripts and the documentation are given there.

- [`ntx-sleep.pl`: II NTX](#ntx-sleeppl--patch-rom-dumps-for-the-laserwriter-ii-ntx)
- [`iif-iig-sleep.pl`: IIf and IIg](#iif-iig-sleeppl--patch-rom-dumps-for-the-laserwriter-iifiig)
- [Replacing the ROM chips](#replacing-the-rom-chips)

This repository contains no Apple firmware, see [ROM images](README.md#rom-images).

---

## `ntx-sleep.pl` — patch ROM dumps for the LaserWriter II NTX

> **Status: tested in a 68k emulator with a simulated engine. Not yet tested on a real printer.**

This perl script patches dumps of your own ROMs, amending the behavior:

- Switches the fuser off after a set time without a page (engine command 0x45).
- Changes the Ready LED every 2 seconds while the fuser is off (slow blink).
- Wakes the engine before the next page (0x46). The original firmware then handles the warm-up, reporting "PrinterError: warming up" until it's ready.
- Blinks the Ready LED twice a second while the fuser warms up.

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

> **Note:** The II NTX uses mask programmed ROMs, so replacing them with standard EPROMs or flash ROMs needs adapters because of different pinouts. See [Replacing the ROM chips](#replacing-the-rom-chips).

### Safeguards

Nothing is written to the files unless all four chips match a known SHA-256, the ROM's own checksums are correct and the area for the new code is empty. The ROM checksums are recalculated, so the power-on self-test accepts the patched chips.

---

## `iif-iig-sleep.pl` — patch ROM dumps for the LaserWriter IIf/IIg

> **Status: the patched ROM 1.0 image passes the firmware's own checksum routine in an emulator. For ROM 2.0, the only check was that exactly one byte changes. Not yet tested on a real printer.**

The IIf and IIg already have a sleep timer. According to the ROM code, they also wake the engine by themselves afterwards. This perl script only changes the time, in the dump of a single chip:

| Firmware | Original time | Chip to patch |
|---|---|---|
| ROM 1.0, PostScript 2010.113 | 4 hours | LL, 341-0860 |
| ROM 2.0, PostScript 2010.130 | 2 hours | LL, 341-0512 |

Any other version is refused.

### Usage

1. Read the LL chip.
2. Check the dump:

   ```sh
   perl iif-iig-sleep.pl -n *.bin
   ```

3. Write the patched file, here with a 20 minute timer (default: 12):

   ```sh
   mkdir patched
   perl iif-iig-sleep.pl -m 20 -o patched *.bin
   ```

   For ROM 1.0 on a 1 MB EPROM, add `-d`. It writes the image twice in a row.

4. Program the new chip and replace the original. Keep the original: putting it back undoes the patch.

The time can be 2 to 270 minutes, in steps of about 1.1 minutes. The nearest step is used.

After replacing the chip, test with a short time first, for example `-m 2`: let the printer go to sleep, then print a page.

### How the timer works

At power-on, the firmware copies the time from ROM to a variable in RAM, as a 32 bit number of milliseconds. It reads this variable each time it restarts the timer:

| Firmware | Set by the code at | Variable in RAM | Value |
|---|---|---|---|
| ROM 1.0 | 0x400C9944 | 0x0002B8F0 | 14,400,000 (0x00DBBA00) |
| ROM 2.0 | 0x400D0D04 | 0x0002D4AC | 7,200,000 (0x006DDD00) |

Changing the variable in RAM would avoid the ROM patch, but I haven't found a PostScript operator which can write to it.

---

## Replacing the ROM chips

> **Status: derived from the pinouts. Not yet tested in a real printer.**

| Printer | Original chip | Replacement |
|---|---|---|
| II NTX | 28 pins, 128 KB | 32 pin EPROM or flash ROM, with [adapter A](#adapter-a-ii-ntx) |
| IIf/IIg, ROM 1.0 | 32 pins, 512 KB | 27C080 or M27C801 without adapter, others with [adapter B](#adapter-b-iifiig-with-rom-10) |
| IIf/IIg, ROM 2.0 | 32 pins, 1 MB | 27C080 or M27C801 without adapter |

Use chips with an access time of 120 ns or faster.

> **Note:** Switch the printer off and unplug it before you change chips. Pin 1 is at the notch. Pin numbers of a 28 pin and a 32 pin chip differ: always check which of them is meant.

### Adapter A: II NTX

The original chips have the pinout of the 23C1000 and TC531000 mask ROMs. It's the pinout of a 27C512, but pin 22 is the address line A16 instead of /OE.

The same adapter fits all of these, because every pin which differs between them may be tied to +5V for reading:

| Chip | Size | Pin 1 | Pin 30 | Pin 31 | Copies of the image |
|---|---|---|---|---|---|
| 27C010, M27C1001 | 128 KB | VPP | — | /PGM | 1 |
| 28F010 | 128 KB | VPP | — | /WE | 1 |
| 29F010, 39SF010 | 128 KB | — | — | /WE | 1 |
| 27C020, M27C2001 | 256 KB | VPP | A17 | /PGM | 2 |
| 28F020 | 256 KB | VPP | A17 | /WE | 2 |
| 39SF020 | 256 KB | — | A17 | /WE | 2 |
| 27C040, M27C4001 | 512 KB | VPP | A17 | A18 | 4 |
| 29F040, 39SF040 | 512 KB | A18 | A17 | /WE | 4 |
| 27C080, M27C801 | 1 MB | A19 | A17 | A18 | 8 |

> **Note:** Check the data sheet of your chip. Some 1 Mbit EPROMs have A16 and /OE swapped (A16 on pin 24, /OE on pin 2), for example the Macronix MX27C1001. They need a different wiring.

#### Parts, for each chip

- 32 pin DIP socket, 0.6 inch wide, for the new chip
- 28 pin DIP plug or socket with round pins, 0.6 inch wide, which goes into the printer's socket
- 100 nF ceramic capacitor
- Thin insulated wire

#### Wiring

Put the 32 pin socket on top of the 28 pin plug, so that pins 3 to 30 sit above pins 1 to 28. The pins 1, 2, 31 and 32 stick out at the notch end. Check that there is room for this on the board.

1. Connect the pins which sit above each other straight through, **except pin 24 of the 32 pin socket**. It must not touch pin 22 of the plug.
2. Add these wires:

   | 32 pin socket | Goes to | Purpose |
   |---|---|---|
   | Pin 2 | Plug pin 22 | A16 |
   | Pin 24 | Plug pin 14 | /OE to GND, always enabled |
   | Pins 1, 31, 32 | Plug pin 28 | +5V |

   Pin 30 already sits on plug pin 28 (+5V).

3. Solder the capacitor between pins 32 and 16 of the 32 pin socket.
4. Before you insert a chip, check with a multimeter:
   - Pin 24 of the socket has contact with plug pin 14, but not with plug pin 22.
   - Pin 2 of the socket has contact with plug pin 22 only.
   - Pins 1, 30, 31 and 32 have contact with plug pin 28.
   - There is no short circuit between plug pins 14 and 28.

Program the chip directly in the programmer, without the adapter.

#### Chips larger than 128 KB

The unused address lines are at +5V, so the printer sees the end of the chip. Fill the chip with copies of the image, as given in the table. For a 256 KB chip:

```sh
cat patched.bin patched.bin >chip.bin
```

For a 512 KB chip:

```sh
cat patched.bin patched.bin patched.bin patched.bin >chip.bin
```

#### Reading the original chips

Many programmers don't know these mask ROMs. They can be read as a 27C512 in two halves:

1. **Lower half:** Put the chip into the programmer and read it as a 27C512. The programmer pulls pin 22 to GND, which selects the lower 64 KB.
2. **Upper half:** Put a 28 pin socket with round pins between chip and programmer. Bend pin 22 of this socket away, so that it has no contact with the programmer, and wire it to pin 28 (+5V) of the same socket. Read again as a 27C512, into `upper.bin`.
3. Join the halves, the lower one first:

   ```sh
   cat lower.bin upper.bin >342-0562.bin
   ```

> **Note:** Switch off the ID check of the programming software. Reading the ID puts about 12V on the address line A9 (pin 24), which a mask ROM isn't made for. With `minipro`, use `-x`.

```sh
minipro -p 'M27C512@DIP28' -x -r lower.bin
```

If your version of `minipro` doesn't know this name, `minipro -L 27C512` lists the alternatives.

The two halves must differ. If they are identical, pin 22 wasn't at +5V. Finally, `perl ntx-sleep.pl -n 342-*.bin` tells you if the dumps are good.

### IIf/IIg without adapter

The sockets have the standard pinout of large EPROMs. A 27C080 or M27C801 fits directly:

- **ROM 2.0:** Program the image as it is.
- **ROM 1.0:** The chip is twice as large as the original, so it needs two copies of the image. `iif-iig-sleep.pl -d` writes it that way.

For the sleep timer, only the chip marked LL needs to be replaced: 341-0860 (ROM 1.0) or 341-0512 (ROM 2.0).

Upgrading from ROM 1.0 to 2.0 means replacing all four chips.

### Adapter B: IIf/IIg with ROM 1.0

With ROM 1.0, 512 KB chips can be used, too. Pin 1 of the printer's sockets is most likely the address line A19, so it must not be connected to the chip.

Use a 32 pin plug and a 32 pin socket. Connect all pins straight through, **except pins 1 and 31**, and leave pin 1 of the plug open. Then add these wires:

| Chip | Socket pin 1 | Socket pin 31 |
|---|---|---|
| 27C040, M27C4001 | Plug pin 32 (+5V) | Plug pin 31 (A18) |
| 29F040, 39SF040 | Plug pin 31 (A18) | Plug pin 32 (+5V) |

Add a 100 nF capacitor between pins 32 and 16.

This doesn't work for ROM 2.0, because its chips hold 1 MB each.

---

poc@pocnet.net, 2026-12-26
