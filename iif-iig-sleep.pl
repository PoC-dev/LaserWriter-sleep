#!/usr/bin/env perl
#
# iif-iig-sleep.pl - shorten the fuser sleep timer of the LaserWriter IIf and IIg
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
# The original firmware already switches the fuser off, but only after 4 hours
# (ROM 1.0) or 2 hours (ROM 2.0). This changes the time. Only one of the four
# ROM chips is modified: the one marked LL.
# Contains no Apple code: you need to read the ROMs of your own board.
#
use strict;
use warnings;
use Digest::SHA qw(sha256_hex);
use File::Spec;
use Getopt::Long qw(:config no_ignore_case bundling);

my $VERSION = '1.0';

# Known LL chips. TIME: chip offset of the only timer byte in this chip.
# The timer is a 32 bit number of milliseconds, this byte is bits 16 to 23.
# LOW: bits 0 to 15, they are in other chips and stay as they are.
# FILL: unused area (0xFF) that balances the ROM checksum, if there is one.
my %KNOWN = (
    '6ccb838f5cebf5a622e5ebe50fd37649a2259f468ced80ce328144cd63b8dcd4' => {
        name => 'ROM 1.0 (PostScript 2010.113), LL (341-0860)',
        size => 0x80000, time => 0x32651, old => 0xDB, low => 0xBA00,
        fill => [ 0x7F800, 0x7FFF0 ],
    },
    '422055635db162466ad0f382f36109fa99fb869c4bad232405b07787dd53a086' => {
        name => 'ROM 2.0 (PostScript 2010.130), LL (341-0512)',
        size => 0x100000, time => 0x34341, old => 0x6D, low => 0xDD00,
    },
);

# The other chips are only recognised to give a useful message.
my %OTHER = (
    '1ef6a04411aa7408ab1746cc2cf8a6c4df97f8ac1dc2e20c708486e25a4f1bc1' => 'ROM 1.0, LM (341-0861)',
    '7378e2da068ebb2ab9774edd03af2e8259c14928bdeb8938112453bb93628371' => 'ROM 1.0, UM (341-0862)',
    'e3b00851eff387f49a7f902cfa8984b2a59086cc9d67eb61df2a5fdec3faa917' => 'ROM 1.0, UU (341-0863)',
    'c1ee9dd0adbeaf1116a08c2e77424eccb3ebe5b3ab290c3c6bc3e5c3e5ddf09e' => 'ROM 2.0, LM (341-0513)',
    '04b6bc99efd3b5f216f50f0e63f8a88ece1f39624a96f4fba7908d6589f76fb6' => 'ROM 2.0, UU (341-0524)',
    '2f2ccb2f619dc9dfb30c71e2a651669725612ccc74f00509c3e149a45ef0df75' => 'ROM 2.0, UM (341-0525)',
);

sub usage {
    my ($fh, $rc) = @_;
    print $fh <<"END";
iif-iig-sleep.pl $VERSION - shorter fuser sleep timer for the LaserWriter IIf and IIg

Usage: iif-iig-sleep.pl [-m MINUTES] [-d] [-o DIR] [-f] FILE...
       iif-iig-sleep.pl -n FILE...

  FILE...              ROM dumps. Only the LL chip is needed and patched:
                       341-0860 (ROM 1.0) or 341-0512 (ROM 2.0)
  -m, --minutes N      idle time before the fuser is switched off, 2 to 270
                       minutes (default: 12). The time can only be set in steps
                       of about 1.1 minutes; the nearest one is used.
  -d, --double         write the image twice in a row, to use a 1 MB EPROM
                       (27C080, M27C801) for ROM 1.0
  -o, --outdir DIR     directory for the patched file (default: .)
  -f, --force          overwrite an existing output file
  -n, --check          only identify the files, write nothing
  -h, --help           this text

Chips are recognised by content, not by file name.
END
    exit $rc;
}

sub read_file {
    my ($name) = @_;
    open(my $fh, '<:raw', $name) or die "$name: $!\n";
    local $/;
    my $data = <$fh>;
    close($fh);
    return defined $data ? $data : '';
}

my ($minutes, $outdir, $double, $force, $check, $help) = (12, '.');
GetOptions(
    'm|minutes=s' => \$minutes,
    'd|double'    => \$double,
    'o|outdir=s'  => \$outdir,
    'f|force'     => \$force,
    'n|check'     => \$check,
    'h|help'      => \$help,
) or usage(\*STDERR, 2);
usage(\*STDOUT, 0) if $help;
usage(\*STDERR, 2) if !@ARGV;
die "Minutes must be a whole number from 2 to 270.\n"
    if $minutes !~ /^\d{1,3}$/ || $minutes < 2 || $minutes > 270;

# Identify all files first
my ($rom, $data);
for my $file (@ARGV) {
    my $d   = read_file($file);
    my $sha = sha256_hex($d);
    if (my $k = $KNOWN{$sha}) {
        print "$file: $k->{name}\n";
        die "More than one LL chip given, please patch one at a time.\n" if $rom && !$check;
        ($rom, $data) = ($k, $d);
    }
    elsif ($OTHER{$sha}) {
        print "$file: $OTHER{$sha}, good, not changed\n";
    }
    else {
        print "$file: unknown: other version, already patched, or a bad dump\n";
    }
}
exit($rom ? 0 : 1) if $check;
die "No known LL chip found, nothing written.\n" if !$rom;
die "-d is only useful for ROM 1.0, the ROM 2.0 image is already 1 MB.\n"
    if $double && $rom->{size} != 0x80000;

# Nearest possible time
my $byte = int(($minutes * 60000 - $rom->{low}) / 65536 + 0.5);
$byte = 1   if $byte < 1;
$byte = 255 if $byte > 255;
my $real = ($byte * 65536 + $rom->{low}) / 60000;

die "Internal error: unexpected data in the chip.\n"
    if length $data != $rom->{size} || ord(substr($data, $rom->{time}, 1)) != $rom->{old};
my $before = unpack('%16C*', $data);
substr($data, $rom->{time}, 1) = chr $byte;

# Keep the 16 bit byte sum of the chip by lowering unused 0xFF bytes
if ($rom->{fill}) {
    my ($from, $to) = @{ $rom->{fill} };
    die "Internal error: filler area is not empty.\n"
        if substr($data, $from, $to - $from) =~ /[^\xFF]/;
    my $excess = (unpack('%16C*', $data) - $before) & 0xFFFF;
    for (my $p = $from; $excess; $p++) {
        die "Internal error: filler area too small.\n" if $p >= $to;
        my $n = $excess > 255 ? 255 : $excess;
        substr($data, $p, 1) = chr(255 - $n);
        $excess -= $n;
    }
    die "Internal error: checksum does not match.\n" if unpack('%16C*', $data) != $before;
}
$data .= $data if $double;

my ($part) = $rom->{name} =~ /(341-\d+)/;
my $out = File::Spec->catfile($outdir, "${part}_LL_sleep$minutes.bin");
die "$out already exists, use -f to overwrite it.\n" if -e $out && !$force;
open(my $fh, '>:raw', $out) or die "$out: $!\n";
print $fh $data or die "$out: $!\n";
close($fh) or die "$out: $!\n";
printf "%s: written, %d KB, fuser off after %.1f minutes\n", $out, length($data) / 1024, $real;
