require "./spec_helper"
require "../src/burl/cli"
require "../src/burl/serve/web"

# ADR-0060, plan 1029 (Paul's Q3 on REVIEW 1739): a drain records each
# contested item in `picks`, serve's receive and `burl-backend merge` name
# it, and `burl-backend picks PATH` counts them. The one shape built in v38
# is `reorder-both`: both sides reordered a note's lines, differently, and
# home's order stands. Helpers are prefixed `pk_`, since every backend spec
# shares one binary.

private record PkRun, status : Int32, stdout : String, stderr : String

private def pk_cli(*argv : String) : PkRun
  captured_out, captured_err = IO::Memory.new, IO::Memory.new
  status = Burl::CLI.run(argv.to_a, captured_out, captured_err)
  PkRun.new(status, captured_out.to_s, captured_err.to_s)
end

private def pk_note(db : Burl::Database, title : String) : Burl::Note
  Burl::Notes.new(db.db).all.find { |note| note.title == title } || raise "no note titled #{title.inspect}"
end

private def pk_move(db : Burl::Database, title : String, from : Int32, to : Int32) : Nil
  blocks = Burl::Blocks.new(db.db)
  rows = blocks.of(pk_note(db, title).id)
  moving = rows[from]
  rest = rows.reject { |row| row.stable_id == moving.stable_id }
  blocks.reorder(moving.stable_id,
    after: to.zero? ? nil : rest[to - 1].ordinal,
    before: rest[to]?.try(&.ordinal))
end

# Home with one note, published to a copy that shares its history.
private def pk_fork(&)
  with_test_db do |home|
    with_scratch_path do |copy_path|
      Burl::Notes.new(home.db).create(nil, "Alpha", body: "one\ntwo\nthree")
      home.save
      home.publish_copy_to(copy_path)
      yield home, copy_path
    end
  end
end

private def pk_in_copy(copy_path : String, &)
  copy = Burl::Database.open(copy_path)
  begin
    yield copy
  ensure
    copy.save
    copy.close
  end
end

# Both sides reordered "Alpha", differently: the one contested shape.
private def pk_both_reordered(home : Burl::Database, copy_path : String) : Nil
  pk_in_copy(copy_path) { |copy| pk_move(copy, "Alpha", 2, 0) }
  pk_move(home, "Alpha", 1, 0)
  home.save
end

private def pk_rows(db : Burl::Database) : Array({String, String, String, String, String?, String, String?, String})
  rows = [] of {String, String, String, String, String?, String, String?, String}
  db.db.query("SELECT import_id, shape, note_id, rule_answer, applied, decided_by, decider, state FROM picks ORDER BY id") do |rs|
    rs.each do
      rows << {rs.read(String), rs.read(String), rs.read(String), rs.read(String), rs.read(String?),
               rs.read(String), rs.read(String?), rs.read(String)}
    end
  end
  rows
end

describe "a drain records its contested items (ADR-0060)" do
  it "writes one row for a note both sides reordered, naming what the rule did" do
    pk_fork do |home, copy_path|
      pk_both_reordered(home, copy_path)
      result = home.import_from!(copy_path)
      result.reorders_declined.should eq(1)
      rows = pk_rows(home)
      rows.size.should eq(1)
      import_id, shape, note_id, rule_answer, applied, decided_by, decider, state = rows.first
      import_id.should eq(result.import_id)
      shape.should eq("reorder-both")
      note_id.should eq(pk_note(home, "Alpha").stable_id)
      rule_answer.should eq("mine")
      applied.should eq("mine")
      decided_by.should eq("rule")
      decider.should be_nil
      state.should eq("applied")
    end
  end

  it "says it in the result: the note, its title, the shape and what the rule did" do
    pk_fork do |home, copy_path|
      pk_both_reordered(home, copy_path)
      result = home.import_from!(copy_path)
      result.picks_defaulted.size.should eq(1)
      item = result.picks_defaulted.first
      item.shape.should eq("reorder-both")
      item.note_title.should eq("Alpha")
      item.note_id.should eq(pk_note(home, "Alpha").stable_id)
      item.rule_answer.should eq("mine")
    end
  end

  it "writes nothing when only one side reordered (the absence control)" do
    pk_fork do |home, copy_path|
      pk_in_copy(copy_path) { |copy| pk_move(copy, "Alpha", 2, 0) }
      result = home.import_from!(copy_path)
      result.reorders_declined.should eq(0)
      result.picks_defaulted.should be_empty
      pk_rows(home).should be_empty
    end
  end

  it "writes nothing when both sides reordered to the same order" do
    pk_fork do |home, copy_path|
      pk_in_copy(copy_path) { |copy| pk_move(copy, "Alpha", 2, 0) }
      pk_move(home, "Alpha", 2, 0)
      home.save
      home.import_from!(copy_path).picks_defaulted.should be_empty
      pk_rows(home).should be_empty
    end
  end

  it "is not written by a dry run" do
    pk_fork do |home, copy_path|
      pk_both_reordered(home, copy_path)
      home.import_report(copy_path)
      pk_rows(home).should be_empty
    end
  end

  it "keeps the row when the copy is forgotten, and loses it only with its import" do
    pk_fork do |home, copy_path|
      pk_both_reordered(home, copy_path)
      home.import_from!(copy_path)
      home.db.exec("DELETE FROM published_copies")
      pk_rows(home).size.should eq(1)
    end
  end
end

describe "burl-backend merge names each contested item" do
  it "prints one line per item, with the note's title and what the rule did" do
    with_scratch_path do |home_path|
      with_scratch_path do |copy_path|
        home = Burl::Database.create(home_path)
        Burl::Notes.new(home.db).create(nil, "Alpha", body: "one\ntwo\nthree")
        home.save
        home.publish_copy_to(copy_path)
        pk_both_reordered(home, copy_path)
        home.close

        run = pk_cli("merge", home_path, copy_path)
        run.status.should eq(Burl::CLI::OK)
        run.stdout.should contain("Alpha: your order kept (both sides reordered it)")
      end
    end
  end

  it "prints no such line when nothing was contested" do
    with_scratch_path do |home_path|
      with_scratch_path do |copy_path|
        home = Burl::Database.create(home_path)
        Burl::Notes.new(home.db).create(nil, "Alpha", body: "one\ntwo\nthree")
        home.save
        home.publish_copy_to(copy_path)
        pk_in_copy(copy_path) { |copy| pk_move(copy, "Alpha", 2, 0) }
        home.close

        run = pk_cli("merge", home_path, copy_path)
        run.status.should eq(Burl::CLI::OK)
        run.stdout.should_not contain("both sides reordered it")
      end
    end
  end
end

describe "serve's receive names each contested item" do
  it "puts picks_defaulted in the JSON, empty when nothing was contested" do
    pk_fork do |home, copy_path|
      pk_both_reordered(home, copy_path)
      result = home.import_from!(copy_path)
      json = JSON.parse(Burl::Serve::Web.receive_result_json(result))
      json["reorders_declined"].as_i.should eq(1)
      items = json["picks_defaulted"].as_a
      items.size.should eq(1)
      items.first["shape"].as_s.should eq("reorder-both")
      items.first["note"].as_s.should eq("Alpha")
      items.first["rule_did"].as_s.should eq("mine")
    end
    clean = Burl::Import::Result.new("i", "r", 0)
    JSON.parse(Burl::Serve::Web.receive_result_json(clean))["picks_defaulted"].as_a.should be_empty
  end

  it "lists each one on the result page" do
    pk_fork do |home, copy_path|
      pk_both_reordered(home, copy_path)
      page = Burl::Serve::Web.receive_result_page(home.import_from!(copy_path))
      page.should contain("Alpha")
      page.should contain("your order kept")
    end
  end
end

describe "burl-backend picks PATH" do
  it "counts the items by shape and who decided, and opens the file read-only" do
    with_scratch_path do |home_path|
      with_scratch_path do |copy_path|
        home = Burl::Database.create(home_path)
        Burl::Notes.new(home.db).create(nil, "Alpha", body: "one\ntwo\nthree")
        home.save
        home.publish_copy_to(copy_path)
        pk_both_reordered(home, copy_path)
        home.import_from!(copy_path)
        home.save
        home.close

        before = File.read(home_path)
        run = pk_cli("picks", home_path)
        run.status.should eq(Burl::CLI::OK)
        run.stdout.should contain("reorder-both: rule 1, person 0, agent 0")
        File.read(home_path).should eq(before)
      end
    end
  end

  it "says so when nothing was recorded, and that is not a failure" do
    with_scratch_path do |path|
      Burl::Database.create(path).close
      run = pk_cli("picks", path)
      run.status.should eq(Burl::CLI::OK)
      run.stdout.should contain("no contested items recorded")
    end
  end

  it "prints a shape it does not know as itself" do
    with_scratch_path do |path|
      db = Burl::Database.create(path)
      db.db.exec("INSERT INTO imports (import_id, source_kind, fork_root, theirs_root, pre_import_root) VALUES ('i', 'copy', x'00', x'00', x'00')")
      db.db.exec("INSERT INTO picks (import_id, shape, note_id, rule_answer, decided_by, state) VALUES ('i', 'future-shape', 'n', 'a', 'person', 'applied')")
      db.save
      db.close
      pk_cli("picks", path).stdout.should contain("future-shape: rule 0, person 1, agent 0")
    end
  end
end
