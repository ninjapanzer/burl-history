require "../../src/burl_ui/settings"

# The spec binary, run again as a child by an example, with one of these
# variables set, does one thing and exits before any example runs. Each
# example's comment says what its child is for; the `write_text`
# reopenings its child relies on stay in that example's file, because
# they take effect at compile time.
#
# The handlers live here, not in their spec files, because spec_helper
# runs before any spec file's own code, whatever order the files load in.
# `crystal spec` loads them in directory order, which differs between
# machines. With the handlers in their spec files, a child whose file
# loaded late ran other files' code first, and a box build failed
# settings_atomic_spec.cr:65 every time (plan 285,
# SETTINGSATOMIC-HANDSHAKE).

# F_GETLK and F_WRLCK, for the LOCK_PROBE handler below and
# svg_refs_open_notebook_spec.cr. They are here so that a run of any one
# spec file compiles this file.
{% if flag?(:darwin) %}
  UI_SPEC_F_GETLK = 7
  UI_SPEC_F_WRLCK = 3
{% else %}
  UI_SPEC_F_GETLK = 5
  UI_SPEC_F_WRLCK = 1
{% end %}

# A handler fires only in a child this suite started: the variable
# BURL_UI_SPEC_PARENT, inherited from the spec process that ran this one,
# must name this process's parent. Every spec process then sets it to its
# own pid for the children it starts. Without this, one of these
# variables left in a shell made the whole run do one save and exit 0
# with no example run.
inherited_parent = ENV["BURL_UI_SPEC_PARENT"]?
ENV["BURL_UI_SPEC_PARENT"] = Process.pid.to_s
child_of_this_suite = inherited_parent == Process.ppid.to_s

if child_of_this_suite && (bad_path = ENV["BURL_UI_SPEC_SETTINGS_BAD"]?)
  settings = Burl::UI::Settings.load(bad_path)
  settings.increase_font!
  STDOUT.puts settings.save(bad_path)
  STDOUT.flush
  LibC._exit(0)
end

if child_of_this_suite && (pause_path = ENV["BURL_UI_SPEC_SETTINGS_PAUSE"]?)
  settings = Burl::UI::Settings.load(pause_path)
  settings.increase_font!
  STDOUT.puts settings.save(pause_path)
  STDOUT.flush
  LibC._exit(0)
end

if child_of_this_suite && (half_path = ENV["BURL_UI_SPEC_SETTINGS_HALF"]?)
  settings = Burl::UI::Settings.load(half_path)
  settings.increase_font!
  settings.save(half_path)
  LibC._exit(0)
end

if child_of_this_suite && (resid_path = ENV["BURL_UI_SPEC_SETTINGS_RESID"]?)
  settings = Burl::UI::Settings.load(resid_path)
  settings.increase_font!
  STDOUT.puts settings.save(resid_path)
  STDOUT.flush
  LibC._exit(0)
end

if child_of_this_suite && (probe_path = ENV["BURL_UI_SPEC_LOCK_PROBE"]?)
  File.open(probe_path) do |file|
    lock = LibC::Flock.new
    lock.l_type = UI_SPEC_F_WRLCK.to_i16
    lock.l_whence = IO::Seek::Set.value.to_i16
    lock.l_start = 0x40000002_i64
    lock.l_len = 510_i64
    LibC._exit(3) unless LibC.fcntl(file.fd, UI_SPEC_F_GETLK, pointerof(lock)).zero?
    STDOUT.print(lock.l_type == 2 ? 0 : lock.l_pid)
    STDOUT.flush
  end
  LibC._exit(0)
end
