package co.burl.droid

import android.app.Activity
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.EditText
import android.widget.LinearLayout

// Remarks on the phone (slice REMARKS; Paul, REVIEW 1908 items 6-8), drawn
// as frames r2 and r3 draw them: the sheet a remark is written in, with
// the line quoted above it, and a line's remarks, oldest first, this
// phone's unsent one in amber with the words that say it waits. Worded by
// RemarkModel.
class RemarkScreens(private val a: Activity, private val s: Screens) {
    private fun wrap(top: Int, bottom: Int) = LinearLayout.LayoutParams(
        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
        topMargin = s.dp(top); bottomMargin = s.dp(bottom)
    }

    private fun quote(text: String): View = s.text(text, 13f, Palette.MUTED).apply {
        background = s.rounded(Palette.PANEL, 10f)
        setPadding(s.dp(12), s.dp(10), s.dp(12), s.dp(10))
        maxLines = 3
        ellipsize = android.text.TextUtils.TruncateAt.END
    }

    // r2: "Remark on this line", the line, a box, and Save. Save is offered
    // only with text in the box; it is handed the text as typed.
    fun write(lineText: String, onSave: (String) -> Unit): View {
        val body = LinearLayout(a).apply { orientation = LinearLayout.VERTICAL; setPadding(s.dp(20), 0, s.dp(20), s.dp(24)) }
        body.addView(s.text("Remark on this line", 18f, bold = true), wrap(4, 10))
        body.addView(quote(lineText), wrap(0, 12))
        val box = EditText(a).apply {
            hint = "Write a remark"
            textSize = 15f
            minLines = 3
            gravity = Gravity.TOP or Gravity.START
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
            setTextColor(Palette.INK)
            setHintTextColor(Palette.MUTED)
            background = s.rounded(Palette.BG, 10f, Palette.ACCENT, 2f)
            setPadding(s.dp(12), s.dp(10), s.dp(12), s.dp(10))
        }
        body.addView(box, wrap(0, 12))
        val save = s.text("Save remark", 15f, android.graphics.Color.WHITE, bold = true, gravity = Gravity.CENTER).apply {
            background = s.rounded(Palette.ACCENT, 22f)
            setOnClickListener { box.text.toString().takeIf { it.isNotBlank() }?.let(onSave) }
        }
        body.addView(save, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, s.dp(44)))
        body.addView(s.text(RemarkModel.SAVED_LINE, 12f, Palette.MUTED, gravity = Gravity.CENTER), wrap(10, 0))
        box.requestFocus()
        return body
    }

    // r3/r4: the line's remarks, oldest first; this phone's unsent one is
    // amber and says it waits; "Add a remark…" at the foot opens r2.
    fun list(lineText: String, remarks: List<RemarkModel.Remark>, zone: java.time.ZoneId, onAdd: () -> Unit): View {
        val body = LinearLayout(a).apply { orientation = LinearLayout.VERTICAL; setPadding(s.dp(20), 0, s.dp(20), s.dp(24)) }
        body.addView(s.text(RemarkModel.heading(remarks.size), 18f, bold = true), wrap(4, 10))
        body.addView(quote(lineText), wrap(0, 12))
        for (r in remarks) {
            val waits = r.mine && r.waiting
            val card = LinearLayout(a).apply {
                orientation = LinearLayout.VERTICAL
                background = if (waits) s.rounded(Palette.WARN_BG, 10f, Palette.WARN_RULE) else s.rounded(Palette.BG, 10f, Palette.RULE)
                setPadding(s.dp(12), s.dp(10), s.dp(12), s.dp(10))
            }
            val who = RemarkModel.author(r) + " · " + RemarkModel.stamp(r.at, zone)
            card.addView(s.text(who, 12f, if (waits) Palette.WARN else Palette.MUTED, bold = true).apply {
                isSingleLine = true; ellipsize = android.text.TextUtils.TruncateAt.MIDDLE
            })
            card.addView(s.text(r.text, 15f), wrap(4, 0))
            if (waits) card.addView(s.text(RemarkModel.WAITS, 11f, Palette.WARN), wrap(4, 0))
            body.addView(card, wrap(0, 8))
        }
        body.addView(s.text("Add a remark…", 15f, Palette.MUTED).apply {
            background = s.rounded(Palette.BG, 10f, Palette.RULE)
            setPadding(s.dp(12), s.dp(12), s.dp(12), s.dp(12))
            setOnClickListener { onAdd() }
        }, wrap(4, 0))
        return body
    }
}
