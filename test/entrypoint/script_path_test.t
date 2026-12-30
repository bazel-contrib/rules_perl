use strict;
use warnings;

use Test::More;

my $script = 'test/entrypoint/script_path_test.t';
plan skip_all => 'no runfiles tree' unless -f $script;

is($0, $script, '$0 is relative, as under prove');
is(__FILE__, $script, '__FILE__ is relative, as under prove');

done_testing();
