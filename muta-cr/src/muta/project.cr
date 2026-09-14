module Muta
  # A target for muta-cr is nothing more than "a Crystal project with a
  # spec suite." This carries the paths/config; muta-cr NEVER imports the
  # target's code, only shells out to `crystal` against these paths.
  #
  # Extraction boundary (note 142): burl is the eventual first *user* of
  # this type, never a dependency of it.
  struct Project
    getter root : String
    getter src_dir : String
    getter spec_files : Array(String)
    getter switch_env : String

    def initialize(@root : String, @src_dir : String = "src",
                   @spec_files : Array(String) = [] of String,
                   @switch_env : String = "MUTA_ACTIVE")
    end

    def src_path : String
      File.join(root, src_dir)
    end

    def path(rel : String) : String
      File.join(root, rel)
    end
  end
end
