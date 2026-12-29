use strict;
use warnings;
use File::Spec;
use File::Temp qw/tempdir/;
use File::Path qw/make_path/;
use File::Copy qw/copy/;
use File::Basename qw/dirname/;
use Cwd 'abs_path';
use JSON::PP;

# Ensure enough args
die "Usage: $0 <config.json> <main.pl> -- [args...]\n" unless @ARGV >= 3;

# Extract config path and main script path
my $config_path = shift @ARGV;
my $main_path   = shift @ARGV;

# Find `--` separator
my $separator_index = 0;
$separator_index++ until $separator_index >= @ARGV || $ARGV[$separator_index] eq '--';
die "Missing -- separator after config and main script paths\n" if $separator_index == @ARGV;

# Get args after --
my @extra_args = @ARGV[ $separator_index + 1 .. $#ARGV ];
splice(@ARGV, $separator_index);  # remove args after --

# Load JSON config
open my $fh, '<', $config_path or die "Can't open config file '$config_path': $!\n";
my $json_text = do { local $/; <$fh> };
close $fh;

my $config = decode_json($json_text);
my $includes = $config->{includes} // [];
my $perlopt = $config->{perlopt} // [];

# Read the [runfiles path, real path] pairs of a runfiles manifest
sub read_manifest {
    my ($manifest) = @_;
    my @entries;
    open my $mfh, '<', $manifest or die "Failed to open manifest file '$manifest': $!\n";
    while (my $line = <$mfh>) {
        chomp $line;

        # skip blank lines
        next if $line =~ /^\s*$/;

        my ($rel_path, $real_path) = split ' ', $line, 2;

        # Skip any lines which don't cleanly split into key value pairs.
        next unless defined $real_path && length $real_path;

        push @entries, [$rel_path, $real_path];
    }
    close $mfh;
    return @entries;
}

# The runfiles tree next to a manifest, if it holds every entry. On Windows
# the tree often holds nothing but the manifest.
sub runfiles_tree {
    my ($manifest, @entries) = @_;
    my $tree = $manifest;
    $tree =~ s{(?:[/\\]MANIFEST|_manifest)\z}{} or return;
    for my $entry (@entries) {
        return unless -e File::Spec->catfile($tree, $entry->[0]);
    }
    return $tree;
}

# Find or create RUNFILES_DIR if not set or empty
my $runfiles = $ENV{RUNFILES_DIR};
unless (defined $runfiles && length $runfiles) {
    my $manifest = $ENV{RUNFILES_MANIFEST_FILE}
        or die "RUNFILES_DIR is not set and RUNFILES_MANIFEST_FILE is not provided.\n";
    my @entries = read_manifest($manifest);

    $runfiles = runfiles_tree($manifest, @entries);
    unless (defined $runfiles) {
        # Create a temporary runfiles directory
        $runfiles = tempdir(CLEANUP => 1);
        if (defined $ENV{RULES_PERL_DEBUG}) {
            warn "[DEBUG] RUNFILES_DIR created: $runfiles\n";
        }

        # Copy entries from manifest
        for my $entry (@entries) {
            my ($rel_path, $real_path) = @$entry;
            my $dst_path = File::Spec->catfile($runfiles, $rel_path);
            make_path(dirname($dst_path));
            copy($real_path, $dst_path)
                or die "Failed to copy '$real_path' to '$dst_path': $!\n";
        }
    }
    $ENV{RUNFILES_DIR} = $runfiles;
}

# Make sure RUNFILES_DIR is absolute
unless (File::Spec->file_name_is_absolute($runfiles)) {
    $runfiles = File::Spec->rel2abs($runfiles);
    $ENV{RUNFILES_DIR} = $runfiles;
}

# Build include paths relative to RUNFILES_DIR
my @include_paths = map { File::Spec->catfile($runfiles, $_) } @$includes;

# Get current Perl interpreter
my $perl = abs_path($^X);

# Build -I include flags
my @inc_flags = map { ('-I', $_) } @include_paths;

# Build the full command array
my @cmd = ($perl, @$perlopt, @inc_flags, $main_path, @extra_args);

# Debug output if RULES_PERL_DEBUG is set
if (defined $ENV{RULES_PERL_DEBUG}) {
    warn "[DEBUG] Subprocess command: @cmd\n";
}

# Run the command in a subprocess, exit with its code
my $exit = system(@cmd);
exit($exit >> 8);
