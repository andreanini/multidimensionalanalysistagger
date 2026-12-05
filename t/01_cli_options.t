# Command-line handling of mat_cli.pl: help, wrong input and missing tagger.
# Needs no Java; runs in a few seconds.

use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/lib";
use Test::More;
use MATTest qw(run_cli new_corpus);

plan skip_all => 'Perl modules GD, Chart and Data::Dump are not installed'
	unless MATTest::have_graph_modules();

my ($code, $out) = run_cli('--help');
is($code, 0, '--help exits with 0');
like($out, qr/Usage:.*tag-analyze/s, '--help shows the usage');

my $corpus = new_corpus();

my @cases = (
	[[],                                            qr/Usage:/,                               'no arguments'],
	[['frobnicate', $corpus],                       qr/unknown command 'frobnicate'/,          'unknown command'],
	[['tag', "$corpus/missing"],                    qr/does not exist/,                        'missing input'],
	[['analyze', $corpus, '--dims', '7'],           qr/--dims takes numbers from 1 to 6/,      'invalid dimension'],
	[['analyze', $corpus, '--ttr', '0'],            qr/--ttr must be a positive number/,       'invalid TTR length'],
	[['inspect', "$corpus/letter.txt"],             qr/only MAT tagged files/,                 'inspect needs a *_MAT.txt file'],
	[['tag', $corpus, '--stanford-dir', "$corpus/nope"], qr/Stanford tagger folder .* not found/, 'missing Stanford tagger folder'],
	[['tag', $corpus, '--model', "$corpus/nope.tagger"], qr/model not found/,                  'missing Stanford model'],
	[['analyze', $corpus],                          qr/other than MAT tagged texts/,           'analyze needs MAT tagged texts'],
);
for my $case (@cases) {
	my ($args, $expected, $name) = @$case;
	my ($c, $o) = run_cli(@$args);
	isnt($c, 0, "$name: fails");
	like($o, $expected, "$name: explains why");
}

ok(!-e "$corpus/ST_corpus" && !-e "$corpus/MAT_corpus" && !-e "$corpus/Statistics",
	'failed runs leave no result folders behind');

done_testing;
