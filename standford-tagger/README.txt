Stanford Log-linear Part-Of-Speech Tagger, version 3.1.4 (built 2012-11-11)
https://nlp.stanford.edu/software/tagger.html

This folder holds the copy of the Stanford tagger that ships with the Windows
version of MAT, so that the command-line version (mat_cli.pl) tags texts
exactly as MAT for Windows does:

  stanford-postagger.jar        tagger, version 3.1.4
  wsj-0-18-left3words.tagger    English model, trained on WSJ sections 0-18,
                                left3words architecture (Penn Treebank tagset)

Both files were taken from the MAT 1.3.3 Windows installer
(MATinstaller-msw-1-3-3.exe, folder app/bin). Stanford no longer offers this
release for download; later releases call the model
wsj-0-18-left3words-nodistsim.tagger.

The Stanford tagger is licensed under the GNU General Public License,
version 2 or later; see LICENSE.txt.
