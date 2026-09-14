require "file_utils"
require "./project"

module Muta
  # Muta::Coverage -- builds a per-source-line -> spec-file map from kcov,
  # for PIT-style test selection: a mutation on line L runs only the specs
  # that EXECUTE L.
  #
  # BAKED-IN REQUIREMENT (measured, proto/coverage/macro): a source line
  # with NO kcov entry is UNKNOWN, never "uncovered." Crystal attributes
  # macro-generated execution to the macro CALL SITE, so a line inside a
  # `macro` DEFINITION body shows no coverage even though its generated
  # copies ran. Such a line falls back to "run the full suite," never "no
  # spec covers it." The selection speedup does not apply to macro-body
  # mutations. A line with no coverage that is NOT inside a macro body is
  # genuinely uncovered/dead.
  module Coverage
    # ------------------------------------------------------------------
    # Pure: which source lines sit inside a `macro ... end` block.
    # ------------------------------------------------------------------
    #
    # Keyword-nesting counter over statement-leading keywords. A line is
    # "macro-body" when the open-block stack contains a `macro` frame.
    # Modifier `if`/`unless`/`while`/`until` never open here because we
    # only match a keyword at the START of the stripped line. Strings and
    # heredocs carrying these keywords are out of scope (documented).
    module MacroScanner
      OPENERS = %w(macro def class struct module enum lib annotation
        if unless while until case begin)

      def self.macro_line_set(source : String) : Set(Int32)
        result = Set(Int32).new
        stack = [] of String
        source.each_line.with_index(1) do |raw, lineno|
          line = strip_comment(raw).strip
          in_macro = stack.includes?("macro")
          result << lineno if in_macro

          # Opener detection on the leading keyword.
          if kw = leading_opener(line)
            stack << kw
          elsif line.starts_with?("end") && (line == "end" || line.starts_with?("end ") || line.starts_with?("end."))
            stack.pop? # close nearest block
          elsif ends_with_do?(line)
            stack << "do"
          end
        end
        result
      end

      private def self.leading_opener(line : String) : String?
        OPENERS.find do |kw|
          line == kw || line.starts_with?("#{kw} ") || line.starts_with?("#{kw}(")
        end
      end

      private def self.ends_with_do?(line : String) : Bool
        line.ends_with?(" do") || line.ends_with?(")do") || line == "do"
      end

      private def self.strip_comment(line : String) : String
        # naive: cut at a ` #` that is not inside a string. Good enough for
        # the macro-detection use; documented limitation.
        idx = line.index(" #")
        idx ? line[0, idx] : line
      end
    end

    # ------------------------------------------------------------------
    # Pure: parse a kcov cobertura.xml into filename -> {line => hits}.
    # ------------------------------------------------------------------
    module Cobertura
      def self.parse(xml : String) : Hash(String, Hash(Int32, Int32))
        out = Hash(String, Hash(Int32, Int32)).new
        # Split into <class ...> ... </class> blocks; each carries a filename.
        xml.scan(/<class\b[^>]*\bfilename="([^"]+)"[^>]*>(.*?)<\/class>/m) do |m|
          file = m[1]
          body = m[2]
          lines = out[file] ||= Hash(Int32, Int32).new
          body.scan(/<line\b[^>]*\bnumber="(\d+)"[^>]*\bhits="(\d+)"/m) do |lm|
            lines[lm[1].to_i] = lm[2].to_i
          end
        end
        out
      end
    end

    # ------------------------------------------------------------------
    # A classification result for one (file, line).
    # ------------------------------------------------------------------
    enum Kind
      CoveredBy        # >=1 spec executed the line
      MacroBodyUnknown # no kcov entry, but line is inside a macro body
      Uncovered        # no kcov entry and not a macro body: dead / no spec
    end

    struct Classification
      getter kind : Kind
      getter specs : Array(String)

      def initialize(@kind : Kind, @specs : Array(String) = [] of String)
      end

      # Which spec files to run for a mutation on this line.
      #   :run_named -> the concrete spec set (fast path)
      #   :run_all   -> macro body: full suite, selection does not apply
      #   :none      -> nothing covers it; muta-cr flags as untested
      def selection : {Symbol, Array(String)}
        case kind
        in Kind::CoveredBy        then {:run_named, specs}
        in Kind::MacroBodyUnknown then {:run_all, [] of String}
        in Kind::Uncovered        then {:none, [] of String}
        end
      end
    end

    # ------------------------------------------------------------------
    # The map: per-spec cobertura + a per-source macro scan -> classify.
    # ------------------------------------------------------------------
    class LineMap
      # hits[file][line] => set of spec files that executed it (hits>0)
      @hits : Hash(String, Hash(Int32, Set(String)))
      # macro-body line sets per source file
      @macro_lines : Hash(String, Set(Int32))

      def initialize
        @hits = Hash(String, Hash(Int32, Set(String))).new
        @macro_lines = Hash(String, Set(Int32)).new
      end

      # Register one source file's contents (for macro-body detection).
      def add_source(file : String, contents : String)
        @macro_lines[normalize(file)] = MacroScanner.macro_line_set(contents)
      end

      # Fold one spec's cobertura map in, tagging every hit>0 line.
      def add_run(spec_file : String, cobertura : Hash(String, Hash(Int32, Int32)))
        cobertura.each do |file, lines|
          nf = normalize(file)
          lines.each do |lineno, hits|
            next if hits <= 0
            (@hits[nf] ||= Hash(Int32, Set(String)).new)[lineno] ||= Set(String).new
            @hits[nf][lineno] << spec_file
          end
        end
      end

      def classify(file : String, line : Int32) : Classification
        nf = normalize(file)
        if (byline = @hits[nf]?) && (specs = byline[line]?) && !specs.empty?
          return Classification.new(Kind::CoveredBy, specs.to_a.sort)
        end
        if (ml = @macro_lines[nf]?) && ml.includes?(line)
          return Classification.new(Kind::MacroBodyUnknown)
        end
        Classification.new(Kind::Uncovered)
      end

      # basename match so absolute kcov paths line up with relative source
      private def normalize(file : String) : String
        File.basename(file)
      end
    end

    # ------------------------------------------------------------------
    # Integration driver: compile each spec to its own binary, run under
    # kcov, parse cobertura, build the LineMap. Shells out to crystal+kcov.
    # ------------------------------------------------------------------
    #
    # `runner` lets tests inject a fake; default shells out for real.
    def self.measure(project : Project,
                     source_files : Array(String),
                     work_dir : String? = nil,
                     runner : Proc(Project, String, String, String)? = nil) : LineMap
      map = LineMap.new
      source_files.each do |sf|
        map.add_source(File.basename(sf), File.read(project.path(sf)))
      end

      wd = work_dir || File.join(project.root, ".muta-kcov")
      Dir.mkdir_p(wd)
      run = runner || ->(p : Project, spec : String, dir : String) { shell_kcov(p, spec, dir) }

      project.spec_files.each do |spec|
        outdir = File.join(wd, "kcov-" + File.basename(spec, ".cr"))
        xml = run.call(project, spec, outdir)
        map.add_run(spec, Cobertura.parse(xml))
      end
      map
    end

    # Compile one spec file, run under kcov limited to the src dir, return
    # the cobertura.xml text. Uses `nix shell nixpkgs#crystal nixpkgs#kcov`.
    def self.shell_kcov(project : Project, spec : String, outdir : String) : String
      bin = File.join(outdir, "bin")
      Dir.mkdir_p(bin)
      binpath = File.join(bin, File.basename(spec, ".cr"))
      src = project.src_path

      build = run_cmd(["nix", "shell", "nixpkgs#crystal", "-c",
                       "crystal", "build", project.path(spec), "-o", binpath],
        project.root)
      raise "crystal build failed for #{spec}: #{build[:err]}" unless build[:status] == 0

      kout = File.join(outdir, "kcov")
      FileUtils.rm_rf(kout)
      cov = run_cmd(["nix", "shell", "nixpkgs#kcov", "-c",
                     "kcov", "--include-path=#{src}", kout, binpath],
        project.root)
      raise "kcov failed for #{spec}: #{cov[:err]}" unless cov[:status] == 0

      # kcov writes a hashed run dir plus a same-named symlink alias; target
      # the hashed dir explicitly (proto RESULT gotcha #3).
      xmls = Dir.glob(File.join(kout, "*.????????", "cobertura.xml"))
      raise "no cobertura.xml under #{kout}" if xmls.empty?
      File.read(xmls.first)
    end

    private def self.run_cmd(argv : Array(String), chdir : String)
      sout = IO::Memory.new
      serr = IO::Memory.new
      status = Process.run(argv[0], argv[1..], chdir: chdir, output: sout, error: serr)
      {status: status.exit_code, out: sout.to_s, err: serr.to_s}
    end
  end
end
