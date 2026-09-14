require "../spec_helper"

# Integration: shells out to `nix shell nixpkgs#crystal nixpkgs#kcov`.
# Proves the line->spec map is built from REAL kcov output, and that the
# macro-body requirement holds against a real macro fixture.
# A mutation site is a CODE line; skip comment lines (the macro fixture's
# header comment also contains the literal `a + b`).
private def line_of(src : String, needle : String) : Int32
  src.lines.index! { |l| !l.lstrip.starts_with?("#") && l.includes?(needle) } + 1
end

describe "Muta::Coverage.measure (integration, real kcov)" do
  it "attributes a covered body line to its spec and leaves an unrun method uncovered" do
    pending! "nix unavailable" unless SpecSupport.have_nix?

    SpecSupport.with_fixture("calc") do |root|
      project = Muta::Project.new(root, "src", ["spec/calc_suite.cr"])
      src = File.read(File.join(root, "src/calc.cr"))
      map = Muta::Coverage.measure(project, ["src/calc.cr"], File.join(root, ".kcov"))

      combine_body = line_of(src, "a + b") # exercised by calc_spec
      scale_body = line_of(src, "x * 2")   # scale() called by NO spec

      c = map.classify("calc.cr", combine_body)
      c.kind.should eq(Muta::Coverage::Kind::CoveredBy)
      c.specs.should eq(["spec/calc_suite.cr"])

      # scale is dead-code-eliminated (uncalled) -> no kcov entry, and it is
      # NOT a macro body, so it is genuinely Uncovered.
      map.classify("calc.cr", scale_body).kind.should eq(Muta::Coverage::Kind::Uncovered)
    end
  end

  it "classifies a macro-body line as UNKNOWN, its call site as covered" do
    pending! "nix unavailable" unless SpecSupport.have_nix?

    SpecSupport.with_fixture("macro") do |root|
      project = Muta::Project.new(root, "src", ["spec/macro_suite.cr"])
      src = File.read(File.join(root, "src/macro_sample.cr"))
      map = Muta::Coverage.measure(project, ["src/macro_sample.cr"], File.join(root, ".kcov"))

      body_line = line_of(src, "a + b") # inside the macro definition
      call_site = line_of(src, "make_adder(add)")

      # The generated add() ran, but kcov attributes it to the CALL SITE.
      map.classify("macro_sample.cr", call_site).kind.should eq(Muta::Coverage::Kind::CoveredBy)

      # The macro BODY line shows no coverage -> UNKNOWN, never "uncovered".
      # Selection falls back to the full suite for a mutation here.
      body = map.classify("macro_sample.cr", body_line)
      body.kind.should eq(Muta::Coverage::Kind::MacroBodyUnknown)
      body.selection[0].should eq(:run_all)
    end
  end
end
