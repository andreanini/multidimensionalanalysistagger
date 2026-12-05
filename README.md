# The Multidimensional Analysis Tagger v 1.3.3 for Windows

The Multidimensional Analysis Tagger (MAT) is a program that replicates Biber's (1988) Variation across Speech and Writing tagger for the multidimensional functional analysis of English texts, generally applied for studies on text type or genre variation. The program can generate a grammatically annotated version of the corpus selected as well as the statistics needed to perform a text-type or genre analysis. The program plots the input text or corpus on Biber’s (1988) Dimensions and it determines its closest text type, as proposed by Biber (1989) A Typology of English Texts. Finally, the program offers a tool for visualising the Dimensions features of an input text. More information about the tagger can be found in the manual at the official website of MAT: https://sites.google.com/site/multidimensionaltagger

MAT is based on the Stanford Tagger. More information on the Stanford Tagger can be obtained from: http://nlp.stanford.edu/software/tagger.shtml. The Stanford Tagger or a corpus of Stanford Tagger tagged texts is required to run MAT.

When citing the code, please use the following book chapter:

Nini, A. (2019). The Multi-Dimensional Analysis Tagger. In Berber Sardinha, T. & Veirano Pinto M. (eds), ["Multi-Dimensional Analysis: Research Methods and Current Issues"](https://www.bloomsbury.com/uk/multi-dimensional-analysis-9781350023840/), 67-94, London; New York: Bloomsbury Academic.
[[Download pre-print]](https://niniandrea.files.wordpress.com/2019/06/pre-print-the-multidimensional-analysis-tagger.pdf)

## Linux and macOS: command-line and graphical version

`mat_cli.pl` (command line) and `mat_gui.pl` (window) run the same analysis as MAT for Windows.

### Dependencies

| Dependency | Needed for | Debian/Ubuntu package |
|---|---|---|
| Perl 5 | everything | `perl` (usually preinstalled) |
| Perl module `GD` | graphs | `libgd-perl` |
| Perl module `Chart` | graphs | `libchart-perl` |
| Perl module `Data::Dump` | graphs | `libdata-dump-perl` |
| Perl/Tk (`Tk`) | the graphical version `mat_gui.pl` only | `perl-tk` |
| Java runtime | tagging (`tag`, `tag-analyze`) | `default-jre-headless` |

All other Perl modules the programs use (`Encode::Guess`, `Getopt::Long`, `File::Copy`, `POSIX` and others) come with Perl. The Stanford POS tagger does not need to be installed separately: the same version as in MAT for Windows is included in `standford-tagger/` (see below). Tested with Perl 5.34 and OpenJDK 11 on Ubuntu 22.04.

Newer releases of `Chart` (from v2.403) use the module `Graphics::Toolkit::Color`, whose version 2.00 removed a method that `Chart` still calls. Systems that install the latest of both, such as Manjaro, Arch Linux or a CPAN installation, would otherwise fail with `Can't locate object method "rgb" via package "Graphics::Toolkit::Color"`. `mat_cli.pl` adds the missing method in that case, so both old and new versions work. Tested with `Chart` 2.4.10 (Ubuntu) and with `Chart` v2.403.9 together with `Graphics::Toolkit::Color` 2.22.

### Installation

On Debian, Ubuntu and derived distributions:

```
sudo apt install libgd-perl libchart-perl libdata-dump-perl perl-tk default-jre-headless
```

Leave out `perl-tk` if you only use the command-line version.

On other systems, install a Java runtime and the GD graphics library with its development files (for example `libgd-dev` or `gd`) using the system's package manager, then install the Perl modules from CPAN:

```
cpanm GD Chart Data::Dump Tk
```

(`cpanm` is in the package `cpanminus`; `cpan GD Chart Data::Dump Tk` works as well.) Building `Tk` from CPAN also needs a C compiler and the X11 development files. On macOS, the graphical version needs an X11 server such as [XQuartz](https://www.xquartz.org/).

To check that everything is in place:

```
perl -MGD -MChart::ErrorBars -MData::Dump -e 'print "graphs: ok\n"'
perl -MTk -e 'print "GUI: ok\n"'
java -version
```

### Usage

```
perl mat_cli.pl tag          PATH   # tag a .txt file or a folder of .txt files
perl mat_cli.pl analyze      PATH   # analyse a MAT tagged file or folder (*_MAT.txt)
perl mat_cli.pl tag-analyze  PATH   # tag, then analyse
perl mat_cli.pl inspect      FILE   # HTML view of the Dimension features of one *_MAT.txt file
```

The options match the GUI settings: `--all-tags`, `--zscore-correction`, `--ttr N` and `--dims 1,2,...`. The folder `standford-tagger/` contains the same Stanford tagger as the Windows version (3.1.4 with `wsj-0-18-left3words.tagger`), and the CLI uses it by default. To use another copy, set `--stanford-dir DIR` or the `MAT_STANFORD_DIR` environment variable. It uses `wsj-0-18-left3words.tagger` if that model is present (as the Windows version does), and otherwise `models/english-left3words-distsim.tagger`. Use `--model` to choose a different model. Run `perl mat_cli.pl --help` for the full list.

There is also a graphical version, `mat_gui.pl`, with the same buttons and settings as the Windows GUI. It needs Perl/Tk (see Dependencies) and runs the analysis through `mat_cli.pl` in the background, so the window stays responsive and a run can be cancelled. Start it with `perl mat_gui.pl`. Choose the input with *File...* or *Folder...*; drag and drop is not supported. *Inspect* opens the feature view in the default browser, and *Open results* opens the results folder.

Results are written to the same places as in the Windows version. As in the GUI, curly quotes in the input texts are replaced with straight quotes in place before tagging.

Differences from the Windows GUI:

- Hidden files (names starting with `.`, such as `.DS_Store`) in an input folder are ignored. The GUI stops with an error when it finds one.
- Texts are processed in alphabetical order, so they appear in that order in the CSV files and graphs. The GUI uses the order in which the file system lists them.

Note for developers: the analysis modules read folders with `readdir` and start at index 2, assuming that `.` and `..` are always the first two entries. They also derive the number of texts from that, as `@files-2`. Windows (NTFS) usually returns entries in that order, but Linux and macOS file systems do not guarantee it. `mat_cli.pl` therefore replaces `readdir` for these modules with a version that returns `.` and `..` first, followed by the other entries sorted, without hidden files. The modules themselves are unchanged and still rely on this order when used without the CLI.

### Tests

The folder `t/` contains automated tests for `mat_cli.pl` and `mat_gui.pl`. Run them from the MAT folder with:

```
prove t/
```

| Test | Checks | Needs |
|---|---|---|
| `t/01_cli_options.t` | help, invalid options and input, missing tagger | the Perl modules for graphs |
| `t/02_cli_analysis.t` | tagging and analysis of a small test corpus (folder and single file) against expected Dimension scores, all options, hidden files, the feature view | also Java |
| `t/03_gui.t` | the window: running an analysis, error dialogs, *Open results*, *Inspect*, *Cancel* | also Perl/Tk and Xvfb |

Tests whose requirements are missing are skipped. The test corpus is in `t/data/corpus/` and the expected scores, as produced by the bundled Stanford tagger, are in `t/data/expected_dimensions.csv`. The tests work on temporary copies, so the repository stays unchanged; set `MAT_TEST_KEEP=1` to keep the copies for inspection.

The GUI test opens its window on a virtual display (Xvfb, Debian/Ubuntu package `xvfb`) so that nothing appears on the screen; to watch it on a real display instead, run `MAT_TEST_DISPLAY=:0 prove -v t/03_gui.t`. It replaces `xdg-open` (or `open` on macOS) with a stand-in that records what would be opened, so no browser or file manager starts.
