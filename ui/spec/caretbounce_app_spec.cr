require "./spec_helper"
require "../src/burl_ui/*"

# BUG CARETBOUNCE (plan 285, note 1496; Paul, 2026-11-18: "the caret is
# also rather bouncy between nav and src when there are a lot of elements
# that change"), measured in note 1523. An outside write to the open note
# reaches the app through `#adopt_database_rows!` and
# `#reload_body_preserving_caret!`; the `remote-*` script steps take that
# same path (`#script_remote_lines!` → `#reload_from_disk!`), so each
# example writes through them and reads where the caret ended up, by line
# stable id. Helpers are prefixed, since every ui spec shares one binary.
class Burl::UI::App
  def cb_open!(url : String) : Nil
    follow_burl_link!(url)
  end

  def cb_action!(name : String) : Nil
    @actions[name].call
  end

  def cb_editor_to!(row : Int32) : Nil
    @body_editor.move_to(RaylibWidgets::TextEditor::Pos.new(row, 0))
  end

  def cb_editor_line_id : String?
    @body_editor.line_id(@body_editor.cursor.row)
  end

  def cb_editor_row : Int32
    @body_editor.cursor.row
  end

  def cb_mode : Mode
    @mode
  end

  def cb_line_id(row : Int32) : String?
    @body_editor.line_id(row)
  end
end

private CB_LINES = 60

private def cb_app(&)
  previous = ENV["BURL_UI_SETTINGS"]?
  with_test_dir do |dir|
    ENV["BURL_UI_SETTINGS"] = File.join(dir, "settings.json")
    begin
      with_test_db do |db|
        notes = Burl::Notes.new(db.db)
        body = (1..CB_LINES).map { |i| "- Line #{i}." }.join('\n')
        note = notes.create(nil, "Lines", body: body)
        db.save
        app = Burl::UI::App.new(notes, db)
        app.cb_open!("burl://note/#{note.stable_id}")
        yield app, notes, note
      end
    ensure
      previous ? (ENV["BURL_UI_SETTINGS"] = previous) : ENV.delete("BURL_UI_SETTINGS")
    end
  end
end

# Ten lines written above row 2, as an agent's insert_lines would.
private def cb_insert_above(app, count = 10) : Nil
  app.run_script((1..count).map { |k| "remote-insert:2:- Inserted #{k}." }.join(','))
end

private def cb_remove_above(app, count = 5) : Nil
  app.run_script((1..count).map { "remote-remove:2:" }.join(','))
end

describe "CARETBOUNCE C2: the editor's caret keeps its LINE across an outside write" do
  it "stays on its line when lines are written above it" do
    cb_app do |app, notes, note|
      app.cb_action!("edit-body")
      app.cb_editor_to!(29)
      line = app.cb_editor_line_id.not_nil!
      cb_insert_above(app)
      notes.find(note.id).not_nil!.body.lines.size.should eq CB_LINES + 10 # the fixture fired
      app.cb_mode.should eq Burl::UI::App::Mode::EditBody
      app.cb_editor_line_id.should eq line
      app.cb_editor_row.should eq 39
    end
  end

  it "stays on its line when lines above it are removed" do
    cb_app do |app, notes, note|
      app.cb_action!("edit-body")
      app.cb_editor_to!(29)
      line = app.cb_editor_line_id.not_nil!
      cb_remove_above(app)
      notes.find(note.id).not_nil!.body.lines.size.should eq CB_LINES - 5 # the fixture fired
      app.cb_editor_line_id.should eq line
      app.cb_editor_row.should eq 24
    end
  end

  it "keeps the old row when its own line is gone" do
    cb_app do |app, notes, note|
      app.cb_action!("edit-body")
      app.cb_editor_to!(29)
      app.run_script("remote-remove:29:")
      notes.find(note.id).not_nil!.body.lines.size.should eq CB_LINES - 1 # the fixture fired
      app.cb_editor_row.should eq 29
    end
  end
end
