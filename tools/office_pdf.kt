package com.islamws.all_in_one

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.pdf.PdfDocument
import android.text.Layout
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import android.text.TextUtils
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import java.io.File
import java.util.concurrent.Executors

/**
 * Workbooks and documents as PDFs, drawn with Android's own text engine so
 * Arabic is shaped and joined properly and the text stays selectable.
 */
class OfficePdf(private val context: Context) {
    private val worker = Executors.newSingleThreadExecutor()

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        val out = call.argument<String>("out")
        if (out == null) {
            result.error("no_out", "No place to save the PDF", null)
            return
        }
        worker.execute {
            try {
                val pages = when (call.method) {
                    "xlsx" -> workbook(call.argument<String>("sheets") ?: "[]", out)
                    "docx" -> document(call.argument<String>("paragraphs") ?: "[]", out)
                    else -> {
                        result.notImplemented()
                        return@execute
                    }
                }
                result.success(pages)
            } catch (e: Throwable) {
                result.error("pdf_failed", e.message ?: e.toString(), null)
            }
        }
    }

    // ------------------------------------------------------------- drawing

    private val pageWidth = 595 // A4 at 72 dpi
    private val pageHeight = 842
    private val margin = 28f
    private val cellPadding = 4f

    private fun bodyPaint(size: Float = 9f) = TextPaint().apply {
        isAntiAlias = true
        color = Color.BLACK
        textSize = size
    }

    private fun titlePaint() = TextPaint().apply {
        isAntiAlias = true
        color = Color.DKGRAY
        textSize = 11f
    }

    private fun linePaint() = Paint().apply {
        isAntiAlias = true
        color = Color.LTGRAY
        strokeWidth = 0.6f
        style = Paint.Style.STROKE
    }

    /** Lays text out so Arabic joins correctly and long text wraps. */
    private fun layout(text: String, paint: TextPaint, width: Int, maxLines: Int = 2): StaticLayout {
        val builder = StaticLayout.Builder.obtain(text, 0, text.length, paint, width)
            .setAlignment(Layout.Alignment.ALIGN_NORMAL)
            .setTextDirection(TextDirectionHeuristics.FIRSTSTRONG_LTR)
            .setMaxLines(maxLines)
            .setEllipsize(TextUtils.TruncateAt.END)
            .setLineSpacing(0f, 1f)
        return builder.build()
    }

    private fun drawCell(
        canvas: Canvas,
        text: String,
        paint: TextPaint,
        left: Float,
        top: Float,
        width: Float,
        height: Float,
    ) {
        if (text.isEmpty()) return
        val inner = (width - cellPadding * 2).toInt().coerceAtLeast(1)
        val l = layout(text, paint, inner)
        canvas.save()
        // Vertically centred inside the cell.
        val y = top + ((height - l.height) / 2f).coerceAtLeast(0f)
        canvas.translate(left + cellPadding, y)
        l.draw(canvas)
        canvas.restore()
    }

    private fun workbook(sheetsJson: String, out: String): Int {
        val sheets = JSONArray(sheetsJson)
        val document = PdfDocument()
        val grid = linePaint()
        var pageNumber = 0
        for (s in 0 until sheets.length()) {
            val sheet = sheets.getJSONObject(s)
            val name = sheet.optString("name", "Sheet")
            val rows = sheet.optJSONArray("rows") ?: JSONArray()
            var columns = 1
            for (r in 0 until rows.length()) {
                val row = rows.optJSONArray(r) ?: continue
                if (row.length() > columns) columns = row.length()
            }
            val usable = pageWidth - margin * 2
            val columnWidth = usable / columns.coerceAtLeast(1)
            val body = bodyPaint()
            val title = titlePaint()

            var page = document.startPage(
                PdfDocument.PageInfo.Builder(pageWidth, pageHeight, ++pageNumber).create()
            )
            var canvas = page.canvas
            var y = margin
            // Sheet name at the top of every page of that sheet.
            fun header() {
                canvas.drawText(name, margin, y + 12f, title)
                y += 20f
            }
            header()

            for (r in 0 until rows.length()) {
                val row = rows.optJSONArray(r) ?: continue
                var rowHeight = 0f
                val heights = ArrayList<Float>()
                for (c in 0 until columns) {
                    val text = if (c < row.length()) row.optString(c, "") else ""
                    val inner = (columnWidth - cellPadding * 2).toInt().coerceAtLeast(1)
                    val h: Float =
                        if (text.isEmpty()) 0f else layout(text, body, inner).height.toFloat()
                    heights.add(h)
                    if (h > rowHeight) rowHeight = h
                }
                rowHeight += cellPadding * 2
                if (rowHeight < 16f) rowHeight = 16f
                if (y + rowHeight > pageHeight - margin - 16f) {
                    document.finishPage(page)
                    page = document.startPage(
                        PdfDocument.PageInfo.Builder(pageWidth, pageHeight, ++pageNumber).create()
                    )
                    canvas = page.canvas
                    y = margin
                    header()
                }
                // Cells, then the row's lines.
                for (c in 0 until columns) {
                    val text = if (c < row.length()) row.optString(c, "") else ""
                    val left = margin + c * columnWidth
                    drawCell(canvas, text, body, left, y, columnWidth, rowHeight)
                }
                canvas.drawRect(margin, y, margin + usable, y + rowHeight, grid)
                y += rowHeight
            }
            document.finishPage(page)
        }
        File(out).parentFile?.mkdirs()
        File(out).outputStream().use { document.writeTo(it) }
        document.close()
        return pageNumber
    }

    private fun document(paragraphsJson: String, out: String): Int {
        val paragraphs = JSONArray(paragraphsJson)
        val pdf = PdfDocument()
        val paint = bodyPaint(11f)
        var pageNumber = 0
        var page = pdf.startPage(
            PdfDocument.PageInfo.Builder(pageWidth, pageHeight, ++pageNumber).create()
        )
        var canvas = page.canvas
        var y = margin
        val width = (pageWidth - margin * 2).toInt()

        for (i in 0 until paragraphs.length()) {
            val text = paragraphs.optString(i, "")
            if (text.isBlank()) {
                y += 8f
                continue
            }
            val l = layout(text, paint, width, maxLines = 400)
            if (y + l.height > pageHeight - margin - 16f) {
                pdf.finishPage(page)
                page = pdf.startPage(
                    PdfDocument.PageInfo.Builder(pageWidth, pageHeight, ++pageNumber).create()
                )
                canvas = page.canvas
                y = margin
            }
            canvas.save()
            canvas.translate(margin, y)
            l.draw(canvas)
            canvas.restore()
            y += l.height + 6f
        }
        pdf.finishPage(page)
        File(out).parentFile?.mkdirs()
        File(out).outputStream().use { pdf.writeTo(it) }
        pdf.close()
        return pageNumber
    }
}
