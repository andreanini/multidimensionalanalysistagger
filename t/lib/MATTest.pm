package MATTest;
# Shared helpers for the MAT test suite.

use strict;
use warnings;

use Cwd qw(abs_path);
use Exporter 'import';
use File::Basename qw(dirname);
use File::Copy qw(copy);
use File::Temp qw(tempdir);
use Test::More;

our @EXPORT_OK = qw($ROOT $CLI $GUI have_graph_modules have_java new_corpus run_cli read_csv dimensions_match);

our $ROOT = abs_path(dirname(__FILE__) . '/../..');
our $CLI  = "$ROOT/mat_cli.pl";
our $GUI  = "$ROOT/mat_gui.pl";

sub have_graph_modules {
	return eval { require GD; require Chart::ErrorBars; require Chart::Composite; require Data::Dump; 1 };
}

sub have_java {
	return system('java -version >/dev/null 2>&1') == 0;
}

# Copies the test corpus to a fresh temporary folder called "corpus", because
# MAT writes its results next to the input and edits the input texts.
sub new_corpus {
	my $base = tempdir('mat-test-XXXXXX', TMPDIR => 1, CLEANUP => !$ENV{MAT_TEST_KEEP});
	my $dir = "$base/corpus";
	mkdir $dir or die "mkdir $dir: $!";
	for my $f (qw(letter.txt report.txt story.txt)) {
		copy("$ROOT/t/data/corpus/$f", "$dir/$f") or die "copy $f: $!";
	}
	return $dir;
}

# Runs mat_cli.pl and returns (exit code, combined output).
sub run_cli {
	my @args = @_;
	my $pid = open(my $fh, '-|') // die "fork: $!";
	if ($pid == 0) {
		open STDERR, '>&', \*STDOUT;
		delete $ENV{MAT_STANFORD_DIR}; # always use the bundled tagger
		exec $^X, $CLI, @args;
		die "exec: $!";
	}
	local $/;
	my $out = <$fh> // '';
	close $fh;
	return ($? >> 8, $out);
}

sub read_csv {
	my ($file) = @_;
	open my $fh, '<', $file or return;
	my @rows;
	while (my $line = <$fh>) {
		$line =~ s/\r?\n$//;
		next unless length $line;
		push @rows, [split /,/, $line];
	}
	return \@rows;
}

# Compares a Dimensions_*.csv with the expected rows, numbers to 0.01.
sub dimensions_match {
	my ($file, $expected_rows, $name) = @_;
	my $got = read_csv($file) or return fail("$name: cannot read $file");
	my @got = @$got[1 .. $#$got];
	my @want = @$expected_rows;
	return is(scalar @got, scalar @want, "$name: number of rows") && do {
		my @diffs;
		for my $i (0 .. $#want) {
			my ($g, $w) = ($got[$i], $want[$i]);
			push @diffs, "row $i: name $g->[0] ne $w->[0]" if $g->[0] ne $w->[0];
			for my $c (1 .. 6) {
				push @diffs, "$w->[0] Dimension$c: got $g->[$c], expected $w->[$c]" if abs($g->[$c] - $w->[$c]) > 0.01;
			}
			push @diffs, "$w->[0] text type: got $g->[7], expected $w->[7]" if $g->[7] ne $w->[7];
		}
		ok(!@diffs, "$name: values as expected") or diag(join "\n", @diffs);
	};
}

1;
