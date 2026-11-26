require "./spec_helper"
require "../src/burl/cli"

# Plan 430 slice 6 (ADR-0061): `recipes due` and `recipes run-due`. Each
# example says what was predicted.

private record CliRun, status : Int32, stdout : String, stderr : String

private def recipes_cli(argv : Array(String)) : CliRun
  stdout, stderr = IO::Memory.new, IO::Memory.new
  status = Burl::CLI.run(argv, stdout, stderr)
  CliRun.new(status, stdout.to_s, stderr.to_s)
end

private def recipes_notebook(&)
  with_scratch_path do |path|
    db = Burl::Database.create(path)
    notes = Burl::Notes.new(db.db)
    recipe = notes.create(nil, "Tidy", body: "Recipe: r\n  When every day at 07:00\n  Archive [[Inbox]]", format: "recipe")
    notes.create(nil, "Inbox")
    Burl::Recipe::Acceptance.new(db.db, notes).accept!(recipe.id)
    db.save
    db.close
    yield path
  end
end

describe "burl-backend recipes" do
  # Predicted: `due` lists the occurrence and writes nothing (a second `due`
  # says the same); `run-due` runs and records it, exit 0, and `due` then
  # says nothing is due; a bad clock and an unknown sub-verb are refused.
  it "lists what is due, runs it once and records it" do
    recipes_notebook do |path|
      before = File.read(path)
      due = recipes_cli(["recipes", "due", path, "--now=2099-01-05T09:12"])
      {due.status, due.stdout}.should eq({0, "2099-01-05T07:00  run   late     Tidy\n"})
      recipes_cli(["recipes", "due", path, "--now=2099-01-05T09:12"]).stdout.should eq(due.stdout)
      File.read(path).should eq(before)
      ran = recipes_cli(["recipes", "run-due", path, "--now=2099-01-05T09:12"])
      {ran.status, ran.stdout}.should eq({0, "2099-01-05T07:00  ran      Tidy (1 change)\n"})
      recipes_cli(["recipes", "due", path, "--now=2099-01-05T09:13"]).stdout.should eq("nothing is due\n")
      recipes_cli(["recipes", "run-due", path, "--now=2099-01-05T09:13"]).stdout.should eq("nothing is due\n")
      bad = recipes_cli(["recipes", "due", path, "--now=tomorrow"])
      bad.status.should_not eq(0)
      bad.stderr.should contain("--now is written YYYY-MM-DDTHH:MM")
      recipes_cli(["recipes", "tidy", path]).status.should_not eq(0)
    end
  end

  # Predicted: a notebook older than this burl's format is refused in one
  # line by both sub-verbs, and left byte-identical.
  it "refuses an older notebook in one line, without upgrading it" do
    recipes_notebook do |path|
      DB.open("sqlite3://#{path}") { |raw| raw.exec "PRAGMA user_version = #{Burl::Migrate::CURRENT_VERSION - 1}" }
      before = File.read(path)
      {"due", "run-due"}.each do |sub|
        run = recipes_cli(["recipes", sub, path, "--now=2099-01-05T09:12"])
        run.status.should_not eq(0)
        run.stderr.lines.size.should eq(1)
      end
      File.read(path).should eq(before)
    end
  end
end
