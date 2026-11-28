# 0064. A recipe note is a module of steps over named data sets

## Status

**Proposed — 2026-11-28.** Drafted by burl-recipelang for plan 430, against master `bab9a8aad`. Every point under *Decision Outcome* quotes the ruling it rests on, most of them Paul's from 2026-11-28 and a few from earlier reviews; a point that is proposed rather than ruled says so. The points under *Open points* are not ruled, and each carries a recommended option. Nothing in it is built.

Several of Paul's rulings are short answers to numbered questions put to him on plan 430, such as *"1 yes"*. Each is quoted here beside the statement it accepted.

This record is for whoever writes the recipe language refactor's slices, and for anyone later adding a step, a data source or a block kind to recipes. It defines the whole grammar a recipe note is read with: its blocks, meta lines, steps, data sets, verb clauses, `Background:` and `Example:`.

## The principle

A recipe that files each open home task from the Inbox into today's note, once per task, reads like this under this record:

    Recipe: File home tasks
      Doc: Files each open +home task in the Inbox into today's note, and remembers it.
      Schedule: every weekday at 07:00
      Open tasks of [[Inbox]] as inbox
      Tasks of inbox with project "home" as home
      Tasks of home not in [[Filed]] as fresh
      File fresh into [[Today]]

    Verb: File {items: tasks} into {dest: note}
      Doc: Moves the tasks into a note and records each in Filed.
      items: the tasks to file
      dest: where they go
      Move items to dest
      Add rows to [[Filed]] from items

Each step stands alone and passes its result on by name. `fresh` is a set of tasks, and `File fresh into [[Today]]` is one step that acts on the whole set. "Skip what was already processed" is not a loop condition: it is a set difference, `not in [[Filed]]`, bound to a name like any other value. `File` is defined in the same note, after the recipe, so it is private: no other note can call it (section 1). Its slot kind `tasks` is a set of tasks, the recommendation of open point 6. The step wordings (`Tasks of`, `not in`, `Add rows to`) illustrate the grammar; the built-in steps themselves are named when the refactor is sliced.

Paul's statement of the principle: *"so we do gherkin as erlang and design around lisping and pattern matching"*. Read as three layers:

- **Gherkin is the surface.** Steps are readable phrases, keywords are optional, and data comes in Data Tables, Doc Strings or inline JSON.
- **Erlang is the structure.** A note is a module with one export and private functions after it. A verb is chosen by matching its pattern, as a function head is. A name is bound once. There are no loops, and a failed step stops the run, whose undo takes it back.
- **Lisp is the handling of data.** Data sets are lists that steps transform and pass on by name, and recipes are notes, so code is data.

### Influences

Paul was inspired by four traditions, and each one shaped a part of this design.

- **Gherkin** gave the step surface: phrases a person reads aloud, optional `Given`/`When`/`Then`/`And`, Data Tables and Doc Strings, and `Background:`. Gherkin's step definitions are code hidden behind a regex; here they are verb notes written in the same language as the recipe.
- **Erlang** gave the module and the clause. A module exports one function and keeps helpers private, a function has several clauses chosen by pattern, a variable is bound once, and a process that fails is restarted clean rather than repaired ("let it crash").
- **Lisp** gave lists first and code as data. Every intermediate set is a named list, and because a recipe is a note, a recipe can read, write or generate recipes.
- **Literate programming** gave the reading order. A recipe note is prose a person reads top to bottom: what it does (`Doc:`), when (`Schedule:`), the steps, the routines it uses, and examples that show it working. Its `Example:` blocks are documentation that runs.

## Context and Problem Statement

Today a recipe is a note of the recipe format whose first line is `Recipe: <name>` or `Verb: <pattern>`, and every later non-blank line is a step, a verb note's `Doc:` or slot line, or a schedule line. A verb's pattern is literal words and typed slots, as in `Rename {id: note} to {title: text}`. A step is read by matching its tokens against every verb's pattern: the words must match, and each slot takes one token, which is a `[[link]]`, a "quoted" value, or a name an earlier step bound with `as`. There are four value kinds: note, attachment, date and text. A verb note is public to the whole notebook. A verb note whose words read the same as another's is a lint error, and so is a verb note named like a built-in.

A recipe runs only after this machine accepts it. Acceptance hashes the recipe's text and the text of every verb note it calls at any depth, which is called its **reach**, so an edit to any of them asks for acceptance again.

Paul asked for five things on 2026-11-28 that this grammar cannot express:

1. **Structured data**: *"I need a way to keep structured data in notes ... if I can address cells as storage"*, then *"I guess I need a table iterator and a todo.txt iterator"*.
2. **A template context with many fields**: *"where templates are involved we need to allow to pass a context that is dynamic that can have more than one field"*, written *"json on the same line or an inline table"*.
3. **Iteration without loops**: *"maybe this should be like a CTE were the iterator is a data set ... One row is the same as a with clause and multiple rows exposes an interator. A collection of native items like a markdown table or a todo.txt also exposes an iterator"*.
4. **Local routines**: *"plan for a recipe note to combine Recipe and Verbs in the same file so its easy to define local routines"*.
5. **Assertions and examples**: *"I need a syntax to exercise assertions against recipes and verbs"*, then *"I need to be able to add a sample note and create temporal real output or something to count as an assertion"*.

So the question for this record: **what grammar reads a recipe note so that data sets, local verbs, clauses and examples all fit, with each step still a single readable line?**

## Decision Drivers

- **Each step is a universe.** Paul: *"each step is a universe that decorates the scope or takes an action and if that action is a set its designed as such"*. No step reaches into another step's state except through a name.
- **What a step touches is visible in the step.** Every value a step reads is in its own line, by link, quote, literal or name (Paul, 2026-10-15: every value a step produces is bound to a name in the recipe text). This is what makes step-through and the linter work.
- **The linter can say why a line will not run** before anything runs, including a wrong kind, a set where one item belongs, and a call no clause matches.
- **Everyone else is offline.** A notebook is one file that is copied between machines, and each copy works without the others; copies merge when they meet. A run is a record that travels in the file (ADR-0061). A set computed on one copy is not the set the other copy will compute.
- **Acceptance stays per machine and per text.** A recipe runs only when this machine accepted its text and the verbs it reaches (Paul, 2026-10-11 and 2026-10-15).
- **No backward compatibility.** Paul: *"since no one uses them we don't have to be backwards compat we just refactor and update the docs"*.

## Considered Options

The direction was ruled by Paul in conversation, so the options here are the shapes he weighed and set aside that day, recorded so the reasons survive.

- **A per-row block** (`For each row of [[Table]]` with indented steps run once per row). Rejected by Paul: *"thats not generally how gherkin works"*. A block makes every step inside it run under an ambient "current row", which a reader has to track.
- **`Given` as a scope-binding keyword** (`Given [[Inbox]] scoped tasks`). Ruled at first, then superseded when Paul answered *"1 yes"* to the statement that binding is by `as` and keywords carry no meaning. A keyword with a meaning makes the same step legal or illegal depending on its first word.
- **Nested expressions in a slot** (`File (tasks not in [[Filed]]) into [[Today]]`). Not ruled in. Paul was asked which of three things "lisping" meant: lists first, code as data, or nesting. He answered *"yes 1 and by definition 2"*, which took the first two and left nesting out. Every intermediate set is a named `as` binding instead, which step-through can show.

## Decision Outcome

### 1. A note is a module of blocks

A recipe note is one or more **blocks**. A block is a **header** line at the start of a line, followed by its own lines indented under it. The block ends at the next header. Paul: *"the parser is Recipe, meta amd indented steps"*.

| Header | What the block is |
|---|---|
| `Recipe: <name>` | The recipe. Only the first block of a note may be one. |
| `Verb: <pattern>` | A verb: a step others can call, with typed slots. |
| `Background:` | Ruled in; what it holds is open point 1. |
| `Example: <name>` | A scenario that runs the module against sample notes. |

Inside a block, lines come in this order: meta lines, then steps. A Data Table or Doc String is indented deeper than the step it belongs to.

**One recipe per note, and the first block is the export.** Paul: *"I am fine with 1 recipe per file with as many scoped verbs as the module needs. My design is a file with recipe first then verbs following are module level and private to the recipe. A file starting with Verb is public and Verbs below that are private subroutines so there are global and local symbols to provide some override for collision"*, and later *"for now the first block in the recipe file is the export and we may change that latter but signature matching makes pattners also public"*.

- A note whose first block is `Recipe:` is a recipe. Every `Verb:` block after it is private to that note.
- A note whose first block is `Verb:` is a public verb. A later `Verb:` block with the same words is a clause of it, and public with it (section 5). Any other later `Verb:` block is private.
- A private verb whose words match a public verb elsewhere wins inside its own note, as a local name shadows a global one. The linter shows the shadowing as information, so the override is visible.
- Two private blocks in one note with the same words and the same slot kinds are an error.

Proposed on plan 430 with these rulings, and not itself ruled: the linter also marks a private verb that nothing in its note calls.

### 2. Meta lines

Meta lines sit directly under a header, before the first step.

| Block | Meta lines |
|---|---|
| `Recipe:` | `Doc: <text>`, `Schedule: <rule>`, `Skip if missed` (other conditions: open point 4) |
| `Verb:` | `Doc: <text>`, then one `<slot>: <meaning>` line per slot |
| `Example:` | none |

Paul on the recipe's description: *"lets go with Docs as thats whate have already"*, so `Doc:` is the one description keyword for both recipes and verbs. On the schedule: *"I do like the Schedule: sibling to Recipe: and Description"*, so `Schedule:` replaces today's `When` line, with the same three rules: `a day starts`, `every <day> [at HH:MM]`, and `cron "<expr>"`. `Skip if missed` stays as ADR-0061 defined it. A verb's `Doc:` and slot lines stay required and linted (review 1483, where Paul chose the option "A Doc: line under the Verb: line and one line per slot, required and linted").

### 3. Steps

A step is a verb's pattern with each slot filled by one value, optionally followed by `as <name>`.

**Keywords carry no meaning.** Paul answered *"1 yes"* to burl-coordinator's statement on plan 430 that "`Given`, `When`, `Then` and `And` are optional and ignored". A step may start with any of them, and it reads as the step after the word. Conditions are their own words (section 7) and assertions are their own step (section 8).

**Binding is by `as`, once.** The same *"1 yes"* accepted the statement that "a scope is an ordinary step whose result is a set, named with `as` (`Tasks of [[Inbox]] as tasks`)". A name is bound once per block, and binding it again is an error, as it is today. That is Erlang's single assignment.

**A value is one of these:**

| Written | Is | Example |
|---|---|---|
| `[[Title]]` | a note | `[[Inbox]]` |
| `"..."` | text, a filename, a date, or a note path | `"{today}"`, `"Journal > {today}"` |
| a bare name | whatever an earlier step bound, or a slot of the verb | `fresh` |
| `{...}` or `[...]` on the step's line | inline JSON: an object is one row, an array of objects is rows | `{"name": "Ana", "due": "2026-12-01"}` |
| a step whose line ends in `:`, after any `as name` | its last slot is filled by the Data Table or Doc String under it | see below |

Paul on the two data forms: *"so json on the same line or an inline table is preferred"*. A Data Table's first row names the fields, and each row's cells fill the template's `{field}` placeholders of the same names:

    Make note "{name}" under [[People]] from template [[Person]] with:
      | name | due        |
      | Ana  | 2026-12-01 |
      | Ben  | 2026-12-03 |

A Doc String is text between two `"""` lines, and may name a format after the opening quotes (`"""todo.txt`). Paul ruled the Gherkin extras to *"just what we discussed and Background for now"*: Data Tables, Doc Strings and inline JSON, plus `Background:`. Not now: tags, vertical key-value tables, a number kind, comments, and Scenario Outline.

**There are no loops.** A step either acts on one item or is written to take a set and acts on the whole set (section 4).

### 4. Data sets

A **data set** is a list of items that a step yields, transforms or acts on. Paul's direction: *"the iterator is a data set ... One row is the same as a with clause and multiple rows exposes an interator. A collection of native items like a markdown table or a todo.txt also exposes an iterator"*. His ruling on how a step uses one: *"each step is a universe that decorates the scope or takes an action and if that action is a set its designed as such"*.

A data set comes from one of three places:

- **A literal**: inline JSON or a Data Table, written in the step.
- **A native collection**: the tasks of a todo.txt note, the rows of a markdown table note, and later perhaps a note's checkbox items or child notes.
- **Another set**, through a step that filters, maps or subtracts, such as `Tasks of home not in [[Filed]] as fresh`.

**A set action is one step.** burl-coordinator recorded what that ruling means on plan 430: "A set action is one step, so it fails or succeeds as one step, and step-through and undo treat it as one step. The template step given a set makes one note per row because it is a set action, not because of a loop."

**Lists first, and code as data.** Paul on "lisping": *"yes 1 and by definition 2"*. Data sets are lists that steps transform and pass on by name. Recipes and verbs are notes, so a recipe can read, write or generate recipes and verbs. A recipe that writes a recipe or verb note un-accepts what it wrote, because acceptance hashes the text, so generated code never runs until a person accepts it on their machine.

How a slot says it takes a set is open point 6. What makes two items "the same" for `not in` is open point 7.

### 5. Verbs are clauses chosen by kind

Several `Verb:` blocks with the same words and different slot kinds are **clauses** of one verb. A call picks the clause whose slot kinds match the kinds of the values it passes:

    Verb: File {x: attachment} of {from: note} into {to: note}
      ...
    Verb: File {x: tasks} of {from: note} into {to: note}
      ...

`File shot of [[Inbox]] into [[Screenshots]]` runs the first clause when `shot` is an attachment, and `File fresh of [[Inbox]] into [[Today]]` runs the second when `fresh` is a set of tasks. Paul: *"oh yes 3 is exacty correct and the linter can then address arity on the binding pattern I love it, But it also true for public verbs"*.

The linter checks every call against the clauses' patterns and marks:

- a call that no clause matches, naming the kinds each clause takes;
- a call that two clauses match, which is an ambiguous kind (open point 2);
- a clause that can never be chosen, because an earlier clause takes the same kinds.

Today's rule that a verb note may not take a built-in's name stays (Paul, 2026-10-15, choosing the option "No, it's a lint error"): a clause cannot extend a built-in.

### 6. Background

`Background:` is in, by Paul's *"Background for now"*. What it holds with one recipe per note is open point 1.

### 7. Conditions

Paul: *"when is also a conditional to me so a when to execute can also conditionall be a skip if and then a logical clause"*, then answered *"1 yes"* to burl-coordinator's statement on plan 430 that "Conditions are their own words (`Skip if <clause>`, perhaps `Only if <clause>`)". Today's `Skip if missed` is one case of `Skip if <clause>`. Where a condition may be written and what a clause can say are open point 4.

### 8. Examples

Paul: *"I also need a way to simulate or write an example scenario now that we are adding sets and filter conditions. I need to be able to add a sample note and create temporal real output or something to count as an assertion."* He answered *"sounds good"* to the `Example:` sketch and its three recommendations:

    Example: a task already in Filed is not filed again
      Sample [[Inbox]]:
        """todo.txt
        Call the plumber +home
        Buy stamps +home
        """
      Sample [[Filed]]:
        """markdown
        | task |
        |---|
        | Buy stamps +home |
        """
      Sample [[Today]]:
        """todo.txt
        """
      Run
      Expect [[Today]] has 1 open task
      Expect [[Filed]] has 2 rows

Ruled with that answer:

- **An example runs only against its own samples**, in a throwaway notebook holding the samples and the module. It never writes the real notebook, and it writes no run record.
- **Its output stays, openable, until that example's next run**, so a person can open the notes it made.
- **Assertions are `Expect` lines for now.** Snapshot comparison against a recorded output is not now.

`Sample [[Title]]:` makes a note with that title in the throwaway notebook, its body the Doc String under it and its format the one the Doc String names. `Run` runs the module's export. In a verb module it is written with the call to run, as in `Run File items into [[Today]]`. The clauses an `Expect` line can say are open point 5.

### The whole grammar

Informally, one production per line. `INDENT` is deeper indentation than the line above it.

    note         = ( recipe | verb ) { verb | background | example }
    recipe       = "Recipe:" name NEWLINE INDENT { recipe-meta } { step }
    verb         = "Verb:" pattern NEWLINE INDENT "Doc:" text { slot-name ":" text } { step }
    background   = "Background:" NEWLINE INDENT { sample | step }      (* contents: open point 1 *)
    example      = "Example:" name NEWLINE INDENT { sample | step | run | expect }
    recipe-meta  = "Doc:" text
                 | "Schedule:" ( "a day starts" | "every" day [ "at" HH:MM ] | "cron" quoted )
                 | "Skip if missed"                    (* "Skip if <clause>", "Only if <clause>": open point 4 *)
    step         = [ "Given" | "When" | "Then" | "And" ] words-and-values [ "as" name ] [ ":" attached ]
    attached     = INDENT ( data-table | doc-string )
    value        = link | quoted | name | json
    pattern      = word { word | "{" slot-name ":" kind "}" }
    kind         = "note" | "attachment" | "date" | "text" | set-kinds   (* set kinds: open point 6 *)
    data-table   = "|" field { "|" field } "|" NEWLINE { "|" cell { "|" cell } "|" NEWLINE }
    doc-string   = '"""' [ format ] NEWLINE { line } '"""'
    sample       = "Sample" link ":" INDENT doc-string
    run          = "Run" [ step ]                  (* a verb module names the call to run *)
    expect       = "Expect" clause                 (* clauses: open point 5 *)

## Open points

Each open point gives its options with cost, buys and fails, recommended first, and the reason for the recommendation.

### 1. What `Background:` means with one recipe per note

**A. Lines every example in the module shares (recommended).** A `Background:` block holds `Sample` lines and steps that run before each `Example:`, as Gherkin's Background runs before each scenario.

- *Cost:* the block does nothing in a module with no examples, so the linter marks one there.
- *Buys:* Gherkin's own meaning, and a module's examples share their sample notes instead of repeating them. Verbs still see only their slots, so what a step reads stays visible in the step.
- *Fails:* a recipe gets no place for setup shared with its private verbs. That setup has to be passed in a slot.

**B. Module-level bindings that the recipe and its private verbs all see.** This is the reading plan 430 proposed to put to Paul.

- *Cost:* a second scope beside a verb's slots, and the linter has to resolve a bare name in the verb against it.
- *Buys:* a module shares a data set, such as `Tasks of [[Inbox]] as inbox`, without passing it to each private verb.
- *Fails:* a private verb reads a name that is not in its slots, which is the ambient scope Paul's *"each step is a universe"* rules out. It also leaves examples with no shared setup.

**C. Both**, with `Background:` lines visible to the module and run before each example.

- *Cost:* both scopes.
- *Buys:* everything A and B buy.
- *Fails:* one block means two things, and an edit made for the examples changes what the recipe does.

Recommended: **A**, because it keeps every value a verb reads in the verb's own line.

### 2. When a call matches two clauses

A quoted value fits several kinds today: `"a.png"` is text and is also a filename, so a call `File "a.png" of [[Inbox]] into [[Shots]]` would match both an attachment clause and a text clause.

**A. A literal's kind is decided by its form, and only what is still ambiguous is marked (recommended).** A `[[link]]` is a note. A quote that reads as a date (`"{today}"`, `"2026-11-18"`) is a date, and one written as a path (`"Journal > {today}"`) is a note. Any other quote is text, and fills an attachment slot only when no clause takes text. A bound name has the kind it was bound with. A call that two clauses still match is marked, with each clause's line.

- *Cost:* a fixed precedence rule the guide has to state.
- *Buys:* marks only the calls a reader could not resolve either. Adding a clause can change which clause an existing call picks only through the fixed precedence, and when it does, the linter marks the call.
- *Fails:* a filename that looks like a date is read as a date, and has to be bound by a step that yields an attachment first.

**B. Any call two clauses accept is marked.**

- *Cost:* none in the linter.
- *Buys:* the simplest rule to state.
- *Fails:* adding a text clause next to an attachment clause marks every quoted call to the attachment clause, and a person rewrites working lines.

**C. The first clause in the note that matches wins, as in Erlang.**

- *Cost:* none in the linter.
- *Buys:* no marks at all, and order is the rule.
- *Fails:* moving a block up or down the note changes which clause a call runs, with no mark, so a tidy-up edit changes behavior. It also overrides Paul's ruling that *"the linter can then address arity on the binding pattern"*, which plan 430 records as marking "a call that two clauses match (an ambiguous kind)".

Recommended: **A**, because it marks only the calls that are ambiguous to a person reading them.

### 3. Whether clauses of one verb may live in different notes

**A. Clauses live in one note, the one that exports the verb (recommended).** Two public notes whose verbs have the same words stay the error they are today.

- *Cost:* a person adding a clause to someone else's verb edits that note.
- *Buys:* one place to read every clause of a verb, as Erlang requires a function's clauses to sit together in one module. Acceptance covers every clause, since it hashes that note.
- *Fails:* a verb that arrived from another notebook can be extended only by editing its note, so the local copy then differs from the one it came from.

**B. Clauses gather across the notebook**, so any public note can add a clause.

- *Cost:* the linter merges patterns across notes, and the guide explains which note a call reaches.
- *Buys:* extending a verb without editing it.
- *Fails:* a new note can change which clause an accepted recipe calls without that recipe's acceptance noticing. Closing that means the reach also covers every note with the same words, so creating any such note un-accepts every recipe that calls the verb.

Recommended: **A**, because under B a recipe is either open to a clause its reader never saw, or un-accepted by every new note that shares its verb's words.

### 4. Where a condition may be written

Both options use one **clause** grammar shared with `Expect` (open point 5), such as `[[Inbox]] has 0 open tasks`, `today_note exists` or `missed`.

**A. Conditions are meta lines that guard the whole run (recommended).** `Skip if <clause>` and `Only if <clause>` sit under the `Recipe:` header. Conditions on items are filters on sets, written as steps.

- *Cost:* a recipe that wants to skip one step splits that step into a verb with its own condition, or filters its set to empty.
- *Buys:* no control flow inside the steps, so each step stays a universe and step-through shows every step in order. One clause grammar serves conditions and assertions.
- *Fails:* a step that should run only sometimes has no guard of its own.

**B. A step may also end with `only if <clause>`.**

- *Cost:* a skipped state in the runner, in step-through and in undo.
- *Buys:* a single optional step without a verb.
- *Fails:* a later step that uses a name the skipped step would have bound has nothing to read. The linter then has to track names that may be unbound, which is the control flow Paul set aside.

**C. Only `Skip if`, with no `Only if`.**

- *Cost:* none.
- *Buys:* one word to learn.
- *Fails:* a positive condition is written as a negated clause (`Skip if [[Inbox]] has 0 open tasks` for "only if there is work").

Recommended: **A**, because it adds conditions without adding a path through the steps.

### 5. What an `Expect` line can say

**A. A small built-in set of clauses (recommended).** Counts (`[[Today]] has 3 open tasks`, `[[Filed]] has 2 rows`), existence (`[[Journal]] has a child "2026-11-28"`), text (`line 1 of [[Today]] reads "Buy stamps +home"`, `cell task of row 1 of [[Filed]] reads "..."`), and the run itself (`the run changed nothing`, `the run fails at line 4`).

- *Cost:* each clause is a built-in, with its own lint and its own failure message.
- *Buys:* the same clauses serve conditions (open point 4), and a failed `Expect` can say what it found.
- *Fails:* an assertion the set lacks waits for a built-in.

**B. Assertions are verbs**, so a verb note can define its own, built from the built-in clauses.

- *Cost:* a boolean result kind, and a verb that yields one.
- *Buys:* a notebook grows its own assertions.
- *Fails:* an assertion verb can call a writing verb, so an `Expect` line could change the throwaway notebook it is checking.

Recommended: **A** now and **B** later, because B needs a rule that an assertion writes nothing, and A does not.

### 6. How a slot says it takes a set

**A. New item kinds `task` and `row`, and a plural kind for a set of each (recommended).** `{t: task}` takes one task; `{items: tasks}` takes a set of tasks, and likewise `notes`, `attachments` and `rows`. A set passed where one item belongs is marked, and so is one item passed where a set belongs, with the reason, as a wrong kind is marked today. Inline JSON and a Data Table are `rows`; an object alone is one row.

- *Cost:* six new kinds (`task`, `row`, `tasks`, `rows`, `notes`, `attachments`) in the verb registry, the linter, the completer and step-through.
- *Buys:* Paul's *"if that action is a set its designed as such"*: whether a step is a set action is in its pattern. The linter can say exactly what is wrong.
- *Fails:* a verb that takes one note does not take a set of notes, so a set needs a verb written for sets. That is the point of the rule.

**B. Every slot takes one item or a set, and a step given a set runs once per item.**

- *Cost:* the runner lifts every step to sets.
- *Buys:* shorter verbs, since no verb needs a set clause.
- *Fails:* whether a step acts on one item or many is no longer visible in the step, and a step given a set becomes a hidden loop, which Paul ruled out.

**C. One untyped `set` kind.**

- *Cost:* one new kind.
- *Buys:* the smallest change.
- *Fails:* the linter cannot tell a set of tasks from a set of rows, so a wrong set fails only at run time.

Recommended: **A**, because it is what makes a set action visible in the step.

### 7. What makes two items the same, for `not in`

`Tasks of home not in [[Filed]] as fresh` needs to know when a task "is in" a table.

**A. By text, with a named column for rows (recommended).** A task is compared by its text with completion, priority and dates removed. A row is compared by the column the step names (`not in [[Filed]] by task`), or by its first column when none is named.

- *Cost:* the guide states the normalization.
- *Buys:* the table holding what was processed is plain text a person can read and edit, and it travels and merges as a table does.
- *Fails:* editing a task's text after it was filed makes it new again.

**B. By the line's hidden id**, stored in the table.

- *Cost:* the table carries an id column a person cannot read.
- *Buys:* an edited task stays the same task.
- *Fails:* a line id belongs to its note, so a task moved to another note gets a new id (plan 430 backlog (d)) and is processed again.

Recommended: **A**, because the record of what was processed should be something Paul can read and fix by hand.

### 8. How a set step shows in step-through and undo

Under Paul's ruling that a set action is one step, plan 430 records that "step-through and undo treat it as one step". What is open is how the one step is shown, and what a failure part-way through a set leaves.

**A. One record, its changes grouped by item, and a set step writes all or nothing (recommended).** Step-through pauses once before and once after the step. Its bindings show a set as its count and its first items, openable to the rest. Its changes are listed under each item. A set step runs inside one write, so a failure on any item leaves nothing of that step written, and the run stops there.

- *Cost:* a verb that takes a set writes every item inside one database transaction, instead of one transaction per item.
- *Buys:* "fails or succeeds as one step" holds literally, and undo of the run takes the step back as one.
- *Fails:* a large set is one large write, and a failure on its last item discards the work on every item before it.

**B. One record, and a failure keeps the items already done.**

- *Cost:* none beyond A's display.
- *Buys:* work on early items survives a late failure.
- *Fails:* the step neither succeeded nor failed as one step, so step-through shows a half-done set and undo has to know how far it got.

**C. One record per item, walked with step into and step out as a verb call is.**

- *Cost:* item frames in the runner.
- *Buys:* a person can watch each item.
- *Fails:* it is the per-row loop Paul set aside, shown in the debugger instead of the text.

Recommended: **A**, because it is the only option where a set action is exactly one step.

### 9. Desync for set steps

A set is read when its step runs, from the copy that runs it. Two copies offline on the same morning each read their own Inbox and each file what they see.

**A. Each copy computes its own set, and the run record lists the items each copy processed (recommended).** A set action skips an item already in its target ("already done", as a single step does today), so a second run on the same copy repeats nothing. The record of a run (ADR-0061's `recipe_runs`) lists each item's key, by the rule of open point 7.

- *Cost:* item keys in the run record, and an "already done" check per item in each set verb.
- *Buys:* each copy's run is correct on its own. Once the copies meet, `not in [[Filed]]` excludes every task either copy filed, so no later run on either copy files it again, and the two run records show which copy processed which task.
- *Fails:* it does not prevent a double filing when both copies run before they meet. Neither copy's target holds the task, so both move it. After the merge, `[[Today]]` can hold the task twice and `[[Filed]]` has two rows for it. The duplicates are visible and a person removes one. Preventing them needs both copies to agree before acting, which no option here offers while copies are offline.

**B. A set is frozen in the run record and the other copy replays it.**

- *Cost:* replay of runs, which ADR-0061 does not have.
- *Buys:* both copies act on the same items.
- *Fails:* the replaying copy acts on items it may no longer hold, and a run takes effect twice: once where it ran and once where it is replayed.

Recommended: **A**, because it never acts on data a copy does not hold, and the worst case after two offline runs is a duplicate a person can see.

### 10. What a cell or JSON value may hold

This is about the value written in a cell, not the template it fills. The row's field names fill a template's `{field}` placeholders (section 3); the question here is what a cell's own text may contain.

**A. The same as a quoted value (recommended).** A cell or JSON string is text. `{today}`, `{yesterday}` and `{tomorrow}` in it are filled, and so is `{x}` for a name `x` bound by an earlier step, exactly as inside quotes today.

- *Cost:* none beyond today's quote rules.
- *Buys:* one rule for every literal.
- *Fails:* a cell cannot hold a set or a note by reference.

**B. A cell may hold a bare bound name**, read as that name's value.

- *Cost:* the linter resolves names in cells.
- *Buys:* a table can hold a note or a set by name.
- *Fails:* a cell that happens to read like a name changes meaning when a step binds that name.

Recommended: **A**, because braces already mark what is filled.

### 11. What a module's acceptance covers

Acceptance hashes a note's text with its links resolved, and one acceptance covers the whole note, private verbs included.

**A. The run's acceptance covers the export and its private verbs, and not its `Background:` or `Example:` blocks (recommended).**

- *Cost:* acceptance hashes a part of the note rather than the whole body.
- *Buys:* editing an example cannot change what the recipe does, so it does not ask for acceptance again. Examples run in a throwaway notebook and need no acceptance to run (they write nothing real).
- *Fails:* if open point 1 is ruled B or C, `Background:` lines change what the recipe does, and must be hashed.

**B. The whole note.**

- *Cost:* none: it is today's rule.
- *Buys:* the simplest statement.
- *Fails:* every edit to an example asks Paul to read and accept the recipe again.

Recommended: **A**, because acceptance protects a person's notes from writes they did not read, and an example writes only to its throwaway notebook.

### 12. One grammar, one IR and one interpreter, or a reader per consumer

Paul asked *"will our gherkin style have a IR and grammar for an interpeter?"*, then *"I figure thats something crystal might be good at"*.

Today a recipe line is read several times, by several readers. `Document` splits the note into lines. The linter, the runner's planner, the vocabulary's call graph and VERBLINKS' CALLS list each walk those lines and call `Vocabulary.split_binding` and `Vocabulary.best` for themselves. The schedule reader matches raw words with `strip.split` and never sees tokens at all. The completer builds its own `Document` from the lines above the caret. Two structures already serve as an informal intermediate representation (IR): the `Token` and `Phrase` of the phrase reader, and the runner's `Run::Step`. No grammar is written down anywhere except in this record.

The options below were proposed by burl-coordinator and are not ruled.

**A. The grammar in this record is normative, one parser reads it, one typed IR comes out, and the interpreter walks the IR (recommended).**

- **One parser.** It is hand-written recursive descent, which is how Crystal's own compiler parses. A spec walks every example in this record's grammar, so the grammar and the parser cannot drift apart.
- **One IR, resolved once.** It holds the module and its blocks (each block's kind and visibility). Each step carries its chosen clause, its slot values and their kinds, and whether it takes one item or a set. It also holds the `as` bindings with their kinds, the conditions and the `Expect` lines.
- **Every reader uses that IR.** The linter, completer, runner, step-through, preview, CALLS and USED BY, acceptance and the MCP lint tool all read it. Clause choice and single assignment are settled when the IR is resolved, and the interpreter never decides either.

In Crystal the IR's nodes are records joined in one union alias. Every reader dispatches on them with `case ... in`, and adding a node kind is then a compile error in every reader that does not handle it. This was measured with Crystal 1.21.0 on a three-type probe. Over a union alias of records, `case ... in` missing one type fails with `case is not exhaustive`, and covering all three compiles. Over an abstract struct with three concrete subtypes, covering all three still fails, because the compiler also asks for the abstract type itself. Satisfying it needs a catch-all branch, which gives the check up. So the IR is a union of records, not a class or struct hierarchy.

- *Cost:* it is the refactor's first and largest slice, and every slice after it builds on it. Each reader listed above is rewritten to read the IR. The parser must also serve the editor. It has to read half-typed lines and keep going after an error, producing error nodes the linter turns into marks. Its cost per editing frame has to be measured against today's lint, which is already cached by `Vocabulary.inputs_digest`.
- *Buys:* one reading of a line, so the linter and the runner cannot disagree about which verb or clause a step calls. Each new construct in this record (blocks, Data Tables, Doc Strings, JSON, clauses, set kinds, `Example:`) is added once, in the parser and the IR, instead of in six readers. Exhaustive dispatch turns a forgotten case into a build failure.
- *Fails:* until the slice lands, nothing else in the refactor can start, so the first visible change waits for it.

**B. One shared parser and syntax tree, with resolution left to each reader.**

- *Cost:* a smaller first slice. Lines are tokenized once and blocks found once, while each reader still matches clauses and kinds itself.
- *Buys:* one place that knows the shape of a note.
- *Fails:* clause choice and kind checking stay duplicated in the linter and the runner, which is exactly where clauses chosen by kind make them most likely to disagree.

**C. Keep a reader per consumer, as today.**

- *Cost:* none up front.
- *Buys:* no large first slice, so the first construct ships sooner.
- *Fails:* each construct in this record is added to every reader separately. The readers already differ: the schedule reader splits raw words while the linter reads tokens.

Recommended: **A**, because clauses chosen by kind are only safe when one resolver decides the clause for linting and for running alike.

## Backward compatibility

None, on Paul's word: *"since no one uses them we don't have to be backwards compat we just refactor and update the docs"*. A recipe written for today's grammar is read by the new one and linted like any other text. Three marks will appear on today's recipes:

- **Steps not indented under their header** are marked, since indentation now says which block a line belongs to. The guide's own examples are written this way and change with it.
- **A `When` schedule line** reads, with `When` ignored, as a step no verb reads. The mark the `Schedule:` change adds for it (`Write this schedule as "Schedule: ..."`, from SCHEDULEHDR, below) stays as an ordinary lint message.
- **A second `Verb:` note with the same words** stays an error, unless it is moved into the first note as a clause (open point 3).

No migration rewrites a recipe, and no notebook format changes for the grammar. A run record gains item keys only if open point 9 is ruled A, and that change rides whatever format version is current when it is built.

## Impact on work in flight

**VERBLINKS** (lane-verblinks) lists a recipe's calls under CALLS and a verb's callers under USED BY, reading each step that resolves to exactly one verb. Under this record:

- A call to a private verb jumps to its block in the same note, by line, instead of to another note. CALLS lists it apart from public verbs, or marks it as local.
- USED BY on a public verb does not count a module whose private verb shadows it, since that module never calls the public one.
- A call to a verb with several clauses resolves to one clause, so the link names the clause's block, not only its note.
- The step reader skips meta lines, Data Table and Doc String lines, and the lines of `Example:` and `Background:` blocks, as it skips schedule lines today. Whether an example's `Run` line counts as a use for USED BY is a choice for the slice that builds examples.
- The vocabulary admits only a note's export (and its clauses) to the notebook's public verbs. Today any recipe-format note starting `Verb:` is admitted whole.

**SCHEDULEHDR** (lane-schedulehdr) builds `Schedule:` and the recipe's `Doc:` line, and reads a step led by `Given`, `When`, `Then` or `And` as the step after it. That is section 3's ruling as built, and this record keeps it. Plan 430 still holds a line saying the four keywords are marked "not available yet"; Paul's later ruling replaced it, and SCHEDULEHDR follows the later one. SCHEDULEHDR's `Document` reads one header; the refactor turns `Document` into a list of blocks, each with its own meta lines and steps, so `Schedule:` and `Doc:` move from the note to its `Recipe:` block without changing what they say.

Both lanes touch `recipe.cr`, `recipe/document.cr`, `recipe/linter.cr`, `recipe/vocabulary.cr` and `recipe/schedule.cr`. The refactor's slices are written against master after both merge.

## Consequences

- **Good:** loops, template contexts, processed-items tracking and per-kind behavior all become ordinary steps and clauses, so the runner, the linter and step-through keep one model: a step, its values and its bindings.
- **Good:** a recipe note reads top to bottom as a document, with its examples running as proof that it does what its `Doc:` says.
- **Good:** private verbs let a recipe override a public verb for itself without renaming it, and the override is shown.
- **Cost:** indentation becomes meaningful, and the linter has to report a misindented line with a reason a person can act on.
- **Cost:** six new kinds (open point 6) and a JSON token reach the registry, the MCP schema, the completer and step-through.
- **For the future, not decided here: recipes on every platform.** Paul: *"that lets the interpreter run from the backend and everything can absorbe it including the android we just have to provide verb profiles compatibility per platform at the implementation. Thats for the future but something to consider"*. Under open point 12's option A, the IR and the interpreter live in the backend, which the Android app's libburl also compiles. So burl-ui, burl-mcp, the CLI and the phone could all run the same recipes. Each platform would declare a **verb profile**: the verbs it implements. A phone might lack the file and UI verbs, and headless burl-mcp the UI ones. The linter, or the acceptance step, then marks a recipe that calls a verb its platform lacks, before the recipe runs. One bound applies to the phone today. libburl is built with `-Dwithout_mt` and answers only the one engine thread that loaded it, which a sync already holds for its whole download. A recipe run on the phone would hold that thread the same way, so reading or switching notebooks would wait behind it.
- **Cost:** examples need a throwaway notebook built from samples and the module, kept until the next run, which is new machinery beside the runner.
- **Risk:** set steps that write many items in one write (open point 8, A) make a large write. A size budget per run, already named in plan 430's limits, applies to sets too.

## References

- **plan 430.** burl.burl note 430, *PLAN -- recipes: Gherkin-forward operators and verbs that burl lints, runs and schedules*; sections dated 2026-11-28 from *Requested by Paul, 2026-11-28 (chat): tables as a recipe's structured storage* to *Recipe files as modules (Paul, 2026-11-28, chat)*.
- **The grammar today.** master `bab9a8aad`; `backend/src/burl/recipe.cr`; `backend/src/burl/recipe/document.cr` (headers, `Doc:` and slot lines); `backend/src/burl/recipe/phrase.cr` (tokens, patterns); `backend/src/burl/recipe/linter.cr` (bindings, kinds, single assignment); `backend/src/burl/recipe/vocabulary.cr` (`Vocabulary.of`, `best`, `split_binding`); `backend/src/burl/recipe/schedule.cr` (the `When` line); `backend/src/burl/placeholders.cr` (`{today}`, `{yesterday}`, `{title}`); `backend/src/burl/verbs.cr` (`Verbs::Kind`).
- **review 1483.** Plan 430 slice 2 review; item 2, a verb note's `Doc:` and slot lines are required and linted.
- **ADR-0061.** `docs/adr/0061-what-runs-a-recipes-schedule-while-burl-is-closed-and-where-a-run-is-recorded.md`; `Skip if missed`, `recipe_runs`, run identity (recipe stable id, scheduled date).
- **the undo interface.** Plan 430, *Slice 3's undo interface merged 2026-11-18*; `396a7161`.
- **plan 430 backlog (d).** A task moved to another note gets new line ids and loses its author.
- **VERBLINKS.** Branch `lane-verblinks`, worktree `burl-lane-verblinks`; `backend/src/burl/recipe/calls.cr` (`step_reads`, `CallList`); plan 430, *VERBLINKS review for Paul (2026-11-28)*.
- **SCHEDULEHDR.** Branch `lane-schedulehdr`, `898d8925c`; `Schedule:`, the recipe's `Doc:`, keywords dropped in `Vocabulary.split_binding`.
- **the phone's engine thread.** `android/flake-module.nix:149` (`-Dwithout_mt` libburl build); burl.burl note 1907, *NOTE 2026-11-27 -- M7/M8 on the phone: why other notebooks wait during a sync, and what the engine needs*; `EngineThread.kt:17`.
- **the recipes guide.** `docs/guide/recipes.md`, newest on `lane-release80` at `b72cba3cf`.
