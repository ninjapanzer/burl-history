require "./spec_helper"
require "../src/burl/mcp"

# Plan 1967, pass 5 (burl-mcp): what a tool call can reach on the machine
# that runs the server. Red at master 106dea132; the review note under
# plan 1967 carries the severity, the reasoning and the fix. The rule the
# example asserts is the one the note proposes: a path handed to
# `burl_attachment_add` is read only when it lies under the notebook's own
# directory or under a root the server was started with. A fixer who
# chooses a different rule keeps an example that goes red for a file the
# person did not put within the server's reach.

describe "burl-mcp and the machine it runs on (plan 1967, pass 5)" do
  it "refuses to attach a file from outside the notebook's directory" do
    dir = File.tempname("burl-sec-mcp")
    Dir.mkdir(dir)
    elsewhere = File.tempname("burl-sec-elsewhere", ".txt")
    File.write(elsewhere, "not for the notebook")
    begin
      db = Burl::Database.create(File.join(dir, "notebook.burl"))
      begin
        notes = Burl::Notes.new(db.db)
        note = notes.create(nil, "Carrier")
        tools = Burl::MCP::Tools.new(notes, db)
        expect_raises(Burl::MCP::Tools::ToolFailure) do
          tools.call("burl_attachment_add",
            JSON.parse(%({"note_id":#{note.id},"path":#{elsewhere.to_json}})))
        end
        notes.attachments.list(note.id).should be_empty
      ensure
        db.close
      end
    ensure
      FileUtils.rm_rf(dir)
      File.delete(elsewhere) if File.exists?(elsewhere)
    end
  end
end
