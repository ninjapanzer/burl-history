require "./spec_helper"

# Format v38 (ADR-0060): the `picks` table and a content hash in
# `sqlar_list_idx`. Red first: none of it exists when this is written.
# Helpers are prefixed `v38_`, since every backend spec shares one binary.

private def v38_raw(path : String, & : DB::Database -> T) : T forall T
  raw = DB.open("sqlite3://#{URI.encode_path(File.expand_path(path))}")
  begin
    yield raw
  ensure
    raw.close
  end
end

# `(type, name)` of every object and `table.column` of every column, the
# two things a build's write guard compares (`SchemaKnowledge`).
private def v38_declared(db : DB::Database) : Set(String)
  found = Set(String).new
  db.query("SELECT type, name FROM sqlite_schema WHERE name NOT LIKE 'sqlite\\_%' ESCAPE '\\'") do |rs|
    rs.each { found << "#{rs.read(String)} #{rs.read(String)}" }
  end
  tables = db.query_all("SELECT name FROM sqlite_schema WHERE type = 'table' AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\'", as: String)
  tables.each do |table|
    db.query("SELECT name FROM pragma_table_info(?)", table) do |rs|
      rs.each { found << "column #{table}.#{rs.read(String)}" }
    end
  end
  found
end

# What v37's schema (frozen in spec/fixtures/schema_v37.sql) declares: the
# reference a build at 37 measures a file against.
private def v38_v37_declared : Set(String)
  with_scratch_path do |path|
    replay_sql_script(File.read(File.join(__DIR__, "fixtures", "schema_v37.sql")), into: path)
    v38_raw(path) { |db| return v38_declared(db) }
  end
  Set(String).new
end

private def v38_schema(db : DB::Database) : Array({String, String, String?})
  rows = [] of {String, String, String?}
  db.query("SELECT type, name, sql FROM sqlite_schema ORDER BY type, name") do |rs|
    rs.each { rows << {rs.read(String), rs.read(String), rs.read(String?).try(&.gsub(/\s+/, " ").strip)} }
  end
  rows
end

private def v38_index_columns(db : DB::Database, index : String) : Array(String)
  db.query_all("SELECT name FROM pragma_index_info(?) ORDER BY seqno", index, as: String)
end

# A v37 file: a fresh one with v38's two changes taken back out, which is
# exactly master's schema before v38.
private def v38_downgrade!(path : String) : Nil
  v38_raw(path) do |raw|
    raw.exec "DROP TABLE picks"
    raw.exec "DROP INDEX sqlar_list_idx"
    raw.exec "CREATE INDEX sqlar_list_idx ON sqlar (note_id, filename, mime_type, sz, created_at)"
    raw.exec "PRAGMA user_version = 37"
  end
end

private def v38_with_v37_file(&)
  with_scratch_path do |path|
    Burl::Database.create(path).close
    v38_downgrade!(path)
    v38_raw(path) { |raw| raw.scalar("PRAGMA user_version").as(Int64).should eq 37 } # the fixture fired
    yield path
  end
end

describe "migration v38 (ADR-0060)" do
  it "is the current version" do
    Burl::Migrate::CURRENT_VERSION.should eq(38)
  end

  it "takes a v37 file to v38: the picks table and the wider index, the schema a fresh file has" do
    v38_with_v37_file do |path|
      v38_raw(path) do |raw|
        raw.scalar("SELECT count(*) FROM sqlite_schema WHERE name = 'picks'").as(Int64).should eq(0)
        v38_index_columns(raw, "sqlar_list_idx").should_not contain("content_hash") # the control: v37's shape
      end

      Burl::Database.open(path).close

      with_scratch_path do |fresh_path|
        fresh = Burl::Database.create(fresh_path)
        begin
          v38_raw(path) do |raw|
            raw.scalar("PRAGMA user_version").as(Int64).should eq 38
            v38_schema(raw).should eq(v38_schema(fresh.db))
            v38_index_columns(raw, "sqlar_list_idx").should eq(%w(note_id filename mime_type sz created_at content_hash))
          end
        ensure
          fresh.close
        end
      end

      # A second open finds nothing to do.
      before = v38_raw(path) { |raw| v38_schema(raw) }
      Burl::Database.open(path).close
      v38_raw(path) { |raw| v38_schema(raw).should eq(before) }
    end
  end

  it "keeps every attachment a v37 file holds, and lists it through the wider index" do
    with_scratch_path do |path|
      db = Burl::Database.create(path)
      note = Burl::Notes.new(db.db).create(nil, "Holder", body: "x")
      Burl::Attachments.new(db.db).add(note.id, "a.txt", "hello".to_slice, "text/plain")
      db.save
      db.close
      v38_downgrade!(path)

      migrated = Burl::Database.open(path)
      begin
        list = Burl::Attachments.new(migrated.db).list(note.id)
        list.map(&.filename).should eq(["a.txt"])
        list.first.content_hash.should eq(Digest::SHA256.hexdigest("hello"))
        migrated.db.scalar("SELECT content_hash FROM sqlar WHERE note_id = ?", note.id).as(String)
          .should eq(Digest::SHA256.hexdigest("hello"))
      ensure
        migrated.close
      end
    end
  end

  it "leaves every note alone: the tree hash does not move" do
    with_scratch_path do |path|
      db = Burl::Database.create(path)
      Burl::Notes.new(db.db).create(nil, "One", body: "x")
      db.save
      before = db.merkle.root_hash
      db.close
      v38_downgrade!(path)
      reopened = Burl::Database.open(path)
      begin
        reopened.merkle.root_hash.should eq(before)
      ensure
        reopened.close
      end
    end
  end

  it "adds exactly one thing a v37 build does not declare, which is why it refuses the file" do
    v38_with_v37_file do |path|
      Burl::Database.open(path).close
      v38_raw(path) do |raw|
        # The wider index keeps its name and adds no column to a table, so
        # only the table is new to the guard; its columns are not counted
        # apart from it.
        extra = (v38_declared(raw) - v38_v37_declared).reject(&.starts_with?("column picks."))
        extra.to_a.sort.should eq(["index picks_import_idx", "table picks"])
      end
    end
  end

  it "has the columns ADR-0060 names, with decided_by and state held to their words" do
    with_test_db do |db|
      columns = db.db.query_all("SELECT name FROM pragma_table_info('picks') ORDER BY cid", as: String)
      columns.should eq(%w(id import_id shape note_id rule_answer applied decided_by decider state recorded_at))
      import_id = db.db.scalar("SELECT 'i1'").as(String)
      db.db.exec("INSERT INTO imports (import_id, source_kind, fork_root, theirs_root, pre_import_root) VALUES (?, 'copy', x'00', x'00', x'00')", import_id)
      ok = ->(by : String, state : String) do
        db.db.exec("INSERT INTO picks (import_id, shape, note_id, rule_answer, decided_by, state) VALUES (?, 'reorder-both', 'n', 'mine', ?, ?)", import_id, by, state)
      end
      %w(rule person agent).each { |by| ok.call(by, "applied") }
      ok.call("rule", "pending")
      expect_raises(Exception, /CHECK/) { ok.call("robot", "applied") }
      expect_raises(Exception, /CHECK/) { ok.call("rule", "held") }
    end
  end

  it "keeps a pick when the note it names is deleted, and drops it with its import" do
    with_test_db do |db|
      db.db.exec("INSERT INTO imports (import_id, source_kind, fork_root, theirs_root, pre_import_root) VALUES ('i1', 'copy', x'00', x'00', x'00')")
      db.db.exec("INSERT INTO picks (import_id, shape, note_id, rule_answer, decided_by, state) VALUES ('i1', 'reorder-both', 'gone', 'mine', 'rule', 'applied')")
      db.db.scalar("SELECT count(*) FROM picks").as(Int64).should eq(1)
      db.db.exec("DELETE FROM imports WHERE import_id = 'i1'")
      db.db.scalar("SELECT count(*) FROM picks").as(Int64).should eq(0)
    end
  end

  it "plans the attachment listing on the wider index, and reaches no blob" do
    with_test_db do |db|
      details = [] of String
      db.db.query("EXPLAIN QUERY PLAN #{Burl::Attachments::LIST_SQL}", 1_i64) do |rs|
        rs.each do
          3.times { rs.read(Int64) }
          details << rs.read(String)
        end
      end
      details.find(&.includes?("sqlar")).not_nil!.should contain("USING COVERING INDEX sqlar_list_idx")
    end
  end
end
