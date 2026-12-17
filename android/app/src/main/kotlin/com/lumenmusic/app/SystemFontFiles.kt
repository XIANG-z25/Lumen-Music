package com.lumenmusic.app

import android.content.Context
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.fonts.Font
import android.graphics.text.TextRunShaper
import android.os.Build
import androidx.annotation.RequiresApi
import java.io.File

/**
 * The files behind the font that the phone draws its own text with.
 *
 * Flutter looks fonts up by itself and misses the ones that manufacturers or
 * themes put in place of the default, so it has to be handed the files.
 */
object SystemFontFiles {
    private val weights = intArrayOf(400, 500, 700)

    /** For each of [samples], the files it is drawn with in all weights. */
    fun find(context: Context, samples: List<String>): List<List<String>> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return emptyList()
        return samples.map { text ->
            weights.toList().mapNotNull { weight -> fontFor(text, weight) }
                .distinctBy { it.file ?: it.sourceIdentifier }
                .mapNotNull { pathOf(it, context) }
        }
    }

    @RequiresApi(Build.VERSION_CODES.S)
    private fun fontFor(text: String, weight: Int): Font? {
        val paint = Paint().apply {
            typeface = Typeface.create(Typeface.DEFAULT, weight, false)
            textSize = 32f
        }
        val glyphs = TextRunShaper.shapeTextRun(
            text, 0, text.length, 0, text.length, 0f, 0f, false, paint,
        )
        return if (glyphs.glyphCount() > 0) glyphs.getFont(0) else null
    }

    @RequiresApi(Build.VERSION_CODES.S)
    private fun pathOf(font: Font, context: Context): String? {
        // Flutter can only open the first font of a collection.
        if (font.ttcIndex != 0) return null
        val file = font.file
        if (file != null && file.canRead()) return file.path
        // Fonts of a theme may exist in memory only.
        val bytes = font.buffer.duplicate().apply { rewind() }
        val size = bytes.remaining()
        // The table directory at the start has checksums of all that follows.
        val head = ByteArray(minOf(size, 1024)).also { bytes.duplicate().get(it) }
        val folder = File(context.cacheDir, "system-fonts").apply { mkdirs() }
        val copy = File(folder, "$size-${head.contentHashCode()}.ttf")
        if (copy.length() != size.toLong()) {
            copy.outputStream().channel.use { it.write(bytes) }
        }
        return copy.path
    }
}
