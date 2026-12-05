#!/usr/bin/env perl
# Graphical front end for the Multidimensional Analysis Tagger (MAT) on Linux
# and macOS, built with Perl/Tk.
#
# It offers the same functions and settings as the Windows GUI (MAT.pl). The
# analysis itself runs in mat_cli.pl as a separate process, so the window stays
# responsive while texts are tagged and a run can be cancelled.

use strict;
use warnings;

use Cwd qw(abs_path);
use File::Basename qw(dirname);
use POSIX ();

our $VERSION = '1.3.3';

my $script_dir;
BEGIN { $script_dir = dirname(abs_path(__FILE__)); }

BEGIN {
	unless (eval { require Tk; Tk->import; require Tk::PNG; require Tk::ProgressBar;
	               require Tk::ROText; require Tk::Balloon; require Tk::LabFrame;
	               require Tk::DialogBox; 1 }) {
		print STDERR "MAT needs Perl/Tk for its window. Install it with\n"
		           . "  sudo apt install perl-tk   (Debian/Ubuntu)\n"
		           . "  cpanm Tk                   (other systems)\n"
		           . "or use the command-line version: perl mat_cli.pl --help\n";
		exit 1;
	}
}

my $cli = "$script_dir/mat_cli.pl";

#------------------------------------------------------------------------------
# State
#------------------------------------------------------------------------------
my $input        = '';
my $last_dir     = $ENV{HOME} // '.';
my $count_tags   = 'biber';   # 'biber' (only VASW tags) or 'all'
my $zscore       = 'no';
my $ttr          = 400;
my %dim          = map { $_ => 1 } 1 .. 6;
my $status_text  = 'Choose a text file or a folder of text files.';

my %run;          # pid, fh, buffer, command, error, result, cancelled
my $result_path;  # what "Open results" opens
my ($progress_max, $progress_pos) = (1, 0);

#------------------------------------------------------------------------------
# Window
#------------------------------------------------------------------------------
my $mw = MainWindow->new(-title => "MAT $VERSION - Multidimensional Analysis Tagger");
$mw->minsize(560, 520);

my $logo = eval { $mw->Photo(-file => "$script_dir/logo.png") };
$mw->iconimage($logo) if $logo;
my $balloon = $mw->Balloon;

# header
my $header = $mw->Frame->pack(-fill => 'x', -padx => 10, -pady => 8);
$header->Label(-image => $logo)->pack(-side => 'left') if $logo;
$header->Label(
	-text => "MAT - Multidimensional Analysis Tagger\nversion $VERSION",
	-font => '{Helvetica} 14 bold', -foreground => '#2B547E', -justify => 'left',
)->pack(-side => 'left', -padx => 12);

# input
my $in_frame = $mw->Frame->pack(-fill => 'x', -padx => 10, -pady => 4);
$in_frame->Label(-text => 'Input:')->pack(-side => 'left');
my $in_entry = $in_frame->Entry(-textvariable => \$input)->pack(-side => 'left', -fill => 'x', -expand => 1, -padx => 4);
my $b_file   = $in_frame->Button(-text => 'File...',   -command => \&choose_file)->pack(-side => 'left');
my $b_folder = $in_frame->Button(-text => 'Folder...', -command => \&choose_folder)->pack(-side => 'left', -padx => 2);
$balloon->attach($in_entry, -msg => 'A single plain text file OR a folder of only plain text files');

# actions, with the button images of the Windows version
my $act_frame = $mw->Frame->pack(-pady => 8);
my @action_buttons;
for my $a (
	['tag',         'Tag',           'tag_img.bmp',      'Tag a text or a folder of texts'],
	['analyze',     'Analyze',       'count_img.bmp',    'Analyze a MAT tagged text or a folder of MAT tagged texts'],
	['tag-analyze', 'Tag & Analyze', 'tagcount_img.bmp', 'Tag and analyze a text or a folder of texts'],
	['inspect',     'Inspect',       'src_img.bmp',      'Inspect a MAT tagged text (*_MAT.txt) for Dimensions features'],
) {
	my ($cmd, $label, $img_file, $tip) = @$a;
	my $img = eval { $mw->Photo(-file => "$script_dir/$img_file") };
	my $b = $act_frame->Button(
		-text => $label, ($img ? (-image => $img, -compound => 'top') : ()),
		-width => 110, -command => sub { start_run($cmd) },
	)->pack(-side => 'left', -padx => 6);
	$b->configure(-width => 12) unless $img; # text-only buttons are sized in characters
	$balloon->attach($b, -msg => $tip);
	push @action_buttons, $b;
}

# settings
my $set = $mw->LabFrame(-label => 'Settings', -labelside => 'acrosstop')->pack(-fill => 'x', -padx => 10, -pady => 4);

my $row = $set->Frame->pack(-anchor => 'w');
$row->Label(-text => 'Count:', -width => 22, -anchor => 'w')->pack(-side => 'left');
$row->Radiobutton(-text => 'Only VASW tags', -variable => \$count_tags, -value => 'biber')->pack(-side => 'left');
$row->Radiobutton(-text => 'All tags',       -variable => \$count_tags, -value => 'all')->pack(-side => 'left');

$row = $set->Frame->pack(-anchor => 'w');
$row->Label(-text => 'Z-score correction:', -width => 22, -anchor => 'w')->pack(-side => 'left');
$row->Radiobutton(-text => 'Yes', -variable => \$zscore, -value => 'yes')->pack(-side => 'left');
$row->Radiobutton(-text => 'No',  -variable => \$zscore, -value => 'no')->pack(-side => 'left');

$row = $set->Frame->pack(-anchor => 'w');
$row->Label(-text => 'Tokens for type/token ratio:', -width => 22, -anchor => 'w')->pack(-side => 'left');
$row->Entry(-textvariable => \$ttr, -width => 6)->pack(-side => 'left');

$row = $set->Frame->pack(-anchor => 'w');
$row->Label(-text => 'Dimensions:', -width => 22, -anchor => 'w')->pack(-side => 'left');
$row->Checkbutton(-text => $_, -variable => \$dim{$_})->pack(-side => 'left') for 1 .. 6;
$balloon->attach($row, -msg => 'Dimensions to plot (Analyze) or to highlight (Inspect)');

# progress and status
my $prog = $mw->ProgressBar(
	-from => 0, -to => 100, -variable => \my $prog_value, -height => 16,
	-colors => [0, '#00FF55'], -troughcolor => '#DDDDDD',
)->pack(-fill => 'x', -padx => 10, -pady => [8, 2]);
$mw->Label(-textvariable => \$status_text, -anchor => 'w')->pack(-fill => 'x', -padx => 10);

# log
my $log = $mw->Scrolled('ROText', -scrollbars => 'oe', -height => 8, -wrap => 'word')
	->pack(-fill => 'both', -expand => 1, -padx => 10, -pady => 4);
$log->tagConfigure('error', -foreground => 'red');
$log->tagConfigure('info',  -foreground => '#2B547E');

# bottom buttons
my $bottom   = $mw->Frame->pack(-fill => 'x', -padx => 10, -pady => [0, 8]);
my $b_quit   = $bottom->Button(-text => 'Quit',         -command => \&quit)->pack(-side => 'right');
my $b_open   = $bottom->Button(-text => 'Open results', -command => \&open_results, -state => 'disabled')->pack(-side => 'right', -padx => 4);
my $b_cancel = $bottom->Button(-text => 'Cancel',       -command => \&cancel_run,   -state => 'disabled')->pack(-side => 'right');

$mw->protocol('WM_DELETE_WINDOW', \&quit);

MainLoop();

#------------------------------------------------------------------------------
# Choosing input
#------------------------------------------------------------------------------
sub choose_file {
	my $f = $mw->getOpenFile(
		-initialdir => $last_dir,
		-filetypes  => [['Text files', ['.txt', '.TXT']], ['All files', '*']],
	);
	return unless defined $f && length $f;
	$input = $f;
	$last_dir = dirname($f);
}

sub choose_folder {
	my $d = $mw->chooseDirectory(-initialdir => $last_dir, -title => 'Choose a folder of plain text files');
	return unless defined $d && length $d;
	$input = $d;
	$last_dir = $d;
}

#------------------------------------------------------------------------------
# Running mat_cli.pl
#------------------------------------------------------------------------------
sub start_run {
	my ($cmd) = @_;
	return if $run{pid};

	(my $path = $input) =~ s/^\s+|\s+$//g;
	return error_box('Please choose a file or a folder first.') unless length $path;
	return error_box("$path does not exist.") unless -e $path;
	return error_box('Only MAT tagged files (*_MAT.txt) can be inspected.')
		if $cmd eq 'inspect' && !(-f $path && $path =~ /_MAT\.txt$/);
	return error_box('Tokens for type/token ratio must be a positive whole number.')
		unless $ttr =~ /^\s*\d+\s*$/ && $ttr > 0;
	my @dims = grep { $dim{$_} } 1 .. 6;

	my @args = ($cmd, $path, '--progress', '--ttr', $ttr + 0);
	push @args, '--all-tags'          if $count_tags eq 'all';
	push @args, '--zscore-correction' if $zscore eq 'yes';
	push @args, '--dims', join(',', @dims) if @dims;
	# no dimension ticked: plot or highlight nothing, as in the Windows version
	push @args, '--dims', 'none' unless @dims;

	pipe(my $reader, my $writer) or return error_box("Cannot start the analysis: $!");
	my $pid = fork;
	return error_box("Cannot start the analysis: $!") unless defined $pid;

	if ($pid == 0) { # child: own process group, so Cancel also stops Java
		close $reader;
		POSIX::setpgid(0, 0);
		open STDOUT, '>&', $writer;
		open STDERR, '>&', $writer;
		{ exec $^X, $cli, @args };
		print STDERR "Error: cannot run $cli: $!\n";
		POSIX::_exit(127);
	}

	close $writer;
	%run = (pid => $pid, fh => $reader, buffer => '', command => $cmd);
	$result_path = undef;
	($progress_max, $progress_pos, $prog_value) = (1, 0, 0);
	$status_text = 'Starting...';
	$log->delete('1.0', 'end');
	$log->insert('end', "mat_cli.pl @args\n", 'info');
	set_busy(1);

	$mw->fileevent($reader, readable => \&read_output);
}

sub read_output {
	my $n = sysread($run{fh}, my $chunk, 65536);
	if ($n) {
		$run{buffer} .= $chunk;
		while ($run{buffer} =~ s/^(.*?)\r?\n//) { handle_line($1); }
		return;
	}
	# end of output: the process has finished
	handle_line($run{buffer}) if length $run{buffer};
	$mw->fileevent($run{fh}, readable => '');
	close $run{fh};
	waitpid($run{pid}, 0);
	finish_run($?);
}

sub handle_line {
	my ($line) = @_;
	if ($line =~ /^#status (.*)/) {
		$status_text = $1;
		$log->insert('end', "$1\n");
	} elsif ($line =~ /^#progress (range|step|pos) (-?\d+)/) {
		if    ($1 eq 'range') { ($progress_max, $progress_pos) = ($2 > 0 ? $2 : 1, 0); }
		elsif ($1 eq 'step')  { $progress_pos += $2; }
		else                  { $progress_pos = $2; }
		my $v = 100 * $progress_pos / $progress_max;
		$prog_value = $v > 100 ? 100 : $v < 0 ? 0 : $v;
	} elsif ($line =~ /^Error: (.*)/) {
		$run{error} = $1;
		$log->insert('end', "$line\n", 'error');
	} else {
		if ($line =~ /^(?:Tagged texts|Statistics):\s+(.+)/ || $line =~ /^Feature view written to (.+)/) {
			$run{result} = $1;
		}
		$log->insert('end', "$line\n");
	}
	$log->see('end');
}

sub finish_run {
	my ($wait_status) = @_;
	my %done = %run;
	%run = ();
	set_busy(0);

	if ($done{cancelled}) {
		$status_text = 'Cancelled.';
		$prog_value = 0;
		$log->insert('end', "Cancelled.\n", 'error');
		$log->insert('end', "Results may be incomplete; move or delete them before running again.\n", 'error');
	} elsif ($wait_status == 0) {
		$prog_value = 100;
		$result_path = $done{result};
		$status_text = $done{command} eq 'inspect' ? 'Feature view created.'
		             : $done{command} eq 'tag'     ? 'Tagging completed.'
		             :                               'Analysis completed.';
		$b_open->configure(-state => 'normal') if defined $result_path;
		open_results() if $done{command} eq 'inspect'; # the Windows version opens the page too
	} else {
		$prog_value = 0;
		$status_text = 'The analysis stopped with an error.';
		error_box($done{error} // 'The analysis stopped with an error. See the messages in the window.');
	}
	$log->see('end');
}

sub cancel_run {
	return unless $run{pid};
	$run{cancelled} = 1;
	kill 'TERM', -$run{pid}; # the whole process group: mat_cli.pl and Java
	$status_text = 'Cancelling...';
}

sub set_busy {
	my ($busy) = @_;
	my $state = $busy ? 'disabled' : 'normal';
	$_->configure(-state => $state) for @action_buttons, $b_file, $b_folder;
	$b_cancel->configure(-state => $busy ? 'normal' : 'disabled');
	$b_open->configure(-state => 'disabled') if $busy;
}

#------------------------------------------------------------------------------
# Helpers
#------------------------------------------------------------------------------
sub open_results {
	return unless defined $result_path;
	my $opener = $^O eq 'darwin' ? 'open' : 'xdg-open';
	# open in the background without waiting; the double fork leaves no zombie
	my $pid = fork;
	return unless defined $pid;
	if ($pid == 0) {
		if (fork == 0) {
			open STDOUT, '>', '/dev/null';
			open STDERR, '>', '/dev/null';
			{ exec $opener, $result_path };
			POSIX::_exit(127);
		}
		POSIX::_exit(0);
	}
	waitpid($pid, 0);
}

sub error_box {
	my ($msg) = @_;
	my $box = $mw->DialogBox(-title => 'MAT - Error', -buttons => ['OK'], -default_button => 'OK');
	$box->add('Label', -text => $msg, -wraplength => 420, -justify => 'left', -foreground => '#B00000')
		->pack(-padx => 16, -pady => 12);
	$box->Show;
	return;
}

sub quit {
	if ($run{pid}) {
		my $box = $mw->DialogBox(-title => 'MAT', -buttons => ['Stop and quit', 'Continue'], -default_button => 'Continue');
		$box->add('Label', -text => 'An analysis is still running. Stop it and quit?')->pack(-padx => 16, -pady => 12);
		return unless ($box->Show // '') eq 'Stop and quit';
		kill 'TERM', -$run{pid};
		waitpid($run{pid}, 0);
	}
	$mw->destroy;
}
