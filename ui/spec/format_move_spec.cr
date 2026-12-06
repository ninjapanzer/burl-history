require "./spec_helper"
require "../src/burl_ui/*"

# Plan 1507, DEVICON (REVIEW 2253): burl dev asks before it moves a notebook
# to a newer format, because the move is one way and the notebooks it opens
# are Paul's real ones. What the question is for is the file on disk, so
# this asks it of a real file at the format before this build's and reads
# the file back: after Cancel its `PRAGMA user_version` and its bytes are
# what they were. Agreeing is the control: the same open does move the file
# to this build's format, so the file was one the open would have changed.
#
# A spec is never compiled as burl dev (`DEV` is false), so each example
# turns the question on with `asks_before_format_move`, the one switch the
# window reads. The window that does not ask is checked too: it moves the
# file at once, as burl always has.
class Burl::UI::App
  def fm_step(step : String) : Nil
    run_script(step)
  end
end

# A closed notebook at `path`, stamped one format behind this build with
# nothing else changed. The question reads only the stamp, and the open
# migrates from it (each step finds its own change already made).
private def fm_behind_notebook(path : String) : Nil
  db = Burl::Database.create(path)
  begin
    Burl::Notes.new(db.db).create(nil, "Older", "kept")
    db.save
  ensure
    db.close
  end
  DB.open("sqlite3://#{URI.encode_path(File.expand_path(path))}") do |raw|
    raw.exec "PRAGMA user_version = #{Burl::Migrate::CURRENT_VERSION - 1}"
    raw.exec "PRAGMA wal_checkpoint(TRUNCATE)"
  end
end

private def fm_version(path : String) : Int64
  DB.open("sqlite3://#{URI.encode_path(File.expand_path(path))}") do |raw|
    raw.scalar("PRAGMA user_version").as(Int64)
  end
end

# A window on its own notebook, a notebook behind this build beside it, and
# settings of its own, so nothing reaches the person's.
private def fm_app(asks : Bool, untitled : Bool = false, &)
  previous = ENV["BURL_UI_SETTINGS"]?
  with_test_dir do |dir|
    ENV["BURL_UI_SETTINGS"] = File.join(dir, "settings.json")
    older = File.join(dir, "older.burl")
    fm_behind_notebook(older)
    begin
      if untitled
        # A launch with a file behind burl dev starts here (`ui.cr`).
        db = Burl::Database.in_memory(Burl::UI::App.untitled_path)
        app = Burl::UI::App.new(Burl::Notes.new(db.db), db)
        app.asks_before_format_move = asks
        begin
          yield app, older, db
        ensure
          app.db.close unless app.db.same?(db)
          db.close
        end
      else
        with_test_db do |own|
          Burl::Notes.new(own.db).create(nil, "Mine", "body")
          own.save
          app = Burl::UI::App.new(Burl::Notes.new(own.db), own)
          app.asks_before_format_move = asks
          begin
            yield app, older, own
          ensure
            app.db.close unless app.db.same?(own)
          end
        end
      end
    ensure
      previous ? (ENV["BURL_UI_SETTINGS"] = previous) : ENV.delete("BURL_UI_SETTINGS")
    end
  end
end

describe "burl dev's question before it moves a notebook to a newer format" do
  behind = Burl::Migrate::CURRENT_VERSION - 1

  describe "File > Open" do
    it "leaves the file at its format, byte for byte, after Cancel" do
      fm_app(asks: true) do |app, older, own|
        before = File.read(older)
        app.open_database!(older)
        app.mode.should eq(Burl::UI::App::Mode::FormatMove)
        app.fm_step("format-move-cancel")
        app.mode.should eq(Burl::UI::App::Mode::Tree)
        app.db.same?(own).should be_true
        (File.read(older) == before).should be_true
        fm_version(older).should eq(behind)
      end
    end

    it "moves the file to this build's format after Move (the control)" do
      fm_app(asks: true) do |app, older, _own|
        app.open_database!(older)
        app.mode.should eq(Burl::UI::App::Mode::FormatMove)
        app.fm_step("format-move-agree")
        app.db.path.should eq(File.expand_path(older))
        fm_version(older).should eq(Burl::Migrate::CURRENT_VERSION)
      end
    end

    it "is not asked by a window that does not ask, which moves the file at once" do
      fm_app(asks: false) do |app, older, _own|
        app.open_database!(older)
        app.mode.should_not eq(Burl::UI::App::Mode::FormatMove)
        fm_version(older).should eq(Burl::Migrate::CURRENT_VERSION)
      end
    end

    it "opens a file already at this build's format with no question" do
      fm_app(asks: true) do |app, older, _own|
        DB.open("sqlite3://#{URI.encode_path(older)}") do |raw|
          raw.exec "PRAGMA user_version = #{Burl::Migrate::CURRENT_VERSION}"
        end
        app.open_database!(older)
        app.mode.should_not eq(Burl::UI::App::Mode::FormatMove)
        app.db.path.should eq(File.expand_path(older))
      end
    end
  end

  describe "a launch with a file behind this build" do
    it "starts untitled and asks only in a window that asks, for a file behind it" do
      with_test_dir do |dir|
        older = File.join(dir, "older.burl")
        fm_behind_notebook(older)
        current = File.join(dir, "current.burl")
        Burl::Database.create(current).close
        Burl::UI::App.launch_asks?(older, asks: true).should be_true
        Burl::UI::App.launch_asks?(current, asks: true).should be_false
        Burl::UI::App.launch_asks?(older, asks: false).should be_false
        Burl::UI::App.launch_asks?(nil, asks: true).should be_false
        fm_version(older).should eq(behind)
      end
    end

    it "leaves the file at its format, byte for byte, after Cancel, on the untitled notebook" do
      fm_app(asks: true, untitled: true) do |app, older, untitled|
        before = File.read(older)
        app.ask_format_move_at_launch!(older)
        app.mode.should eq(Burl::UI::App::Mode::FormatMove)
        app.fm_step("format-move-cancel")
        app.db.same?(untitled).should be_true
        (File.read(older) == before).should be_true
        fm_version(older).should eq(behind)
      end
    end

    it "opens and moves the file after Move (the control)" do
      fm_app(asks: true, untitled: true) do |app, older, _untitled|
        app.ask_format_move_at_launch!(older)
        app.mode.should eq(Burl::UI::App::Mode::FormatMove)
        app.fm_step("format-move-agree")
        app.db.path.should eq(File.expand_path(older))
        fm_version(older).should eq(Burl::Migrate::CURRENT_VERSION)
      end
    end
  end
end
