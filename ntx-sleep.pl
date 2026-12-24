#!/usr/bin/env perl
#
# ntx-sleep.pl - add a fuser power save timer to the LaserWriter II NTX firmware
#
# Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:
#
# 1. Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.
# 2. Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.
# Subject to the terms and conditions of this license, each copyright holder and contributor hereby grants to those receiving rights under this license a perpetual, worldwide, non-exclusive, no-charge, royalty-free, irrevocable (except for failure to satisfy the conditions of this license) patent license to make, have made, use, offer to sell, sell, import, and otherwise transfer this software, where such license applies only to those patent claims, already acquired or hereafter acquired, licensable by such copyright holder or contributor that are necessarily infringed by:
#
# (a) their Contribution(s) (the licensed copyrights of copyright holders and non-copyrightable additions of contributors, in source or binary form) alone; or
# (b) combination of their Contribution(s) with the work of authorship to which such Contribution(s) was added by such copyright holder or contributor, if, at the time the Contribution is added, such addition causes such combination to be necessarily infringed. The patent license shall not apply to any other combinations which include the Contribution.
# Except as expressly stated above, no rights or licenses from any copyright holder or contributor is granted under this license, whether expressly, by implication, estoppel or otherwise.
#
# DISCLAIMER
#
# THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDERS OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
#
# Reads dumps of the four upper ROM chips and writes patched copies.
# Contains no Apple code: you need to read the ROMs of your own board.
#
use strict;
use warnings;
$| = 1;
use Digest::SHA qw(sha256_hex);
use File::Spec;
use Getopt::Long qw(:config no_ignore_case bundling);

my $VERSION   = '1.1';
my $CHIP_SIZE = 0x20000;        # 128 KB per chip
my $BANK_BASE = 0x40080000;     # address of the upper bank (4 chips x 128 KB)
my $BANK_SIZE = 4 * $CHIP_SIZE;
my $SUM_OFFS  = $BANK_SIZE - 16;    # byte sums of these four chips; the lower four precede them

# Chips to patch, in byte order on the 32 bit bus.
my @LANES = qw(HH1 HM1 LM1 LL1);
my %PART  = (HH1 => '342-0563', HM1 => '342-0567', LM1 => '342-0566', LL1 => '342-0562');

# Known firmware sets. Only sets analysed and tested may be added here:
# all patch addresses are valid for exactly these images.
my %KNOWN = (
    'NTX revision 1 (PostScript 47.0)' => {
        HH1 => '41f46fda1e0c5ff73313ce4ba970be9ffe1af474aa0e810518d406200c23b9f3',
        HM1 => '605a554668680ccffb60f9bf226946086d4ba4a2dc1b3c9cc455fc03e2cf9485',
        LM1 => '1462266620bf35265e43e7d3ad55678b2fb5288e19455dc8a42bd384b675d20f',
        LL1 => 'f8236b41301b316f6d6955ef0145dd1b4b41d3ba2cb3b97b1e5a3d9a89c8628d',
    },
);

# The lower chips are not patched, but recognised to give a useful message.
# Value: part number, byte sum as stored in the upper bank.
my %LOWER_SUM = (
    0xE5EE27 => 'HH0 (342-0561)',
    0xDF9555 => 'HM0 (342-0565)',
    0xE3FCF1 => 'LM0 (342-0564)',
    0xE212C7 => 'LL0 (342-0560)',
);

# Addresses in the firmware, revision 1
my %A = (
    ORG       => 0x400FDDB0,    # unused, zero filled area for the new code
    LED_CALL  => 0x400ECF04,    # jsr to the status/LED routine, every 500 ms
    TASK_END  => 0x400ECF0A,    # moveq #0,d0: result of that 500 ms task
    PAGE_CALL => 0x400EC6AE,    # call of the page start routine
    BSS_END   => 0x400F89C8,    # end address of cleared RAM
    HEAP      => 0x400F8A00,    # start address of heap
    LEDS      => 0x400ECF10,    # status/LED routine
    PAGE      => 0x400EBBAC,    # page start routine
    SEND      => 0x400EB7EA,    # send engine command, return reply
    DELAY     => 0x400EB77C,    # wait n milliseconds
    CNT       => 0x8001E784,    # RAM: our tick counter (old end of BSS)
    HALF      => 0x8001E788,    # RAM: set between the two halves of a fast blink
    STAT      => 0x80017108,    # RAM: last reply to engine status request 1
    ERR       => 0x8001711C,    # RAM: error is being displayed
    LED       => 0x50003E00,    # LED port, bit 0 = Ready
);

sub usage {
    my ($fh, $rc) = @_;
    print $fh <<"END";
ntx-sleep.pl $VERSION - fuser power save for the Apple LaserWriter II NTX

Usage: ntx-sleep.pl [-m MINUTES] [-o DIR] [-f] FILE...
       ntx-sleep.pl -n FILE...

  FILE...              dumps of the four upper ROM chips, in any order:
                       342-0562, 342-0563, 342-0566, 342-0567
  -m, --minutes N      idle time before the fuser is switched off,
                       1 to 1440 minutes (default: 12)
  -o, --outdir DIR     directory for the patched files (default: .)
  -f, --force          overwrite existing output files
  -n, --check          only identify the files, write nothing
  -h, --help           this text

Chips are recognised by content, not by file name.
END
    exit $rc;
}

sub bytesum { return unpack('%32C*', $_[0]) }

sub read_file {
    my ($name) = @_;
    open(my $fh, '<:raw', $name) or die "$name: $!\n";
    local $/;
    my $data = <$fh>;
    close($fh);
    return defined $data ? $data : '';
}

# Returns (revision, lane) for a patchable chip, or (undef, description).
sub identify {
    my ($data) = @_;
    return (undef, sprintf('wrong size (%d bytes, expected %d)', length $data, $CHIP_SIZE))
        if length $data != $CHIP_SIZE;
    my $sha = sha256_hex($data);
    for my $rev (sort keys %KNOWN) {
        for my $lane (@LANES) {
            return ($rev, $lane) if $KNOWN{$rev}{$lane} eq $sha;
        }
    }
    my $lower = $LOWER_SUM{ bytesum($data) };
    return (undef, "looks like lower chip $lower, checksum good, not needed") if $lower;
    return (undef, 'unknown: other firmware version, already patched, or a bad dump');
}

# Assemble the new code. Returns (code, address of tick, address of page).
sub assemble {
    my ($ticks, $retry) = @_;
    my ($code, %label, @fixup) = ('');
    my $emit   = sub { $code .= ref $_ ? pack('N', $$_) : pack('H*', $_) for @_ };
    my $label  = sub { $label{ $_[0] } = $A{ORG} + length $code };
    my $branch = sub { push @fixup, [ length $code, $_[1] ]; $code .= pack('CC', $_[0], 0) };
    my ($BMI, $BNE, $BEQ, $BCS) = (0x6B, 0x66, 0x67, 0x65);

    # Every 500 ms, instead of the original LED routine. The result in d0 is the
    # time in ms until the next call, 0 means the usual 500.
    my $one = 1;
    $label->('tick');
    $emit->('4AB9', \$A{HALF});                 # tst.l   HALF
    $branch->($BNE, 'half');                    # bne     half      second half of a fast blink
    $emit->('4EB9', \$A{LEDS});                 # jsr     LEDS
    $emit->('52B9', \$A{CNT});                  # addq.l  #1,CNT
    $emit->('2039', \$A{STAT});                 # move.l  STAT,d0
    $branch->($BMI, 'ret');                     # bmi     ret       no valid reply
    $emit->('08000002');                        # btst    #2,d0     asleep?
    $branch->($BNE, 'asleep');                  # bne     asleep
    $emit->('08000003');                        # btst    #3,d0     warming up?
    $branch->($BNE, 'warm');                    # bne     warm
    $emit->('0CB9', \$ticks, \$A{CNT});         # cmpi.l  #ticks,CNT
    $branch->($BCS, 'ret');                     # bcs     ret
    $emit->('23FC', \$retry, \$A{CNT});         # move.l  #retry,CNT
    $emit->('48780045', '4EB9', \$A{SEND});     # SEND(0x45)        sleep
    $emit->('588F');                            # addq.l  #4,sp
    $label->('ret');
    $emit->('7000', '4E75');                    # moveq   #0,d0 / rts

    # Warming up: Ready off for 250 ms, then on for 250 ms
    $label->('warm');
    $emit->('4AB9', \$A{ERR});                  # tst.l   ERR
    $branch->($BNE, 'ret2');                    # bne     ret2      keep error display
    $emit->('023900FE', \$A{LED});              # andi.b  #$FE,LED  Ready off
    $emit->('23FC', \$one, \$A{HALF});         # move.l  #1,HALF
    $emit->('203C000000FA', '4E75');            # move.l  #250,d0 / rts
    $label->('half');
    $emit->('42B9', \$A{HALF});                 # clr.l   HALF
    $emit->('4AB9', \$A{ERR});                  # tst.l   ERR
    $branch->($BNE, 'half2');                   # bne     half2
    $emit->('00390001', \$A{LED});              # ori.b   #1,LED    Ready on
    $label->('half2');
    $emit->('203C000000FA', '4E75');            # move.l  #250,d0 / rts

    $label->('asleep');
    my $seven = 7;
    $emit->('02B9', \$seven, \$A{CNT});         # andi.l  #7,CNT    4 s blink cycle
    $emit->('4AB9', \$A{ERR});                  # tst.l   ERR
    $branch->($BNE, 'ret2');                    # bne     ret2      keep error display
    $emit->('023900FE', \$A{LED});              # andi.b  #$FE,LED  Ready off
    my $cnt_low = $A{CNT} + 3;
    $emit->('08390002', \$cnt_low);             # btst    #2,CNT+3
    $branch->($BEQ, 'ret2');                    # beq     ret2
    $emit->('00390001', \$A{LED});              # ori.b   #1,LED    Ready on
    $label->('ret2');
    $emit->('7000', '4E75');                    # moveq   #0,d0 / rts
    $emit->('4E71') while length($code) % 4;    # nop

    # Before each page, instead of the original page start
    $label->('page');
    $emit->('42B9', \$A{CNT});                  # clr.l   CNT
    $emit->('48780001', '4EB9', \$A{SEND});     # SEND(1)           read status
    $emit->('588F', '4A80');                    # addq.l  #4,sp / tst.l d0
    $branch->($BMI, 'go');                      # bmi     go        no valid reply
    $emit->('08000002');                        # btst    #2,d0     asleep?
    $branch->($BEQ, 'go');                      # beq     go
    $emit->('48780046', '4EB9', \$A{SEND});     # SEND(0x46)        wake up
    $emit->('588F');                            # addq.l  #4,sp
    $emit->('487807D0', '4EB9', \$A{DELAY});    # DELAY(2000)
    $emit->('588F');                            # addq.l  #4,sp
    $label->('go');
    $emit->('4EF9', \$A{PAGE});                 # jmp     PAGE

    for my $f (@fixup) {
        my ($pos, $name) = @$f;
        my $dist = $label{$name} - ($A{ORG} + $pos + 2);
        die "internal error: branch to $name out of range\n" if $dist <= 0 || $dist > 127;
        substr($code, $pos + 1, 1) = pack('C', $dist);
    }
    return ($code, $label{tick}, $label{page});
}

my ($minutes, $outdir, $force, $check, $help) = (12, '.', 0, 0, 0);
GetOptions(
    'm|minutes=s' => \$minutes,
    'o|outdir=s'  => \$outdir,
    'f|force'     => \$force,
    'n|check'     => \$check,
    'h|help'      => \$help,
) or usage(\*STDERR, 2);
usage(\*STDOUT, 0) if $help;
usage(\*STDERR, 2) if !@ARGV;
die "Minutes must be a whole number from 1 to 1440.\n"
    if $minutes !~ /^[0-9]{1,4}\z/ || $minutes < 1 || $minutes > 1440;
$minutes += 0;

# Identify the input
my (%chip, %rev);
for my $file (@ARGV) {
    my $data = read_file($file);
    my ($rev, $what) = identify($data);
    if (!defined $rev) {
        print "$file: $what\n";
        next;
    }
    print "$file: $what ($PART{$what}), firmware $rev\n";
    die "Chip $what was given twice.\n" if $chip{$what} && !$check;
    $chip{$what} = $data;
    $rev{$rev} = 1;
}
my @missing = grep { !$chip{$_} } @LANES;
if ($check) {
    print @missing ? "Missing for patching: @missing\n" : "All four chips present.\n";
    exit(@missing ? 1 : 0);
}
die 'Nothing written. Missing or not recognised: '
    . join(', ', map { "$_ ($PART{$_})" } @missing) . "\n" if @missing;
die "Nothing written. Chips are from different firmware versions.\n" if keys %rev != 1;

# Interleave into one image of the upper bank
my $bank = "\0" x $BANK_SIZE;
for my $i (0 .. 3) {
    my $data = $chip{ $LANES[$i] };
    substr($bank, 4 * $_ + $i, 1) = substr($data, $_, 1) for 0 .. $CHIP_SIZE - 1;
}
my $lane = sub {
    my ($i, $len) = @_;
    my $out = '';
    $out .= substr($bank, $_ * 4 + $i, 1) for 0 .. $len - 1;
    return $out;
};
my $sums = sub { return join '', map { pack('N', bytesum($lane->($_, $CHIP_SIZE - 8))) } 0 .. 3 };
die "Nothing written. ROM checksums do not match.\n" if substr($bank, $SUM_OFFS) ne $sums->();

# Patch
my $ticks = $minutes * 120;     # 500 ms each
my $retry = $ticks - 120;       # try again after a minute if the engine refuses
my ($code, $tick, $page) = assemble($ticks, $retry);
my $put = sub {
    my ($addr, $new) = @_;
    substr($bank, $addr - $BANK_BASE, length $new) = $new;
};
die "Nothing written. The area for the new code is not empty.\n"
    if substr($bank, $A{ORG} - $BANK_BASE, length $code) =~ /[^\0]/;
$put->($A{ORG}, $code);
$put->($A{LED_CALL},  pack('nN', 0x4EB9, $tick));      # jsr tick
$put->($A{TASK_END},  pack('n', 0x4E71));               # nop: keep our d0
$put->($A{PAGE_CALL}, pack('nN', 0x4EB9, $page));      # jsr page
$put->($A{BSS_END},   pack('N', $A{CNT} + 8));         # reserve and clear 8 bytes
$put->($A{HEAP},      pack('N', $A{CNT} + 8));
substr($bank, $SUM_OFFS) = $sums->();

# Write, after making sure that nothing gets overwritten by accident
die "$outdir: not a directory\n" if !-d $outdir;
my %name = map {
    $_ => File::Spec->catfile($outdir, sprintf('%s_%s_sleep%d.bin', $PART{$_}, $_, $minutes))
} @LANES;
if (!$force) {
    for my $l (@LANES) { die "Nothing written. $name{$l} exists, use -f to overwrite.\n" if -e $name{$l} }
}
print "\nFuser off after $minutes minute", ($minutes == 1 ? '' : 's'), " without a page:\n";
for my $i (0 .. 3) {
    my $l    = $LANES[$i];
    my $data = $lane->($i, $CHIP_SIZE);
    open(my $fh, '>:raw', $name{$l}) or die "$name{$l}: $!\n";
    print {$fh} $data or die "$name{$l}: $!\n";
    close($fh) or die "$name{$l}: $!\n";
    die "$name{$l}: verify failed\n" if read_file($name{$l}) ne $data;
    printf "  %s  byte sum %08X  replaces %s\n", $name{$l}, bytesum($data), $PART{$l};
}
