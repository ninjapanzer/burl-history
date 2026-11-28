import co.burl.droid.RemarkModel
import co.burl.droid.RemarkModel.Line
import co.burl.droid.RemarkModel.Mark
import co.burl.droid.RemarkModel.Remark

// Run by the APK's build (android/flake-module.nix): a failure stops the
// APK from being built. Slice REMARKS (Paul, REVIEW 1908 items 5-8).
fun main() {
    var failures = 0
    fun check(what: String, got: Any?, want: Any?) {
        if (got != want) { failures++; println("FAIL: $what: got <$got>, want <$want>") } else println("ok: $what")
    }
    val lines = listOf(Line("a", "# Watering plan"), Line("", ""), Line("c", "How often each bed is watered."),
        Line("d", ""), Line("e", "- The neighbor"))
    fun r(id: String, line: String, at: String, mine: Boolean = false, waiting: Boolean = false, retired: Boolean = false) =
        Remark(id, line, if (mine) "a1".repeat(16) else "b2".repeat(16), mine, waiting, at, "", "text $id", retired)
    val remarks = listOf(
        r("r2", "e", "2026-11-27T18:12:00.000Z", mine = true, waiting = true),
        r("r1", "e", "2026-11-26T21:04:00.000Z"),
        r("r3", "c", "2026-11-27T10:00:00.000Z"),
        r("r4", "c", "2026-11-27T11:00:00.000Z", retired = true),
        r("r5", "gone", "2026-11-27T12:00:00.000Z"))

    check("marks: one per line, by source line (index + 1), retired and unknown lines left out",
        RemarkModel.marks(lines, remarks), listOf(Mark(3, 1, false), Mark(5, 2, true)))
    check("a mark is amber only for this phone's own waiting remark",
        RemarkModel.marks(lines, listOf(r("x", "c", "2026-11-27T10:00:00.000Z", mine = false, waiting = true))),
        listOf(Mark(3, 1, false)))
    check("the line at source line 3 is the note's third line", RemarkModel.lineAt(lines, 3)?.sid, "c")
    check("a line with no id cannot be remarked", RemarkModel.lineAt(lines, 2), null)
    check("past the end there is no line", RemarkModel.lineAt(lines, 9), null)
    check("a line's remarks, oldest first, both sides together",
        RemarkModel.onLine(remarks, "e").map { it.id }, listOf("r1", "r2"))
    check("a tie on time orders by id, as every copy does",
        RemarkModel.onLine(listOf(r("z", "c", "2026-11-27T10:00:00.000Z"), r("y", "c", "2026-11-27T10:00:00.000Z")), "c").map { it.id },
        listOf("y", "z"))
    check("a block from source line 3 to 5 holds the lines that can take a remark",
        RemarkModel.block(lines, 3, 5).map { it.sid }, listOf("c", "d", "e"))
    check("a block's remarks: every line's, oldest first",
        RemarkModel.onLines(remarks, listOf("c", "e")).map { it.id }, listOf("r1", "r3", "r2"))
    check("this phone's own remark reads This phone", RemarkModel.author(remarks[0]), "This phone")
    check("another's shows its author as stored (item 7: a device id)", RemarkModel.author(remarks[1]), "b2".repeat(16))
    check("the heading counts", listOf(RemarkModel.heading(1), RemarkModel.heading(2)),
        listOf("1 remark on this line", "2 remarks on this line"))
    check("a time reads as month, day and clock", RemarkModel.stamp("2026-11-26T21:04:00.000Z", java.time.ZoneOffset.UTC), "Nov 26, 21:04")
    check("a time that does not parse reads as stored", RemarkModel.stamp("soon", java.time.ZoneOffset.UTC), "soon")

    if (failures > 0) { println("$failures failures"); System.exit(1) }
    println("all ok")
}
