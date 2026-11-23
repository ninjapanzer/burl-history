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
          be read is rejected, and you must start again without `after`.

          Lines. `blocks` lists this body's line ids IN ORDER, and by default it is
          those ids and nothing else: an array of strings that lines up one for
          one with `body` split on newlines, because that split is exactly how the
          note is stored. Pass an id back in burl_note_set_body's `lines`
          argument, or to burl_note_set_line, to say which line you mean instead
          of replacing the whole body. You do NOT need blocks:"full" to write a
          line: zip the ids with body's lines. Ask for "full" only when you want
          each line's text repeated beside its id, and pass false to leave `blocks`
          out entirely. On a large note that is the difference between an answer
          and a result your client rejects for being too big.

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
          higher level. A missing or ambiguous heading is rejected, listing the
          candidates and their ids. The answer adds section {heading, level,
          first, last}; `from` and `line_count` stay the whole note's, and `next`
          is null at the section's end.

          Conflicts and damage. `write_conflicts` counts the lines of this note
          already waiting on the owner's decision; a non-zero count means somebody
          is owed an answer about text in it, so say so rather than writing the
          note again. `unreadable` appears only when this note's stored version is
          damaged and cannot be read: the text is still right, but a write sending
          this hash as `base` is rejected, so say so; burl_note_append rewrites it.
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
        "tasks" => <<-TEXT,
          burl_task_list: what comes back, and how to page it.

          Addressing. Every task row has the note id and the line index that
          address it; burl_task_complete, burl_task_edit, burl_task_delete and
          burl_task_move take exactly that pair, and a `source` saying which
          grammar the row was read with. `line` counts every line of the note,
          blank ones included, so it is not a position in the list; a markdown
          item that wraps over several lines is addressed at the line carrying its
          checkbox. Paging does not change what `line` means.

          Grammars. Tasks live in two note formats: every non-blank line of a
          todotxt note, and every GFM checkbox item (- [ ] / - [x], nested ones
          included) of a markdown note. A checkbox inside a code block is text,
          not a task. A todotxt task reports every key:value pair its line carries
          in `pairs`, one value per key (`due` included; it keeps its own field
          too). A markdown checkbox item reports those fields only once burl has
          written its line: such a line holds a whole todotxt line behind its
          "- [ ] ", creation date first (a ticked one: "- [x] <completed>
          <created> text", the box being its done mark in place of the "x "), and
          `adopted` true says so. An item burl has never written is prose with a
          box on it: adopted false, `pairs` empty, every todotxt field null,
          because +project, @context and due: are todotxt vocabulary and in
          markdown prose they are ordinary words.

          Indentation is structure. A task indented under another is its
          subtask, and burl preserves leading whitespace byte for byte, so never
          strip or normalise it. `depth` is how many tasks this one is nested
          under and `parent_line` is the line of the task it sits under (null at
          the top level), addressed exactly as `line` is. `children` and
          `open_children` count the tasks nested directly under this one and how
          many of those are not done, which is what makes a parent with unfinished
          subtasks visible: burl reports that and never declines to complete such a
          task. Read the structure from these fields rather than by measuring
          `raw`: `raw` carries the literal indent and `text` does not, and the rule
          for what an indent means differs per grammar (todotxt counts indent
          columns with tabs at every fourth, markdown uses the list nesting the
          markdown parser found).

          Filters. They combine, and matching is exact including case: `project`
          and `context` name the tag without its + or @ sigil. The project,
          context and due_before filters match todotxt tasks and adopted markdown
          ones, never an unadopted item. Filters never change the nesting fields:
          they are read from the whole note, so `parent_line` can name a task a
          filter dropped and `open_children` can count one.

          The answer is two lists, `open` and `done`, each an object with its own
          `count` (every matching task, not just the ones sent), `offset`, `tasks`
          and `truncated` (true when offset + tasks.size is less than count, so
          there is more to page through). By default the done list carries no
          rows: it reports `done.count` and `requested` false, so you always learn
          how many completed tasks matched even when you did not ask for them; pass
          include_done true to have it carry rows too. `done` is no longer a
          filter and is rejected if sent.

          Paging. Page with `offset` and `limit`: they apply to each list
          separately and identically, so offset 50 is the second page of each, and
          successive pages of one list partition it, no task twice and none
          missed, FOR AS LONG AS `fingerprint` IS UNCHANGED. `fingerprint` is a
          digest of the tasks this call matched, taken from the same read the page
          came from: offset counts positions, so a line inserted or removed above
          your cursor by somebody else between two pages shifts every later task
          and makes the pages repeat or skip one. Compare `fingerprint` across
          pages and start over if it moved. Every listing has one, including a
          listing over every note. It is comparable only between calls whose other
          arguments are identical: change note_id, a filter or include_done and you
          have asked about a different population, so a different fingerprint is
          correct and says nothing about whether anybody edited the file. It is
          also NOT the note hash burl_note_read returns: that one answers whether
          the NOTE changed, so renaming the note or changing its icon moves it
          while moving no task, and a listing over every note has no such hash at
          all. It guards the PARTITION and not the CONTENT of rows you already
          hold: `note_title` rides on every row, so a rename changes what a later
          page says while the fingerprint correctly reports that the pages still
          line up.

          Creating (burl_task_create). With neither parent_line nor before_line the
          task is appended as the last line: the note grows by exactly one line and
          nothing else moves, so every line index burl_task_list has already
          reported stays valid. Pass parent_line to place the task as a SUBTASK of
          the task on that line instead: burl indents the new line one level in
          (copying the indent style the note already uses) and inserts it after
          that task's existing subtasks, which is the only way to nest a task
          through this surface. Pass before_line to insert the task IN FRONT OF
          the task on that line, at that task's own indent and therefore at its
          depth, which is how a line is added to a note whose ORDER means
          something, a priority-sorted list included; burl_task_move repositions a
          line that already exists. parent_line and before_line in one call are
          rejected: under and in front of are two answers to one question.
          Indentation is how burl records nesting (see depth above) and it is
          preserved byte for byte, spaces or tabs. So text must NOT begin with
          whitespace when either is given (the indent and the placement would be
          two spellings of one fact, and the call is rejected); with neither,
          leading whitespace in text is written verbatim and makes the new last
          line a child of whatever task precedes it. With either, LINE NUMBERS
          SHIFT: every line below the insert moves down by one, so any index held
          from an earlier burl_task_list is stale and usually still names a task,
          just the wrong one; list again before addressing a line. A NEW TASK WILL
          NOT BE WRITTEN OUT OF A PRIORITY ORDER THAT IS ALREADY THERE: if the
          level the line would land in already holds two or more lettered tasks in
          order, and the new one's priority would break that order where it lands,
          the call is rejected and the note is untouched; pass before_line naming
          the task it belongs in front of, which places it at that task's level in
          the same call. This holds for all three placements, parent_line included,
          since a subtask level is a level: the tasks compared are the new line's
          own siblings, never its parent's. A level that is not already sorted is
          never argued with, and burl never imposes an order. `text` is the task's
          sentence, written to the line verbatim: a leading "(A)" is a priority and
          a leading "x " makes a completed task, both by the format's own rule. It
          may NOT carry a key:value pair: pass pairs in `kv`, which appends each one
          to the end of the line, where todo.txt readers and burl_task_list's
          `pairs` look for them. A pair found inside text is rejected, and so is an
          ordinary word with a colon in it (a bare "12:30" is a pair by the
          format's own rule); spell that another way. Today's date is stamped as
          the task's creation date unless text already carries one: burl keeps a
          creation date on every task it writes, since nothing can recover it
          afterwards. markdown and other non-todotxt notes are rejected: a checkbox
          item has no slot for these fields, and a task appended to prose is just
          prose. The reply is an object holding `task`, the line as written, and
          `merge`: the write is merged against the version this call read, so
          anything written to the note in between survives, merge.diverged says the
          note now spells lines this edit did not, and merge.awaiting_resolution
          says a line collided and the owner owes a decision: stop and tell them
          rather than writing the note again.
          TEXT
        "search" => <<-'TEXT',
          burl_search_query: the long form.

          Run one structured search: text, tags, contexts, key:value pairs,
          priorities, which kinds of line to look at, which subtrees to look in,
          and any/all grouping. This is the engine behind burl's own search drawer
          -- burl_search is the older, simpler tool over titles and bodies, and
          this is the one that can filter. EXECUTED, NEVER STORED: nothing here
          writes, and no note appears in the database as a result of calling it.
          Ask burl_search_vocabulary first for the words this file actually uses.

          TWO ANSWERS, because a query asks two questions. notes lists the notes
          that matched, as {id, title}. tasks lists the TASK LINES that matched, in
          burl_task_list's row shape -- so a row here is addressed by the same
          note_id and line that burl_task_complete, burl_task_edit,
          burl_task_delete and burl_task_move take. A note whose task matched
          appears in BOTH lists: notes says which notes the query found, tasks says
          which of their lines did. A line only reaches tasks if it matched AS a
          task, which is what the default kinds do -- narrow kind to body alone and
          a task line that matches is a note hit with no row, because you asked
          about lines and not about tasks.

          EVERY FILTER VALUE IS A TOKEN, spelled the way burl's own saved views
          spell it, so a query run here can be kept as a view unchanged: tag takes
          +project or @context, pair takes key:value, prio takes (A), and a leading
          - excludes instead of requiring -- so "-@home" means not at home. The key
          says which member a token must be: prio:+work is rejected rather than
          quietly read as a tag. in takes +<stable_id> to search that note and
          everything under it, or -<stable_id> to exclude that subtree; a stable id
          names the same note after a sync, which a note id does not.

          HOW TERMS COMBINE: passed loosely in tag/pair/prio, terms of the same
          kind are OR'd and the kinds are AND'd -- two projects means either
          project, a project and a context means both. group is the explicit form
          for anything else: each group joins its own terms with any or all, and
          the groups are AND'd with each other. There is ONE level and no nesting,
          so an OR of ANDs cannot be expressed and is not silently approximated.
          kind chooses what the find text is compared against: titles, body (every
          line), tasks (task lines by their whole text) or tags (task lines by
          their +project and @context tokens only, so "home" finds +home and not
          "buy home insurance"). Omit for all four.

          QUESTIONS ARE A FIFTH KIND, NOT A DEFAULT: kind ["questions"] matches the
          heading line of every burl question (a heading ending {single} or
          {multi}), reported in lines with the reason questions. A question state
          narrows it, written as a group term: ?open keeps unanswered questions,
          ?done answered or invalid ones, and ?stale ones closed as stale -- e.g.
          group [{"join":"all","terms":["?open"]}]. tag, pair and prio reject a
          state term. A state term turns the questions kind on, as typing ?open
          does in burl's search drawer, and query echoes kind:questions when it
          did. Tag, pair and priority filters always restrict to task lines
          whatever kind says, because they are task vocabulary. A query needs
          something to look for -- find, or at least one tag, pair, prio or group
          term. kind, in, match, case and lines narrow a search and are not one, so
          a call carrying only those is rejected rather than answered with an empty
          result you would read as "nothing matches". query echoes back what your
          arguments became, as the clause lines a saved view carries. searched and
          total say how many notes the scope let this look at out of how many the
          file holds, and skipped names a scope entry whose note is gone -- the
          search ran on what was left. widenings appear only when nothing matched:
          each is a relaxation that WAS RUN, with the hits it would really find.

          THE LISTINGS ARE burl_task_list's, FIELD FOR FIELD: notes is an object
          {count, offset, truncated, notes}, and the matched task lines arrive as
          the same two lists that tool answers with -- open and done, each {count,
          offset, truncated, tasks}, done carrying no rows and a requested false
          unless you pass include_done true. offset and limit page all three the
          same way, and fingerprint is the same guard: a digest of the task lines
          this call matched, comparable only between calls whose query arguments
          are identical. notes is the QUERY's answer and include_done does not
          narrow it, so a note whose only task hits are completed lines still
          appears there with no rows in open -- done.count is what explains that,
          and the drawer running the same query shows the same notes. The caps are
          on the listings and not on the search, so a row in open can name a note
          the cut notes list did not reach -- raise limit, page with offset, or
          narrow the query rather than reading that as an inconsistency.

          AND lines IS THE MATCHING TEXT ITSELF: the same envelope again, reporting
          how many body lines matched and carrying none of them until you pass
          include_lines true. A row is {note_id, line, text, reasons, heading,
          heading_level}, addressed by the same note_id and line every task tool
          takes, so a hit can be read and then edited with no second lookup.
          reasons is empty on a context line -- the lines argument decides how many
          of those sit either side of a hit. heading is the markdown heading the
          line sits under, from the parser rather than from a search for #, and it
          is null when there is none to name: before the first heading, or in a
          note that is not markdown.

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
