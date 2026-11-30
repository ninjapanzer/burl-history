package boxd

import (
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
)

// Idle is deskbox.sh's idle mode (plan 1352, slice S3): run once a minute
// by root's burl-deskbox-idle.timer, it puts the desktop to sleep after
// Limit idle ticks in a row. A tick is idle when nobody is logged in, no
// wrapper lease is live, no build dir exists and no builder connection
// holds a `burl` inhibitor.
//
// IDLE COUNTS TICKS, NOT TIME. /proc/uptime runs on through suspend, so a
// clock-based window would read the hours asleep as idle and sleep again
// straight after the wake, before the build the wake was for arrived. A
// tick count does not move while the machine sleeps. It is reset to 0 by
// any busy tick and just before each sleep.
//
// Every input is deskbox.sh's, under its name; the CLI fills them from the
// environment.
type Idle struct {
	Loginctl Loginctl
	State    string // IDLE_STATE, the tick file
	Limit    int    // IDLE_MINUTES
	Builds   string // BUILDS_DIR
	// InhibitList lists inhibitors, one per line, the holder first.
	InhibitList string
	LeaseFile   string // LEASE_FILE
	LeaseSecs   int64  // LEASE_SECONDS
	Now         int64  // DESK_NOW
	// SleepMethod is suspend, poweroff or none. It is a setting because
	// whether the desktop should suspend at all is open: one suspend in
	// three hung on resume in the NVIDIA driver (plan 281, DESKSLEEP
	// residual), and Paul's ruling becomes this one value.
	SleepMethod string
	Suspend     string // SUSPEND, a command line
	Poweroff    string // POWEROFF, a command line
	// SleepJobs lists systemd's jobs, one "id unit type state" per line.
	SleepJobs  string // SLEEP_JOBS, a command line
	Systemctl  string // SYSTEMCTL, a command line
	StuckState string // STUCK_STATE, the stuck-suspend tick file
	StuckLimit int    // STUCK_MINUTES
	Stdout     io.Writer
}

// Run is one tick. Its messages and exit codes are deskbox.sh's.
func (d *Idle) Run() int {
	_ = os.MkdirAll(filepath.Dir(d.State), 0o755)
	_ = os.MkdirAll(filepath.Dir(d.StuckState), 0o755)
	// First, since a hung suspend outlasts any login.
	if jobs, under := d.suspendUnderWay(); under { // rule:stuckfirst
		return d.stuck(jobs)
	}
	writeCount(d.StuckState, 0)
	ticks := 0
	if b, err := os.ReadFile(d.State); err == nil {
		if n, err := strconv.Atoi(strings.TrimRight(string(b), "\n")); err == nil && n >= 0 && isDigits(strings.TrimRight(string(b), "\n")) {
			ticks = n
		}
	}
	if busy, _ := LoggedIn(d.Loginctl); busy { // rule:idlelogin
		d.write(0)
		return 0
	}
	if _, live := d.leaseAge(); live { // rule:idlelease
		d.write(0)
		return 0
	}
	if d.buildsRunning() > 0 || d.connectionsOpen() > 0 { // rule:idlebusy
		d.write(0)
		return 0
	}
	ticks++
	if ticks < d.Limit { // rule:idlelimit
		d.write(ticks)
		return 0
	}
	// Reset before sleeping, so the wake starts a fresh window rather than
	// sleeping again on the first tick after it.
	d.write(0) // rule:idlereset
	head := fmt.Sprintf("burl-deskbox-idle: no build and nobody logged in for %d ticks (limit %d)", ticks, d.Limit)
	switch d.SleepMethod {
	case "suspend":
		fmt.Fprintln(d.Stdout, head+"; suspending")
		if !run(d.Suspend) {
			fmt.Fprintln(d.Stdout, "burl-deskbox-idle: the suspend failed")
			return 1
		}
	case "poweroff":
		fmt.Fprintln(d.Stdout, head+"; powering off")
		if !run(d.Poweroff) { // rule:poweroff
			fmt.Fprintln(d.Stdout, "burl-deskbox-idle: the power-off failed")
			return 1
		}
	case "none":
		fmt.Fprintln(d.Stdout, head+"; SLEEP_METHOD is none, so staying up")
	default:
		fmt.Fprintf(d.Stdout, "burl-deskbox-idle: SLEEP_METHOD is '%s', not suspend, poweroff or none; staying up\n", d.SleepMethod)
		return 2
	}
	return 0
}

func (d *Idle) write(n int) { writeCount(d.State, n) }

func writeCount(path string, n int) { _ = os.WriteFile(path, []byte(fmt.Sprintf("%d\n", n)), 0o644) }

// A suspend can hang before the desktop sleeps. On 2026-11-29 its
// nvidia-suspend.service waited 17 hours on `chvt 63` in nvidia-sleep.sh,
// with suspend.target queued behind it: fans on, no builds, and every
// builder connection refused with "Failed to inhibit". A tick never runs
// while the desktop is really asleep, so a tick that finds a
// suspend.target job is watching a suspend that has not finished.

// suspendUnderWay lists the jobs and says whether suspend.target has one.
// A list that fails counts as none.
func (d *Idle) suspendUnderWay() ([][]string, bool) {
	argv := strings.Fields(d.SleepJobs)
	if len(argv) == 0 {
		return nil, false
	}
	out, _ := exec.Command(argv[0], argv[1:]...).Output()
	var jobs [][]string
	under := false
	for _, line := range strings.Split(string(out), "\n") {
		f := strings.Fields(line)
		if len(f) == 0 {
			continue
		}
		jobs = append(jobs, f)
		if len(f) > 1 && f[1] == "suspend.target" {
			under = true
		}
	}
	return jobs, under
}

// stuck counts a tick with a suspend under way and, after StuckLimit of
// them in a row, gives the suspend up: it cancels each waiting sleep job
// and stops each running one, which kills whatever the sleep hook was
// stuck on, and starts the idle count again.
func (d *Idle) stuck(jobs [][]string) int {
	n := 0
	if b, err := os.ReadFile(d.StuckState); err == nil {
		if s := strings.TrimRight(string(b), "\n"); isDigits(s) {
			n, _ = strconv.Atoi(s)
		}
	}
	n++
	if n < d.StuckLimit { // rule:stucklimit
		writeCount(d.StuckState, n)
		return 0
	}
	writeCount(d.StuckState, 0)
	d.write(0)
	fmt.Fprintf(d.Stdout, "burl-deskbox-idle: a suspend has been under way for %d ticks (limit %d); giving it up\n", n, d.StuckLimit)
	systemctl := func(args ...string) bool {
		return runArgv(append(strings.Fields(d.Systemctl), args...))
	}
	rc := 0
	// Waiting jobs first, so that stopping the hung one cannot let the
	// sleep, or the resume hook, go ahead behind it.
	for _, pass := range []string{"waiting", "running"} {
		for _, f := range jobs {
			if len(f) < 2 || !sleepUnit(f[1]) {
				continue
			}
			id, unit, st := f[0], f[1], ""
			if len(f) > 3 {
				st = f[3]
			}
			switch {
			case pass == "waiting" && st != "running": // rule:stuckcancel
				if systemctl("cancel", id) {
					fmt.Fprintf(d.Stdout, "burl-deskbox-idle: cancelled job %s (%s)\n", id, unit)
				} else {
					fmt.Fprintf(d.Stdout, "burl-deskbox-idle: cancelling job %s (%s) failed\n", id, unit)
					rc = 1
				}
			case pass == "running" && st == "running": // rule:stuckstop
				if systemctl("stop", unit) {
					fmt.Fprintf(d.Stdout, "burl-deskbox-idle: stopped %s, which job %s was hung in\n", unit, id)
				} else {
					fmt.Fprintf(d.Stdout, "burl-deskbox-idle: stopping %s failed\n", unit)
					rc = 1
				}
			}
		}
	}
	return rc
}

// sleepUnit is deskbox.sh's *suspend*|*resume*|*sleep*: the units a sleep
// transaction queues, and never the idle unit itself.
func sleepUnit(u string) bool {
	return strings.Contains(u, "suspend") || strings.Contains(u, "resume") || strings.Contains(u, "sleep")
}

func isDigits(s string) bool {
	if s == "" {
		return false
	}
	for _, c := range s {
		if c < '0' || c > '9' {
			return false
		}
	}
	return true
}

// leaseAge is deskbox.sh's lease_age: the wrapper lease's age and whether
// it is live. Only a regular file is read, and never through a symlink: a
// FIFO in its place would block the read and wedge the idle unit, which
// then never ticks again. Anything but digits, or a time in the future,
// is no lease: a bad file costs a sleep, never a desktop kept awake.
func (d *Idle) leaseAge() (int64, bool) {
	st, err := os.Lstat(d.LeaseFile)
	if err != nil || !st.Mode().IsRegular() { // rule:leaseregular
		return 0, false
	}
	f, err := os.Open(d.LeaseFile)
	if err != nil {
		return 0, false
	}
	defer f.Close()
	buf := make([]byte, 32)
	n, _ := io.ReadFull(f, buf)
	ts := strings.TrimRight(string(buf[:n]), "\n")
	if !isDigits(ts) {
		return 0, false
	}
	t, err := strconv.ParseInt(ts, 10, 64)
	if err != nil || t > d.Now || d.Now-t >= d.LeaseSecs { // rule:leasewindow
		return 0, false
	}
	return d.Now - t, true
}

// buildsRunning counts the entries in the builds dir; a missing dir is 0.
func (d *Idle) buildsRunning() int {
	ents, err := os.ReadDir(d.Builds)
	if err != nil {
		return 0
	}
	return len(ents)
}

// connectionsOpen counts the inhibitors held by `burl`: each builder
// connection holds one for its whole life, including while it copies
// inputs before any build dir exists. A list that fails counts none.
func (d *Idle) connectionsOpen() int {
	argv := strings.Fields(d.InhibitList)
	if len(argv) == 0 {
		return 0
	}
	out, _ := exec.Command(argv[0], argv[1:]...).Output()
	n := 0
	for _, line := range strings.Split(string(out), "\n") {
		if f := strings.Fields(line); len(f) > 0 && f[0] == "burl" {
			n++
		}
	}
	return n
}

func run(cmdline string) bool { return runArgv(strings.Fields(cmdline)) }

func runArgv(argv []string) bool {
	if len(argv) == 0 {
		return false
	}
	cmd := exec.Command(argv[0], argv[1:]...)
	cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
	return cmd.Run() == nil
}
