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

- Positional folders to walk, defaulting to the current folder.

- Filter options, against each file's path. [Rule pipeline](#rule-pipeline) has how they combine:
	- `--inc[lude][-g[lob]]` and `--exc[lude][-g[lob]]` wildcard patterns, and `--inc[lude]-r[egex]` and `--exc[lude]-r[egex]` regexes.
	- `--name` and `--iname` globs on the file name, as in `find`.
	- `--widen` and `--not` in front of a filter, and `--and` and `--or` between groups of them.
	- `[` and `]` around filters, or `--begin-gr[ou]p` and `--end-gr[ou]p`.
	- `-i` or `--ignore-case`, and `-ni` or `--no-ignore-case`, for the patterns after them.
	- `--explain`, which prints the filters with their grouping.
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

- A filter option narrows the list it's given. The options are read left to right, and each one works on what the one before it left:
	- `--inc[lude][-g[lob]][=]PATTERN` keeps the paths that match a wildcard pattern, and `--exc[lude][-g[lob]][=]PATTERN` drops them.
	- `--inc[lude]-r[egex][=]PATTERN` and `--exc[lude]-r[egex][=]PATTERN` do the same with a regular expression.
	- `--name` and `--iname` keep the paths whose file name matches a glob, as in `find`.

- A pattern is matched against the whole path, as it prints. A regular expression can match any part of it. A wildcard pattern has to match all of it:
	- Its `*` matches a `/` too, so `*/folder-name/*` picks everything under any folder of that name.
	- `/` and `\` both match a path separator, so `*\folder-name\*` picks the same paths, on any system.
	- A `\` never escapes, there or in `--name` and `--iname`. An escape is written as in shcl, with a name between 2 `◉` marks, and the character it names is never a wildcard. `◉STAR◉` is a real `*`, and `◉BACKSLASH◉` is a real `\`. The other names for a pattern are `◉QUESTION_MARK◉`, `◉LEFT_BRACKET◉`, and `◉RIGHT_BRACKET◉`, and `◉U+2A◉` names any character by its code.

- `-i` or `--ignore-case` makes the patterns after it ignore case, and `-ni` or `--no-ignore-case` turns that off again:
	- Each one lasts until the other, or to the end of the line. A bracket doesn't change it.
	- `--inc '*/photos/*' -i --inc '*.jpg' -ni --exc '*/Thumbs/*'` ignores case only for `*.jpg`.
	- They work on `--inc`, `--exc`, their regex forms, and `--name`. `--iname` always ignores case.
	- They're for the command line. A case setting in a rule file comes with version 2.

- A run of filter options without an `--and` or `--or` between them is a group. Each group starts from every path the walk finds.

- `--and` and `--or` go between 2 groups. `--and` keeps the paths that both picked, and `--or` keeps the ones that either picked.

- `[` and `]` go around filters, and work the way parentheses do in math:
	- Each one is its own argument, with a space on both sides.
	- What's inside starts from every path the walk finds, and then counts as one filter option. `--inc A [ --inc B --or --inc C ]` keeps the paths that match `A`, and also match `B` or `C`.
	- They can be nested.
	- `--begin-gr[ou]p` and `--end-gr[ou]p` mean the same as `[` and `]`, and work in any shell. `[` and `]` are for the shells that pass them on as typed. Nushell and xonsh don't.

- `--not` goes before a filter option or a `[`, and negates only that.

- Using both `--and` and `--or` is an error, unless brackets say which goes first. `A --or B --and C` has to be written as `[ A --or B ] --and C` or as `A --or [ B --and C ]`.

- 2 `--inc` options next to each other both have to match.

- `--widen` goes before a filter option or a `[`, and makes it widen the list instead. It puts back every path that the filter matches, whichever option in the group dropped it. The options after it still narrow what it put back:
	- `--exc '*.bak' --widen --inc '*/my-backups/*'` drops the `.bak` files, then puts back the ones under a `my-backups` folder.
	- `--exc '*/.cache/*' --widen [ --inc '*/.cache/*' --name '*.db' ]` drops what's under a `.cache` folder, then puts back the `.db` files there.
	- `--widen` and `--or` differ only in what the options after them work on. `--inc '*.jpg' --widen --inc '*.png' --exc '*/thumbs/*'` keeps the `.jpg` and the `.png` files that aren't under a `thumbs` folder. With `--or` there, `--exc` is in the second group, so it keeps every `.jpg` file, plus the `.png` files that aren't under `thumbs`.
	- A `--widen` goes before a `--not`. One that's first in its group is an error, since nothing has been dropped yet.

- `--explain` prints the filters with a bracket pair around every group, and doesn't do anything else:

	~~~text
	flisty --inc '*.jpg' --exc '*/thumbs/*' --or --inc-regex '\.(png|gif)$' --explain

	[ --inc '*.jpg' --exc '*/thumbs/*' ]
	--or [ --inc-regex '\.(png|gif)$' ]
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

- The rules in a file are one group, read top to bottom, and nesting is the only grouping. `widen`, `not`, `and`, `or`, and the brackets are for the command line only, and are an error in a file.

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

- `--widen` in front of a filter replaced link-doctor's `--re-include`. It works on any filter option or bracket, where `--re-include` took only a regex.

- `[` and `]` group the filters, rather than parentheses. A `(` has to be escaped or quoted in almost every shell. A lone `[` gets through bash, zsh, fish, sh, csh, tcsh, cmd, and PowerShell as typed. `{` doesn't, in zsh, fish, or PowerShell. Nushell and xonsh read `[` as the start of a list, so `--begin-group` and `--end-group` are there for any shell.

- Using both `--and` and `--or` without brackets is an error, rather than `and` going first. Not everyone remembers which one goes first.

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

## References

- link-doctor, for the filter options and engine.

- x9incexc's `notes.txt`, for the version 2 rule language.
