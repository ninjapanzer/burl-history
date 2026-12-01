require "./spec_helper"
require "../src/burl_ui/*"
require "./support/draw_stub"

# REVIEW 2026 item 2 (L2), Paul's answer B: a SQLite error raised by a
# read mid-frame -- a damaged page, or a crafted file -- keeps the notebook
# open read only, with `damaged - read only: <message>` in the save zone,
# and the crash report still written. The frame is l2-b-read-only.svg;
# its caption adds that the notebook stays "read only, as a held file
# is", that each further read that fails says the same in the save zone,
# and that a note that cannot be read shows an empty body.
#
# The fixture is a real damaged file, not a stub: `blocks` is pointed at
# an index's root page, through a second connection, as a damaged page
# would leave it. Every read of a note's text then raises SQLite's own
# `database disk image is malformed` (code 11), on every frame.

class Burl::UI::App
  def dn_body_text : String
    @body_editor.text
  end

  def dn_mode : Mode
    @mode
  end

  def dn_selected_title : String?
    @tree.selected_row.try(&.item.title)
  end

  def dn_draw_surface(surface : RaylibCompose::Surface) : Nil
    draw_kit_surface(surface, RaylibCompose::Rect.new(0, 0, 100, 20))
  end
end

# A pane whose draw reads the note's text, so it raises on every frame.
private class DnReadingSurface
  include RaylibCompose::Surface
  getter tries = 0

  def initialize(@notes : Burl::Notes, @note_id : Int64)
  end

  def name : String
    "body"
  end

  def draw(canvas : RaylibCompose::Canvas, rect : RaylibCompose::Rect) : Nil
    @tries += 1
    @notes.blocks.of(@note_id)
  end
end

# A pane that reads nothing, standing for the context pane and the footer.
private class DnCountingSurface
  include RaylibCompose::Surface
  getter draws = 0

  def initialize(@name : String)
  end

  def name : String
    @name
  end

  def draw(canvas : RaylibCompose::Canvas, rect : RaylibCompose::Rect) : Nil
    @draws += 1
  end
end

# What another process's lock raises: SQLite's BUSY, not damage.
private class DnBusy < SQLite3::Exception
  def initialize
    @message = "database is locked"
    @code = 5
  end
end

private class DnBusySurface
  include RaylibCompose::Surface

  def name : String
    "body"
  end

  def draw(canvas : RaylibCompose::Canvas, rect : RaylibCompose::Rect) : Nil
    raise DnBusy.new
  end
end

private MALFORMED = "database disk image is malformed"

private def dn_damage_blocks!(path : String) : Nil
  DB.open("sqlite3://#{path}") do |raw|
    raw.using_connection do |c|
      index = c.scalar("SELECT rootpage FROM sqlite_master WHERE type = 'index' AND tbl_name = 'blocks' LIMIT 1").as(Int64)
      version = c.scalar("PRAGMA schema_version").as(Int64)
      c.exec("PRAGMA writable_schema = ON")
      c.exec("UPDATE sqlite_master SET rootpage = ? WHERE name = 'blocks'", index)
      c.exec("PRAGMA schema_version = #{version + 1}")
      c.exec("PRAGMA writable_schema = OFF")
    end
  end
end

private def dn_reports(dir : String) : Array(String)
  Dir.exists?(dir) ? Dir.children(dir) : [] of String
end

private def with_damaged_app(&)
  keys = {"BURL_UI_SETTINGS", Burl::UI::CrashReport::DIR_ENV}
  previous = keys.map { |key| ENV[key]? }
  with_test_dir do |dir|
    crashes = File.join(dir, "crashes")
    ENV["BURL_UI_SETTINGS"] = File.join(dir, "settings.json")
    ENV[Burl::UI::CrashReport::DIR_ENV] = crashes
    path = nil
    begin
      with_test_db do |db|
        path = db.path
        notes = Burl::Notes.new(db.db)
        notes.create(nil, "Read first", "first text", format: "markdown")
        note = notes.create(nil, "Unreadable", "a line", format: "markdown")
        db.save
        app = Burl::UI::App.new(notes, db)
        # The first note is shown before the damage, so a body left over
        # from it cannot pass for the empty one.
        app.run_script("down")
        app.dn_body_text.should eq("first text")
        dn_damage_blocks!(db.path)
        yield app, db, notes, note, crashes
      end
    ensure
      path.try { |p| {"#{p}-wal", "#{p}-shm"}.each { |f| File.delete(f) if File.exists?(f) } }
      keys.zip(previous) { |key, value| value ? (ENV[key] = value) : ENV.delete(key) }
    end
  end
end

describe "a notebook whose reads raise a SQLite error, in the window" do
  it "shows a note that cannot be read with an empty body, and says damaged - read only in the save zone" do
    with_damaged_app do |app, db, _notes, _note, crashes|
      app.footer_save_state.should_not contain("damaged") # the control

      app.run_script_guarded("down")

      app.dn_selected_title.should eq("Unreadable")
      app.dn_body_text.should eq("")
      app.footer_save_state.should eq("damaged - read only: #{MALFORMED}")
      app.footer_save_error?.should be_true # drawn in the error ink, red in the frame
      db.damaged.should eq(MALFORMED)
      dn_reports(crashes).size.should eq(1) # the crash report, as the record
      app.damage_reports.should eq(1)
    end
  end

  it "keeps the window through frames that read the file again, and writes nothing to it" do
    with_damaged_app do |app, db, notes, note, crashes|
      app.run_script_guarded("down")
      before = File.read(db.path).to_slice.dup
      10.times { app.update_guarded }
      # An edit is ignored as a held file's is: the editor does not open,
      # and the save zone keeps its line rather than flashing.
      # Refused where a held file's is, by the end of the frame's update.
      app.run_script_guarded("edit-body")
      app.update_guarded
      app.dn_mode.should eq(Burl::UI::App::Mode::Tree)
      expect_raises(Burl::DamagedRefused) { notes.rename(note.id, "Renamed") }
      10.times { app.update_guarded }
      app.footer_save_state.should eq("damaged - read only: #{MALFORMED}")
      File.read(db.path).to_slice.should eq(before)
      dn_reports(crashes).size.should eq(1) # once, not once a frame
      app.damage_reports.should eq(1)       # the folder alone is named to the second
    end
  end

  # Found by the render scenario: the window closed and the process then
  # died at `close_database!`, whose save-on-close asks whether the file
  # can be written rather than rescuing. A damaged file is skipped there
  # as a held one is. The file's bytes are not compared: SQLite itself
  # checkpoints the WAL into the file when the last connection closes,
  # saved or not (measured: they differ either way). The refused save is
  # what raised, so the close finishing is the assertion.
  it "closes without saving, as a held file does" do
    with_damaged_app do |app, _db, _notes, _note, _crashes|
      app.run_script_guarded("down")
      app.damaged?.should be_true
      app.close_database!
    end
  end

  # The review's own caveat: the error came from reading, so later frames
  # can raise again. A pane whose read raises on every frame is skipped,
  # every frame, and the panes after it -- the footer among them -- still
  # draw, so the window neither ends nor shows a frame cut short.
  it "skips a pane whose read raises on every frame and draws the rest, every frame" do
    with_damaged_app do |app, _db, notes, note, crashes|
      body = DnReadingSurface.new(notes, note.id)
      context = DnCountingSurface.new("context")
      footer = DnCountingSurface.new("footer")
      resets = Burl::UI::App.draw_mode_resets
      Burl::UI::App.draw_for_spec = -> do
        app.dn_draw_surface(body)
        app.dn_draw_surface(context)
        app.dn_draw_surface(footer)
        nil
      end
      begin
        60.times do
          app.update_guarded
          app.draw_guarded
        end
      ensure
        Burl::UI::App.draw_for_spec = nil
      end
      body.tries.should eq(60)
      context.draws.should eq(60)
      footer.draws.should eq(60)
      # The pane's scissor and shader modes are ended each time it stops.
      Burl::UI::App.draw_mode_resets.should eq(resets + 60)
      app.footer_save_state.should eq("damaged - read only: #{MALFORMED}")
      dn_reports(crashes).size.should eq(1)
      app.damage_reports.should eq(1)
    end
  end

  # A lock held by another process is not damage, and "damaged" would be
  # untrue: BUSY, LOCKED and INTERRUPT keep today's behavior and reach
  # the crash report (burl-coordinator, 2026-12-01).
  it "does not call a lock damage" do
    with_damaged_app do |app, db, _notes, _note, _crashes|
      Burl::UI::App.draw_for_spec = -> do
        app.dn_draw_surface(DnBusySurface.new)
        nil
      end
      begin
        expect_raises(DnBusy) { app.draw_guarded }
      ensure
        Burl::UI::App.draw_for_spec = nil
      end
      db.damaged.should be_nil
      app.footer_save_state.should_not contain("damaged")
    end
  end
end
