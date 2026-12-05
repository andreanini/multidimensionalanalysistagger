# Full runs of mat_cli.pl with the bundled Stanford tagger: tagging, analysis,
# options, single files and the feature view. Needs Java; takes about ten seconds.

use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/lib";
use File::Copy qw(copy);
use File::Path qw(remove_tree);
use File::Temp qw(tempdir);
use Test::More;
use MATTest qw(run_cli new_corpus read_csv dimensions_match $ROOT);

plan skip_all => 'Perl modules GD, Chart and Data::Dump are not installed'
	unless MATTest::have_graph_modules();
plan skip_all => 'Java is not installed' unless MATTest::have_java();

# expected Dimension scores with the bundled tagger (as MAT for Windows)
my $expected = read_csv("$ROOT/t/data/expected_dimensions.csv");
my @expected = @$expected[1 .. $#$expected];
my %expected_row = map { $_->[0] => $_ } @expected;

my @dim_pngs = map { "Dimension${_}_corpus.png" } 1 .. 6;

#--- tag-analyze a folder -------------------------------------------------------
{
	my $corpus = new_corpus();
	open my $fh, '>', "$corpus/.DS_Store" or die; close $fh; # hidden files must be ignored

	my ($code, $out) = run_cli('tag-analyze', $corpus, '-q');
	is($code, 0, 'tag-analyze folder: succeeds') or diag($out);

	my $stats = "$corpus/MAT_corpus/Statistics";
	ok(-s "$corpus/ST_corpus/ST_$_.txt", "Stanford tagged $_.txt") for qw(letter report story);
	ok(-s "$corpus/MAT_corpus/${_}_MAT.txt", "MAT tagged $_.txt") for qw(letter report story);
	ok(-s "$stats/$_", "$_ written") for
		qw(Statistics_corpus.csv Zscores_corpus.csv Dimensions_corpus.csv Types_corpus.png), @dim_pngs;
	like($out, qr/^Statistics:\s+\Q$stats\E$/m, 'prints where the statistics are');

	dimensions_match("$stats/Dimensions_corpus.csv", \@expected, 'tag-analyze folder');

	my $rows = read_csv("$stats/Statistics_corpus.csv");
	is_deeply([map { $_->[0] } @$rows[1 .. 3]], [qw(letter report story)], 'texts in alphabetical order');
	ok(!grep({ $_ eq 'CC' } @{ $rows->[0] }), 'only VASW tags counted by default');

	open $fh, '<', "$corpus/letter.txt" or die;
	my $text = do { local $/; <$fh> };
	ok($text =~ /you're/ && $text !~ /\x{e2}\x{80}\x{99}/, 'curly apostrophe replaced in the input text');

	open $fh, '<', "$corpus/MAT_corpus/letter_MAT.txt" or die;
	my $mat = do { local $/; <$fh> };
	like($mat, qr/^hope_VPRT \[PRIV\] \[THATD\]$/m, 'MAT adds Biber tags (private verb, that-deletion)');
	like($mat, qr/^I_FPP1$/m, 'MAT tags first person pronouns');

	# a second run on the same folder is refused
	($code, $out) = run_cli('tag-analyze', $corpus, '-q');
	isnt($code, 0, 'second tag-analyze on the same folder: fails');
	like($out, qr/analysed already/, 'second tag-analyze: explains why');

	#--- analyze a MAT folder with all options --------------------------------------
	my $copy = tempdir('mat-test-XXXXXX', TMPDIR => 1, CLEANUP => !$ENV{MAT_TEST_KEEP}) . '/tagged';
	mkdir $copy or die;
	copy("$corpus/MAT_corpus/${_}_MAT.txt", $copy) or die for qw(letter report story);

	($code, $out) = run_cli('analyze', $copy, '-q', '--all-tags', '--zscore-correction', '--dims', '1,2', '--ttr', '50');
	is($code, 0, 'analyze with options: succeeds') or diag($out);
	ok(-e "$copy/Statistics/Dimension1_tagged.png" && -e "$copy/Statistics/Dimension2_tagged.png",
		'--dims 1,2: graphs for dimensions 1 and 2');
	ok(!grep({ -e "$copy/Statistics/Dimension${_}_tagged.png" } 3 .. 6), '--dims 1,2: no other dimension graphs');
	$rows = read_csv("$copy/Statistics/Statistics_tagged.csv");
	ok(grep({ $_ eq 'CC' } @{ $rows->[0] }), '--all-tags: Penn tags such as CC are counted too');

	remove_tree("$copy/Statistics");
	($code, $out) = run_cli('analyze', $copy, '-q', '--dims', 'none');
	is($code, 0, 'analyze --dims none: succeeds') or diag($out);
	ok(!grep({ -e "$copy/Statistics/Dimension${_}_tagged.png" } 1 .. 6), '--dims none: no dimension graphs');

	#--- progress output for front ends ------------------------------------------------
	remove_tree("$copy/Statistics");
	($code, $out) = run_cli('analyze', $copy, '--progress');
	is($code, 0, 'analyze --progress: succeeds') or diag($out);
	like($out, qr/^#progress range \d+$/m, '--progress: reports the progress range');
	like($out, qr/^#progress step 1$/m,    '--progress: reports progress steps');
	like($out, qr/^#status Counting tags of letter$/m, '--progress: reports the status');

	#--- inspect --------------------------------------------------------------------
	($code, $out) = run_cli('inspect', "$corpus/MAT_corpus/letter_MAT.txt", '--dims', '1');
	is($code, 0, 'inspect: succeeds') or diag($out);
	my $html = "$corpus/MAT_corpus/letter_MAT_features.html";
	ok(-s $html, 'inspect: feature view written');
	like($out, qr/\Q$html\E/, 'inspect: prints where the feature view is');
	open $fh, '<', $html or die;
	my $page = do { local $/; <$fh> };
	like($page, qr/<img src="\Q$ROOT\E\/logo\.png"/, 'inspect: logo linked with its full path');
	like($page, qr/<font color="red">hope/, 'inspect: Dimension 1 features highlighted');
}

#--- tag-analyze a single file --------------------------------------------------------
{
	my $corpus = new_corpus();
	my ($code, $out) = run_cli('tag-analyze', "$corpus/report.txt", '-q');
	is($code, 0, 'tag-analyze single file: succeeds') or diag($out);
	my $results = "$corpus/Results_report.txt";
	ok(-s "$results/report.txt", 'single file: copied into Results_report.txt');
	ok(-s "$results/MAT_report/report_MAT.txt", 'single file: MAT tagged');
	dimensions_match("$results/MAT_report/Statistics/Dimensions_report.csv", [$expected_row{report}], 'single file');

	($code, $out) = run_cli('tag', "$corpus/report.txt", '-q');
	isnt($code, 0, 'second run on the same file: fails');
	like($out, qr/analysed already/, 'second run on the same file: explains why');
}

done_testing;
