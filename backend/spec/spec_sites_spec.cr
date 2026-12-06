require "./spec_helper"
require "../src/burl/instance"

# A backend spec run's two sites, its account home and its cache (plan
# 281, ACCOUNTSITE). Both hold handoff sockets, and a socket path is
# capped at 107 bytes (`Burl::Instance::SOCKET_PATH_MAX`). They used to be
# `File.tempname`s under TMPDIR: under `just spec`, whose TMPDIR is a
# /dev/shm directory that `nix develop` nests its own nix-shell directory
# in, the account site's socket was 125 bytes. `Instance.addressable?`
# went false there, and instance_site_spec and lock_site_followup_spec
# failed on a laptop and nowhere else.
#
# The children below are this spec binary run again with its sites unset,
# so each makes its own, as a top-level run does. BURL_SPEC_SITES_REPORT
# names a file the child writes them to.

private SPEC_SITES_SOCKET = "#{"0" * 32}.sock" # Instance's form: 32 hex of an identity's sha256

private def spec_sites_child(args : Array(String), env = {} of String => String?) : {Process::Status, String, Array(String)}
  report = File.tempname("sitesreport")
  full_env = {"BURL_SPEC_ACCOUNT_HOME" => nil, "BURL_SPEC_CACHE" => nil,
              "BURL_SPEC_SITES_REPORT" => report} of String => String?
  env.each { |key, value| full_env[key] = value }
  error = IO::Memory.new
  status = Process.run(Process.executable_path.not_nil!, args, env: full_env,
    output: Process::Redirect::Close, error: error)
  made = File.exists?(report) ? File.read(report).lines : [] of String
  File.delete?(report)
  {status, error.to_s, made}
end

if ENV["BURL_SPEC_SITES_FAIL"]?
  describe "spec sites, a run that fails" do
    it "SPEC-SITES fails on purpose" do
      fail "on purpose, so the run's exit is a failure"
    end
  end
end

describe "a backend spec run's account home and cache (plan 281, ACCOUNTSITE)" do
  it "leaves room for a handoff socket at both sites, whatever TMPDIR is" do
    {Burl::Database.lock_dir, Burl::Database.account_lock_dir.not_nil!}.each do |dir|
      File.join(dir, SPEC_SITES_SOCKET).bytesize.should be <= Burl::Instance::SOCKET_PATH_MAX
    end
  end

  it "makes them short directories under /tmp, not under TMPDIR" do
    {ENV["BURL_SPEC_ACCOUNT_HOME"], ENV["BURL_SPEC_CACHE"]}.zip({"bh", "bc"}).each do |dir, prefix|
      dir.should match(/\A\/tmp\/#{prefix}[0-9a-f]{6}\z/)
      File.info(dir).permissions.value.should eq(0o700)
    end
  end

  it "removes the sites a run made when it ends, passed or failed" do
    status, _, made = spec_sites_child(["-e", "SPEC-SITES-NO-SUCH-EXAMPLE"])
    status.success?.should be_true
    made.size.should eq(2)
    made.each { |dir| Dir.exists?(dir).should be_false }

    status, _, made = spec_sites_child(["-e", "SPEC-SITES fails on purpose"], {"BURL_SPEC_SITES_FAIL" => "1"})
    status.success?.should be_false
    made.size.should eq(2)
    made.each { |dir| Dir.exists?(dir).should be_false }
  end

  it "refuses to start with a site too long for a socket, naming the cap and the length" do
    long = "/tmp/#{"c" * 80}#{Random::Secure.hex(3)}"
    Dir.mkdir_p(long)
    begin
      status, error, made = spec_sites_child(["-e", "SPEC-SITES-NO-SUCH-EXAMPLE"], {"BURL_SPEC_CACHE" => long})
      status.success?.should be_false
      socket = File.join(long, "burl", "locks", SPEC_SITES_SOCKET)
      error.should contain("#{socket.bytesize} bytes")
      error.should contain("cap of #{Burl::Instance::SOCKET_PATH_MAX}")
      # It made the account home, and took it away before refusing.
      made.size.should eq(1)
      Dir.exists?(made.first).should be_false
    ensure
      FileUtils.rm_rf(long)
    end
  end
end
