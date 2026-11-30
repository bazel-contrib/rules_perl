# Checks that the BUILD files toolchain resolution loads in every build load no
# .bzl file of rules_perl. Each argument is the rlocationpath of one.

use strict;
use warnings;

use Test::More;

use Runfiles;

my $runfiles = Runfiles->create() or die "Failed to locate runfiles.";

plan tests => scalar @ARGV;

for my $rlocationpath (@ARGV) {
    my $path = $runfiles->rlocation($rlocationpath);
    die "Failed to find runfile: $rlocationpath" unless defined $path && -e $path;
    open my $fh, '<:utf8', $path or die "open $path: $!";
    my $content = do { local $/; <$fh> };
    close $fh;

    # A label of rules_perl: relative, of the main repository (rules_perl as
    # the root module), or naming rules_perl by its apparent or canonical name.
    my @loads = $content =~ /^\s*load\(\s*"([^"]+)"/mg;
    my @own = grep { m{^(?://|:|\@\@//|\@?\@rules_perl(?:[+~][^/]*)?//)} } @loads;
    is_deeply(\@own, [], "$rlocationpath loads no .bzl file of rules_perl");
}
