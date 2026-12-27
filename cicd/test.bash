#!/usr/bin/env bash

#  shellcheck enable=require-variable-braces  ## Every expansion braced: "${var}", not "$var".

##	Purpose:
##		- Regression suite. Drives the built binary and checks what it prints and returns.
##		- Binary under test: $CICDTEST_EXE, which cicd.bash sets to its fresh build.
##		  Without it, a build of the tree is made in the run's temp folder.
##		- Each check carries its test ID at the front of its label, "[<id>] label".
##		  Mint one with cicd/utility/test-id.bash.
##	History: At bottom of script.

##	Copyright © 2026 Jim Collier [ID: 2უNაɘ«҂թȹɤξπ๙¿ձϖ]
##	Licensed under the GNU General Public License v2.0 or later. Full text at:
##		https://spdx.org/licenses/GPL-2.0-or-later.html
##	SPDX-License-Identifier: GPL-2.0-or-later


if (( BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1] < 404 )); then
	printf '%s\n' "${0##*/}: needs bash 4.4 or newer, and this is bash ${BASH_VERSION}." >&2; exit 1
fi
set -Eeuo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "${here}/.." && pwd)"
declare -i nPass=0 nFail=0

## "[id] label" -> "PASS id label", the per-test line the pipeline prints.
fReport(){ local verdict="$1" label="$2" id="-"
	if [[ "${label}" =~ ^\[([0-9a-z]+)\]\ (.*)$ ]]; then id="${BASH_REMATCH[1]}"; label="${BASH_REMATCH[2]}"; fi
	printf '  %s %s %s\n' "${verdict}" "${id}" "${label}"
	if [[ "${verdict}" == PASS ]]; then nPass+=1; else nFail+=1; fi
}
## fAssertRun LABEL WANT_RC WANT_TEXT ARGS...: runs the binary, checks its exit code and that
## stdout+stderr has WANT_TEXT (empty matches anything).
fAssertRun(){
	local label="$1" wantRc="$2" wantText="$3" out="" rc=0
	shift 3
	out="$("${exe}" "$@" 2>&1)" || rc=$?
	if ((rc != wantRc)); then fReport FAIL "${label} (exit ${rc}, want ${wantRc})"
	elif [[ -n "${wantText}" && "${out}" != *"${wantText}"* ]]; then fReport FAIL "${label} (no '${wantText}' in: ${out})"
	else fReport PASS "${label}"; fi
}

exe="${CICDTEST_EXE:-}"
if [[ -z "${exe}" ]]; then
	exe="$(mktemp "${TMPDIR:-/tmp}/flisty-test.XXXXXX")"
	trap 'rm -f -- "${exe:?}"' EXIT
	(cd "${root}/source" && CGO_ENABLED=0 go build -o "${exe}" ./cmd/flisty) || { echo "test: build failed" >&2; exit 1; }
fi
[[ -x "${exe}" ]] || { echo "test: not executable: ${exe}" >&2; exit 1; }

fAssertRun "[dej9x] --version line" 0 "flisty v" --version
fAssertRun "[dej9y] --help" 0 "Usage:" --help
fAssertRun "[dej9z] -h short form" 0 "Usage:" -h
fAssertRun "[deja0] folder arg while listing is unbuilt" 2 "" some-folder

## The pipeline's memory cap (include/mem-cap.bash and its call in cicd.bash), against a
## stand-in systemd-run that only logs its args, so nothing real starts.
memT="$(mktemp -d "${TMPDIR:-/tmp}/flisty-memcap.XXXXXX")"
mkdir -p -- "${memT}/bin"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "%s/calls"\n' "${memT}" > "${memT}/bin/systemd-run"
## choom is checked for by name only, so a box without it still runs these.
printf '#!/bin/sh\nexit 0\n' > "${memT}/bin/choom"
chmod +x "${memT}/bin/systemd-run" "${memT}/bin/choom"
## fMemTry CAP: sources the include as cicd.bash does, with CAP as CICD_MEM_CAP (unset for
## '-'). Prints stderr, then 'ran' if fMemScope came back.
fMemTry(){
	local cap="$1"
	rm -f -- "${memT}/calls" "${memT}/pwned"
	(
		unset CICD_MEM_SCOPED GITHUB_ACTIONS CICD_MEM_CAP
		[[ "${cap}" == - ]] || export CICD_MEM_CAP="${cap}"
		# shellcheck disable=SC2030  ## for this subshell only
		export PATH="${memT}/bin:${PATH}" CICD_SYSTEMD_RUN="${memT}/bin/systemd-run"
		cd "${memT}"
		# shellcheck disable=SC1091  ## found by path at run time
		source "${here}/utility/include/mem-cap.bash"
		fMemCap || exit 2
		fMemScope /path/cicd.bash --gate lint
		echo ran
	) 2>&1
}
fMemCalls(){ cat -- "${memT}/calls" 2>/dev/null || true ;}
fMemLine(){ printf -- '--user --scope --quiet -p MemoryMax=%s -p MemorySwapMax=0 choom -n 1000 -- bash /path/cicd.bash --gate lint' "$1" ;}
## The run as cicd.bash, --help so one without the cap only prints its help.
# shellcheck disable=SC2031  ## PATH as the caller has it
fMemCicd(){ (cd "${memT}" && env -u CICD_MEM_SCOPED -u GITHUB_ACTIONS PATH="${memT}/bin:${PATH}" CICD_SYSTEMD_RUN="${memT}/bin/systemd-run" CICD_MEM_CAP="$1" "${here}/cicd.bash" --help 2>&1) ;}

memKb="$(awk '/^MemTotal:/ { print $2 }' /proc/meminfo 2>/dev/null || true)"
[[ "${memKb}" =~ ^[0-9]{1,15}$ ]] || memKb=0
memWant=$(( memKb / 3 / 1048576 )); ((memWant <= 32)) || memWant=32; ((memWant >= 4)) || memWant=4

out="$(fMemTry -)" || true; calls="$(fMemCalls)"
if [[ "${calls}" == *"$(fMemLine "${memWant}G")"* && "${out}" != *ran* ]]; then fReport PASS "[df2bv] mem cap: default ${memWant}G, no swap, choom 1000, the run again in the scope"
else fReport FAIL "[df2bv] mem cap: default (got: ${calls:-no call}; ${out})"; fi

out="$(fMemTry 7g)" || true; calls="$(fMemCalls)"
if [[ "${calls}" == *"$(fMemLine 7G)"* && "${out}" != *ran* ]]; then fReport PASS "[df2bw] mem cap: CICD_MEM_CAP=7g gives MemoryMax=7G"
else fReport FAIL "[df2bw] mem cap: 7g (got: ${calls:-no call}; ${out})"; fi

out="$(fMemTry none)" || true; calls="$(fMemCalls)"
if [[ -z "${calls}" && "${out}" == ran ]]; then fReport PASS "[df2bx] mem cap: CICD_MEM_CAP=none runs with no scope"
else fReport FAIL "[df2bx] mem cap: none (got: ${calls:-no call}; ${out})"; fi

# shellcheck disable=SC2016  ## the $(...) must reach the include unexpanded
bad='x[$(touch pwned)]'
rc=0; out="$(fMemTry "${bad}")" || rc=$?; calls="$(fMemCalls)"
if ((rc == 2)) && [[ -z "${calls}" && ! -e "${memT}/pwned" && "${out}" == "CICD_MEM_CAP='${bad}' isn't a size such as 24g, or none" ]]; then
	fReport PASS "[df2by] mem cap: a bad CICD_MEM_CAP fails with one line and runs nothing"
else fReport FAIL "[df2by] mem cap: bad value (rc ${rc}; got: ${calls:-no call}; ${out})"; fi

rm -f -- "${memT}/calls"
rc=0; out="$(fMemCicd 0)" || rc=$?; calls="$(fMemCalls)"
if ((rc == 2)) && [[ -z "${calls}" && "${out}" == "CICD_MEM_CAP='0' isn't a size such as 24g, or none" ]]; then fReport PASS "[df2bz] mem cap: cicd.bash with CICD_MEM_CAP=0 exits 2 before anything runs"
else fReport FAIL "[df2bz] mem cap: cicd.bash bad value (rc ${rc}; got: ${calls:-no call}; ${out})"; fi

rm -f -- "${memT}/calls"
rc=0; out="$(fMemCicd 7g)" || rc=$?; calls="$(fMemCalls)"
if ((rc == 0)) && [[ "${calls}" == *"MemoryMax=7G -p MemorySwapMax=0 choom -n 1000 -- bash ${here}/cicd.bash --help" && -z "${out}" ]]; then
	fReport PASS "[df2c0] mem cap: cicd.bash runs again whole under the scope"
else fReport FAIL "[df2c0] mem cap: cicd.bash re-run (rc ${rc}; got: ${calls:-no call}; ${out})"; fi
[[ -d "${memT}/bin" ]] && rm -rf -- "${memT:?}"

## The real thing, when the suite runs inside a capped pipeline run.
if [[ "${CICD_MEM_SCOPED:-none}" != none && -r /proc/self/cgroup ]]; then
	cg="/sys/fs/cgroup$(cut -d: -f3- /proc/self/cgroup | head -n 1)"
	got="$(cat "${cg}/memory.max" "${cg}/memory.swap.max" /proc/self/oom_score_adj 2>/dev/null | tr '\n' ' ' || true)"
	if [[ "${got}" =~ ^[0-9]+\ 0\ 1000\ $ ]]; then fReport PASS "[df2c1] mem cap: this run's cgroup is capped, no swap, oom_score_adj 1000"
	else fReport FAIL "[df2c1] mem cap: this run's cgroup (max, swap max, oom_score_adj: ${got:-unreadable})"; fi
fi

printf '\n  %d passed, %d failed\n' "${nPass}" "${nFail}"
((nFail == 0))


##	History:
##		- 2026-10-28 JC: Created.
##		- 2026-11-09 JC: CI memory cap checks.
