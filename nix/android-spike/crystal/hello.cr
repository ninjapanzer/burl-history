puts "hello from crystal #{Crystal::VERSION} on #{{{ flag?(:android) ? "android" : "other" }}}"
r = /b(u+)rl/.match("buuurl")
puts "regex: #{r.try &.[1]}"
ch = Channel(Int32).new
spawn { ch.send 42 }
puts "fiber: #{ch.receive}"
GC.collect
puts "gc ok"
