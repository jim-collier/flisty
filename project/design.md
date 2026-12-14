<!-- markdownlint-disable MD007 -- Unordered list indentation -->
<!-- markdownlint-disable MD010 -- No hard tabs -->
<!-- markdownlint-disable MD033 -- No inline html -->
<!-- markdownlint-disable MD055 -- Table pipe style [Expected: leading_and_trailing; Actual: leading_only; Missing trailing pipe] -->
<!-- markdownlint-disable MD041 -- First line in a file should be a top-level heading -->

<!-- TOC ignore:true -->
# Design

Design, requirements, and direction. The active pre-v1.0.0 bug and feature list is in `backlog.md`.

- Status: draft.

- Started: 2026-10-28.

<!-- TOC ignore:true -->
## Table of contents

<!-- TOC -->

- [Summary](#summary)
- [Background](#background)
- [Goals and non-goals](#goals-and-non-goals)
- [Requirements](#requirements)
	- [Version 1](#version-1)
	- [Version 2](#version-2)
- [Architecture](#architecture)
	- [Software stack](#software-stack)
	- [Folder structure](#folder-structure)
	- [Data flow](#data-flow)
- [Rule pipeline](#rule-pipeline)
	- [Nested rules](#nested-rules)
- [Rule files](#rule-files)
	- [Indentation](#indentation)
- [Direction decisions](#direction-decisions)
- [Testing](#testing)
- [Need to work out ambiguities](#need-to-work-out-ambiguities)
- [References](#references)

<!-- /TOC -->

## Summary

flisty walks one or more folders and prints the paths that pass a set of include and exclude rules. The rules come from command-line options or from a rule file. The output goes to stdout or to a file.

## Background

A backup, sync, or archive job usually starts with "which files?" The answer is a list of rules, like skip the trash folders, keep the photos, skip the cache but keep this one folder in it. `find` can do it, but its syntax gets hard to read past a few rules. Each backup tool also has its own rule format, and they don't agree.

flisty answers only that question, and prints a list that other tools can read. Its filter options started from link-doctor's, a sister project. It adds grouping, and a rule file with nesting. Version 2 adds the rule language sketched in x9incexc's notes, from an older project called Rsyncy.

## Goals and non-goals

- Goals:
	- Filter options that read left to right, one rule at a time.
	- A rule file where nesting limits a rule to what its parent matched.
	- Fast on large trees, and a small binary.
	- Linux, macOS, Windows, and FreeBSD.

- Non-goals:
	- Copying, syncing, or deleting anything. flisty only lists.
	- Searching file contents.

## Requirements

### Version 1

- Positional folders to walk. Without one, the first filter has to be an `--inc` that begins with a folder, and the walk starts there.

- Filter options, against each file's path. [Rule pipeline](#rule-pipeline) has how they combine:
	- `--inc[lude][-g[lob]]` and `--exc[lude][-g[lob]]` wildcard patterns, and `--inc[lude]-r[egex]` and `--exc[lude]-r[egex]` regexes.
	- `--name` and `--iname` globs on the file name, as in `find`.
	- `--not`, `--or`, and `--and` in front of a filter, with `-o` and `-a` as short forms. `--all` for `--inc '*'`.
	- `[` and `]` around filters, or `--begin-gr[ou]p` and `--end-gr[ou]p`.
	- `-i` or `--ignore-case`, and `-ni` or `--no-ignore-case`, for the patterns after them.
	- `--explain`, which prints what each filter does to the list.
	- `--max-depth`, `--no-cross-device`, and `--follow-links`.

- `--input-config[=]FILE` reads nested include and exclude rules from a rule file.

- Rules come from the options or from the rule file, never both. That's an error, so there's no question of which comes first.

- `--output-file[=]FILE` writes the list there. Otherwise it goes to stdout. The file name is required.

- The output file is left out of the list when it's inside a walked folder. `--include-output-file` keeps it.

- Paths print as given. An absolute start folder gives absolute paths, and a relative one gives relative paths.

- Anything the rules match is listed: files, folders, and links. `--no-folders` and `--no-links` leave those out.

### Version 2

From x9incexc's `notes.txt`. All of this needs more detail before it's built.

- Macros: named regex pieces, used as `$Name`. The notes name some with emoji, which is hard to type and should change.

- Rule files that include other rule files, and inherit their macros.

- Settings that hold for a scope and revert when it ends, such as case sensitivity and how to treat symlinks.

- `consider` roots, which are scanned but list nothing until a rule includes it.

- A built-in set of common excludes, such as trash folders, `.DS_Store`, and swap files.

- Ordering the output by size, by date, and by name groups.

- Sizes with units, where `MB` is 1000 bytes and `MiB` is 1024.

## Architecture

### Software stack

- Go, standard library first.

- `github.com/dlclark/regexp2` for regex, for lookaround and backreferences.

- A small parser of its own for the rule file.

### Folder structure

| Path                  | What
|:---                   |:---
| `source/cmd/flisty/`  | The command: options, help, and version.
| `source/filter/`      | The rule pipeline, copied from link-doctor.
| `cicd/`               | The pipeline script, its settings, and the regression suite.
| `project/`            | This file and the backlog.

### Data flow

1. The options, or the rule file, become one ordered list of rules.

2. The walk visits each folder in turn and hands each path to the rules.

3. A path that passes goes straight to the output. Nothing is held in memory past the current folder.

## Rule pipeline

- The filters are read strictly left to right, and each one works on the list so far. Nothing goes first, the way "and" goes before "or" in find:
	- `--inc[lude][-g[lob]][=]PATTERN` adds the paths that match a wildcard pattern, and `--exc[lude][-g[lob]][=]PATTERN` removes them.
	- `--inc[lude]-r[egex][=]PATTERN` and `--exc[lude]-r[egex][=]PATTERN` do the same with a regular expression.
	- `--name`, `--iname`, or a bracket keeps only what matches. `--name` and `--iname` match a glob against the file name, as in `find`.
	- `--or` before a `--name`, an `--iname`, or a bracket makes it add what matches instead. Before an `--inc` it's allowed, and means the same as the `--inc` alone.
	- `--and` before an `--inc` makes it keep only what matches. `--inc '*/photos/*' --and --inc '*.jpg'` picks the `.jpg` files under a `photos` folder.
	- `--or` and `--and` anywhere else are errors. `--or --exc B` would add everything that doesn't match `B`, which `--or [ --inc '*' --exc B ]` says plainly.
	- `--not` goes before a `--name`, an `--iname`, or a bracket, and flips what it matches. Before `--inc` or `--exc` it's an error, which names the other option.
	- With `--or`, the order is `--or --not`. `--not --or` is an error.
	- `-o` and `-a` are short for `--or` and `--and`, as in find.

- flisty never starts from the whole file system, so a line has to say where it starts:
	- It needs one or more folders to walk, as `find` does, or a first filter that's an `--inc` whose pattern begins with a folder. `--inc '/home/*/photos/*'` starts the walk at `/home`. Without either it's an error.
	- The list starts empty, and the first filter is an `--inc`, or a bracket that starts with one. When folders were given and the first filter is anything else, flisty starts as if `--inc '*'` came before it, which is every path under those folders.
	- On a line that started that way, a later `--inc` has to say which it means. `--or --inc` adds, and `--and --inc` keeps only what matches. A bare one is an error, since `--exc '*/thumbs/*' --inc '*.jpg'` would list nearly everything.
	- `--all` means the same as `--inc '*'`, and doesn't need quotes.

- `flisty ~/pics --inc '*.jpg' --exc '*/thumbs/*' --inc '*.png'` takes the `.jpg` files and removes the ones under a `thumbs` folder. It then adds every `.png` file, under `thumbs` too.

- A pattern is matched against the whole path, as it prints. A regular expression can match any part of it. A wildcard pattern has to match all of it:
	- Its `*` matches a `/` too, so `*/folder-name/*` picks everything under any folder of that name.
	- `/` and `\` both match a path separator, so `*\folder-name\*` picks the same paths, on any system.
	- A `\` never escapes, there or in `--name` and `--iname`. An escape is written as in shcl, with a name between 2 `◉` marks, and the character it names is never a wildcard. `◉STAR◉` is a real `*`, and `◉BACKSLASH◉` is a real `\`. The other names for a pattern are `◉QUESTION_MARK◉`, `◉LEFT_BRACKET◉`, and `◉RIGHT_BRACKET◉`, and `◉U+2A◉` names any character by its code.

- `-i` or `--ignore-case` makes the patterns after it ignore case, and `-ni` or `--no-ignore-case` turns that off again:
	- Each one lasts until the other, or to the end of the line. A bracket doesn't change it.
	- `--inc '*/photos/*' -i --inc '*.jpg' -ni --exc '*/Thumbs/*'` ignores case only for `*.jpg`.
	- They work on `--inc`, `--exc`, their regex forms, and `--name`. `--iname` always ignores case.
	- They're for the command line. A case setting in a rule file comes with version 2.

- `[` and `]` go around filters, and work the way parentheses do in math:
	- Each one is its own argument, with a space on both sides.
	- What's inside is read as a line of its own, starting empty. `--inc A [ --inc B --inc C ]` keeps the paths that match `A`, and also match `B` or `C`.
	- They can be nested.
	- `--begin-gr[ou]p` and `--end-gr[ou]p` mean the same as `[` and `]`, and work in any shell. `[` and `]` are for the shells that pass them on as typed. Nushell and xonsh don't.

- `--explain` prints each filter on its own line, after what it does to the list, and doesn't do anything else. A bracket's filters are indented under it:

	~~~text
	flisty ~/pics --inc '*.jpg' --exc '*/thumbs/*' \
	    --or [ --inc-regex '\.(png|gif)$' --iname 'cover.*' ] --explain

	add     --inc '*.jpg'
	remove  --exc '*/thumbs/*'
	add     [
	    add     --inc-regex '\.(png|gif)$'
	    keep    --iname 'cover.*'
	]
	~~~

- Each path is checked against the rules as the walk finds it, so none of this holds a list in memory.

### Nested rules

A nested list applies only to the paths its parent rule matched. It starts from the state the parent left.

- Under an include, the nested rules narrow or subtract from what that include matched.

- Under an exclude, a nested include brings back part of what was excluded.

Paths the parent didn't match never see the nested rules.

## Rule files

A rule file has one rule per line. The name is the long option name, then a colon, then the value. Nesting is by indent:

~~~text
include-regex: /home/[^/]+/
	exclude-regex: /\.cache/
		include-regex: /\.cache/keep-me/
exclude-regex: \.tmp$
iname: *.jpg
no-links
~~~

- The value is the rest of the line after the colon, with the spaces around it trimmed. Nothing in it is quoted or escaped, so a regex is written as it is.

- The rules in a file are read top to bottom, as the options are read left to right, and nesting is the only grouping. `not`, `and`, `or`, and the brackets are for the command line only, and are an error in a file.

- A line whose first character after the indent is `#` is a comment. There are no comments at the end of a line, since `#` can be part of a regex.

- Blank lines and comment lines don't count for indent.

- An on/off setting is its bare name, like `no-links`. The settings are `no-folders`, `no-links`, and `include-output-file`, and they go at the top level only. Setting one in both the file and the options is an error, the same as rules in both places.

- An unknown name, a rule with no value, or a value on a setting is an error, with its line number.

- The file is UTF-8. A byte order mark and CRLF line ends are accepted.

### Indentation

- Tabs or spaces, but not both. A file that uses both anywhere in its indents is an error.

- The step doesn't have to be even. A line indented more than the one above it is that line's child, by any amount.

- A line indented less goes back to the open level with exactly that indent. If no open level has it, the line falls between two levels and could belong to either, so it's an error.

- The first rule sets the top level. A line left of it is an error.

~~~text
include: a
    exclude: b
            include: c      <- child of b, an uneven step is fine
    exclude: d              <- back to b's level
  include: e                <- error, between the top level and b's
~~~

## Direction decisions

- The filter engine was copied from link-doctor rather than shared as a module. It's small, and the 2 programs can change it at their own pace.

- regexp2 was chosen over Go's `regexp` for lookaround and backreferences. It's slower and has no linear-time guarantee, so every match has a time limit.

- A hand-written option parser was chosen over go-arg, go-flags, cobra, and docopt. link-doctor's parser already handles prefix abbreviations and repeated options in order, which the libraries don't do well.

- Filters are read in order, with `--inc` adding and `--exc` removing, as ripgrep's `-g` and `.gitignore` do. An `--inc` after an `--exc` puts paths back, which is what link-doctor's `--re-include` was for. That replaced groups and `--widen` on 2026-12-14. Those made `--inc A --inc B` pick only what matched both, which few would expect.

- `[` and `]` group the filters, rather than parentheses. A `(` has to be escaped or quoted in almost every shell. A lone `[` gets through bash, zsh, fish, sh, csh, tcsh, cmd, and PowerShell as typed. `{` doesn't, in zsh, fish, or PowerShell. Nushell and xonsh read `[` as the start of a list, so `--begin-group` and `--end-group` are there for any shell.

- Filters are read strictly left to right, rather than `and` going first. find puts `-a` before `-o`, so `find . -name a -o -name b -print` prints only `b`. Every option here has its own way of joining the list, so an order to remember would list the wrong files.

- A line never starts from the whole file system. A walk from `/` can read a lot of disk for nothing, so the start is a folder, or a first `--inc` that begins with one. With a folder given, a line whose first filter isn't an `--inc` starts from everything under it.

- An `--inc` after a line that started from everything has to say `--or` or `--and`. ripgrep never starts from everything once a line has an include, so `-g '!*/thumbs/*' -g '*.jpg'` picks only `.jpg` files. Read in order, the same line here would pick nearly everything.

- `--wholename` and `--iwholename` were dropped. `--inc` with a wildcard matches the whole path, which is what they did.

- A rule file groups by nesting only, and the operators are for the command line. A nested include under an exclude already puts paths back, so a file doesn't need a second way to say it.

- The case flags have GNU grep's names, `-i`, `--ignore-case`, and `--no-ignore-case`. `-ni` is flisty's own short form. They replaced `--iwholename`, and one pair covers every kind of pattern.

- A `\` in a wildcard pattern is a path separator, rather than an escape as in `find`. A Windows path can then be pasted into a rule as it is. Escapes are shcl's, a name between 2 marks, so every character on the keyboard stays plain text.

- Rules come from one place only. Mixing options and a rule file would need a rule for which goes first, and either answer surprises someone.

- The rule file has its own small format rather than shcl, YAML, or TOML. A rule list is order that matters, with repeats. shcl merges 2 siblings with the same name and value, and hands back each kind of field on its own, so the order had to be rebuilt by line number. Regexes also had to go in backticks. A line format with indent for nesting has none of those problems, and is easy to parse.

## Testing

- Go unit tests for each package, and native fuzz targets for anything that parses input.

- A regression suite that runs the built binary against scratch folder trees.

- Every test has an ID, as described in the pipeline script.

## Need to work out ambiguities

- Should Windows paths print with forward slashes? Version 2's notes want them in rules.

- Without a folder, the walk starts from the first `--inc`. Whether a later `--inc` that begins with another folder starts a second walk isn't settled.

- Under an include in a rule file, a nested include narrows. On the command line, a second `--inc` now adds. Whether the file should say that another way isn't settled.

## References

- link-doctor, for the filter options and engine.

- x9incexc's `notes.txt`, for the version 2 rule language.
