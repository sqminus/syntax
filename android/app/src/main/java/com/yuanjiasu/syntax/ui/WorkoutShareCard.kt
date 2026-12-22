package com.yuanjiasu.syntax.ui

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.FileProvider
import com.yuanjiasu.syntax.domain.WorkoutReceipt
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

@Composable
internal fun rememberShareWorkout(
    failed: (String) -> Unit, content: () -> WorkoutReceipt,
): () -> Unit {
    val context = LocalContext.current
    val palette = colors
    val scope = rememberCoroutineScope()
    var sharing by remember { mutableStateOf(false) }
    return {
        if (!sharing) {
            sharing = true
            scope.launch {
                try {
                    val file = withContext(Dispatchers.IO) { exportReceipt(context, content(), palette) }
                    shareReceipt(context, file)
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (_: Exception) {
                    failed("Could not share the workout.")
                } finally {
                    sharing = false
                }
            }
        }
    }
}

private fun exportReceipt(context: Context, receipt: WorkoutReceipt, palette: SyntaxColors): File {
    val directory = File(context.cacheDir, "exports/receipts").apply { mkdirs() }
    val image = ReceiptRenderer(palette).render(receipt)
    try {
        val file = File.createTempFile("Workout-", ".png", directory)
        try {
            file.outputStream().use { check(image.compress(Bitmap.CompressFormat.PNG, 100, it)) }
            return file
        } catch (error: Exception) {
            file.delete()
            throw error
        }
    } finally {
        image.recycle()
    }
}

private fun shareReceipt(context: Context, file: File) {
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    val intent = Intent(Intent.ACTION_SEND).setType("image/png")
        .putExtra(Intent.EXTRA_STREAM, uri)
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        .apply { clipData = ClipData.newRawUri("Workout receipt", uri) }
    context.startActivity(Intent.createChooser(intent, null))
}

private class ReceiptRenderer(private val palette: SyntaxColors) {
    private val width = 360
    private val margin = 24
    private val contentWidth = width - 2 * margin
    private val scale = 3
    private val elements = mutableListOf<(Canvas) -> Unit>()
    private var top = margin

    fun render(receipt: WorkoutReceipt): Bitmap {
        text(receipt.date.uppercase(), 10f, Tone.Ink2, mono = true)
        top += 6
        text(receipt.title, 29f, Tone.Ink1, bold = true, lines = 2)
        rule()
        stats(receipt.stats)
        if (receipt.records.isNotEmpty()) {
            rule()
            text("PERSONAL RECORDS", 10f, Tone.Ink2, mono = true)
            top += 6
            receipt.records.forEach { (name, value) -> row(name, value, badge = "PR") }
            if (receipt.moreRecords > 0) text("+${receipt.moreRecords} more", 11f, Tone.Ink2)
        }
        if (receipt.exercises.isNotEmpty()) {
            rule()
            text("EXERCISES", 10f, Tone.Ink2, mono = true)
            top += 6
            receipt.exercises.forEach { (name, count) -> row(name, count) }
            if (receipt.moreExercises > 0) text("+${receipt.moreExercises} more", 11f, Tone.Ink2)
        }
        rule()
        text("SYNTAX", 10f, Tone.Ink2, bold = true, mono = true)
        val image = Bitmap.createBitmap(width * scale, (top + margin) * scale, Bitmap.Config.ARGB_8888)
        Canvas(image).apply {
            drawColor(palette[Tone.Surface1].toArgb())
            scale(this@ReceiptRenderer.scale.toFloat(), this@ReceiptRenderer.scale.toFloat())
            elements.forEach { it(this) }
        }
        return image
    }

    private fun stats(values: List<Pair<String, String>>) {
        values.chunked(3).forEach { row ->
            val y = top
            val column = contentWidth / 3
            var bottom = y
            row.forEachIndexed { index, (label, value) ->
                top = y
                val x = margin + index * column
                text(label.uppercase(), 10f, Tone.Ink2, x, column - 8, mono = true)
                top += 4
                text(value, 16f, Tone.Ink1, x, column - 8, bold = true, mono = true, lines = 2)
                bottom = maxOf(top, bottom)
            }
            top = bottom + 4
        }
    }

    private fun row(name: String, value: String, badge: String? = null) {
        val y = top
        val start = if (badge == null) margin else margin + 25
        val valueWidth = if (badge == null) 64 else 124
        if (badge != null) {
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = palette[Tone.Surface2].toArgb() }
            elements += { it.drawRoundRect(margin.toFloat(), y.toFloat(), margin + 20f, y + 14f, 3f, 3f, paint) }
            text(badge, 9f, Tone.Ink1, margin + 4, 18, bold = true, mono = true)
            top = y
        }
        text(name, 13f, Tone.Ink1, start, width - margin - valueWidth - start - 8, lines = 2)
        val nameBottom = top
        top = y
        text(value, 11f, Tone.Ink2, width - margin - valueWidth, valueWidth, mono = true, lines = 2,
            align = Layout.Alignment.ALIGN_OPPOSITE)
        top = maxOf(nameBottom, top) + 5
    }

    private fun rule() {
        val y = top + 12f
        val paint = Paint().apply { color = palette[Tone.Line].toArgb(); strokeWidth = 1f }
        elements += { it.drawLine(margin.toFloat(), y, (width - margin).toFloat(), y, paint) }
        top += 25
    }

    private fun text(
        value: String, size: Float, tone: Tone, x: Int = margin, maxWidth: Int = contentWidth,
        bold: Boolean = false, mono: Boolean = false, lines: Int = 1,
        align: Layout.Alignment = Layout.Alignment.ALIGN_NORMAL,
    ) {
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            color = palette[tone].toArgb()
            textSize = size
            typeface = Typeface.create(if (mono) Typeface.MONOSPACE else Typeface.DEFAULT,
                if (bold) Typeface.BOLD else Typeface.NORMAL)
        }
        val layout = StaticLayout.Builder.obtain(value, 0, value.length, paint, maxWidth)
            .setIncludePad(false).setMaxLines(lines).setEllipsize(TextUtils.TruncateAt.END)
            .setAlignment(align).build()
        val y = top
        elements += { canvas ->
            canvas.save()
            canvas.translate(x.toFloat(), y.toFloat())
            layout.draw(canvas)
            canvas.restore()
        }
        top += layout.height
    }
}
