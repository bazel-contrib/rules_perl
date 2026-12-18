use strict;
use warnings;

use File::Spec;
use File::Temp qw(tempdir);
use JSON::PP;
use Runfiles;
use Test::More tests => 2;

my $entrypoint = $ENV{ENTRYPOINT};
if (!File::Spec->file_name_is_absolute($entrypoint)) {
    $entrypoint = Runfiles->create()->rlocation($entrypoint);
}
ok(defined $entrypoint && -f $entrypoint, 'entrypoint.pl is found');

my $tmp = tempdir(CLEANUP => 1);

sub write_file {
    my ($path, $content) = @_;
    open my $fh, '>', $path or die "open $path: $!\n";
    print $fh $content;
    close $fh;
}

write_file("$tmp/data.txt", "from manifest\n");
write_file("$tmp/manifest", "pkg/data.txt $tmp/data.txt\n");
write_file("$tmp/config.json", encode_json({includes => [], perlopt => []}));
write_file("$tmp/main.pl", <<'MAIN');
print -f "$ENV{RUNFILES_DIR}/pkg/data.txt" ? "found\n" : "missing\n";
MAIN

# Bazel's bash runfiles library exports an empty RUNFILES_DIR when only a
# manifest is available.
my $out = do {
    local $ENV{RUNFILES_DIR} = '';
    local $ENV{RUNFILES_MANIFEST_FILE} = "$tmp/manifest";
    open my $ph, '-|', $^X, $entrypoint, "$tmp/config.json", "$tmp/main.pl", '--'
        or die "exec: $!\n";
    my $text = do { local $/; <$ph> };
    close $ph;
    $text;
};

is($out, "found\n", 'manifest entries are copied into RUNFILES_DIR');
