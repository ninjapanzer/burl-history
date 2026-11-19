# A Crystal shared library for JNI (spike, plan 1507). There is no C main:
# JNI_OnLoad brings the runtime up once, then the exported function runs
# on the caller's thread.

lib LibJNI
  alias JNIEnv = Void**
end

@[NoInline]
def burl_report : String
  m = /b(u+)rl/.match("buuurl")
  ch = Channel(Int32).new
  spawn { ch.send 42 }
  v = ch.receive
  GC.collect
  "crystal #{Crystal::VERSION} android=#{{{ flag?(:android) }}} regex=#{m.try &.[1]} fiber=#{v} gc=ok"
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
  s = burl_report
  # (*env)->NewStringUTF is slot 167 of JNINativeInterface.
  table = env.value.as(Void**)
  new_string_utf = Proc(LibJNI::JNIEnv, UInt8*, Void*).new(table[167], Pointer(Void).null)
  new_string_utf.call(env, s.to_unsafe)
end
