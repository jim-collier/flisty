// The build number: minutes elapsed since 2000-01-01 UTC, Crockford base32, lower
// case. Five characters until 2063. Stamped at build time from the source commit's
// date rather than the clock, so the same commit always builds to the same bytes.

//	Copyright © 2026 Jim Collier [ID: 2უNაɘ«҂թȹɤξπ๙¿ձϖ]
//	Licensed under the GNU General Public License v2.0 or later. Full text at:
//		https://spdx.org/licenses/GPL-2.0-or-later.html
//	SPDX-License-Identifier: GPL-2.0-or-later

package main

import (
	"time"

	"github.com/jim-collier/flisty/source/internal/kit/buildinfo"
)

// Set at build time: -ldflags "-X main.buildEpoch=<unix seconds>". Empty on a hand
// -run 'go build', which then reports no build number at all rather than inventing
// one - a number that moved every minute would say the opposite of what it means.
var buildEpoch = ""

// versionText is "v2.1.0 build dbrk8", or just the version where nothing stamped a build. Between releases the commit's date follows in the viewer's time zone, since a build number can't be read as a date by eye.
func versionText() string {
	// Was hand-rolled here. Kit has it now.
	t, ok := buildinfo.Epoch(buildEpoch)
	return buildinfo.Text("", "v"+version, t, ok, buildinfo.IsRelease(version), time.Local)
}
