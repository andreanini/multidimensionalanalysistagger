# The Perl/Tk window mat_gui.pl, driven through its widgets: running an
# analysis, error dialogs, opening results, Inspect and Cancel.
#
# Runs on a virtual X display (Xvfb, package xvfb) so that no windows appear
# on the screen; set MAT_TEST_DISPLAY (e.g. :0) to watch it on a real display
# instead. Needs Perl/Tk and Java; takes about ten seconds.

use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/lib";
use File::Temp qw(tempdir);
use POSIX ();
use Test::More;
use MATTest qw(new_corpus read_csv dimensions_match $ROOT $GUI);

plan skip_all => 'Perl/Tk is not installed' unless eval { require Tk; 1 };
plan skip_all => 'Perl modules GD, Chart and Data::Dump are not installed'
	unless MATTest::have_graph_modules();
plan skip_all => 'Java is not installed' unless MATTest::have_java();

#--- display ---------------------------------------------------------------------
my ($display, $xvfb_pid) = ($ENV{MAT_TEST_DISPLAY});
unless ($display) {
	my ($xvfb) = grep { -x } map { "$_/Xvfb" } split /:/, $ENV{PATH};
	plan skip_all => 'needs Xvfb (package xvfb) or MAT_TEST_DISPLAY' unless $xvfb;
	for my $n (90 .. 140) {
		next if -e "/tmp/.X11-unix/X$n" || -e "/tmp/.X$n-lock";
		$xvfb_pid = fork // die "fork: $!";
		if ($xvfb_pid == 0) {
			open STDOUT, '>', '/dev/null'; open STDERR, '>', '/dev/null';
			{ exec $xvfb, ":$n", '-screen', '0', '1024x768x24', '-nolisten', 'tcp' };
			POSIX::_exit(127);
		}
		for (1 .. 50) { last if -e "/tmp/.X11-unix/X$n"; select undef, undef, undef, 0.1 }
		if (-e "/tmp/.X11-unix/X$n") { $display = ":$n"; last }
		kill 'TERM', $xvfb_pid; waitpid $xvfb_pid, 0; undef $xvfb_pid;
	}
	plan skip_all => 'could not start Xvfb' unless $display;
}
END { if ($xvfb_pid) { kill 'TERM', $xvfb_pid; waitpid $xvfb_pid, 0 } }
$ENV{DISPLAY} = $display;
delete $ENV{MAT_STANFORD_DIR};

# record what the GUI asks the desktop to open instead of opening it
my $bin = tempdir('mat-test-XXXXXX', TMPDIR => 1, CLEANUP => 1);
my $opened_log = "$bin/opened.txt";
for my $opener (qw(xdg-open open)) {
	open my $fh, '>', "$bin/$opener" or die;
	print $fh "#!/bin/sh\necho \"\$1\" >> '$opened_log'\n";
	close $fh;
	chmod 0755, "$bin/$opener";
}
$ENV{PATH} = "$bin:$ENV{PATH}";

sub opened { open my $fh, '<', $opened_log or return (); chomp(my @l = <$fh>); return @l }

#--- test data ---------------------------------------------------------------------
my $expected = read_csv("$ROOT/t/data/expected_dimensions.csv");
my @expected = @$expected[1 .. $#$expected];
my $corpus = new_corpus();
my $big = new_corpus(); # many texts, to have time to cancel
for my $i (1 .. 8) { system('cp', "$ROOT/t/data/corpus/report.txt", "$big/report$i.txt") == 0 or die }

#--- driving the window -----------------------------------------------------------------
my ($mw, @dialogs);

sub find_w {
	my ($w, $pred) = @_;
	return $w if $pred->($w);
	for ($w->children) { my $r = find_w($_, $pred); return $r if $r }
	return;
}
sub button {
	my ($text, $in) = @_;
	return find_w($in // $mw, sub { $_[0]->isa('Tk::Button') && (eval { $_[0]->cget('-text') } // '') eq $text })
		|| die "no button '$text'";
}
sub state_of { button($_[0])->cget('-state') }
sub entry    { find_w($mw, sub { ref($_[0]) eq 'Tk::Entry' }) }
sub status   { my $l = find_w($mw, sub { $_[0]->isa('Tk::Label') && defined eval { $_[0]->cget('-textvariable') } }); $l->cget('-text') }
sub set_input { my $e = entry(); $e->delete(0, 'end'); $e->insert(0, $_[0]) }
sub running  { state_of('Cancel') eq 'normal' }

# closes every dialog that appears and remembers its text
sub watch_dialogs {
	for my $d (grep { $_->isa('Tk::DialogBox') && $_->ismapped } $mw->children) {
		my $label = find_w($d, sub { ref($_[0]) eq 'Tk::Label' });
		push @dialogs, $label ? $label->cget('-text') : '';
		button('OK', $d)->invoke;
	}
	$mw->after(150, \&watch_dialogs);
}

# each step returns 'wait' to be called again later
my @steps = (
	sub {
		ok(Tk::Exists($mw), 'window opens');
		ok(eval { button($_) }, "button '$_' present") for 'Tag', 'Analyze', 'Tag & Analyze', 'Inspect';
		is(state_of('Cancel'), 'disabled', 'Cancel disabled while idle');
		is(state_of('Open results'), 'disabled', 'Open results disabled before a run');
		button('Tag & Analyze')->invoke;
		is($dialogs[-1], 'Please choose a file or a folder first.', 'no input: error dialog');
	},
	sub {
		set_input($corpus);
		button('Tag & Analyze')->invoke;
		ok(running(), 'Tag & Analyze: run started, Cancel enabled');
		is(state_of('Tag'), 'disabled', 'action buttons disabled while running');
	},
	sub {
		return 'wait' if running();
		is(status(), 'Analysis completed.', 'Tag & Analyze: completed');
		dimensions_match("$corpus/MAT_corpus/Statistics/Dimensions_corpus.csv", \@expected, 'GUI Tag & Analyze');
		is(state_of('Open results'), 'normal', 'Open results enabled after the run');
		button('Open results')->invoke;
	},
	sub {
		return 'wait' unless opened();
		is((opened())[-1], "$corpus/MAT_corpus/Statistics", 'Open results opens the Statistics folder');
		my $before = @dialogs;
		button('Tag & Analyze')->invoke;
		$mw->{_dialogs_before} = $before;
	},
	sub {
		return 'wait' if running() || @dialogs == $mw->{_dialogs_before};
		like($dialogs[-1], qr/analysed already/, 'second run on the same folder: error dialog');
		is(status(), 'The analysis stopped with an error.', 'second run: status shows the error');
		set_input("$corpus/letter.txt");
		button('Inspect')->invoke;
		like($dialogs[-1], qr/Only MAT tagged files/, 'Inspect on a plain text: error dialog');
		set_input("$corpus/MAT_corpus/letter_MAT.txt");
		button('Inspect')->invoke;
	},
	sub {
		return 'wait' if running() || (opened())[-1] !~ /\.html$/;
		is(status(), 'Feature view created.', 'Inspect: completed');
		is((opened())[-1], "$corpus/MAT_corpus/letter_MAT_features.html", 'Inspect opens the feature view');
		set_input($big);
		button('Tag')->invoke;
		$mw->{_started} = time;
	},
	sub {
		return 'wait' unless -s "$big/ST_corpus/ST_report1.txt" || time - $mw->{_started} > 30;
		button('Cancel')->invoke;
	},
	sub {
		return 'wait' if running();
		is(status(), 'Cancelled.', 'Cancel: run stopped');
		my @left = grep { /MaxentTagger|mat_cli\.pl/ && /\Q$big\E/ } `ps -eo args`;
		is(scalar @left, 0, 'Cancel: no tagger processes left') or diag(@left);
		opendir my $dh, "$big/ST_corpus"; my $done = grep { /\.txt$/ } readdir $dh;
		cmp_ok($done, '<', 11, 'Cancel: not all texts were tagged');
		is(state_of('Tag'), 'normal', 'action buttons enabled again');
		$mw->destroy;
		return;
	},
);

sub run_steps {
	return unless @steps && Tk::Exists($mw);
	my $r = $steps[0]->();
	if (($r // '') eq 'wait') { $mw->after(200, \&run_steps) }
	else                      { shift @steps; $mw->after(50, \&run_steps) if @steps }
}

my $real_mainloop = \&Tk::MainLoop;
{
	no warnings 'redefine';
	*Tk::MainLoop = sub {
		($mw) = Tk::MainWindow->Existing;
		$mw->after(150, \&watch_dialogs);
		$mw->after(300, \&run_steps);
		$mw->after(180_000, sub { fail('timeout'); $mw->destroy });
		$real_mainloop->();
	};
}

local @ARGV = ();
do $GUI;
die $@ if $@;
is(scalar @steps, 0, 'all steps ran');

done_testing;
