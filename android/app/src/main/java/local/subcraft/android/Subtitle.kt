package local.subcraft.android

import java.util.Locale
import kotlin.math.roundToLong

data class Cue(
    val id: Long,
    val start: Double,
    val end: Double,
    val text: String,
    val sub: String = "",
) {
    val lines: List<String> get() = listOf(text, sub).map { it.trim() }.filter { it.isNotEmpty() }
}

data class Snapshot(val cues: List<Cue>, val selectedId: Long?)

object Subs {
    private var seq = System.currentTimeMillis()
    fun newId(): Long = ++seq

    fun stamp(t: Double, vtt: Boolean = false): String {
        val ms = (maxOf(0.0, t) * 1000).roundToLong()
        val h = ms / 3_600_000
        val m = ms / 60_000 % 60
        val s = ms / 1000 % 60
        val r = ms % 1000
        return if (vtt) String.format(Locale.US, "%02d:%02d:%02d.%03d", h, m, s, r)
        else String.format(Locale.US, "%02d:%02d:%02d,%03d", h, m, s, r)
    }

    fun parseTime(input: String): Double? {
        val clean = input.trim().replace(',', '.').trimEnd('.')
        if (clean.isEmpty()) return null
        val parts = clean.split(':')
        if (parts.size > 3) return null
        var t = 0.0
        for ((i, raw) in parts.withIndex()) {
            val v = raw.trim().toDoubleOrNull() ?: return null
            if (!v.isFinite() || v < 0) return null
            if (i > 0 && v >= 60) return null
            t = t * 60 + v
        }
        return if (t in 0.0..359999.999) t else null
    }

    fun encodeSrt(cues: List<Cue>): String = cues.mapIndexed { i, c ->
        "${i + 1}\n${stamp(c.start)} --> ${stamp(c.end)}\n" + c.lines.joinToString("\n") + "\n"
    }.joinToString("\n")

    fun encodeVtt(cues: List<Cue>): String = "WEBVTT\n\n" + cues.mapIndexed { i, c ->
        "${i + 1}\n${stamp(c.start, true)} --> ${stamp(c.end, true)}\n" + c.lines.joinToString("\n") + "\n"
    }.joinToString("\n")

    fun parse(text: String): List<Cue>? {
        val clean = text.replace("\uFEFF", "").replace("\r\n", "\n").replace('\r', '\n')
            .replace(Regex("\n[ \t]*\n+"), "\n\n")
        val cues = ArrayList<Cue>()
        for (block in clean.split("\n\n")) {
            val lines = block.split("\n")
            val i = lines.indexOfFirst { it.contains("-->") }
            if (i < 0) continue
            val pair = lines[i].split("-->").map { it.trim() }
            if (pair.size != 2) return null
            val a = parseTime(pair[0]) ?: return null
            val b = parseTime(pair[1].split(" ").first()) ?: return null
            if (b <= a) return null
            val words = lines.drop(i + 1).filter { it.trim().isNotEmpty() }
            if (words.isEmpty()) return null
            cues.add(Cue(newId(), a, b, words.first().trim(), words.drop(1).joinToString("\n")))
        }
        if (cues.isEmpty()) return null
        return cues.sortedBy { it.start }
    }

    fun validate(c: Cue, all: List<Cue>, duration: Double, ignoreId: Long? = null): String? {
        if (c.lines.isEmpty()) return "字幕内容不能为空"
        if (!c.start.isFinite() || !c.end.isFinite() || c.start < 0) return "时间无效"
        if (c.end <= c.start) return "结束时间必须大于开始时间"
        if (duration > 0 && c.end > duration + 0.05) return "字幕超出视频时长"
        val others = all.filter { it.id != ignoreId }
        if (others.any { c.start < it.end - 1e-6 && it.start < c.end - 1e-6 }) return "与已有字幕时间重叠"
        return null
    }

    fun clean(raw: String): String =
        raw.replace(Regex("<\\|[^|]*\\|>"), "").replace(Regex("\\s+"), " ").trim()

    fun fromSegments(segments: List<Triple<Double, Double, String>>, duration: Double): List<Cue> {
        val limit = if (duration > 0) duration else Double.MAX_VALUE
        val out = ArrayList<Cue>()
        for ((s, e, raw) in segments.sortedBy { it.first }) {
            val text = clean(raw)
            if (text.isEmpty()) continue
            var a = s.coerceIn(0.0, limit)
            var b = e.coerceIn(a, limit)
            if (b <= a) continue
            val last = out.lastOrNull()
            if (last != null && a < last.end) {
                if (b <= last.end) continue
                a = last.end
            }
            if (b - a < 0.04) continue
            out.add(Cue(newId(), a, b, text))
        }
        return out
    }
}
