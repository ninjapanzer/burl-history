# `burl_help`: the long material burl-mcp used to put in its tool
# descriptions, read on demand (plan 1689, Paul, 2026-11-23: "The MCP is
# rather large are the context descriptions the right shape?").
#
# A description is read every turn by every client, to choose a tool; the
# rules for using one well are read once the tool is chosen. This moves the
# second kind here, one topic per family of tools, and each trimmed
# description names its topic. Nothing here is a second source of truth for
# a result's own shape: a result says what it holds, and a refusal says why
# it refused. This says what a caller should do with them.
#
# A topic is plain text, not JSON, because a model reads it and nothing
# parses it. `burl_help` with no topic lists the topics, so a client never
# has to guess one.
module Burl
  module MCP
    class Tools
      # Topic name => the text the topic answers with. Insertion order is
      # the order `burl_help` lists them in.
      HELP_TOPICS = {
        "reading" => <<-TEXT,
          burl_note_read: how a note comes back.

          Versions. `hash` names the exact version you read. Pass it back as
          burl_note_set_body's `base` and your rewrite is merged with anything
          written in between instead of replacing it. Every page of one read is
          the same version: the cursor carries the version the first page came
          from, every later page is cut from it, and every page's `hash` is that
          version, so the pages joined in order are one body and `hash` is what
          burl_note_set_body takes as `base` for it. `current_hash` is the note's
          live version: when it differs from `hash`, somebody changed the note
          since your first page, and a write with `hash` as `base` merges with
          their change rather than undoing it. A read whose version can no longer
          be read is refused, and you must start again without `after`.

          Lines. `blocks` lists this body's line ids IN ORDER, and by default it is
          those ids and nothing else: an array of strings that lines up one for
          one with `body` split on newlines, because that split is exactly how the
          note is stored. Pass an id back in burl_note_set_body's `lines`
          argument, or to burl_note_set_line, to say which line you mean instead
          of replacing the whole body. You do NOT need blocks:"full" to write a
          line: zip the ids with body's lines. Ask for "full" only when you want
          each line's text repeated beside its id, and pass false to leave `blocks`
          out entirely. On a large note that is the difference between an answer
          and a result your client refuses for being too big.

          Pages. A big note comes back one page at a time, and you must check
          `next`. `body` is this page's text, `blocks` is this page's ids, `from`
          is the 0-based line the page starts at, and `line_count` is how many
          lines the whole note has. `next` is ALWAYS present: null means you have
          the whole note, and any other value is a cursor to pass back, unchanged,
          as `after` for the following page. A note that fits comes back whole
          with `next` null. Reading `body` and ignoring `next` on a large note
          gives you a PREFIX that looks like a whole note.

          Sections. `section` (markdown notes only) reads one heading's lines:
          the heading and every line before the next heading of the same or a
          higher level. A missing or ambiguous heading is refused, listing the
          candidates and their ids. The answer adds section {heading, level,
          first, last}; `from` and `line_count` stay the whole note's, and `next`
          is null at the section's end.

          Conflicts and damage. `write_conflicts` counts the lines of this note
          already waiting on the owner's decision; a non-zero count means somebody
          is owed an answer about text in it, so say so rather than writing the
          note again. `unreadable` appears only when this note's stored version is
          damaged and cannot be read: the text is still right, but a write sending
          this hash as `base` is refused, so say so; burl_note_append rewrites it.
          Then `guidance.own` may be true with `guidance.hash` null: the note has
          guidance of its own that cannot be read, and burl_guidance_read says it
          is blocked.

          Memo. A first page (no `after`) may carry `memo` {remarks, new_remarks,
          open_questions, new_answers}, so you can decide whether to read the
          margin or the answers. `remarks` counts what burl_annotation_list
          returns for this note by default; `new_remarks` is how many of them
          this session has not been shown by burl_annotation_list, which marks
          the remarks it returns as seen. `open_questions` counts unanswered
          questions; `new_answers` counts answered ones whose answer this session
          has not read through burl_question_answers, which marks them seen, and a
          changed answer is new again. A question closed as stale is neither open
          nor a new answer. `memo` is left out when all four are 0.
          TEXT
      }

      # What `burl_help` with no topic answers, and what it prefixes to an
      # unknown topic's refusal.
      private def help_index : String
        HELP_TOPICS.keys.join(", ")
      end

      private def help(args : JSON::Any) : String
        topic = arg_s?(args, "topic").try(&.strip.downcase)
        return "burl_help topics: #{help_index}. Call it again with one as `topic`." if topic.nil? || topic.empty?
        HELP_TOPICS[topic]? || raise ToolFailure.new("no help topic #{topic.inspect}; the topics are: #{help_index}")
      end
    end
  end
end
