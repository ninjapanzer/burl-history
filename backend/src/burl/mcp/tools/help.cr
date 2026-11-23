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
        "editing" => <<-'TEXT',
          Editing a note: the whole of the rules the server instructions summarize.

          The person who owns this database may have burl open on it at the
          same time; their app picks up your writes within a frame. Prefer
          small, targeted edits over rewriting a whole body, and read a note
          before replacing its text. To change one line, use
          `burl_note_set_line` with the `stable_id` that line has in
          `burl_note_read`'s `blocks`: rewriting a whole note to change a
          line of it means sending the whole note, which on a long note is
          far more text than the edit. To add lines, use
          `burl_note_insert_lines` after a line's `stable_id`; to rewrite or
          delete a run of lines, `burl_note_replace_lines` from one
          `stable_id` to another. Each carries only the lines it changes.
          To find the line in a long note without reading all of it,
          `burl_note_grep` returns the lines that match with their
          neighbours and ids (plain text unless `regex: true`); in a
          markdown note, `burl_note_read`'s `section` reads one heading's
          lines and `burl_note_insert_lines`' `under` adds to the end of
          one, by its heading.
          When you do replace a whole body,
          pass the hash `burl_note_read` gave you as `burl_note_set_body`'s
          `base`: the write is then merged with whatever landed in between
          instead of overwriting it.

          **A write that carries a `base` has to carry `lines`, not `body`,
          and `body` with a `base` is rejected.** A base-relative merge
          needs to know which line is which, and a bare body cannot say:
          identities would be assigned by position against the base, which
          is correct only when the base is the exact version that body came
          from. An older hash you are still holding is *wrong* rather than
          merely stale -- it moves every line's identity after the first
          difference, and the merge then does its correct work on the wrong
          lines.

          Pair the ids in `burl_note_read`'s `blocks` with the lines of the
          `body` it returned, in order, and send that as `lines` — one
          entry per line, `stable_id` null on a line you are adding.
          **You pair them against the note you just read, which is always
          the right pairing; the server pairing them against a `base` is
          the thing that is only right when the base is that same read.**

          That read also reports
          `write_conflicts` — how many lines of the note are already
          waiting on the owner's decision. A non-zero count means somebody
          owes an answer about text in it: say so rather than writing the
          note again.

          `force: true` is for a write that read nothing, and it is not an
          overwrite: a line that already has text keeps it. For each such
          line your forced version is filed as a "sent" proposal the owner
          picks in their gutter, `merge.conflicts` counts them and
          `merge.awaiting_resolution` is true, so stop and say so rather
          than writing again. A line that is empty takes your text, a new
          line is added, and a line you drop or blank that has text stays,
          which `merge.diverged` reports. So the note after a forced write
          is not the text you sent: read it again. `merge.base` is null, as
          there was no base. Use `base` when you can: it also merges your
          edit into a line they changed, which `force` never does.

          `burl_note_create`, `burl_note_set_body`, `burl_note_set_line`,
          `burl_note_insert_lines`, `burl_note_replace_lines` and
          `burl_note_append` answer with the note's identity, its
          `hash`, its `write_conflicts` count and the `merge` verdict —
          and deliberately not with the note's text or its lines. On a
          large note that echo is big enough for the whole answer to be
          rejected before you can read it, which is how a write that
          succeeded comes back looking like a failure. Because `hash` is
          in the answer, those six chain: you can write twice in a row
          without reading in between. When `merge.diverged` is true the
          note now spells lines your write did not, so read it again
          before writing to it a second time.

          Those six only. `burl_note_rename`, `burl_note_move` and
          `burl_note_set_format` answer with the note's fields and no
          `hash`, so a rename does not hand you a `base` for a following
          body write — read the note again for that. The task tools carry
          `merge` but no `hash`. `burl_note_delete` and
          `burl_note_restore` have their own shapes, and delete's is the
          one answer here that is deliberately large: it carries the whole
          deleted subtree because that payload is the only undo on this
          side.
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

          Also, from the server instructions.

          Every non-blank line of a `todotxt` note is a task, as is every
          checkbox item of a `markdown` note. Tick one with
          `burl_task_complete` rather than appending a second line saying
          it is done. The task tools merge against the version they read,
          the way `base` does, so a tick or an edit keeps what landed
          underneath it and says so in `merge`. A task's `{note_id, line}`
          address goes stale the moment a line is inserted above it,
          silently -- unless you pass the `raw` `burl_task_list` gave that
          task back with it, and then a line that moved is rejected rather
          than another task written.

          A task indented under another is its subtask, in both grammars.
          Keep leading whitespace exactly as you found it — it is the only
          record of that nesting, and normalising it silently reparents
          somebody's list. `burl_task_list` reports the structure as
          `depth` and `parent_line`, and `burl_task_create` takes a
          `parent_line` to place a child under its parent.

          The order of a note's lines can carry meaning too — a
          priority-sorted list is the common one — so it is kept rather
          than reflowed. `burl_task_create` takes a `before_line` to put a
          new task in front of an existing one, `burl_task_move`
          repositions a line that already exists, and a `key:value` pair
          belongs at the end of a line: pass it as `kv`, never inside the
          sentence.

          A long list is read a page at a time, never by raising the cap.
          `burl_task_list`, `burl_search_query` and `burl_view_run` all
          answer with two task lists, `open` and `done`, each carrying the
          full `count` of what matched and at most `limit` rows of it, and
          the `done` list carries no rows unless you pass
          `include_done`. Walk a long one with `offset` rather than asking
          for all of it: a listing large enough to be rejected by whatever
          is reading this is rejected *after* the server has answered, so
          nothing here can tell you it happened. `fingerprint` is what
          says the pages still line up — it is a digest of the tasks the
          call matched, so if it changes between two pages somebody wrote
          to the file and the paging has to start again.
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

          `burl_search_query` runs a structured search — tags, contexts,
          `key:value` pairs, priorities — and stores nothing. That is the
          one to reach for when you need a slice of this notebook for an
          answer. `burl_view_create` keeps such a query as a permanent
          note, and it is for when the **person has asked** for a slice to
          be kept, not for making your own next query easier.
          TEXT
        "notebook" => <<-'TEXT',
          Links, deletion, attachments and text.

          To hand the person a note, give its link,
          `burl://note/<stable_id>` -- `burl_note_read` returns it as
          `link` -- and burl opens that note when they follow it. For one
          line, append `#` and that line's `stable_id` from `blocks`:
          `burl://note/<stable_id>#<line stable_id>`. Build it from a
          `stable_id`, never the integer `id`, which means nothing in
          another copy of the notebook.

          Deleting a note deletes its entire subtree. `burl_note_delete`
          returns every deleted row so `burl_note_restore` can put them
          back — that returned payload is the only undo on this side.

          Notes can also carry attached files, which appear in no body and
          in no other tool: `burl_attachment_list` is the only way to see
          them. `burl_attachment_delete` has no undo at all — it returns no
          bytes, and nothing here can read an attachment's bytes back out,
          so a file removed from the database is gone.

          Write note text in plain ASCII: no emoji, and use `-`, `--` or
          the word "to" rather than em/en dashes. The owner's display
          covers only a small punctuation set beyond ASCII, and an emoji
          has no glyph there at all — either way the character draws as a
          missing-glyph box on their screen even though the file stores it
          correctly.
          TEXT
        "task-writes" => <<-'TEXT',
          The long form of the four task write tools, each as its description used to read.

          burl_task_edit:
          Change parts of one todo.txt task in place, addressed by the note_id and
          line burl_task_list reports; todotxt notes only. Pass the task's raw from
          that listing too: if the line has changed under the index, the call is
          rejected and nothing is written, where without raw it acts on whichever
          task sits there now. Every field is optional and absent means untouched:
          text replaces the task's whole sentence (todo.txt keeps +tags and
          key:value tokens inside it, so restate the ones you want to keep, or pass
          due/kv in the same call -- they land after the text swap). The line's
          leading whitespace is NOT part of text: burl reads it as nesting (see
          depth in burl_task_list) and keeps it across the edit, so text beginning
          with whitespace is rejected and nothing here re-indents or repositions a
          task -- burl_task_move does that. text may NOT carry a key:value pair
          either: pass pairs in kv (or a due date in due), which put them at the
          end of the line where readers look for them. An ordinary word with a
          colon in it, a bare "12:30", is a pair by the format's own rule and is
          rejected with them -- spell it another way. priority is a single letter
          A-Z, or null to clear it; due replaces the line's due: token in place
          (appending one if there is none) and null removes it; kv sets each named
          key:value pair -- rewritten in place where the line already carries the
          key, appended where it does not, and pairs the call does not name are
          untouched; the due argument rejects a kv pair that also names due. done
          true completes the task exactly as burl_task_complete does, stamping
          today's date; reopen true clears the completion marker and date. done and
          reopen are affirmative-only and rejected together. changed false means
          the line came back byte-identical and nothing was written. A priority
          change that would break an order the note already has is REJECTED: where
          two or more tasks at this line's level carry priorities and those are
          currently in order, setting one that would leave them out of order is
          turned down, because a line promoted where it sits reads as a mistake to
          everyone but you. Move it with burl_task_move to where the new priority
          belongs first, then set the priority. A level that is not already sorted
          is never argued with. The write is merged against the version this call
          read, so anything written to the note in between survives: merge.diverged
          says the note now spells lines this edit did not, and
          merge.awaiting_resolution says a line collided and the owner owes a
          decision -- stop and tell them rather than writing the note again.

          burl_task_complete:
          Mark one task done, and nothing else in the note changes. On a todotxt
          note the line gains a leading "x " and today's completion date; on an
          unadopted markdown item the checkbox cell becomes [x] -- one character of
          one line, the rest of the line untouched. An adopted markdown item (see
          adopted in burl_task_list) gets both: the cell becomes [x], which is its
          done mark, and the completion date goes in front of the creation date
          behind it -- "- [x] <completed> <created> text", with no todo.txt "x " (a
          line still spelled "- [x] x <completed> <created> text" reads the same).
          This is the same edit as ticking the task in burl, so the result is
          indistinguishable from one. Address the task with the note_id and line
          burl_task_list reports; line is an index into the note's own lines,
          counting blank ones, not a position in that list. Pass the task's raw
          from that listing too: if the line has changed under the index, the call
          is rejected and nothing is written, where without raw it acts on
          whichever task sits there now. Pass done false to reopen a completed
          task: todotxt clears the completion date with the marker, markdown writes
          [ ] back. On a todotxt task, pass kv to append key:value pairs (e.g.
          "estimate:3h") to the line as part of the same edit -- appended, never
          replaced: a pair whose key the line already carries is rejected, and
          burl_task_edit is the tool that sets one. A markdown task rejects kv,
          having no key:value vocabulary. Calling this twice is harmless: a task
          already in the state asked for is left alone, keeping the date (or the
          [X] capital) it already had, and comes back with changed false. The write
          is merged against the version this call read, so anything written to the
          note in between survives: merge.diverged says the note now spells lines
          this edit did not, and merge.awaiting_resolution says a line collided and
          the owner owes a decision -- stop and tell them rather than writing the
          note again.

          burl_task_move:
          Move one todo.txt task so that it sits immediately IN FRONT OF another,
          without changing a word of either; todotxt notes only, both lines
          addressed by the note_id and line burl_task_list reports; pass each one's
          raw too (raw, before_raw), and a line that changed under its index is
          rejected. This is the tool for a note whose ORDER carries meaning -- a
          priority-sorted backlog, a ranked list -- where the alternative is
          rewriting the whole body with burl_note_set_body, which knows nothing
          about the format and overwrites whatever landed since your read. THE
          TASK'S SUBTASKS TRAVEL WITH IT: every line indented under it moves too,
          keeping its own indentation, so the subtree arrives intact -- moved_lines
          says how many lines moved in total. IT REORDERS WITHIN ONE LEVEL AND
          NEVER RE-PARENTS: before_line must name a task at the SAME depth (see
          depth in burl_task_list), and a destination at another depth is rejected,
          because the indent a re-parented subtree should take is not something
          burl can derive without restructuring your list. Nothing here re-parents
          a task; burl_note_set_body is where a caller who means it can see what it
          is changing. before_line inside the moved task's own span is rejected too
          -- a task cannot go in front of itself or of its own subtasks. LINE
          NUMBERS SHIFT for every line between the old position and the new one, so
          any index held from an earlier burl_task_list is stale: from is where the
          task was, task.line is where it landed, and everything else wants a fresh
          burl_task_list. changed false means the task was already there and
          nothing was written. Priorities and text are untouched -- promote a task
          with burl_task_edit, which rejects a priority that would break a sorted
          level and points back here. The move is merged against the version this
          call read, so a line written to the note in between survives:
          merge.diverged says the note now spells lines this call did not, and
          merge.awaiting_resolution says a line collided and the owner owes a
          decision -- stop and tell them rather than writing the note again.
          markdown notes are rejected: a checkbox item can wrap over several lines
          and carry nested items, burl_task_list addresses only its checkbox line,
          and moving that line alone would tear the item in half.

          burl_task_delete:
          Remove one todo.txt task line from a note -- that line and nothing else
          -- addressed by the note_id and line burl_task_list reports; todotxt
          notes only. Use this rather than rewriting the body with
          burl_note_set_body: this touches one line, so it cannot destroy an edit
          somebody else made to the note between your read and your write. LINE
          NUMBERS SHIFT: the note loses a line, so every line below the deleted one
          moves up by one and any line index you are still holding from an earlier
          burl_task_list is stale -- a stale index usually still names a task, just
          the wrong one, so call burl_task_list again before the next delete. The
          result carries the removed task and, in before, the deleted line's exact
          bytes: that is the only record of it, so keep it if there is any chance
          you want it back. Putting it back is not automatic -- burl_task_create
          writes a new line, and although its before_line can place that line where
          this one was, the block comes back under a new identity either way.
          Deleting a task does NOT delete the tasks indented under it: their lines
          stay, keep their indentation, and become subtasks of the nearest
          less-indented task still above them. lines is how many lines the note has
          after the delete. The removal is merged against the version this call
          read, so a line written to the note in between is kept rather than
          deleted with yours: merge.diverged says the note now spells lines this
          call did not, which is also why lines can be larger than you expected,
          and merge.awaiting_resolution says a line collided and the owner owes a
          decision -- stop and tell them rather than writing the note again.
          markdown notes are rejected: a checkbox item can wrap over several lines
          and carry nested items, burl_task_list addresses only its checkbox line,
          and deleting that line alone would leave the rest of the item behind.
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
