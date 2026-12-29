use strict;
use warnings;

use File::Path qw(make_path);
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

# The RUNFILES_DIR that a script gets when only a manifest is given.
sub runfiles_dir {
    my ($manifest) = @_;
    local $ENV{RUNFILES_DIR} = '';
    local $ENV{RUNFILES_MANIFEST_FILE} = $manifest;
    open my $ph, '-|', $^X, $entrypoint, "$tmp/config.json", "$tmp/main.pl", '--'
        or die "exec: $!\n";
    my $text = do { local $/; <$ph> };
    close $ph;
    return $text;
}

write_file("$tmp/config.json", encode_json({includes => [], perlopt => []}));
write_file("$tmp/main.pl", 'print $ENV{RUNFILES_DIR};');
write_file("$tmp/a.txt", 'a');
write_file("$tmp/b.txt", 'b');

my $tree = "$tmp/bin.runfiles";
my $manifest = "pkg/a.txt $tmp/a.txt\npkg/b.txt $tmp/b.txt\n";
make_path("$tree/pkg");
write_file("$tree/MANIFEST", $manifest);
write_file("$tmp/bin.runfiles_manifest", $manifest);

write_file("$tree/pkg/a.txt", 'a');
isnt(runfiles_dir("$tree/MANIFEST"), $tree, 'an incomplete tree is not used');

write_file("$tree/pkg/b.txt", 'b');
is(runfiles_dir("$tree/MANIFEST"), $tree, 'the tree of bin.runfiles/MANIFEST is used');
is(runfiles_dir("$tmp/bin.runfiles_manifest"), $tree, 'the tree of bin.runfiles_manifest is used');

done_testing;
