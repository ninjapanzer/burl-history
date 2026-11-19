# libburl.so for the Android spike (plan 1507): burl's whole engine, with
# every C library linked in statically, behind one JNI function. The build
# copies this file into backend/src/ so `require "./burl"` resolves.
#
# The JNI function touches every static library once, so the phone run
# shows each of them working: SQLite and the schema (an in-memory
# Burl::Database), cmark-gfm (markdown to HTML), OpenSSL (SHA-512, and an
# Ed25519 verify that must answer false), PCRE2 (a regex), and Boehm GC.
require "./burl"

lib LibJNI
  alias JNIEnv = Void**
end

module BurlDroid
  def self.report : String
    parts = [] of String
    parts << "crystal #{Crystal::VERSION} android=#{{{ flag?(:android) }}}"

    db = Burl::Database.in_memory("spike.burl")
    version = db.@db.scalar("SELECT sqlite_version()").as(String)
    tables = db.@db.scalar("SELECT count(*) FROM sqlite_schema WHERE type = 'table'").as(Int64)
    parts << "sqlite=#{version} tables=#{tables}"

    parts << "cmark=#{Cmark.gfm_to_html("# burl").strip}"

    digest = Digest::SHA512.hexdigest("burl")[0, 12]
    verified = Burl::Identity.verify?(Bytes.new(32, 1u8), "burl".to_slice, Bytes.new(64))
    parts << "sha512=#{digest} ed25519_bogus_verifies=#{verified}"

    parts << "regex=#{/b(u+)rl/.match("buuurl").try &.[1]}"
    ch = Channel(Int32).new
    spawn { ch.send 42 }
    parts << "fiber=#{ch.receive}"
    GC.collect
    parts << "gc=ok"
    parts.join(" ")
  rescue ex
    "error: #{ex.class}: #{ex.message}"
  end
end

fun jni_on_load = "JNI_OnLoad"(vm : Void*, reserved : Void*) : Int32
  GC.init
  Crystal.init_runtime
  # A real argv: the engine reads PROGRAM_NAME (argv[0]) at startup, and a
  # null argv crashed it in kernel.cr on the phone (2026-11-18, Test 1b).
  argv = Pointer(UInt8*).malloc(2)
  argv[0] = "libburl".to_unsafe
  argv[1] = Pointer(UInt8).null
  Crystal.main_user_code(1, argv)
  0x00010006 # JNI_VERSION_1_6
end

fun jni_hello = "Java_co_burl_droid_MainActivity_hello"(env : LibJNI::JNIEnv, cls : Void*) : Void*
  s = BurlDroid.report
  # (*env)->NewStringUTF is slot 167 of JNINativeInterface.
  table = env.value.as(Void**)
  new_string_utf = Proc(LibJNI::JNIEnv, UInt8*, Void*).new(table[167], Pointer(Void).null)
  new_string_utf.call(env, s.to_unsafe)
end
