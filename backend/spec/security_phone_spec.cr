require "./spec_helper"
require "../src/burl/phone_pair"

# Plan 1967, pass 6 (the phone app): the one trust decision the phone's
# backend makes on its own. Red at master 106dea132; the review note under
# plan 1967 carries the severity, the reasoning and the fix. The rule the
# example asserts is the one the note proposes: a notebook directory bound
# to one home is not rebound to a different home by `bind!`; a person who
# means it removes the notebook and pulls it again.

private def paired_with(home : String, host : String) : Burl::PhoneEngine::Paired
  Burl::PhoneEngine::Paired.new(home, "home #{home[0, 4]}", Bytes.new(32, 7_u8), host,
    "http://192.0.2.#{home[0, 1].to_i(16) + 1}:7373", Time.utc, "0123456789abcdef0123456789abcdef")
end

describe "the phone's pairing (plan 1967, pass 6)" do
  it "does not rebind a notebook directory to a different home" do
    dir = File.tempname("burl-sec-phone")
    begin
      first = paired_with("a" * 64, "1" * 64)
      other = paired_with("b" * 64, "2" * 64)
      Burl::PhoneEngine.bind!(dir, first)
      expect_raises(Burl::PhoneEngine::Refused) do
        Burl::PhoneEngine.bind!(dir, other)
      end
      ref = File.read(File.join(dir, Burl::PhoneEngine::REF_FILE))
      Burl::PhoneEngine::Key.from_json(ref).home_fingerprint.should eq("a" * 64)
    ensure
      FileUtils.rm_rf(dir)
    end
  end
end
