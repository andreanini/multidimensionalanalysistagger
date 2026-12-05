#!/usr/bin/env perl
# Command-line front end for the Multidimensional Analysis Tagger (MAT).
#
# It drives the same analysis modules as the Windows GUI (MAT.pl): Tagger_MAT.pl,
# count_only.pl, calc_dimensions.pl, dimensions_graph.pl, texttype_graph.pl and
# concordancer.pl. The GUI widgets those modules talk to are replaced by small
# stand-in objects whose state comes from command-line options.

use strict;
use warnings;

use Cwd qw(abs_path getcwd);
use File::Basename qw(dirname basename);
use File::Copy qw(copy);
use File::Spec;
use Getopt::Long qw(:config no_ignore_case bundling);
use Symbol qw(qualify_to_ref);

our $VERSION = '1.3.3';

my $script_dir;
BEGIN { $script_dir = dirname(abs_path(__FILE__)); }
use lib $script_dir; # the modules are loaded with require 'x.pl', and '.' is no longer in @INC

#------------------------------------------------------------------------------
# Directory listing
#
# The modules read directories with "@files = readdir(DR)" and then start at
# index 2, assuming "." and ".." come first. That holds on Windows (NTFS) but not
# on Linux filesystems, where the order is arbitrary. This override returns "."
# and ".." first, then the remaining entries sorted, and leaves out hidden files
# (.DS_Store and the like), which would otherwise abort the run.
#------------------------------------------------------------------------------
BEGIN {
	*CORE::GLOBAL::readdir = sub (*) {
		my $dh = qualify_to_ref(shift, caller);
		return CORE::readdir($dh) unless wantarray;
		my @entries = grep { !/^\./ } CORE::readdir($dh);
		return ('.', '..', sort @entries);
	};
}

#------------------------------------------------------------------------------
# Stand-ins for the Win32::GUI widgets
#------------------------------------------------------------------------------
package MAT::CLI::Widget;

sub new { my ($class, %args) = @_; return bless {%args}, $class; }

# status label
sub Change {
	my ($self, %args) = @_;
	my $text = $args{-text};
	return if !defined $text || $text =~ /^\s*$/;
	if ($self->{machine}) { print STDOUT "#status $text\n"; return; }
	return if $self->{quiet};
	print STDERR "$text\n";
}

# progress bar: silent, or "#progress ..." lines on STDOUT for front ends (--progress)
sub SetRange { my ($self, $min, $max) = @_; print STDOUT "#progress range $max\n" if $self->{machine}; }
sub DeltaPos { my ($self, $step)      = @_; print STDOUT "#progress step $step\n" if $self->{machine}; }
sub SetPos   { my ($self, $pos)       = @_; print STDOUT "#progress pos $pos\n"   if $self->{machine}; }

# dialog windows
sub Show    { }
sub Hide    { }
sub DoModal { }

# checkboxes and radio buttons
sub GetCheck { return $_[0]{checked} ? 1 : 0; }

package main;

#------------------------------------------------------------------------------
# Globals shared with the analysis modules (they all live in package main)
#------------------------------------------------------------------------------
our ($dir, $input_dir, $file_name, $corpus_name, @folders);
our ($status, $progress_bar, $prompt_window, $concordance_window, $dimensions_window);
our ($rb_biber, $rb_all, $correction_yes, $correction_no);
our ($db_dim1, $db_dim2, $db_dim3, $db_dim4, $db_dim5, $db_dim6);
our ($cb_dim1, $cb_dim2, $cb_dim3, $cb_dim4, $cb_dim5, $cb_dim6);
our ($tokens_for_ttr, $stanford_jar, $stanford_model, $java_mem);

sub usage {
	my ($exit) = @_;
	print <<"USAGE";
MAT $VERSION - Multidimensional Analysis Tagger (command line)

Usage:
  $0 tag          PATH [options]   tag a .txt file or a folder of .txt files
  $0 analyze      PATH [options]   analyse a MAT tagged file or folder (*_MAT.txt)
  $0 tag-analyze  PATH [options]   tag, then analyse
  $0 inspect      FILE [options]   HTML view of the Dimension features of one *_MAT.txt file

Analysis options:
  --all-tags             count all tags (default: only Biber's VASW tags)
  --zscore-correction    apply the z-score correction
  --ttr N                tokens used for the type/token ratio (default: 400)
  --dims LIST            dimensions to plot or highlight, e.g. 1,3,5, or none
                         (default: 1-6)

Stanford tagger options (tag, tag-analyze):
  --stanford-dir DIR     folder holding the Stanford POS tagger
                         (default: \$MAT_STANFORD_DIR, else standford-tagger/
                         in the MAT folder, else the MAT folder itself)
  --stanford-jar FILE    tagger jar (default: stanford-postagger.jar in that folder)
  --model FILE           tagger model (default: wsj-0-18-left3words.tagger, or
                         models/english-left3words-distsim.tagger if that is missing)
  --java-mem SIZE        Java heap for the tagger (default: 1g)

General:
  -q, --quiet            only print errors
      --progress         print status and progress as "#status ..." and
                         "#progress ..." lines on stdout (for front ends)
  -h, --help             show this help

Results are written next to the input, as in the Windows version:
  folder input  ->  FOLDER/ST_<name>, FOLDER/MAT_<name>, .../Statistics
  file input    ->  Results_<file>.txt/ next to the file
USAGE
	exit $exit;
}

#------------------------------------------------------------------------------
# Options
#------------------------------------------------------------------------------
my %opt = (ttr => 400, 'java-mem' => '1g', dims => '1,2,3,4,5,6');
GetOptions(\%opt,
	'all-tags', 'zscore-correction', 'ttr=i', 'dims=s',
	'stanford-dir=s', 'stanford-jar=s', 'model=s', 'java-mem=s',
	'quiet|q', 'progress', 'help|h',
) or usage(2);
usage(0) if $opt{help};

my ($command, $path) = @ARGV;
usage(2) unless defined $command && defined $path && @ARGV == 2;
my %commands = map { $_ => 1 } qw(tag analyze tag-analyze inspect);
fail("unknown command '$command'") unless $commands{$command};
fail("--ttr must be a positive number") unless $opt{ttr} > 0;

my %dims;
for my $d ($opt{dims} eq 'none' ? () : split /\s*,\s*/, $opt{dims}) {
	fail("--dims takes numbers from 1 to 6, got '$d'") unless $d =~ /^[1-6]$/;
	$dims{$d} = 1;
}

-e $path or fail("$path does not exist");
$path = abs_path($path);

#------------------------------------------------------------------------------
# Wire up the stand-in widgets
#------------------------------------------------------------------------------
my $widget = sub { MAT::CLI::Widget->new(@_) };

$| = 1 if $opt{progress}; # front ends read the lines as they come
$status            = $widget->(quiet => $opt{quiet}, machine => $opt{progress});
$progress_bar      = $widget->(machine => $opt{progress});
$prompt_window     = $widget->();
$concordance_window = $widget->();
$dimensions_window = $widget->();

$rb_biber       = $widget->(checked => !$opt{'all-tags'});
$rb_all         = $widget->(checked =>  $opt{'all-tags'});
$correction_yes = $widget->(checked =>  $opt{'zscore-correction'});
$correction_no  = $widget->(checked => !$opt{'zscore-correction'});

($db_dim1, $db_dim2, $db_dim3, $db_dim4, $db_dim5, $db_dim6) = map { $widget->(checked => $dims{$_}) } 1 .. 6;
($cb_dim1, $cb_dim2, $cb_dim3, $cb_dim4, $cb_dim5, $cb_dim6) = map { $widget->(checked => $dims{$_}) } 1 .. 6;

$tokens_for_ttr = $opt{ttr};

#------------------------------------------------------------------------------
# Compatibility with Graphics::Toolkit::Color 2.x
#
# Chart up to at least v2.403.9 calls $color->rgb on Graphics::Toolkit::Color
# objects. Graphics::Toolkit::Color 2.00 removed that method in favour of
# values(), which returns the same (red, green, blue) list. Distributions that
# ship the latest of both (e.g. Manjaro, Arch, CPAN) therefore fail with
# 'Can't locate object method "rgb" via package "Graphics::Toolkit::Color"'.
# Older Chart releases (e.g. Debian/Ubuntu) do not use the module at all.
#------------------------------------------------------------------------------
if (eval { require Graphics::Toolkit::Color; 1 }
	&& !Graphics::Toolkit::Color->can('rgb')
	&& Graphics::Toolkit::Color->can('values')) {
	no strict 'refs';
	*{'Graphics::Toolkit::Color::rgb'} = sub { $_[0]->values(in => 'RGB', as => 'list') };
}

#------------------------------------------------------------------------------
# Run
#------------------------------------------------------------------------------
require 'Tagger_MAT.pl';
require 'count_only.pl';
require 'concordancer.pl';

my $ok = eval {
	if ($command eq 'inspect') {
		run_inspect();
	} else {
		setup_stanford() if $command =~ /^tag/;
		prepare_input($command);
		if ($command =~ /^tag/) {
			Tagger_MAT();
			check_stanford_output();
			print "Tagged texts: $dir\n";
		}
		if ($command =~ /analyze$/) {
			count_only();
			print "Statistics:   $dir/Statistics\n";
		}
	}
	1;
};
unless ($ok) {
	my $err = $@;
	$err =~ s/\s+$//;
	fail($err);
}
exit 0;

#------------------------------------------------------------------------------
# Helpers
#------------------------------------------------------------------------------
sub fail {
	my ($msg) = @_;
	print STDERR "Error: $msg\n";
	exit 1;
}

# Same rules as the GUI buttons: a single .txt file is copied into a
# Results_<file> folder next to it; a folder is analysed in place.
sub prepare_input {
	my ($cmd) = @_;

	@folders = split m{/}, $path;

	if (-f $path) {
		fail("$path is not a .txt file") unless $path =~ /\.txt$/i;

		$input_dir = dirname($path) . '/';
		$dir = $input_dir . 'Results_' . basename($path);
		fail("$path has been analysed already ($dir exists). Move the old results elsewhere to run a new analysis.") if -e $dir;

		mkdir $dir or fail("cannot create $dir: $!");
		copy($path, $dir) or fail("cannot copy $path to $dir: $!");

		$folders[$#folders] =~ s/\.txt$//i;
		$corpus_name = $folders[$#folders];
	} else {
		$dir = $path;
		$input_dir = $path;
		$corpus_name = $folders[$#folders];

		my $previous = $cmd eq 'analyze' ? "$dir/Statistics" : "$dir/ST_$corpus_name";
		fail("this corpus has been analysed already ($previous exists). Move the old results elsewhere to run a new analysis.") if -e $previous;
	}
}

sub run_inspect {
	fail("$path is not a file") unless -f $path;
	fail("only MAT tagged files (*_MAT.txt) can be inspected") unless $path =~ /_MAT\.txt$/;

	$dir = $path;
	@folders = split m{/}, $path;
	$input_dir = dirname($path);
	($file_name = basename($path)) =~ s/\.txt$//i;

	local $0 = "$script_dir/" . basename($0); # the HTML page links logo.png next to the script

	Concordancer();
}

sub setup_stanford {
	my $sdir = $opt{'stanford-dir'} // $ENV{MAT_STANFORD_DIR}
		// (-d "$script_dir/standford-tagger" ? "$script_dir/standford-tagger" : $script_dir);
	-d $sdir or fail("Stanford tagger folder $sdir not found (use --stanford-dir or MAT_STANFORD_DIR)");
	$sdir = abs_path($sdir);

	my $jar = $opt{'stanford-jar'} // "$sdir/stanford-postagger.jar";
	-f $jar or fail("Stanford tagger jar not found: $jar (use --stanford-jar)");

	my $model = $opt{model};
	unless (defined $model) {
		($model) = grep { -f } map { "$sdir/$_" } qw(
			wsj-0-18-left3words.tagger
			models/wsj-0-18-left3words.tagger
			models/english-left3words-distsim.tagger
		);
		fail("no Stanford tagger model found in $sdir (use --model)") unless defined $model;
	}
	-f $model or fail("Stanford tagger model not found: $model");

	system('java -version >/dev/null 2>&1') == 0 or fail("java not found; the Stanford tagger needs a Java runtime");

	$stanford_jar   = abs_path($jar);
	$stanford_model = abs_path($model);
	$java_mem       = $opt{'java-mem'};
	fail("--java-mem must look like 300m or 1g") unless $java_mem =~ /^\d+[kmgKMG]?$/;
}

# Tagger_MAT ignores the exit status of java. An empty Stanford output means
# the tagger failed, and the MAT files built from it would be empty too.
sub check_stanford_output {
	(my $base = $dir) =~ s{/MAT_[^/]+$}{};
	my $st_dir = "$base/ST_$folders[$#folders]";
	opendir(my $dh, $st_dir) or fail("cannot read $st_dir: $!");
	my @empty = grep { /\.txt$/i && -z "$st_dir/$_" } readdir($dh);
	closedir $dh;
	fail("the Stanford tagger produced no output for: @empty (see the Java messages above)") if @empty;
}
