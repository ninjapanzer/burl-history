# Prints the line->spec classification for the macro fixture, showing the
# macro-body-UNKNOWN requirement against real kcov.
# Run: nix shell nixpkgs#crystal nixpkgs#kcov -c crystal run examples/coverage_demo.cr
require "../src/muta"
require "file_utils"

fixture = File.expand_path("../spec/fixtures/macro", __DIR__)
root = File.join(Dir.tempdir, "muta-cov-#{Random.rand(1_000_000)}")
FileUtils.rm_rf(root); FileUtils.cp_r(fixture, root)

project = Muta::Project.new(root, "src", ["spec/macro_suite.cr"])
src = File.read(File.join(root, "src/macro_sample.cr"))
map = Muta::Coverage.measure(project, ["src/macro_sample.cr"], File.join(root, ".kcov"))

puts "line-to-spec classification for src/macro_sample.cr"
puts "-" * 60
src.each_line.with_index(1) do |code, n|
  c = map.classify("macro_sample.cr", n)
  tag = case c.kind
        when .covered_by?         then "COVERED  #{c.specs.join(",")}"
        when .macro_body_unknown? then "UNKNOWN (macro body -> full suite)"
        else                           "uncovered"
        end
  printf "L%-2d %-38s | %s\n", n, tag, code.chomp
end
FileUtils.rm_rf(root)
