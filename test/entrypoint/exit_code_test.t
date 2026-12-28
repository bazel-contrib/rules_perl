use strict;
use warnings;

use File::Spec;
use File::Temp qw(tempdir);
use JSON::PP;
use Runfiles;
use Test::More;

my $entrypoint = $ENV{ENTRYPOINT};
if (!File::Spec->file_name_is_absolute($entrypoint)) {
    $entrypoint = Runfiles->create()->rlocation($entrypoint);
}

my $tmp = tempdir(CLEANUP => 1);

sub write_file {
    my ($path, $content) = @_;
    open my $fh, '>', $path or die "open $path: $!\n";
    print $fh $content;
    close $fh;
}

sub exit_code {
    my ($main) = @_;
    write_file("$tmp/main.pl", $main);
    local $ENV{RUNFILES_DIR} = $tmp;
    return system($^X, $entrypoint, "$tmp/config.json", "$tmp/main.pl", '--') >> 8;
}

write_file("$tmp/config.json", encode_json({includes => [], perlopt => []}));

is(exit_code('exit 0;'), 0, 'success');
is(exit_code('exit 3;'), 3, 'the exit code of the script is kept');

SKIP: {
    skip 'Windows has no signals', 1 if $^O eq 'MSWin32';
    is(exit_code('kill "KILL", $$; sleep 10;'), 128 + 9, 'a script killed by a signal fails');
}

done_testing;
