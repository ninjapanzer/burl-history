var data = {lines:[
{"lineNum":"    1","line":"module M"},
{"lineNum":"    2","line":"  # Macro that GENERATES a method. Line 7 (`a + b`) is the mutable line;"},
{"lineNum":"    3","line":"  # it lives in the macro DEFINITION but runs as generated code per call."},
{"lineNum":"    4","line":"  macro make_adder(name)"},
{"lineNum":"    5","line":"    def self.{{name}}(a, b)"},
{"lineNum":"    6","line":"      a + b"},
{"lineNum":"    7","line":"    end"},
{"lineNum":"    8","line":"  end"},
{"lineNum":"    9","line":""},
{"lineNum":"   10","line":"  make_adder(add)","class":"lineCov","hits":"2","order":"1","possible_hits":"2",},
{"lineNum":"   11","line":"  make_adder(addtwo)"},
{"lineNum":"   12","line":""},
{"lineNum":"   13","line":"  # Hand-written control: only reached if called."},
{"lineNum":"   14","line":"  def self.plain(a, b)"},
{"lineNum":"   15","line":"    a * b"},
{"lineNum":"   16","line":"  end"},
{"lineNum":"   17","line":"end"},
]};
var percent_low = 25;var percent_high = 75;
var header = { "command" : "bin_macro_spec", "date" : "2026-09-14 10:59:46", "instrumented" : 1, "covered" : 1,};
var merged_data = [];
